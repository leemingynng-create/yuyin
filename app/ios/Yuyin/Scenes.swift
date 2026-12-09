import AVFoundation
import SwiftUI

// MARK: 场景：时间轴、阅读、总结都按它分（家里 0.11 的 /v1/day 给 scenes；老的服务或演示数据在手机上按地点和间隔自己分）

struct SceneData: Decodable {
    let a: Int
    let b: Int
    var scene: String? = nil        // 你在后台标的或机器猜的场景：在家 / 办公室 / 路上…
    var place: String? = nil
    var title: String? = nil
    var source: String? = nil       // label 你标的 / guess 机器猜的 / talk 只有对话 / health 手表记的睡觉、锻炼
    var ai: String? = nil           // AI 总结里起的标题（写过才有）
    var mode: String? = nil         // 「路上」主要怎么在动：walking / running / cycling / automotive
    var judge: Judge? = nil         // 0.13：AI 判断这段在干什么
    var summ: SummBody? = nil       // 这段的录音总结
    var fb: Feedback? = nil         // 你点过的「对 / 不对」
    // 0.15：这段的依据够不够（服务端算的）
    var cov: Cov? = nil
    var trust: String? = nil        // full 依据齐全 / nopend 没录音（推测）/ nowatch 没心率 / none 没数据
    var why: String? = nil          // 缺了的那样为什么缺：「吊坠 13:02 没电了，15:38 才回来」
    var cards: Int? = nil           // 这段有几张卡片（值得注意的事）
    var filled: Bool? = nil         // 你在「补一句」里补的
    var guess: Bool? = nil          // 0.17：没戴手表的夜里，按手机推算的睡觉
    var v5: SceneV5? = nil          // 0.18：做得好 / 可改进 / 代表性原话 / 压力分 / 几条灵感
}
struct Cov: Decodable, Equatable { var audio: Double; var hr: Double; var phone: Double }
struct Judge: Decodable, Equatable { var doing: String; var short: String? = nil; var sure: String? = nil; var why: [String]? = nil; var body: String? = nil; var tip: String? = nil }
struct SummBody: Decodable, Equatable { var title: String; var gist: String; var points: [String]? = nil; var todos: [String]? = nil }
struct Feedback: Decodable, Equatable { var ok: Bool; var fix: String? = nil }
struct DayAI: Decodable { var headline: String; var highlights: [String]? = nil; var body: String? = nil; var tip: String? = nil }

/// 移动方式的中文名
func moveName(_ k: String?) -> String? {
    switch k { case "walking": return "走路"; case "running": return "跑步"; case "cycling": return "骑车"; case "automotive": return "驾乘"; default: return nil }
}

/// 手机上用的一个场景：时间、叫什么、里面的几段对话。
struct DayScene: Identifiable, Equatable {
    let a: Int, b: Int
    let name: String                // 「办公室」「东湖湾」「路上」
    let place: String?
    let ai: String?
    let guess: Bool
    var segments: [Segment]
    var judge: Judge? = nil         // 0.13：AI 判断
    var summ: SummBody? = nil
    var fb: Feedback? = nil
    var trust = "full", why: String? = nil, cards = 0, filled = false, cov: Cov? = nil, sleepGuess = false
    var v5: SceneV5? = nil
    var id: Int { a }
    static func == (l: DayScene, r: DayScene) -> Bool { l.a == r.a && l.b == r.b && l.ai == r.ai && l.judge == r.judge && l.fb == r.fb && l.trust == r.trust && l.cards == r.cards && l.filled == r.filled && l.v5 == r.v5 && l.segments.map(\.count) == r.segments.map(\.count) }
    var inferred: Bool { trust == "nopend" && fb?.fix == nil && !filled }    // 没录音，判断只是推测
    var yours: Bool { fb?.fix != nil || filled }                               // 你改过 / 你补的
    /// 卡片的大标题：你改过的 > AI 判断 > 场景名（只用来显示：固定的中文名按界面语言翻译）
    var doing: String { displayName(fb?.fix ?? judge?.doing ?? name) }

