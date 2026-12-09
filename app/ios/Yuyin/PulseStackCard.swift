import SwiftUI

/// 设备页的 Smart Stack（v5，用户 12-08 定稿）：固定 159pt 高，[今日 | 14天] 原地切换，吊坠不跟着动；点 › 进完整的节律 Sheet。
/// 今日：一句话导语 + 8–20 点的脉搏曲线（心率比平时静坐高多少；没心率时是说话密度）+ 3 个关键段 + 标记点；点节点出一行速览。
/// 14 天：上午 / 午间 / 下午 / 晚间 4 根柱子 = 专注度。数据来自 /v1/rhythm（服务端现算，不调大模型）。
@MainActor
final class RhythmModel: ObservableObject {
    @Published var data: Rhythm? = V5API.cached("/v1/rhythm?days=14", as: Rhythm.self)
    @Published var error: String?
    func load() async {
        do { data = try await V5API.get("/v1/rhythm?days=14", as: Rhythm.self); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct PulseStackCard: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: RhythmModel
    let day: DayData?
    var openSheet: () -> Void
    @State private var mode = 0                 // 0 今日 · 1 14天
    @State private var picked: Int?             // 选中的节点（a）；-1 = 最新的标记
    @State private var pickedWin: String?

    static let height: CGFloat = 159

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head.padding(.bottom, 8)
            if mode == 0 { todayBody } else { windowsBody }
        }
        .padding(.horizontal, 15).padding(.top, 13).padding(.bottom, 11)
        .frame(height: Self.height, alignment: .top)
        .frame(maxWidth: .infinity)
        .porcelain(24)
        .animation(.easeInOut(duration: 0.2), value: mode)
    }

    // MARK: 头：标题 + 一行数 + [今日 | 14天] + ›
    private var head: some View {
        HStack(spacing: 7) {
            Text(mode == 0 ? "今日概览" : "专注窗口").font(.system(size: 14.5, weight: .bold)).foregroundStyle(V5.ink)
            Group {
                if mode == 0 {
                    HStack(spacing: 5) {
                        if let s = dayStress { Text("压力 \(s)").foregroundStyle(s >= 50 ? V5.amber : V5.green) }
                        else { Text("缺心率").foregroundStyle(V5.amber) }
                        Text("·").foregroundStyle(V5.faint)
                        Text(recorded)
                    }
                } else {
                    Text("\(model.data?.days ?? 14) 天均值")
                }
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(V5.sub).lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                seg(String(localized: "今日"), 0); seg(String(localized: "14天"), 1)
            }.padding(2).background(V5.cardSoft, in: Capsule()).overlay(Capsule().strokeBorder(V5.border, lineWidth: 0.5))
            Button(action: openSheet) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(V5.faint).frame(width: 22, height: 22).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    private func seg(_ t: String, _ i: Int) -> some View {
        Button { mode = i; picked = nil; pickedWin = nil } label: {
            Text(t).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(mode == i ? V5.ink : V5.sub)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background { if mode == i { Capsule().fill(V5.cardSolid).shadow(color: .black.opacity(0.1), radius: 2, y: 1) } }
        }.buttonStyle(.plain)
    }

    /// 0.17.1：直接用服务端给的场景（以前这里每次重画都把一整天重新切一遍，吊坠连着时每秒重画，很卡）
    private var scenes: [SceneData] { day?.scenes ?? [] }
    /// 今天的压力分：各段按时长加权（有心率的段才算）
    private var dayStress: Int? {
        let s = scenes.compactMap { x -> (Int, Int)? in x.v5?.stress.map { ($0, x.b - x.a) } }
        let w = s.reduce(0) { $0 + $1.1 }
        return w > 0 ? s.reduce(0) { $0 + $1.0 * $1.1 } / w : nil
    }
    private var recorded: String {
        let h = Double(day?.recorded_ms ?? 0) / 3_600_000
        return h > 0 ? String(localized: "录 \(String(format: "%.1f", h))h") : String(localized: "还没录")
    }
    private var sparkCount: Int { scenes.reduce(0) { $0 + ($1.v5?.sparks ?? 0) } }

    // MARK: 今日
    private var todayBody: some View {
        let t = model.data?.today
        return VStack(alignment: .leading, spacing: 0) {
            peekBar(t).frame(height: 20).padding(.bottom, 6)
            if let t, t.mode != "none" {
                PulseCurve(today: t, picked: $picked)
                    .frame(height: 62)
            } else {
                Text(model.error.map { String(localized: "连不上家里：\($0)") } ?? String(localized: "8 点以后有心率或说话，这里会画出今天的曲线"))
                    .font(.system(size: 12)).foregroundStyle(V5.faint).frame(maxWidth: .infinity, minHeight: 62)
            }
            HStack { ForEach(["08:00", "12:00", "16:00", "20:00"], id: \.self) { s in Text(s); if s != "20:00" { Spacer() } } }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit()).foregroundStyle(V5.faint).padding(.top, 3)
        }
    }

    @ViewBuilder private func peekBar(_ t: Rhythm.Today?) -> some View {
        if let p = picked, let t {
            if p == -1, let m = t.marks.last {
                peek(color: V5.accent, text: String(localized: "\(clock(m)) 我的标记"), go: String(localized: "看标记")) { openSheet() }
            } else if let n = t.nodes.first(where: { $0.a == p }) {
                peek(color: PulseCurve.color(n.kind), text: "\(clock(n.t)) \(displayName(n.label))" + (n.metric.map { " · \($0)" } ?? ""), go: String(localized: "详情")) {
                    app.openScene = n.a; app.date = Date(); app.tab = 1
                }
            }
        } else {
            Button(action: openSheet) {
                HStack(spacing: 6) {
                    Text(day?.day_ai?.headline ?? (t?.mode == "talk" ? String(localized: "今天没心率，曲线是说话的多少") : String(localized: "今天的一句话会在第一段结束后出来")))
                        .lineLimit(1)
                    if sparkCount > 0 { Text("· ✦ \(sparkCount) 想法").foregroundStyle(V5.accent).fixedSize() }
                    Spacer(minLength: 0)
                }.font(.system(size: 12)).foregroundStyle(V5.sub)
            }.buttonStyle(.plain)
        }
    }
    private func peek(color: Color, text: String, go: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(V5.ink).lineLimit(1)
            Spacer(minLength: 4)
            Button(go + " ›", action: action).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(V5.accent).buttonStyle(.plain)
        }
    }

