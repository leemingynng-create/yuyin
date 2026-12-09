import SwiftUI

// MARK: 设置页 v5 顶部的「系统观测与运行态」主卡 + 点开的全量观测台（用户 12-08 定稿，原型 design/v5-settings）
// 主卡：今日采集覆盖 · 自动降噪率 · 48h 可打捞；四条迷你轨（吊坠 / 手表 / 定位 / 日历）。
// 观测台：醒着以来四轨泳道 + 空窗原因 + AI 漏斗（录了多久 → 有人声 → 几段 → 前台几条）+ 48 小时打捞池 + 家里电脑。数据 /v1/observability/today。

@MainActor
final class ObsModel: ObservableObject {
    @Published var data: Observability? = V5API.cached("/v1/observability/today", as: Observability.self)
    @Published var error: String?
    func load() async {
        do { data = try await V5API.get("/v1/observability/today", as: Observability.self); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct ObservabilityCard: View {
    @ObservedObject var m: ObsModel
    @EnvironmentObject var link: ServerLink
    @ObservedObject private var watch = WatchLink.shared
    var open: () -> Void
    var body: some View {
        let d = m.data
        let pool = d?.rescue.count ?? 0
        let ok = link.summary.1 == 0 || DemoV5.on
        return Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image("PendantHero").resizable().scaledToFit().frame(width: 44, height: 44)
                        .background(LinearGradient(colors: [V5.accentSoft, V5.cardSoft], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ok ? "余音全链路正常" : "家里的电脑连不上").font(.system(size: 16, weight: .bold)).foregroundStyle(V5.ink)
                        HStack(spacing: 5) {
                            Circle().fill(ok ? V5.green : V5.amber).frame(width: 6, height: 6)
                            Text((watch.state == .paired ? "DevKit 1 · Watch · " : "DevKit 1 · ") + (DemoV5.on ? "12 ms" : link.summary.0)).lineLimit(1)
                        }.font(.system(size: 12)).foregroundStyle(V5.sub)
                    }
                    Spacer(minLength: 4)
                    Text("◎ 观测台 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(V5.xray).padding(.horizontal, 9).padding(.vertical, 5).background(V5.xraySoft, in: Capsule())
                }
                HStack(spacing: 0) {
                    cell(d.map { "\($0.coverage.pend)%" } ?? "—", String(localized: "今日采集覆盖"), V5.ink)
                    cell(d?.funnel.noise_pct.map { "\($0)%" } ?? "—", String(localized: "自动降噪率"), V5.ink)
                    cell(String(localized: "\(pool) 条"), String(localized: "48h 可打捞"), pool > 0 ? V5.xray : V5.green)
                }.padding(.vertical, 10).background(V5.bg.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
                HStack(spacing: 10) {
                    mini(String(localized: "吊坠"), d?.coverage.pend, V5.accent)
                    mini(String(localized: "手表"), d?.coverage.watch, V5.green)
                    mini(String(localized: "定位"), d?.coverage.phone, V5.blue)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 2) { Text("日历").font(.system(size: 10.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0); Text(d.map { String(localized: "\($0.coverage.cal)场") } ?? "—").font(.system(size: 10.5).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7) }.foregroundStyle(V5.sub)
                        Capsule().fill(V5.amber.opacity((d?.coverage.cal ?? 0) > 0 ? 0.8 : 0.2)).frame(height: 3.5)
                    }
                }
                if let e = m.error, d == nil { Text("观测数据没取到：\(e)").font(.system(size: 11.5)).foregroundStyle(V5.amber) }
            }.padding(15).porcelain(24)
        }.buttonStyle(PressStyle())
    }
    private func cell(_ v: String, _ k: String, _ c: Color) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundStyle(c)
            Text(k).font(.system(size: 10.5)).foregroundStyle(V5.faint)
        }.frame(maxWidth: .infinity)
    }
    private func mini(_ name: String, _ pct: Int?, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) { Text(name).font(.system(size: 10.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0); Text(pct.map { "\($0)%" } ?? "—").font(.system(size: 10.5).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7) }.foregroundStyle(V5.sub)
            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(V5.cardSoft); Capsule().fill(c).frame(width: g.size.width * CGFloat(pct ?? 0) / 100) } }.frame(height: 3.5)
        }
    }
}