    var lines: [Line] { segments.flatMap(\.lines) }
    var clear: Int { segments.reduce(0) { $0 + $1.clearN } }
    var mine: Int { segments.reduce(0) { $0 + $1.mineN } }
    var others: Int { segments.map(\.othersN).max() ?? 0 }
    var talkMs: Int { segments.reduce(0) { $0 + $1.talkMs } }
    var hasTalk: Bool { !segments.isEmpty }
    var start: Int { min(a, segments.first?.start_ms ?? a) }
    var end: Int { max(b, segments.last?.end_ms ?? b) }
    var icon: String { DayScene.icon(name) }
    var tint: Color { DayScene.tint(name) }

    static func icon(_ n: String) -> String {
        switch n {
        case let s where s.contains("睡"): return "moon.zzz.fill"
        case "攀岩": return "figure.climbing"
        case "游泳": return "figure.pool.swim"
        case "瑜伽", "普拉提", "拉伸", "冥想": return "figure.yoga"
        case "力量训练", "核心训练", "HIIT": return "dumbbell.fill"
        case "徒步", "健走": return "figure.hiking"
        case "羽毛球", "篮球", "足球", "网球", "乒乓球", "跳舞", "有氧", "椭圆机", "划船", "爬楼", "锻炼": return "figure.mixed.cardio"
        case let s where s.contains("家"): return "house.fill"
        case let s where s.contains("办公") || s.contains("公司") || s.contains("上班"): return "briefcase.fill"
        case let s where s.contains("驾乘") || s.contains("坐车") || s.contains("开车"): return "car.fill"
        case let s where s.contains("骑车"): return "bicycle"
        case let s where s.contains("跑步"): return "figure.run"
        case let s where s.contains("路上") || s.contains("通勤"): return "figure.walk"
        case let s where s.contains("饭") || s.contains("餐") || s.contains("吃"): return "fork.knife"
        case let s where s.contains("音乐"): return "music.note"
        case let s where s.contains("视频") || s.contains("电视"): return "play.rectangle.fill"
        case "对话": return "bubble.left.and.bubble.right.fill"
        default: return "mappin.and.ellipse"
        }
    }
    static func tint(_ n: String) -> Color {
        switch icon(n) {
        case "moon.zzz.fill": return Color(red: 0.36, green: 0.36, blue: 0.85)
        case "figure.climbing", "figure.pool.swim", "figure.yoga", "dumbbell.fill", "figure.hiking", "figure.mixed.cardio": return Color(red: 0.96, green: 0.45, blue: 0.1)
        case "house.fill": return Color(red: 0.95, green: 0.55, blue: 0.2)
        case "briefcase.fill": return Color(red: 0.2, green: 0.45, blue: 0.9)
        case "figure.walk", "figure.run", "bicycle", "car.fill": return Color(red: 0.2, green: 0.65, blue: 0.45)
        case "fork.knife": return Color(red: 0.85, green: 0.35, blue: 0.35)
        case "music.note", "play.rectangle.fill": return Color(red: 0.6, green: 0.4, blue: 0.85)
        case "bubble.left.and.bubble.right.fill": return Color(red: 0.1, green: 0.6, blue: 0.75)
        default: return Color(red: 0.45, green: 0.5, blue: 0.6)
        }
    }
}

