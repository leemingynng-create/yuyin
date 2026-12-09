import SwiftUI

// MARK: 记录页精简版（0.13，照原型 /p/yuyin-trust-0293ce/，用户 12-03 定的「开发吧，先出这个版本」）
// 规矩：每一行都得是结论；一天两句话（这一天 + 和平时不一样的）+ 一条时间条 + 几行；同一个地方连着的几段并成一行；
// 要处理的事只在「总结」展开，这里只留一行入口；设备不在线的那段说「没录音 / 没记录」，不猜，可以补一句。

/// 列表里的一行
enum DayRow: Identifiable {
    case main(DayScene)            // 睡觉、锻炼、单独一段
    case minor([DayScene])         // 路上、短的：并成一行灰字
    case group([DayScene])         // 同一处连着的几段：一行，点了展开
    case gap(Int, Int)             // 没有记录（醒着、三样都没数据）
    var id: Int {
        switch self {
        case .main(let s): return s.a
        case .minor(let l), .group(let l): return l[0].a
        case .gap(let a, _): return -a
        }
    }
}

func shortDur(_ ms: Int) -> String {
    let m = max(1, ms / 60000)
    return m < 60 ? String(localized: "\(m) 分钟") : m % 60 == 0 ? String(localized: "\(m / 60) 小时") : String(localized: "\(m / 60) 小时 \(m % 60) 分")
}
/// 「2.5 小时」「40 分钟」（缺了多久，不用那么细）
func roughDur(_ ms: Int) -> String {
    let m = ms / 60000
    if m < 60 { return String(localized: "\(max(1, m)) 分钟") }
    let h = (Double(m) / 30).rounded() / 2
    return h == h.rounded() ? String(localized: "\(Int(h)) 小时") : String(localized: "\(String(format: "%.1f", h)) 小时")
}

extension DayScene {
    var isSleep: Bool { name.contains("睡") }
    var isWorkout: Bool { ["figure.climbing", "figure.pool.swim", "figure.yoga", "dumbbell.fill", "figure.hiking", "figure.mixed.cardio"].contains(icon) }
    var isTravel: Bool { name.hasPrefix("路上") }
    var ms: Int { b - a }
    var missing: Bool { trust == "nopend" || trust == "none" }
    /// 灰字一行里的说法：「在车上 40 分钟」「在家 50 分钟」
    var minorText: String {
        let d = shortDur(ms)
        if let f = fb?.fix { return "\(displayName(f)) \(d)" }
        if name.contains("驾乘") { return String(localized: "在车上 \(d)") }
        if name.contains("走路") { return String(localized: "走路 \(d)") }
        if name.contains("骑车") { return String(localized: "骑车 \(d)") }
        if name.contains("跑步") { return String(localized: "跑步 \(d)") }
        if isTravel { return String(localized: "在路上 \(d)") }
        if name == "对话" { return String(localized: "说话 \(d)") }
        let place = name.hasPrefix("在") ? String(name.dropFirst()) : name
        return String(localized: "在\(L10n.zh ? place : displayName(name)) \(d)")
    }
}

