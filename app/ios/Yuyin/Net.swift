import Foundation
import Network
import Security
import SwiftUI

/// 钥匙放在钥匙串里。锁屏时后台也要能传，所以用「开机解锁过一次之后都能读」。
enum Keychain {
    private static func base(_ k: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Bundle.main.bundleIdentifier ?? "yuyin", kSecAttrAccount as String: k]
    }
    static func get(_ k: String) -> String? {
        var q = base(k)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ k: String, _ v: String) {
        SecItemDelete(base(k) as CFDictionary)
        guard !v.isEmpty else { return }
        var add = base(k)
        add[kSecValueData as String] = Data(v.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// 一个带锁的小盒子：主线程写，后台的上传队列读。
final class Atomic<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}

/// 现在读数据用哪个地址（没有能用的就是 nil）。
let apiBase = Atomic<URL?>(nil)
/// 现在上传用哪个地址。和上面的区别：走流量而没开「用流量上传」时，这个是 nil。
let uploadBase = Atomic<URL?>(nil)
/// 上传停着的原因，给界面显示。
let holdReason = Atomic<String?>(nil)

struct Endpoint: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var url: String
    var kind: String            // lan：家里的网络；wan：公网
    var custom: Bool?           // 手动加的：家里更新地址表时不动它
}

enum Probe: Equatable { case unknown, trying, ok(Int), down }

/// 家里那台电脑怎么连：存一张地址表，从上往下试，哪个先通用哪个。换网络时重试。
@MainActor
final class ServerLink: ObservableObject {
    static let shared = ServerLink()

    @Published var endpoints: [Endpoint] { didSet { save(); choose() } }
    @Published var probes: [String: Probe] = [:]
    @Published var active: Endpoint?
    @Published var policy: String { didSet { UserDefaults.standard.set(policy, forKey: "linkPolicy"); choose() } }          // auto / lan / wan
    @Published var cellularOK: Bool { didSet { UserDefaults.standard.set(cellularOK, forKey: "cellularOK"); choose() } }
    @Published var follow: Bool { didSet { UserDefaults.standard.set(follow, forKey: "followServer") } }
    @Published var expensive = false          // 现在走的是流量或别人的热点
    @Published var online = true
    @Published var paired = !Config.token.isEmpty
    @Published var testing = false
    // 家里那边的设置（连上后读回来）
    @Published var engine = "accurate"
    @Published var retainDays: Int?
    @Published var voiceEnrolled: Bool?
    @Published var ai: [String: Bool] = [:]          // 0.14：AI 总结的四个开关（every / gate / learn / clear）
    @Published var model: String?
    @Published var cardPrefs: [String: Int] = [:]  // 每类卡片被忽略过几次

    private let monitor = NWPathMonitor()
    private var timer: Timer?
    private var ticks = 0
    private var started = false
    private var lastProbe = Date.distantPast
    var onChange: (() -> Void)?               // 连上了：让上传队列再试一次

    private static func isLAN(_ url: String) -> Bool {
        guard let h = URL(string: url)?.host else { return false }
        return h.hasSuffix(".local") || h.hasPrefix("192.168.") || h.hasPrefix("10.") || h.hasPrefix("172.") || h == "localhost" || h.hasPrefix("127.")
    }

    private init() {
        let d = UserDefaults.standard
        policy = d.string(forKey: "linkPolicy") ?? "auto"
        cellularOK = d.bool(forKey: "cellularOK")
        follow = d.object(forKey: "followServer") as? Bool ?? true
        if let raw = d.data(forKey: "endpoints"), let list = try? JSONDecoder().decode([Endpoint].self, from: raw), !list.isEmpty {
            endpoints = list
        } else {
            let u = Config.legacyURL          // 升级上来的：原来那一个地址先放进表里
            endpoints = [Endpoint(id: u, name: Self.isLAN(u) ? String(localized: "家里 Wi-Fi") : String(localized: "公网"), url: u, kind: Self.isLAN(u) ? "lan" : "wan", custom: nil)]
        }
    }

    private func save() {
        if let raw = try? JSONEncoder().encode(endpoints) { UserDefaults.standard.set(raw, forKey: "endpoints") }
    }