extension DayData {
    /// 这一天的场景，每段对话放进它开始时所在的场景（落在外面的放进最近的那个）。
    func dayScenes(onlyMe: Bool = false) -> [DayScene] {
        let segs: [Segment] = segments.map { s in
            guard onlyMe, s.lines.contains(where: { $0.who != nil }) else { return s }
            return s.with(s.lines.filter { $0.who == "me" })
        }.filter { $0.count > 0 }
        var out: [DayScene]
        if let sc = scenes, !sc.isEmpty {
            out = sc.map { x in
                var name = (x.scene?.isEmpty == false ? x.scene : nil) ?? (x.place?.isEmpty == false ? x.place : nil) ?? "对话"
                if name == "路上", let m = moveName(x.mode) { name = "路上 · " + m }
                return DayScene(a: x.a, b: x.b, name: name, place: x.place == name ? nil : x.place, ai: x.ai, guess: x.source != "label", segments: [],
                                judge: x.judge, summ: x.summ, fb: x.fb, trust: x.trust ?? "full", why: x.why, cards: x.cards ?? 0, filled: x.filled ?? false, cov: x.cov, sleepGuess: x.guess ?? false, v5: x.v5)
            }
        } else {
            // 家里没给场景：按地点变了、或者隔了 20 分钟以上来分
            out = []
            for s in segs {
                let name = s.place ?? "对话"
                if let last = out.last, last.name == name, s.start_ms - last.b < 40 * 60_000 {
                    out[out.count - 1] = DayScene(a: last.a, b: s.end_ms, name: name, place: nil, ai: nil, guess: true, segments: [])
                } else {
                    out.append(DayScene(a: s.start_ms, b: s.end_ms, name: name, place: nil, ai: nil, guess: true, segments: []))
                }
            }
        }
        guard !out.isEmpty else { return [] }
        for s in segs {
            let i = out.firstIndex { $0.a <= s.start_ms && s.start_ms < $0.b }
                ?? out.indices.min { abs(dist(out[$0], s)) < abs(dist(out[$1], s)) }!
            out[i].segments.append(s)
        }
        return out
    }
    private func dist(_ x: DayScene, _ s: Segment) -> Int { s.start_ms < x.a ? x.a - s.end_ms : s.start_ms - x.b }
}

/// 毫秒 → 「2 小时 10 分」「25 分钟」（场景用，不到 1 分钟写「1 分钟」）
func span(_ ms: Int) -> String { ms < 60_000 ? String(localized: "1 分钟") : dur(ms) }

// MARK: 读的地方：大字、按场景分节、同一个人连着说的并成一段

/// 一个人连着说的几句话。
struct Turn: Identifiable {
    let who: String?
    let lines: [Line]
    var id: Int { lines[0].id }
    var t: Int { lines[0].t }
}

func turns(_ lines: [Line]) -> [Turn] {
    var out: [Turn] = []
    var cur: [Line] = []
    for l in lines {
        if let f = cur.first, f.who != l.who || (l.t - (cur.last!.t + (cur.last!.dur ?? 0))) > 45_000 || cur.count >= 4 || cur.reduce(0, { $0 + $1.text.count }) > 90 {
            out.append(Turn(who: f.who, lines: cur)); cur = []
        }
        cur.append(l)
    }
    if let f = cur.first { out.append(Turn(who: f.who, lines: cur)) }
    return out
}

struct ReaderView: View {
    let date: Date
    let scenes: [DayScene]
    var focus: Int?                             // 从哪个场景读起（场景的 a）；nil = 从这一天第一段读起
    @Environment(\.dismiss) private var dismiss
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerUnclear") private var showUnclear = false
    @StateObject private var player = LinePlayer()
    // 0.16：原文一页一页取，滑到底再取下一页（以前一打开就把一整天几千句全拿来）
    @State private var from: Int?               // 现在从哪个场景读起
    @State private var got: [Int: [Line]] = [:] // 每段对话（按开始时间）已经拿到的句子
    @State private var reach = 0                // 已经拿到哪一刻为止（最后一句的开始时间）
    @State private var cursor: String?          // 下一页的游标
    @State private var done = false
    @State private var loading = false
    @State private var failed = false
    @State private var bottom = false           // 底部那行「在取下面的…」现在露在外面
    private static var page: Int { Int(Config.arg("-page") ?? 150) }      // 截图 / 测试时可以改小：-page 5