enum DayRows {
    /// 场景 → 列表的行。空白（醒着、两段之间隔了 20 分钟以上）也算一行「没有记录」。
    static func build(_ scenes: [DayScene], wake: Int?, now: Int, isToday: Bool) -> [DayRow] {
        let ss = scenes.sorted { $0.a < $1.a }
        func awake(_ t: Int) -> Bool {
            let h = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: Double(t) / 1000))
            return (wake.map { t >= $0 } ?? (h >= 7)) && h < 23
        }
        var seq: [(DayScene?, Int, Int)] = []
        for (i, s) in ss.enumerated() {
            if i > 0, s.a - ss[i - 1].b >= 20 * 60_000, awake(ss[i - 1].b) { seq.append((nil, ss[i - 1].b, s.a)) }
            seq.append((s, s.a, s.b))
        }
        if isToday, let l = ss.last, now - l.b >= 30 * 60_000, awake(l.b) { seq.append((nil, l.b, now)) }

        var out: [DayRow] = [], minor: [DayScene] = [], stay: [DayScene] = []
        func flushMinor() { if !minor.isEmpty { out.append(.minor(minor)); minor = [] } }
        func flushStay() { if stay.count == 1 { out.append(.main(stay[0])) } else if stay.count > 1 { out.append(.group(stay)) }; stay = [] }
        for (s, a, b) in seq {
            guard let s else { flushStay(); flushMinor(); out.append(.gap(a, b)); continue }
            if s.isSleep || s.isWorkout { flushStay(); flushMinor(); out.append(.main(s)) }
            else if s.cards == 0 && (s.isTravel || s.ms < 40 * 60_000) { flushStay(); minor.append(s) }      // 路上、短的、又没有值得说的：灰字
            else if s.isTravel { flushStay(); flushMinor(); out.append(.main(s)) }
            else {
                flushMinor()
                if let l = stay.last, s.a - l.b > 15 * 60_000 { flushStay() }
                stay.append(s)
            }
        }
        flushStay(); flushMinor()
        return out
    }
}

// MARK: 一天：两句话 + 两行入口 + 时间条 + 几行

struct DayLite: View {
    let day: DayData, scenes: [DayScene], isToday: Bool
    var open: (Int) -> Void
    var fillGap: (Int, Int) -> Void
    var toSummary: () -> Void
    @State private var showLanes = false
    @State private var openGroups: Set<Int> = []