struct ObservabilitySheet: View {
    @ObservedObject var m: ObsModel
    @Environment(\.dismiss) private var dismiss
    @State private var rescued: Set<Int> = []
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let d = m.data {
                        lanes(d)
                        funnel(d)
                        rescue(d)
                        server(d)
                    } else {
                        Text(m.error.map { String(localized: "没取到：\($0)") } ?? String(localized: "在取…")).foregroundStyle(V5.sub).padding(.top, 40).frame(maxWidth: .infinity)
                    }
                }.padding(16)
            }
            .background(V5Background())
            .navigationTitle("◎ 全量观测台").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } } }
            .refreshable { await m.load() }
            .task { await m.load() }
        }
    }

    // MARK: 四轨泳道
    private func lanes(_ d: Observability) -> some View {
        let a = d.from, b = max(d.to, d.from + 1)
        let total = d.gaps.reduce(0) { $0 + $1.min }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("醒着以来的多源覆盖").font(.system(size: 15, weight: .bold)).foregroundStyle(V5.ink)
                Spacer()
                if !d.gaps.isEmpty { V5Chip(text: String(localized: "\(d.gaps.count) 处空窗 \(total)m"), color: V5.amber, bg: V5.amberSoft) }
            }
            lane(String(localized: "吊坠"), d.coverage.pend, d.lanes.pend, a, b, V5.accent)
            lane(String(localized: "手表"), d.coverage.watch, d.lanes.watch, a, b, V5.green)
            lane(String(localized: "定位"), d.coverage.phone, d.lanes.phone, a, b, V5.blue)
            lane(String(localized: "日历"), nil, d.cal.map { [$0.a, $0.b] }, a, b, V5.amber, label: String(localized: "\(d.coverage.cal) 场"))
            HStack { Text(clock(a)); Spacer(); Text(clock(b)) }.font(.system(size: 10).monospacedDigit()).foregroundStyle(V5.faint).padding(.leading, L10n.zh ? 44 : 64)
            ForEach(d.gaps) { g in
                Text(String(localized: "\(clock(g.a))–\(g.open == true ? String(localized: "现在") : clock(g.b)) 吊坠\(L10n.zh && g.why.hasPrefix("吊坠") ? String(g.why.dropFirst(2)) : g.why)，今日页这段如实留白。"))
                    .font(.system(size: 12)).foregroundStyle(V5.sub).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(15).porcelain(22)
    }
    private func lane(_ name: String, _ pct: Int?, _ runs: [[Int]], _ a: Int, _ b: Int, _ c: Color, label: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(V5.sub).lineLimit(1).minimumScaleFactor(0.8).frame(width: L10n.zh ? 36 : 56, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(V5.cardSoft)
                    ForEach(Array(runs.enumerated()), id: \.offset) { _, r in
                        let x0 = CGFloat(max(0, r[0] - a)) / CGFloat(b - a), x1 = CGFloat(min(b, r[1]) - a) / CGFloat(b - a)
                        if x1 > x0 { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: max(2, (x1 - x0) * g.size.width)).offset(x: x0 * g.size.width) }
                    }
                }
            }.frame(height: 10)
            Text(label ?? pct.map { "\($0)%" } ?? "—").font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(V5.ink).lineLimit(1).minimumScaleFactor(0.7).frame(width: L10n.zh ? 40 : 52, alignment: .trailing)
        }
    }

    // MARK: AI 漏斗
    private func funnel(_ d: Observability) -> some View {
        let f = d.funnel
        let rec = max(1, f.recorded_ms)
        let h = { (ms: Int) in String(format: "%.1f h", Double(ms) / 3_600_000) }
        let rows: [(String, String, Double, Color)] = [
            (String(localized: "原始录音"), h(f.recorded_ms), 1, V5.faint),
            (String(localized: "有效人声"), h(f.speech_ms), Double(f.speech_ms) / Double(rec), V5.blue),
            (String(localized: "叙事切分"), String(localized: "\(f.scenes) 段"), 0.2, V5.accent),
            (String(localized: "前台呈现"), String(localized: "\(f.sparks) 灵感 · \(f.insights) 洞察"), 0.12, V5.green),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日 AI 聚合漏斗").font(.system(size: 15, weight: .bold)).foregroundStyle(V5.ink)
                Spacer()
                Text(f.noise_pct.map { String(localized: "降噪率 \($0)%") } ?? "").font(.system(size: 11.5)).foregroundStyle(V5.sub)
            }
            ForEach(rows, id: \.0) { r in
                HStack(spacing: 8) {
                    Text(r.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(V5.sub).frame(width: 60, alignment: .leading)
                    GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(V5.cardSoft); Capsule().fill(r.3).frame(width: max(4, g.size.width * CGFloat(min(1, r.2)))) } }.frame(height: 8)
                    Text(r.1).font(.system(size: 11.5, weight: .bold).monospacedDigit()).foregroundStyle(V5.ink).frame(width: 104, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Text("降噪率 = 录到的声音里不是听得清的人声的部分（安静、杂音、视频、听不清的话），这些不进叙事。").font(.system(size: 11)).foregroundStyle(V5.faint).fixedSize(horizontal: false, vertical: true)
        }.padding(15).porcelain(22)
    }

    // MARK: 48h 打捞池
    private func rescue(_ d: Observability) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("48h 过滤打捞池（防 AI 误杀）").font(.system(size: 15, weight: .bold)).foregroundStyle(V5.ink)
                Spacer()
                V5Chip(text: String(localized: "剩 \(d.rescue.filter { !rescued.contains($0.id) }.count) 条"), color: V5.xray, bg: V5.xraySoft)
            }
            if d.rescue.isEmpty { Text("这 48 小时 AI 没有拿不准而滤掉的想法。").font(.system(size: 12.5)).foregroundStyle(V5.faint) }
            ForEach(d.rescue) { r in
                RescueRow(r: r, done: rescued.contains(r.id)) {
                    Task {
                        struct R: Decodable { let ok: Bool }
                        if (try? await V5API.send("/v1/sparks/rescue/\(r.id)", json: [:], as: R.self)) != nil { rescued.insert(r.id); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    }
                }
            }
        }.padding(15).porcelain(22)
    }

    private func server(_ d: Observability) -> some View {
        let s = d.server
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Text("家里电脑与隐私存储").font(.system(size: 15, weight: .bold)).foregroundStyle(V5.ink); Spacer(); V5Chip(text: String(localized: "运行正常"), color: V5.green, bg: V5.greenSoft) }
            Text(String(localized: "家里的电脑 · 服务 \(s.version) · 转写 \(s.engine == "fast" ? String(localized: "SenseVoice（快）") : String(localized: "Qwen3-ASR（更准）")) · 分析模型 \(s.model.replacingOccurrences(of: "claude-", with: "Claude ").capitalized) · 原始声音留 \(s.retain_days.map { String(localized: "\($0) 天") } ?? String(localized: "一直"))。"))
                .font(.system(size: 12.5)).foregroundStyle(V5.sub).fixedSize(horizontal: false, vertical: true)
        }.padding(15).porcelain(22)
    }
}