    private var title: String { L10n.date(date, zh: "M 月 d 日 EEEE", en: "EEEEMMMd") }
    private var talk: [DayScene] { scenes.filter(\.hasTalk) }
    private var start: Int { from ?? focus ?? talk.first?.a ?? 0 }
    private var shownScenes: [DayScene] { talk.filter { $0.a >= start } }
    /// 演示数据、老的服务、手机里存的老版本：原文已经在里面，不用再取
    private var inline: Bool { !talk.contains { $0.segments.contains(where: \.needsLines) } }
    private var earlier: Int { talk.filter { $0.a < start }.count }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if earlier > 0 {
                            Button { restart(at: talk.first?.a) } label: {
                                Label("从这一天开头读（前面还有 \(earlier) 段）", systemImage: "arrow.up").font(.system(size: 14, weight: .medium))
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            }.id(-1)
                        }
                        ForEach(shownScenes.filter { inline || $0.start <= reach }) { sc in
                            Section {
                                ForEach(sc.segments.filter { inline || $0.start_ms <= reach }) { seg in segment(inline ? seg : seg.with(got[seg.start_ms] ?? [])) }
                            } header: { header(sc) }
                            .id(sc.a)
                        }
                        if talk.isEmpty {
                            Text("这一天还没有转出来的话").font(.system(size: 17)).foregroundStyle(Color.sub).frame(maxWidth: .infinity).padding(.top, 80)
                        } else if !inline && !done {
                            Group {
                                if failed {
                                    Button { failed = false; Task { await more() } } label: { Label("没取到，点一下再试", systemImage: "arrow.clockwise").font(.system(size: 14)) }
                                } else {
                                    HStack(spacing: 8) { ProgressView(); Text(reach == 0 ? "在取原文…" : "在取下面的…").font(.system(size: 13)).foregroundStyle(Color.sub) }
                                        .onAppear { bottom = true; Task { await more() } }        // 不用 .task：滑走时它会取消请求，回来就成了「没取到」
                                        .onDisappear { bottom = false }
                                }
                            }.frame(maxWidth: .infinity).padding(.vertical, 28)
                        }
                    }.padding(.bottom, 40)
                }
                .onChange(of: from) { _, _ in proxy.scrollTo(start, anchor: .top) }
                .onChange(of: reach) { _, _ in if bottom { Task { await more() } } }      // 这页很短、底部还露在外面：接着取
            }
            .background(Color.page)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Toggle("显示听不清的句子", isOn: $showUnclear)
                        Section("字号") {
                            Button { size = max(15, size - 2) } label: { Label("小一点", systemImage: "textformat.size.smaller") }
                            Button { size = min(29, size + 2) } label: { Label("大一点", systemImage: "textformat.size.larger") }
                        }
                    } label: { Image(systemName: "textformat.size") }
                }
            }
        }
    }

    /// 取下一页：从读起的那个场景开始，到这一天最后一段对话为止
    private func more() async {
        guard !loading, !done, !inline, let first = shownScenes.first else { return }
        loading = true; defer { loading = false }
        let a = first.start, b = (talk.last?.end ?? first.end) + 1
        do {
            let (ls, next) = try await Server.lines(from: a, to: b, after: cursor, limit: reach == 0 ? Self.page : Self.page + Self.page / 3)
            guard a == (shownScenes.first?.start ?? a) else { return }          // 取的时候点了「从开头读」，这页作废
            let segs = talk.flatMap(\.segments)
            let starts = segs.map(\.start_ms)
            for l in ls {                                       // 按时间放进所在的那段对话
                var i = starts.lastIndex { $0 <= l.t } ?? 0
                if i + 1 < segs.count, l.t > segs[i].end_ms, starts[i + 1] - l.t < l.t - segs[i].end_ms { i += 1 }
                got[starts[i], default: []].append(l)
            }
            log("读原文：取了 \(ls.count) 句，\(next == nil ? "取完了" : "还有")")
            reach = max(reach, ls.last?.t ?? b)
            cursor = next
            if next == nil { done = true; reach = b }
        } catch { failed = true }
    }

    private func restart(at a: Int?) {
        got = [:]; reach = 0; cursor = nil; done = false; failed = false
        from = a
    }

    private func header(_ sc: DayScene) -> some View {
        HStack(spacing: 10) {
            Image(systemName: sc.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(sc.tint, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(sc.ai ?? displayName(sc.name)).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Text(verbatim: "\(clock(sc.start)) – \(clock(sc.end)) · \(sc.ai != nil ? displayName(sc.name) + " · " : "")\(String(localized: "\(sc.clear) 句"))").font(.system(size: 12.5)).foregroundStyle(Color.sub).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.bar)
    }

    @ViewBuilder private func segment(_ seg: Segment) -> some View {
        let shown = showUnclear ? seg.lines : seg.lines.filter { $0.hide != true }
        let hidden = seg.lines.count - shown.count
        VStack(alignment: .leading, spacing: size * 0.85) {
            HStack(spacing: 8) {
                Text(clock(seg.start_ms)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                Rectangle().fill(Color.line.opacity(0.7)).frame(height: 0.6)
                if seg.end_ms - seg.start_ms >= 60_000 { Text(span(seg.end_ms - seg.start_ms)).font(.system(size: 12)) }
            }.foregroundStyle(Color.sub).padding(.top, 22)
            if shown.isEmpty {
                Text("有人说话，听不清 · \(hidden) 句").font(.system(size: size * 0.8)).foregroundStyle(Color.sub.opacity(0.8))
            }
            ForEach(turns(shown)) { t in turn(t) }
            if hidden > 0 && !shown.isEmpty {
                Text("另 \(hidden) 句听不清，没显示").font(.system(size: 12.5)).foregroundStyle(Color.sub.opacity(0.8))
            }
        }.padding(.horizontal, 20)
    }

    private func turn(_ t: Turn) -> some View {
        let me = t.who == "me"
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(me ? "我" : t.who == "other" ? "别人" : "有人").font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(me ? Color.tint : Color.sub)
                Text(clock(t.t)).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Color.sub.opacity(0.7))
                if player.playing.map({ id in t.lines.contains { $0.id == id } }) == true {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Color.tint)
                }
            }
            Text(rich(t.lines))
                .font(.system(size: size))
                .lineSpacing(size * 0.42)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(me ? Color.tint : Color.line).frame(width: 3) }
        .contentShape(Rectangle())
        .contextMenu {
            Button { UIPasteboard.general.string = t.lines.map(\.text).joined() } label: { Label("复制这段", systemImage: "doc.on.doc") }
            Button { player.play(t.lines) } label: { Label("听原声", systemImage: "play.circle") }
        }
    }

    /// 拿不准的句子颜色淡一点；听不清的（打开「显示听不清的」时）更淡。
    private func rich(_ ls: [Line]) -> AttributedString {
        var out = AttributedString()
        for l in ls {
            var s = AttributedString(l.text.trimmingCharacters(in: .whitespaces))
            s.foregroundColor = l.hide == true ? Color.sub.opacity(0.55) : l.low == true ? Color.primary.opacity(0.55) : Color.primary
            out += s
        }
        return out
    }
}

/// 一句一句放原声（家里的 /v1/audio）。
@MainActor
final class LinePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playing: Int?
    private var queue: [Line] = []
    private var player: AVAudioPlayer?
    func play(_ ls: [Line]) {
        queue = ls.filter { $0.hide != true }
        if queue.isEmpty { queue = ls }
        next()
    }
    private func next() {
        guard !queue.isEmpty else { playing = nil; return }
        let l = queue.removeFirst()
        playing = l.id
        Task {
            do {
                let d = try await Server.audio(lineID: l.id)
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                player = try AVAudioPlayer(data: d)
                player?.delegate = self
                player?.play()
            } catch { next() }
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.next() }
    }
}