    private var t0: Int { Int(Calendar.current.startOfDay(for: dayDate).timeIntervalSince1970 * 1000) }
    private var dayDate: Date { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: day.date) ?? Date() }

    var body: some View {
        let rows = DayRows.build(scenes, wake: day.lanes?.wake, now: nowMs(), isToday: isToday)
        let gaps = rows.compactMap { r -> (Int, Int)? in if case .gap(let a, let b) = r { return (a, b) }; return nil }
        let miss = scenes.filter(\.missing)
        let missN = gaps.count + miss.count, missMs = gaps.reduce(0) { $0 + $1.1 - $1.0 } + miss.reduce(0) { $0 + $1.ms }
        VStack(alignment: .leading, spacing: 0) {
            if let h = day.day_ai?.headline, !h.isEmpty {
                Text(h.hasSuffix("。") ? h : h + "。").font(.system(size: 23, weight: .bold)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
            if let v = day.vs_usual {
                vsLine(v).font(.system(size: 15)).foregroundStyle(Color.primary.opacity(0.65)).padding(.top, 6)
            }
            VStack(spacing: 0) {
                Divider()
                if isToday, let n = day.cards_new, n > 0 {
                    link("checkmark", .tint, "\(n) 件事要你处理", "在「总结」里", action: toSummary)
                    Divider()
                }
                if missN > 0 {
                    link("exclamationmark.triangle", Color(red: 0.71, green: 0.33, blue: 0.04), "有 \(missN) 段缺数据，共 \(roughDur(missMs))", nil, down: showLanes) { withAnimation(.easeOut(duration: 0.2)) { showLanes.toggle() } }
                    Divider()
                }
            }.padding(.top, 16)
            if showLanes, let l = day.lanes { DeviceLanes(lanes: l, t0: t0).padding(.top, 12) }
            DayBar(scenes: scenes, gaps: gaps, t0: t0, open: open).padding(.top, 16)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Divider() }
                    row(r)
                }
            }.padding(.top, 12)
        }
    }

    private func vsLine(_ v: VsUsual) -> Text {
        if v.items.isEmpty { return Text("和平时差不多。") }
        var t = Text("比平时")
        for (i, x) in v.items.enumerated() {
            if i > 0 { t = t + Text("，") }
            t = t + Text(x).fontWeight(.semibold).foregroundColor(Color(red: 0.71, green: 0.33, blue: 0.04))
        }
        return t + Text("。")
    }

    private func link(_ icon: String, _ color: Color, _ title: LocalizedStringKey, _ trailing: LocalizedStringKey?, down: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13, weight: .bold)).frame(width: 18)
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 4)
                if let trailing { Text(trailing).font(.system(size: 12.5)).foregroundStyle(Color.sub) }
                Image(systemName: down ? "chevron.down" : "chevron.right").font(.system(size: 12, weight: .semibold)).opacity(0.5)
            }.foregroundStyle(color).padding(.vertical, 11).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func row(_ r: DayRow) -> some View {
        switch r {
        case .main(let s): mainRow(s)
        case .minor(let l):
            Button { open(l[0].a) } label: {
                HStack(spacing: 10) {
                    Text(clock(l[0].a)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 42, alignment: .leading)
                    Text(l.map(\.minorText).joined(separator: "，")).font(.system(size: 13.5)).foregroundStyle(Color.sub).lineLimit(2)
                    Spacer(minLength: 0)
                }.padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain)
        case .group(let l): groupRows(l)
        case .gap(let a, let b):
            Button { fillGap(a, b) } label: {
                HStack(spacing: 10) {
                    Text(clock(a)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 42, alignment: .leading)
                    Image(systemName: "questionmark.circle").font(.system(size: 15)).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 18)
                    Text("没有记录 \(shortDur(b - a))").font(.system(size: 15)).foregroundStyle(Color.sub)
                    Spacer(minLength: 4)
                    Text("补一句").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.tint)
                }.padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func mainText(_ s: DayScene) -> String {
        if s.isSleep, let r = (day.sleep ?? []).max(by: { overlap($0, s) < overlap($1, s) }), overlap(r, s) > 0 {
            return r.guess == true ? String(localized: "在床上约 \(r.asleep_min / 60) 小时 \(r.asleep_min % 60) 分") : String(localized: "睡了 \(r.asleep_min / 60) 小时 \(r.asleep_min % 60) 分")
        }
        if s.isSleep || s.isWorkout { return "\(displayName(s.name)) \(shortDur(s.ms))" }
        return s.doing
    }
    private func overlap(_ r: SleepRun, _ s: DayScene) -> Int { max(0, min(r.b, s.b) - max(r.a, s.a)) }

    private func mainRow(_ s: DayScene) -> some View {
        Button { open(s.a) } label: {
            HStack(spacing: 10) {
                Text(clock(s.a)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 42, alignment: .leading)
                Image(systemName: s.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(s.tint).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if s.inferred { Guess() } else if s.sleepGuess { Guess(text: String(localized: "推算")) }
                        Text(mainText(s)).font(.system(size: 15.5, weight: .semibold)).lineLimit(2)
                        if s.yours { Mine() }
                    }
                    if s.sleepGuess {
                        Text("没戴手表，按手机推算").font(.system(size: 12.5)).foregroundStyle(Color(uiColor: .tertiaryLabel))
                    } else if !s.isSleep && !s.isWorkout {
                        Text(verbatim: "\(displayName(s.name)) · \(shortDur(s.ms))").font(.system(size: 12.5)).foregroundStyle(Color(uiColor: .tertiaryLabel))
                    }
                }
                Spacer(minLength: 4)
                if s.cards > 0 { Circle().fill(Color.tint).frame(width: 8, height: 8) }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel))
            }.padding(.vertical, 11).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func groupRows(_ l: [DayScene]) -> some View {
        let longest = l.max { $0.ms < $1.ms }!
        let shorts = l.sorted { $0.ms > $1.ms }.compactMap { $0.fb?.fix ?? $0.judge?.short }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(2)
        let title = displayName(longest.name) + " · " + (shorts.isEmpty ? String(localized: "\(l.count) 段") : shorts.map { displayName($0) }.joined(separator: L10n.zh ? "、" : ", "))
        let total = l.last!.b - l[0].a, noAudio = l.filter(\.missing).reduce(0) { $0 + $1.ms }, n = l.reduce(0) { $0 + $1.cards }
        let isOpen = openGroups.contains(l[0].a)
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { if isOpen { openGroups.remove(l[0].a) } else { openGroups.insert(l[0].a) } } } label: {
                HStack(spacing: 10) {
                    Text(clock(l[0].a)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 42, alignment: .leading)
                    Image(systemName: longest.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(longest.tint).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 15.5, weight: .semibold)).lineLimit(2)
                        (Text(shortDur(total)) + (noAudio > 0 ? Text(" · \(roughDur(noAudio)) 没录音").foregroundColor(Color(red: 0.71, green: 0.33, blue: 0.04)) : Text("")))
                            .font(.system(size: 12.5)).foregroundStyle(Color(uiColor: .tertiaryLabel))
                    }
                    Spacer(minLength: 4)
                    if n > 0 { Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(minWidth: 18, minHeight: 18).background(Color.tint, in: Capsule()) }
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel))
                }.padding(.vertical, 11).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if isOpen {
                ForEach(l) { s in
                    Button { open(s.a) } label: {
                        HStack(spacing: 10) {
                            Text(clock(s.a)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 42, alignment: .leading)
                                .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.tint.opacity(0.18)).frame(width: 2) }
                            if s.inferred { Guess() }
                            Text(s.doing).font(.system(size: 14.5)).foregroundStyle(Color.primary.opacity(0.8)).lineLimit(1)
                            if s.yours { Mine() }
                            Spacer(minLength: 4)
                            if s.cards > 0 { Circle().fill(Color.tint).frame(width: 7, height: 7) }
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(uiColor: .quaternaryLabel))
                        }.padding(.vertical, 9).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

