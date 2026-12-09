import SwiftUI

// MARK: 总结页 0.16（用户 12-03 定的）：从「一堆卡片」改成四块——本周在练 · 答应过的事 · 今天最值得看的 1 张 · 身体一周一句。
// 练哪个由你确认：在「表达」卡片上点收藏，就从那件事开始练（一次只练一件，其余排队）。其余卡片收进「今天其余」。

struct Digest: Decodable {
    struct Week: Decodable { var n: Int; var hours: Double; var per10: Double?; var `where`: String? }
    struct Last: Decodable { var t: String; var day: String; var text: String }
    struct Practice: Decodable { var id: Int; var name: String; var rule: String?; var tip: String?; var busy: Bool; var weeks: Int; var week: Week; var prev: Week?; var last: Last? }
    struct Queued: Decodable, Identifiable { var id: Int; var name: String }
    struct Tense: Decodable { var day: String; var t: String; var hr: Int; var base: Int; var what: String? }
    struct Wake: Decodable { var median: String; var sleep_min: Int?; var watch: Int; var guess: Int; var none: Int }
    struct Body: Decodable { var tense: Tense?; var wake: Wake? }
    /// 答应过的事：就是「要做的 / 跟进」卡片，加上什么时候要做
    struct Promise: Decodable, Identifiable {
        let card: InsightCard
        var due: String?
        var late: Bool?
        var id: Int { card.id }
        private enum K: String, CodingKey { case due, late }
        init(from d: Decoder) throws {
            card = try InsightCard(from: d)
            let c = try d.container(keyedBy: K.self)
            due = try c.decodeIfPresent(String.self, forKey: .due)
            late = try c.decodeIfPresent(Bool.self, forKey: .late)
        }
    }
    var date: String
    var busy: Bool
    var practice: Practice?
    var queue: [Queued]
    var saved_express: Int?
    var promises: [Promise]
    var top: InsightCard?
    var rest: Int
    var body: Body

    static func load(_ date: String) async throws -> Digest {
        let o = try await Server.call("/v1/digest?date=\(date)", timeout: 20)
        let raw = try JSONSerialization.data(withJSONObject: o)
        Cache.save("digest-" + date, raw)
        let d = try JSONDecoder().decode(Digest.self, from: raw)
        PracticeNudge.remember(d.practice)
        return d
    }
}

/// 上车时提醒在练的事（用户 12-03 定的「推」）：手机连上 CarPlay / 车载、或开始坐车时推一句，3 小时最多一次，算进每天 3 条。
enum PracticeNudge {
    private static let d = UserDefaults.standard
    static func remember(_ p: Digest.Practice?) {
        guard let p else { d.removeObject(forKey: "practiceTitle"); return }
        d.set(String(localized: "在练：\(p.name)"), forKey: "practiceTitle")
        var body = p.week.where.map { String(localized: "这周 \(p.week.n) 次，\($0)。") } ?? String(localized: "这周 \(p.week.n) 次。")
        if let t = p.tip { body += String(localized: "试试：\(t)") }
        d.set(body, forKey: "practiceBody")
    }
    @MainActor static func car(_ why: String) {
        guard d.object(forKey: "push_practice") as? Bool ?? true, let title = d.string(forKey: "practiceTitle"), let body = d.string(forKey: "practiceBody") else { return }
        let now = Date().timeIntervalSince1970
        guard now - d.double(forKey: "practiceNudgeAt") > 3 * 3600 else { return }
        d.set(now, forKey: "practiceNudgeAt")
        log("上车提醒（\(why)）")
        Notifier.shared.send(id: "practice", title: title, body: body, once: "practice-\(Int(now / 10800))")
    }
}