    func start() {
        guard !started, !Config.demo else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                self.online = path.status == .satisfied
                self.expensive = path.isExpensive
                await self.probeAll()
            }
        }
        monitor.start(queue: .global(qos: .utility))
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.ticks += 1
                if self.active == nil || self.ticks % 7 == 0 { await self.probeAll() }      // 没连上：45 秒试一次；连着：约 5 分钟看一眼
            }
        }
    }

    // MARK: 试地址

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private static func probe(_ e: Endpoint) async -> Probe {
        guard let u = URL(string: e.url)?.appendingPathComponent("health") else { return .down }
        var r = URLRequest(url: u)
        r.timeoutInterval = e.kind == "lan" ? 1.5 : 5
        let t0 = Date()
        guard let (_, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return .down }
        return .ok(max(1, Int(Date().timeIntervalSince(t0) * 1000)))
    }

    func probeAll() async {
        guard !testing else { return }
        testing = true
        lastProbe = Date()
        let list = endpoints
        for e in list where probes[e.id] == nil || probes[e.id] == .down || probes[e.id] == .unknown { probes[e.id] = .trying }
        let results = await withTaskGroup(of: (String, Probe).self) { g -> [(String, Probe)] in
            for e in list { g.addTask { (e.id, await Self.probe(e)) } }
            var out: [(String, Probe)] = []
            for await r in g { out.append(r) }
            return out
        }
        for (id, p) in results { probes[id] = p }
        testing = false
        choose()
        if active != nil, paired { await refreshConfig() }
    }

    /// 上传没成功时叫一声：过 2 秒重新试一遍地址。
    func reprobeSoon() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await self.probeAll()
        }
    }

    /// 手机里有东西等着传、却没有能用的地址时叫一声：离上次试超过 30 秒就再试一遍（后台时定时器不一定走）。
    func nudge() {
        if Date().timeIntervalSince(lastProbe) > 30 { Task { await self.probeAll() } }
    }

    func allowed(_ e: Endpoint) -> Bool { policy == "auto" || (policy == "lan") == (e.kind == "lan") }

    private func isUp(_ e: Endpoint) -> Bool { if case .ok = probes[e.id] { return true }; return false }

    private func choose() {
        let before = uploadBase.value
        active = endpoints.first { allowed($0) && isUp($0) }
        paired = !Config.token.isEmpty
        apiBase.value = active.flatMap { URL(string: $0.url) }
        let blockedByCellular = active != nil && expensive && !cellularOK && active?.kind != "lan"
        uploadBase.value = blockedByCellular ? nil : apiBase.value
        holdReason.value = !paired ? String(localized: "还没配对，先存在手机里") : blockedByCellular ? String(localized: "没开「用流量上传」，连上 Wi-Fi 再传") : active == nil ? String(localized: "现在连不上家里，先存在手机里") : nil
        if uploadBase.value != nil, uploadBase.value != before { onChange?() }
    }

    /// 给界面用的一句话和颜色：0 正常，1 等着，2 没配对。
    var summary: (String, Int) {
        if !paired { return (String(localized: "还没配对"), 2) }
        guard let a = active else { return (String(localized: "先存手机"), 1) }
        if expensive && !cellularOK && a.kind != "lan" { return (String(localized: "等 Wi-Fi"), 1) }
        return (a.kind == "lan" ? String(localized: "家里 Wi-Fi") : String(localized: "公网"), 0)
    }

    // MARK: 家里的设置、地址表

    func refreshConfig() async {
        guard let o = try? await Server.call("/v1/config") else { return }
        engine = o["engine"] as? String ?? "accurate"
        retainDays = o["retain_days"] as? Int
        voiceEnrolled = (o["voice"] as? [String: Any])?["enrolled"] as? Bool
        ai = o["ai"] as? [String: Bool] ?? [:]
        model = o["model"] as? String
        cardPrefs = o["card_prefs"] as? [String: Int] ?? [:]
        if follow, let list = o["endpoints"] as? [[String: Any]] { merge(list) }
    }

    private func merge(_ list: [[String: Any]]) {
        let fresh: [Endpoint] = list.compactMap { o in
            guard let u = o["url"] as? String, URL(string: u)?.host != nil else { return nil }
            return Endpoint(id: u, name: o["name"] as? String ?? u, url: u, kind: o["kind"] as? String ?? (Self.isLAN(u) ? "lan" : "wan"), custom: nil)
        }
        guard !fresh.isEmpty else { return }
        let mine = endpoints.filter { e in e.custom == true && !fresh.contains { $0.url == e.url } }
        let next = fresh + mine
        if next != endpoints {
            for e in next where probes[e.id] == nil { probes[e.id] = .unknown }
            endpoints = next
            Task { await self.probeAll() }
        }
    }

    func add(name: String, url: String) {
        var u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u.removeLast() }
        guard URL(string: u)?.host != nil, !endpoints.contains(where: { $0.url == u }) else { return }
        endpoints.append(Endpoint(id: u, name: name.isEmpty ? (Self.isLAN(u) ? String(localized: "局域网") : String(localized: "公网")) : name, url: u, kind: Self.isLAN(u) ? "lan" : "wan", custom: true))
        Task { await self.probeAll() }
    }

    func setToken(_ t: String) {
        Config.token = t.trimmingCharacters(in: .whitespacesAndNewlines)
        choose()
        onChange?()
    }

    /// 配对链接：yuyin://pair?u=<家里的地址>&c=<一次性的配对码>。拿配对码换这台手机自己的钥匙。
    func pair(link: String) async -> String {
        guard let c = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), c.scheme == "yuyin", c.host == "pair",
              let u = c.queryItems?.first(where: { $0.name == "u" })?.value, let code = c.queryItems?.first(where: { $0.name == "c" })?.value,
              let url = URL(string: u)?.appendingPathComponent("v1/pair") else { return String(localized: "这不是配对链接") }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.timeoutInterval = 12
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code, "name": UIDevice.current.name])
        guard let (data, resp) = try? await Self.session.data(for: r) else { return String(localized: "连不上家里，稍后再点一次配对链接") }
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let token = o["token"] as? String else { return o["error"] as? String ?? String(localized: "配对没成功") }
        Config.token = token
        paired = true
        if let list = o["endpoints"] as? [[String: Any]], !list.isEmpty { merge(list) }
        if !endpoints.contains(where: { $0.url == u }) { add(name: "", url: u) }
        await probeAll()
        onChange?()
        return String(localized: "配对好了")
    }
}
