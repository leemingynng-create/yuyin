import SwiftUI

/// 第三栏「总结」（0.9，照原型 /p/yuyin-summary-proto-2afdb8/）：AI 读完一段记录后发的一张张卡片。
/// 用户 12-01 定的：每段结束就读，有价值才发；收藏 / 已处理 / 忽略（都能撤销），忽略过的那类少发；要紧的推手机；当天的第二天清空，只留收藏。
struct InsightCard: Decodable, Identifiable, Equatable {
    struct Quote: Decodable, Equatable { var t: String?; var who: String?; var text: String? }
    struct Ctx: Decodable, Equatable { var t: String; var who: String; var text: String; var hit: Bool? }
    let id: Int
    let day: String
    let a_ms: Int, b_ms: Int
    let scene: String
    let type: String
    let title: String
    let body: String
    var quote: Quote? = nil
    var better: String? = nil
    var action: String? = nil
    var score: Int? = nil
    var urgent: Bool? = nil
    var urgent_why: String? = nil
    var ctx: [Ctx]? = nil
    var state: String
    let from: String, to: String

    var kind: (name: String, icon: String, color: Color) {
        switch type {
        case "express": return (String(localized: "表达"), "text.bubble", .purple)
        case "stress": return (String(localized: "压力"), "heart.text.square", .red)
        case "todo": return (String(localized: "要做的"), "checkmark.square", .blue)
        case "followup": return (String(localized: "跟进"), "arrow.uturn.forward.circle", .orange)
        default: return (String(localized: "照顾自己"), "leaf", .green)
        }
    }
}

struct CardsData: Decodable {
    let date: String
    let cards: [InsightCard]
    let busy: Bool
    var scenes: Int? = nil
    var read: Int? = nil
    var said: Int? = nil
}

enum Cards {
    static func load(_ date: String) async throws -> CardsData {
        let o = try await Server.call("/v1/cards?date=\(date)", timeout: 15)
        let raw = try JSONSerialization.data(withJSONObject: o)
        Cache.save("cards-" + date, raw)                    // 连不上家里时先显示这份
        return try JSONDecoder().decode(CardsData.self, from: raw)
    }
    static func set(_ id: Int, _ state: String) async { _ = try? await Server.call("/v1/cards/\(id)", method: "POST", json: ["state": state]) }
    static var today: String {
        let a = ProcessInfo.processInfo.arguments                  // 截图用：-cardsday 2026-11-27
        if let i = a.firstIndex(of: "-cardsday"), i + 1 < a.count { return a[i + 1] }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    /// 要紧的新卡片：弹本地通知（夜里静音、每天最多 3 条由 Notifier 管）。设备页的看门狗每 30 秒叫一次，这里自己控制 3 分钟问一回。
    private static var last = Date.distantPast
    private static var practiceAt = Date.distantPast
    @MainActor static func watch() async {
        guard !Config.demo, Date().timeIntervalSince(last) > 180, UserDefaults.standard.object(forKey: "push_card") as? Bool != false else { return }
        last = Date()
        guard let d = try? await load(today) else { return }
        for c in d.cards where c.urgent == true && c.state == "new" && c.day == today {
            Notifier.shared.send(id: "card-\(c.id)", title: c.title, body: c.action ?? c.body)
        }
        if Date().timeIntervalSince(practiceAt) > 1800 { practiceAt = Date(); _ = try? await Digest.load(today) }     // 上车提醒用的「在练」那句，半小时更新一次
    }
}
