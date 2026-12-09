import Foundation

/// 吊坠发来的蓝牙小包 → 拼成 Opus 帧 → 每 10 秒存成一个文件 → 一个一个传给家里，传到了才删。
/// 文件名：<这一包第一帧的时间毫秒>-<帧数>[-f].opk，-f 表示这一条流到此结束。
final class ChunkStore: ObservableObject {
    static let chunkFrames = 1000            // 一帧 10 毫秒，1000 帧 = 10 秒

    @Published var pendingMs = 0             // 手机里还没传回家的声音
    @Published var uploading = false
    @Published var lastUpload: Date?
    @Published var lastError: String?
    @Published var packetsPerSec = 0
    @Published var lost = 0
    @Published var levels: [Double] = Array(repeating: 0, count: 16)   // 最近 16 秒的声音大小（0–1）

    private let q = DispatchQueue(label: "yuyin.chunks")
    private let dir: URL
    private var cur = Data(), frames: [Data] = []
    private var lastID: Int?, streamStart = 0, closedFrames = 0, streamOpen = false
    private var secPackets = 0, secBytes = 0, lostTotal = 0, busy = false
    private var timer: DispatchSourceTimer?, ticks = 0

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("chunks")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if Config.demo { levels = (0..<16).map { 0.25 + 0.5 * abs(sin(Double($0) * 1.3)) }; packetsPerSec = 100; return }
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.everySecond() }
        t.resume()
        timer = t
        kick()
    }

    // MARK: 收

    /// 蓝牙通知原样丢进来：前 3 个字节是 包号低位、包号高位、这一帧的第几片。
    func ingest(_ d: Data) { q.async { self._ingest([UInt8](d)) } }

    private func _ingest(_ b: [UInt8]) {
        guard b.count > 3 else { return }
        let pid = Int(b[0]) | (Int(b[1]) << 8), frag = b[2]
        if !streamOpen { streamOpen = true; streamStart = nowMs(); closedFrames = 0 }
        if let l = lastID {
            let gap = (pid - l - 1) & 0xFFFF
            if gap > 0 && gap < 50 {                       // 丢了几包：用空帧占位，家里解码时会补上
                flushCur()
                frames.append(contentsOf: Array(repeating: Data(), count: gap))
                lostTotal += gap
            }
        }
        lastID = pid
        if frag == 0 { flushCur() }
        cur.append(contentsOf: b[3...])
        if frag == 0 && b.count < 180 { flushCur() }        // 一帧只有几十字节，一包装得下
        secPackets += 1; secBytes += b.count - 3
        if frames.count >= Self.chunkFrames { closeChunk(final: false) }
    }

    private func flushCur() { if !cur.isEmpty { frames.append(cur); cur = Data() } }

    /// 吊坠断开或暂停时调用：把手上不满 10 秒的也存下来，并标成「这条流结束了」。
    func endStream() {
        q.async {
            self.flushCur()
            if !self.frames.isEmpty { self.closeChunk(final: true) }
            self.streamOpen = false; self.lastID = nil
        }
    }

    /// 不等凑满 10 秒，把手上的先存成一包传走（教声音、试一下的时候用）。流不断。
    func flushNow() {
        q.async { if !self.frames.isEmpty { self.closeChunk(final: false) } else { self.uploadNext() } }
    }

    /// 「现在」在这条流的时间线上是几点（毫秒）。家里按这个时间取声音，比手机的钟对得准。没在收声音时是 nil。
    func position() async -> Int? {
        await withCheckedContinuation { c in
            q.async { c.resume(returning: self.streamOpen ? self.streamStart + (self.closedFrames + self.frames.count) * 10 : nil) }
        }
    }

    private func closeChunk(final: Bool) {
        let n = final ? frames.count : min(frames.count, Self.chunkFrames)
        var body = Data(capacity: n * 48)
        for f in frames[0..<n] {
            body.append(UInt8(f.count & 0xFF)); body.append(UInt8(f.count >> 8)); body.append(f)
        }
        frames.removeFirst(n)
        let start = streamStart + closedFrames * 10
        closedFrames += n
        log("存了一段 \(n) 帧 \(body.count) 字节\(final ? "（流结束）" : "")")
        try? body.write(to: dir.appendingPathComponent("\(start)-\(n)\(final ? "-f" : "").opk"), options: .atomic)
        uploadNext()
    }

    // MARK: 传

    func kick() { q.async { self.uploadNext() } }

    private func pending() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "opk" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func publish(_ files: [URL], uploading u: Bool? = nil, error: String?? = nil, done: Bool = false) {
        let ms = files.reduce(0) { $0 + (Int($1.deletingPathExtension().lastPathComponent.split(separator: "-").dropFirst().first ?? "0") ?? 0) * 10 }
        DispatchQueue.main.async {
            self.pendingMs = ms
            if let u { self.uploading = u }
            if let error { self.lastError = error }
            if done { self.lastUpload = Date() }
        }
    }

    private func uploadNext() {
        let files = pending()
        guard !busy else { publish(files); return }
        guard let f = files.first, let base = uploadBase.value, !Config.token.isEmpty else {
            if !files.isEmpty {
                log("有 \(files.count) 个文件先存着：\(holdReason.value ?? "没有能用的地址")")
                Task { @MainActor in ServerLink.shared.nudge() }
            }
            publish(files, uploading: false, error: files.isEmpty ? nil : .some(holdReason.value)); return
        }
        let parts = f.deletingPathExtension().lastPathComponent.split(separator: "-")
        var c = URLComponents(url: base.appendingPathComponent("v1/chunks"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "device", value: Config.deviceID), .init(name: "start_ms", value: String(parts[0])),
                        .init(name: "final", value: parts.last == "f" ? "1" : "0")]
        var r = URLRequest(url: c.url!)
        r.httpMethod = "POST"; r.timeoutInterval = 20
        r.setValue("Bearer \(Config.token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        busy = true
        publish(files, uploading: true)
        URLSession.shared.uploadTask(with: r, fromFile: f) { _, resp, err in
            self.q.async {
                self.busy = false
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                log("上传 \(f.lastPathComponent) → \(code) \(err?.localizedDescription ?? "")")
                if code == 200 {
                    try? FileManager.default.removeItem(at: f)          // 家里说收到了，才从手机删
                    self.publish(self.pending(), error: .some(nil), done: true)
                    self.uploadNext()
                } else {
                    let why = code == 401 ? String(localized: "钥匙不对") : code == 429 ? String(localized: "试错太多次，10 分钟后再试") : err != nil ? String(localized: "家里连不上，先存在手机里") : String(localized: "家里的服务出错了（\(code)）")
                    self.publish(self.pending(), uploading: false, error: .some(why))
                    if err != nil { Task { @MainActor in ServerLink.shared.reprobeSoon() } }      // 多半是换了网络：把地址重新试一遍
                }
            }
        }.resume()
    }

    private func everySecond() {
        // 固件用的是可变码率：一帧越大，声音越响、越复杂。拿它当音量条，不用在手机上解码。
        let avg = secPackets > 0 ? Double(secBytes) / Double(secPackets) : 0
        let level = secPackets > 0 ? max(0.04, min(1, (avg - 12) / 60)) : 0
        let pps = secPackets, lostNow = lostTotal
        secPackets = 0; secBytes = 0
        ticks += 1
        if ticks % 10 == 0, pps > 0 || lostNow > 0 { log("每秒 \(pps) 包，累计丢 \(lostNow) 包，待传 \(pending().count) 个文件") }
        if ticks % 15 == 0 { uploadNext() }                 // 上次没传成的，每 15 秒再试一次
        DispatchQueue.main.async {
            if self.packetsPerSec != pps { self.packetsPerSec = pps }          // 没变就不赋值：每赋一次值，看着它的界面都要重画
            if self.lost != lostNow { self.lost = lostNow }
            if level > 0 || self.levels.contains(where: { $0 > 0 }) { self.levels.removeFirst(); self.levels.append(level) }      // 没声音、条也都是空的：不动它
        }
    }

    /// 删掉手机里最近 10 分钟还没传回家的声音。
    func deleteRecent(minutes: Int = 10) {
        q.async {
            let cut = nowMs() - minutes * 60_000
            for f in self.pending() where (Int(f.lastPathComponent.split(separator: "-").first ?? "0") ?? 0) >= cut {
                try? FileManager.default.removeItem(at: f)
            }
            self.frames.removeAll(); self.cur = Data()
            self.publish(self.pending())
        }
    }
}