// MARK: AI 与专注规则（替换旧版 AIView 的「5 张卡片 / 次日清空」）

struct FocusRulesView: View {
    @State private var p: FocusPrefs?
    @State private var err: String?
    @State private var newTopic = ""
    @AppStorage("xrayMode") private var xray = false
    @AppStorage("todayFocusOnly") private var focusOnly = true
    var body: some View {
        List {
            if let p {
                Section {
                    ForEach(Array(p.topics.enumerated()), id: \.element.id) { i, t in
                        Toggle(String("#" + displayName(t.label)), isOn: Binding(get: { t.on }, set: { v in var q = p; q.topics[i].on = v; save(q) }))
                    }.onDelete { idx in var q = p; q.topics.remove(atOffsets: idx); save(q) }
                    HStack {
                        TextField("加一个主题", text: $newTopic)
                        Button("加") { var q = p; q.topics.append(.init(label: newTopic.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#")), on: true)); newTopic = ""; save(q) }
                            .disabled(newTopic.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("长期关注的主题") } footer: { Text("AI 挑灵感时按这几个主题归类；左滑删掉。") }
                Section {
                    Picker("洞察最多几条", selection: Binding(get: { p.insight_cap }, set: { v in var q = p; q.insight_cap = v; save(q) })) {
                        ForEach(1...3, id: \.self) { Text("\($0) 条").tag($0) }
                    }
                    Picker("没收藏的灵感留多久", selection: Binding(get: { p.spark_ttl_h }, set: { v in var q = p; q.spark_ttl_h = v; save(q) })) {
                        Text("24 小时").tag(24); Text("48 小时").tag(48); Text("72 小时").tag(72)
                    }
                    Toggle("滤掉视频和播客的声音", isOn: Binding(get: { p.filter_media }, set: { v in var q = p; q.filter_media = v; save(q) }))
                } header: { Text("防膨胀阀门") } footer: { Text("总结页的洞察不分日周月，AI 自己挑，最多这么多条；灵感没收藏的到时间自动清走，收藏的一直留着。外放的视频、播客里的话不会当成你的想法。") }
                Section {
                    Toggle("今日页默认只看重点", isOn: Binding(get: { p.today_focus_only }, set: { v in var q = p; q.today_focus_only = v; focusOnly = v; save(q) }))
                    Toggle("默认打开 X-Ray 透视", isOn: Binding(get: { p.default_xray }, set: { v in var q = p; q.default_xray = v; xray = v; save(q) }))
                } header: { Text("显示") } footer: { Text("只看重点：路上和很短的段折成一行。X-Ray：每段多显示覆盖和依据，今日页和总结页右上角也能随时切。") }
            } else {
                Text(err ?? String(localized: "在取…")).foregroundStyle(err == nil ? Color.secondary : Color.orange)
            }
        }
        .scrollContentBackground(.hidden).background(V5Background())
        .navigationTitle("AI 与专注规则").navigationBarTitleDisplayMode(.inline)
        .task {
            do { p = try await V5API.get("/v1/prefs/focus", as: FocusPrefs.self) } catch { err = String(localized: "连不上家里：\(error.localizedDescription)") }
        }
    }
    private func save(_ q: FocusPrefs) {
        p = q
        Task {
            guard let data = try? JSONEncoder().encode(q), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if let r = try? await V5API.send("/v1/prefs/focus", method: "PUT", json: o, as: FocusPrefs.self) { p = r } else { err = String(localized: "没存上") }
        }
    }
}