/// 「推测」小标签：没录音，判断只凭位置、心率、日历
struct Guess: View {
    var text = String(localized: "推测")
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(red: 0.71, green: 0.33, blue: 0.04))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Color(red: 1, green: 0.95, blue: 0.78), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.orange.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2])))
    }
}

/// 斜纹：没录音的段（场景色）、没有记录的空白（灰）
private func hatch(_ ctx: inout GraphicsContext, _ r: CGRect, _ c: Color) {
    ctx.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(c.opacity(0.12)))
    var p = Path()
    var x = r.minX - r.height
    while x < r.maxX { p.move(to: CGPoint(x: x, y: r.maxY)); p.addLine(to: CGPoint(x: x + r.height, y: r.minY)); x += 5 }
    ctx.drawLayer { l in
        l.clip(to: Path(roundedRect: r, cornerRadius: 3))
        l.stroke(p, with: .color(c.opacity(0.75)), lineWidth: 1.6)
    }
}

/// 一天的时间条：每段一块颜色；没录音的段是斜纹，没有记录的空白是灰斜纹。点一下打开那段。
struct DayBar: View {
    let scenes: [DayScene], gaps: [(Int, Int)], t0: Int
    var open: (Int) -> Void
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                Canvas { ctx, size in
                    let W = size.width, H = size.height
                    func rect(_ a: Int, _ b: Int) -> CGRect {
                        let x0 = max(0, Double(a - t0) / 86_400_000 * W), x1 = min(W, Double(b - t0) / 86_400_000 * W)
                        return CGRect(x: x0, y: 0, width: max(2, x1 - x0), height: H)
                    }
                    ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6), with: .color(Color(uiColor: .systemGray6)))
                    for s in scenes {
                        if s.missing { hatch(&ctx, rect(s.a, s.b), s.trust == "none" ? .gray : s.tint) }
                        else { ctx.fill(Path(roundedRect: rect(s.a, s.b), cornerRadius: 3), with: .color(s.tint)) }
                    }
                    for gp in gaps { hatch(&ctx, rect(gp.0, gp.1), .gray) }
                }
                .contentShape(Rectangle())
                .onTapGesture { p in
                    let t = t0 + Int(p.x / max(1, g.size.width) * 86_400_000)
                    if let s = scenes.min(by: { dist($0, t) < dist($1, t) }) { open(s.a) }
                }
            }.frame(height: 20)
            HStack { ForEach(["00", "06", "12", "18", "24"], id: \.self) { Text($0); if $0 != "24" { Spacer() } } }
                .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
    }
    private func dist(_ s: DayScene, _ t: Int) -> Int { t < s.a ? s.a - t : t > s.b ? t - s.b : 0 }
}

