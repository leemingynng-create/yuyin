import Foundation

/// 演示用的一整天（带 -demo 启动时用，不连家里的服务）。地点、人名、对话都是编的，
/// 数据在 demo-day.json（中文）和 demo-day.en.json（英文）里，由 tools/mk_demo.py 生成；这里只把「当天第几分钟」换成那一天的时刻。
enum Demo {
    private struct Raw: Decodable {
        struct Seg: Decodable { let a: Double; let b: Double; let lines: [[Mixed]] }
        let track: [[Double]]
        let hr: [[Double]]
        let places: [[Mixed]]
        let segs: [Seg]
        let recorded_min: Int
    }
    /// JSON 里一个位置上可能是数字，也可能是字。
    private enum Mixed: Decodable {
        case num(Double), str(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let v = try? c.decode(Double.self) { self = .num(v) } else { self = .str(try c.decode(String.self)) }
        }
        var num: Double { if case .num(let v) = self { return v }; return 0 }
        var str: String { if case .str(let v) = self { return v }; return "" }
    }
    private static let raw: Raw? = {
        // 界面是英文时用英文那一份（demo-day.en.json，同一条路线和心率，地名和对话是英文），没有就退回中文的
        guard let u = (L10n.zh ? nil : Bundle.main.url(forResource: "demo-day.en", withExtension: "json")) ?? Bundle.main.url(forResource: "demo-day", withExtension: "json"),
              let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Raw.self, from: d)
    }()

    static func day(for date: Date) -> DayData? {
        guard let r = raw else { return nil }
        let base = Calendar.current.startOfDay(for: date).timeIntervalSince1970 * 1000
        let ms: (Double) -> Int = { Int(base + $0 * 60000) }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        func at(_ m: Double) -> [Double]? { r.track.last { $0[0] <= m } }
        var id = 0
        let segs: [Segment] = r.segs.map { s in
            let hs = r.hr.filter { $0[0] >= s.a && $0[0] <= s.b }.map { $0[1] }
            let p = at(s.a)
            let lines: [Line] = s.lines.map { l in id += 1; return Line(id: id, t: ms(l[0].num), text: l[1].str, lang: L10n.zh ? "zh" : "en") }
            return Segment(start_ms: ms(s.a), end_ms: ms(s.b), lines: lines,
                           place: r.places.last { $0[0].num <= s.a }?[1].str,
                           hr: hs.isEmpty ? nil : Int(hs.reduce(0, +) / Double(hs.count)),
                           lat: p?[1], lon: p?[2], hrs: hs)
        }
        let speech = r.segs.reduce(0.0) { $0 + ($1.b - $1.a) }
        var out = DayData(date: f.string(from: date), segments: segs, sentences: id,
                       recorded_ms: r.recorded_min * 60000, speech_ms: Int(speech * 60000), chunks: r.recorded_min * 6, lost_frames: 0,
                       last_ms: segs.last?.end_ms,
                       places: r.places.map { Place(t: ms($0[0].num), name: $0[1].str) },
                       hr_avg: Int(r.hr.reduce(0.0) { $0 + $1[1] } / Double(max(1, r.hr.count))),
                       hr: r.hr.map { HRPoint(t: ms($0[0]), bpm: $0[1]) },
                       track: r.track.map { TrackPoint(t: ms($0[0]), lat: $0[1], lon: $0[2]) })
        out.scenes = DemoV5.scenes(day: base)          // 每一段在干什么、一句原话、做得好 / 可改进（家里的 AI 会写的那些，这里是编好的）
        out.day_ai = DemoV5.dayAI
        out.base_hr = 64
        return out
    }
}