    // MARK: 14 天
    private var windowsBody: some View {
        let ws = model.data?.windows ?? []
        let sel = ws.first { $0.id == pickedWin }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                if let w = sel {
                    Circle().fill(Self.winColor(w.id)).frame(width: 7, height: 7)
                    Text(Self.winLine(w)).foregroundStyle(V5.ink)
                } else {
                    Text("轻点任意时段看规律，或点 › 看完整节律").foregroundStyle(V5.sub)
                }
                Spacer(minLength: 0)
            }.font(.system(size: 12)).lineLimit(1).frame(height: 20).padding(.bottom, 6)
            HStack(spacing: 7) {
                ForEach(ws) { w in
                    Button { pickedWin = pickedWin == w.id ? nil : w.id } label: {
                        VStack(spacing: 2) {
                            GeometryReader { g in
                                VStack { Spacer(minLength: 0); RoundedRectangle(cornerRadius: 4).fill(Self.winColor(w.id).opacity(w.pct == nil ? 0.2 : 1))
                                    .frame(width: 18, height: max(3, g.size.height * CGFloat(w.pct ?? 6) / 100)) }.frame(maxWidth: .infinity)
                            }
                            Text(w.pct.map { "\($0)%" } ?? "—").font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(V5.ink)
                            Text(displayName(w.label)).font(.system(size: 9.5, weight: .medium)).foregroundStyle(V5.faint)
                        }
                        .padding(.vertical, 5).frame(maxWidth: .infinity).frame(height: 84)
                        .background(V5.bg, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(pickedWin == w.id ? Self.winColor(w.id) : V5.border, lineWidth: pickedWin == w.id ? 1.2 : 0.5))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    static func winColor(_ id: String) -> Color { id == "am" ? V5.green : id == "md" ? V5.blue : id == "pm" ? V5.amber : V5.accent }
    static func winLine(_ w: Rhythm.Window) -> String {
        guard let p = w.pct else { return String(localized: "\(w.from)–\(w.to) · 有心率的天不够，先不下结论") }
        let d = w.hr_delta.map { $0 >= 0 ? String(localized: "心率比平时 +\($0)") : String(localized: "心率比平时 \($0)") } ?? ""
        return String(localized: "\(w.from)–\(w.to) · 专注 \(p)% · \(d)")
    }
}

/// 脉搏曲线：Catmull-Rom 平滑 + 下面一层淡淡的渐变；虚线 = 平时静坐；彩色点 = 关键段（绿专注 / 蓝聊天 / 橙压力），靛蓝点 = 标记
struct PulseCurve: View {
    let today: Rhythm.Today
    @Binding var picked: Int?
    var big = false

    static func color(_ kind: String) -> Color { kind == "peak" ? V5.amber : kind == "social" ? V5.blue : V5.green }

    private func geo(_ size: CGSize) -> (x: (Int) -> CGFloat, y: (Double) -> CGFloat, val: (Int) -> Double?) {
        let span = Double(max(1, today.to - today.from))
        let vs = today.pts.compactMap(\.v)
        let lo = min(vs.min() ?? 0, today.mode == "hr" ? -8 : 0), hi = max(vs.max() ?? 1, today.mode == "hr" ? 20 : 1)
        let top: CGFloat = 9, bottom: CGFloat = size.height - 6
        let x: (Int) -> CGFloat = { t in CGFloat(Double(t - today.from) / span) * (size.width - 8) + 4 }
        let y: (Double) -> CGFloat = { v in bottom - CGFloat((v - lo) / max(1e-6, hi - lo)) * (bottom - top) }
        let val: (Int) -> Double? = { t in
            let pts = today.pts.filter { $0.v != nil }
            guard let f = pts.last(where: { $0.t + 900_000 <= t }) ?? pts.first else { return nil }
            guard let g = pts.first(where: { $0.t + 900_000 > t }) else { return f.v }
            let fx = Double(f.t + 900_000), gx = Double(g.t + 900_000)
            return gx == fx ? f.v : f.v! + (g.v! - f.v!) * (Double(t) - fx) / (gx - fx)
        }
        return (x, y, val)
    }

    var body: some View {
        GeometryReader { g in
            let m = geo(g.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // 平时静坐的那条虚线
                    if today.mode == "hr" {
                        var base = Path(); base.move(to: CGPoint(x: 2, y: m.y(0))); base.addLine(to: CGPoint(x: size.width - 2, y: m.y(0)))
                        ctx.stroke(base, with: .color(V5.border), style: StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
                    }
                    // 连续的几段分开画（没数据的桶断开）
                    var runs: [[CGPoint]] = [[]]
                    for p in today.pts {
                        if let v = p.v { runs[runs.count - 1].append(CGPoint(x: m.x(p.t + 900_000), y: m.y(v))) } else if !runs.last!.isEmpty { runs.append([]) }
                    }
                    for r in runs where r.count >= 2 {
                        let line = Self.smooth(r)
                        var area = line
                        area.addLine(to: CGPoint(x: r.last!.x, y: size.height)); area.addLine(to: CGPoint(x: r.first!.x, y: size.height)); area.closeSubpath()
                        ctx.fill(area, with: .linearGradient(Gradient(colors: [V5.accent.opacity(0.16), V5.accent.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                        ctx.stroke(line, with: .linearGradient(Gradient(colors: [V5.accent.opacity(0.72), V5.accent, V5.curveEnd]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                                   style: StrokeStyle(lineWidth: big ? 3 : 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                // 关键段和标记：可点
                ForEach(today.nodes) { n in
                    dot(Self.color(n.kind), on: picked == n.a).position(x: m.x(n.t), y: m.y(m.val(n.t) ?? 0) - 4)
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { picked = picked == n.a ? nil : n.a } }
                }
                ForEach(today.marks, id: \.self) { t in
                    dot(V5.accent, on: picked == -1 && t == today.marks.last).position(x: m.x(t), y: m.y(m.val(t) ?? 0) - 4)
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { picked = picked == -1 ? nil : -1 } }
                }
            }
        }
    }

    private func dot(_ c: Color, on: Bool) -> some View {
        ZStack {
            Circle().fill(c.opacity(on ? 0.22 : 0.08)).frame(width: on ? 19 : 13, height: on ? 19 : 13)
            Circle().fill(c).frame(width: on ? 10.4 : 8.8, height: on ? 10.4 : 8.8).overlay(Circle().strokeBorder(V5.cardSolid, lineWidth: 1.9))
        }.frame(width: 30, height: 30).contentShape(Circle())
    }

    /// Catmull-Rom → 三次贝塞尔
    static func smooth(_ p: [CGPoint]) -> Path {
        var path = Path()
        path.move(to: p[0])
        for i in 0..<(p.count - 1) {
            let p0 = p[max(0, i - 1)], p1 = p[i], p2 = p[i + 1], p3 = p[min(p.count - 1, i + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }
}

/// 点 › 打开的完整节律：今天的大曲线 + 关键段列表 + 近 14 天 4 个时段 + 怎么算的
struct RhythmSheet: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: RhythmModel
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Int?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let t = model.data?.today {
                        VStack(alignment: .leading, spacing: 10) {
                            V5Section(title: String(localized: "今天的脉搏"), right: t.mode == "hr" ? String(localized: "心率比平时静坐（\(t.base_hr ?? 0)）高多少") : t.mode == "talk" ? String(localized: "缺心率 · 用说话的多少") : String(localized: "还没有数据"))
                            if t.mode != "none" { PulseCurve(today: t, picked: $picked, big: true).frame(height: 140) }
                            HStack { ForEach(["08", "10", "12", "14", "16", "18", "20"], id: \.self) { s in Text(s); if s != "20" { Spacer() } } }
                                .font(.system(size: 10).monospacedDigit()).foregroundStyle(V5.faint)
                        }.padding(16).porcelain(24)
                        if !t.nodes.isEmpty || !t.marks.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(t.nodes) { n in
                                    Button { dismiss(); app.openScene = n.a; app.date = Date(); app.tab = 1 } label: {
                                        row(color: PulseCurve.color(n.kind), title: "\(clock(n.a))–\(clock(n.b)) \(displayName(n.label))",
                                            sub: [n.kind == "peak" ? String(localized: "压力最高") : n.kind == "focus" ? String(localized: "最长的专注") : String(localized: "聊得最多"), n.metric].compactMap { $0 }.joined(separator: " · "), chevron: true)
                                    }.buttonStyle(.plain)
                                }
                                ForEach(t.marks, id: \.self) { m in row(color: V5.accent, title: String(localized: "\(clock(m)) 我的标记"), sub: String(localized: "在「标记这一刻」里能看到当时在哪一段"), chevron: false) }
                            }.padding(.horizontal, 16).porcelain(22)
                        }
                    }
                    if let ws = model.data?.windows {
                        VStack(alignment: .leading, spacing: 12) {
                            V5Section(title: String(localized: "近 \(model.data?.days ?? 14) 天的专注窗口"))
                            ForEach(ws) { w in
                                HStack(spacing: 10) {
                                    Text(displayName(w.label)).font(.system(size: 13, weight: .semibold)).foregroundStyle(V5.ink).lineLimit(1).minimumScaleFactor(0.8).frame(width: L10n.zh ? 34 : 72, alignment: .leading)
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(V5.cardSoft)
                                            Capsule().fill(PulseStackCard.winColor(w.id)).frame(width: g.size.width * CGFloat(w.pct ?? 0) / 100)
                                        }
                                    }.frame(height: 8)
                                    Text(w.pct.map { "\($0)%" } ?? "—").font(.system(size: 13, weight: .bold).monospacedDigit()).frame(width: 40, alignment: .trailing)
                                }
                                Text(PulseStackCard.winLine(w) + String(localized: " · \(w.days) 天有数据")).font(.system(size: 11.5)).foregroundStyle(V5.sub).padding(.leading, 44).padding(.top, -6)
                            }
                            Text("专注度 = 这个时段有心率的 10 分钟里，坐着、心率不比平时高 10 以上、自己说话不到 3 分钟的占多少。有心率的时间不到一半的天不算。")
                                .font(.system(size: 11.5)).foregroundStyle(V5.faint).fixedSize(horizontal: false, vertical: true)
                        }.padding(16).porcelain(24)
                    }
                }.padding(16)
            }
            .background(V5Background())
            .navigationTitle("节律").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } } }
            .task { await model.load() }
        }
    }
    private func row(color: Color, title: String, sub: String, chevron: Bool) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(V5.ink).lineLimit(1)
                Text(sub).font(.system(size: 12)).foregroundStyle(V5.sub).lineLimit(1)
            }
            Spacer()
            if chevron { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(V5.faint) }
        }.padding(.vertical, 11).contentShape(Rectangle())
    }
}