/// 三条细线：吊坠 / 手表 / 手机什么时候有数据。醒着却没数据 = 橙色斜纹；起床前吊坠不算（睡觉不戴）。
struct DeviceLanes: View {
    let lanes: Lanes, t0: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach([("吊坠", String(localized: "吊坠"), lanes.pend), ("手表", String(localized: "手表"), lanes.watch), ("手机", String(localized: "手机"), lanes.phone)], id: \.0) { name, label, on in
                HStack(spacing: 8) {
                    Text(label).font(.system(size: 11)).foregroundStyle(Color.sub).lineLimit(1).frame(width: L10n.zh ? 28 : 48, alignment: .leading)
                    Canvas { ctx, size in
                        let W = size.width, H = size.height
                        func rect(_ a: Int, _ b: Int) -> CGRect {
                            let x0 = max(0, Double(a - t0) / 86_400_000 * W), x1 = min(W, Double(b - t0) / 86_400_000 * W)
                            return CGRect(x: x0, y: 0, width: max(0, x1 - x0), height: H)
                        }
                        let from = name == "吊坠" ? lanes.wake : t0
                        if name == "吊坠" { ctx.fill(Path(roundedRect: rect(t0, lanes.wake), cornerRadius: 3), with: .color(Color(uiColor: .systemGray5))) }
                        var t = from                                     // 醒着、没数据的地方
                        for x in on where x[1] > from {
                            if x[0] > t { hatch(&ctx, rect(t, x[0]), .orange) }
                            t = max(t, x[1])
                        }
                        if lanes.end > t { hatch(&ctx, rect(t, lanes.end), .orange) }
                        for x in on { ctx.fill(Path(roundedRect: rect(x[0], x[1]), cornerRadius: 3), with: .color(Color(uiColor: .darkGray))) }
                    }.frame(height: 7)
                }
            }
            HStack(spacing: 14) {
                legend(Color(uiColor: .darkGray), "有数据"); legend(.orange, "醒着但不在线", hatched: true); legend(Color(uiColor: .systemGray5), "夜里不戴")
            }.padding(.leading, L10n.zh ? 36 : 56).padding(.top, 2)
        }
    }
    private func legend(_ c: Color, _ t: LocalizedStringKey, hatched: Bool = false) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(hatched ? c.opacity(0.45) : c).frame(width: 14, height: 7)
            Text(t).font(.system(size: 11)).foregroundStyle(Color.sub)
        }
    }
}

/// 没有记录的那段：补一句你在干什么（存成你标的场景）
struct GapSheet: View {
    let date: String, a: Int, b: Int
    var done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var err: String?
    @State private var other = ""
    static let options = ["在家休息", "上班", "开会", "吃饭", "在路上", "开车", "运动", "购物", "见朋友", "睡觉"]
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(clock(a)) – \(clock(b)) · \(shortDur(b - a))").font(.system(size: 13).monospacedDigit()).foregroundStyle(Color.sub)
                Text("没有记录").font(.system(size: 25, weight: .bold))
                Text("这段吊坠、手表、手机都没有数据，所以不猜。补一句，以后同一个地方、同一个时间没数据时会先照这个猜。").font(.system(size: 14.5)).foregroundStyle(Color.sub)
                Text("那会儿你在干什么？").font(.system(size: 15, weight: .semibold)).padding(.top, 6)
                FlowChips(items: Self.options) { o in save(o) }
                HStack {
                    TextField("别的，自己写", text: $other).textFieldStyle(.roundedBorder)
                    Button("好") { save(other) }.disabled(other.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let err { Text(err).font(.footnote).foregroundStyle(.orange) }
                Spacer()
            }
            .padding(20).disabled(busy)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
    private func save(_ what: String) {
        let w = what.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        busy = true
        Task {
            do { try await Server.call("/v1/fill", method: "POST", json: ["date": date, "a": a, "b": b, "what": w]); done(); dismiss() }
            catch { err = String(localized: "没存上：\(error.localizedDescription)"); busy = false }
        }
    }
}
