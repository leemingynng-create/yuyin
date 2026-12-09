import Foundation

/// 演示模式下 v5 接口的回答（不连家里）：曲线用演示那一天的心率现算，洞察 / 灵感 / 观测台是编好的（人名、事情都是编的，照原型 design/v5-*）。
/// 录屏、截图用；真数据时一行都不走。
enum DemoV5 {
    static var on = Config.demo
    private static func dayKey() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }

    static func response(_ path: String, method: String = "GET", json: [String: Any] = [:]) -> Data? {
        let p = path.split(separator: "?").first.map(String.init) ?? path
        let o: Any?
        switch (method, p) {
        case ("GET", "/v1/rhythm"): o = rhythm()
        case ("GET", "/v1/insights"): o = ["insights": insights, "at": nowMs() - 3_600_000, "busy": false]
        case ("GET", "/v1/sparks"):
            let view = path.contains("view=saved") ? "saved" : path.contains("view=filtered") ? "filtered" : "recent"
            let list = view == "saved" ? sparks.filter { $0["saved"] as? Bool == true } : view == "filtered" ? rescue : sparks
            o = ["view": view, "ttl_h": 48, "sparks": list, "counts": ["recent": sparks.count, "saved": sparks.filter { $0["saved"] as? Bool == true }.count, "filtered": rescue.count]]
        case ("GET", "/v1/observability/today"): o = observability()
        case ("GET", "/v1/marks"): o = ["date": dayKey(), "marks": [["t": at(10, 18), "scene": "科技园工位", "a": at(9, 30), "doing": "一个人梳理设计稿"]]]
        case ("GET", "/v1/prefs/focus"): o = focus
        case ("PUT", "/v1/prefs/focus"): o = focus.merging(json) { $1 }
        case ("POST", "/v1/ask"):
            o = ["q": json["q"] ?? "", "answer": "你这几天反复在说同一件事：主界面要安静，想查证据时再一键透视 [1]。午饭时林峰也补了一句：要能看到 AI 过滤掉了什么 [2]。",
                 "quotes": [["n": 1, "id": 1, "t": at(10, 18), "when": "今天 10:18", "who": "我", "text": "主界面不用放一堆开关，做一个像透视镜一样的切换。"],
                            ["n": 2, "id": 2, "t": at(12, 41), "when": "今天 12:41", "who": "别人", "text": "要能看到 AI 过滤掉了什么，不然老担心好点子被扔。"]],
                 "spark": "主界面安静，证据按需透视"]
        case ("POST", "/v1/sparks/synthesize"):
            o = ["title": "安静的界面，透明的 AI", "text": "这几条想法连起来是一个原则：平时只给结论，证据和被过滤的东西随时能翻。\n· 首页只放判断，X-Ray 一键看依据（12-08）\n· 灵感 48 小时自动清，收藏才留（12-08）\n· 打捞池让人不怕 AI 漏掉好点子（12-07）", "n": 2]
        case ("POST", _): o = ["ok": true]
        default: o = nil
        }
        return o.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    private static func at(_ h: Int, _ m: Int) -> Int { Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 * 1000) + (h * 60 + m) * 60_000 }

    private static func rhythm() -> [String: Any] {
        let d = Demo.day(for: Date())
        let base = 64.0
        let x0 = at(8, 0), x1 = at(20, 0)
        var pts: [[String: Any]] = []
        let hr = d?.hr ?? []
        for k in 0..<24 {
            let a = x0 + k * 1_800_000, b = a + 1_800_000
            let vs = hr.filter { $0.t >= a && $0.t < b }.map(\.bpm)
            pts.append(["t": a, "v": vs.isEmpty ? NSNull() : (vs.reduce(0, +) / Double(vs.count) - base) as Any])
        }
        // 三点平滑
        let raw = pts.map { $0["v"] as? Double }
        for k in 0..<24 where raw[k] != nil {
            let near = [k - 1, k, k + 1].filter { $0 >= 0 && $0 < 24 }.compactMap { raw[$0] }
            pts[k]["v"] = (near.reduce(0, +) / Double(near.count) * 10).rounded() / 10
        }
        let nodes: [[String: Any]] = [
            ["kind": "focus", "a": at(9, 30), "b": at(11, 0), "t": at(10, 15), "label": "一个人梳理设计稿 · 低压平稳", "stress": 8, "metric": "心率 66 · ✦ 2 想法"],
            ["kind": "social", "a": at(12, 18), "b": at(12, 47), "t": at(12, 32), "label": "和林峰午饭 · 放松发散", "stress": 22, "metric": "心率 74 · ✦ 2 想法"],
            ["kind": "peak", "a": at(14, 2), "b": at(14, 38), "t": at(14, 20), "label": "跨组方案评审 · 压力峰值", "stress": 71, "metric": "心率 98 · 1 处可改进"],
        ]
        let windows: [[String: Any]] = [
            ["id": "am", "label": "上午", "from": "09:00", "to": "12:00", "days": 12, "pct": 88, "hr_delta": 2],
            ["id": "md", "label": "午间", "from": "12:00", "to": "14:00", "days": 13, "pct": 64, "hr_delta": 8],
            ["id": "pm", "label": "下午", "from": "14:00", "to": "18:00", "days": 13, "pct": 52, "hr_delta": 14],
            ["id": "ev", "label": "晚间", "from": "18:00", "to": "22:00", "days": 11, "pct": 76, "hr_delta": 5],
        ]
        return ["date": dayKey(), "days": 14, "windows": windows,
                "today": ["from": x0, "to": x1, "now": min(nowMs(), x1), "mode": "hr", "base_hr": Int(base), "pts": pts, "nodes": nodes, "marks": [at(10, 18)]]]
    }

    static let insights: [[String: Any]] = [
        ["id": 1, "tag": "规律", "span": "近 14 天跨天发现", "short": "下午评审易高压抢话，上午独自口述最清晰",
         "title": "上午独自口述时条理最清晰，下午跨组大讨论最易触发高压与抢话", "sub": "近 7 天 3 次心率冲高都在 15:00 后的评审会",
         "evidence": ["12-08 14:05 跨组方案评审 · 心率到 98（平时 64），连续打断 2 次", "12-06 15:40 排期对齐会 · 心率最高 94", "对比 · 12-08 09:30 工位独自梳理 · 心率稳在 66"],
         "tip": "下次 15:00 后开评审会前，给自己留一句提醒：听到质疑先停 2 秒再回应。", "can_done": false],
        ["id": 2, "tag": "汇聚", "span": "近 5 天 3 次提及", "short": "反复打磨同一原则：透视开关解耦极简与透明",
         "title": "你在反复打磨同一个设计原则：用「透视开关」解耦极简与可观测", "sub": "串起 12-05 散步独白、今天工位独白和午饭聊天",
         "evidence": ["12-05 21:40 散步独白：「只给纠错的复盘会让人逃避」", "12-08 10:18 工位独白：「做一个像透视镜一样的切换」", "12-08 12:41 和林峰午饭：「要能看到 AI 过滤掉了什么」"],
         "tip": "这三条已经是一篇完整的方法论短文，可以收藏后一键汇总成草稿。", "can_done": false],
        ["id": 3, "tag": "跟进", "span": "还剩 2 天", "short": "周四前审完周舟的新接口文档",
         "title": "答应周四前审完周舟的新接口文档，还剩 2 天", "sub": "来自昨天上午的版本范围讨论 · 勾掉后自动消失",
         "evidence": ["12-07 10:32 周舟：「周四前把新接口文档发群里，你帮我看一眼字段命名？」", "12-07 10:33 你：「行，周四下午我审完直接批注给你。」"],
         "tip": "排进周四上午的专注窗口，15 分钟就能审完。", "can_done": true],
    ]

    static let sparks: [[String: Any]] = [
        ["id": 11, "created_ms": nowMs() - 6 * 3_600_000, "t_ms": at(10, 18), "dur_ms": 11000, "who": "me", "source": "solo", "place": "科技园工位", "topic": "余音产品",
         "title": "用「X-Ray 透视开关」拆开极简和全量可观测", "quote": "主界面不用放一堆开关，做一个像透视镜一样的切换，想查证据一键透视。", "conf": 0.94, "status": "recent", "saved": true, "origin": "auto", "when": "今天 10:18"],
        ["id": 12, "created_ms": nowMs() - 8 * 3_600_000, "t_ms": at(12, 32), "dur_ms": 14000, "who": "me", "source": "chat", "place": "咖啡馆", "topic": "余音产品",
         "title": "未收藏的灵感 48 小时自动清理，收藏才进长期库", "quote": "如果 AI 每天丢进 20 条灵感又全留着，一周就成垃圾山了；留 2 天让人随手淘金刚好。", "conf": 0.92, "status": "recent", "saved": false, "origin": "auto", "left_h": 40.0, "when": "今天 12:32"],
        ["id": 13, "created_ms": nowMs() - 2 * 3_600_000, "t_ms": at(18, 58), "dur_ms": 9000, "who": "me", "source": "solo", "place": "沿江散步", "topic": "内容选题",
         "title": "视频钩子：左右对比「满屏仪表盘」和「只讲结论的 AI」", "quote": "下期视频直接左右放两套界面，观众 3 秒就懂为什么 AI 软件越用越累。", "conf": 0.95, "status": "recent", "saved": false, "origin": "auto", "left_h": 46.0, "when": "今天 18:58"],
        ["id": 14, "created_ms": nowMs() - 40 * 3_600_000, "t_ms": at(18, 45) - 86_400_000, "dur_ms": 12000, "who": "me", "source": "chat", "place": "书房", "topic": "余音产品",
         "title": "给 AI 过滤层加一个隐藏的打捞池", "quote": "平时不要给我看被滤掉的废话，但我要知道它有个池子随时能翻。", "conf": 0.88, "status": "recent", "saved": false, "origin": "auto", "left_h": 8.0, "when": "昨天 18:45"],
    ]

    static let rescue: [[String: Any]] = [
        ["id": 21, "created_ms": nowMs() - 5 * 3_600_000, "t_ms": at(14, 22), "who": "me", "source": "solo", "topic": "余音产品", "title": "充电底座加个磁吸指示灯",
         "quote": "其实可以在吊坠充电底座上加个磁吸指示灯，一放上去就知道今天同步完了。", "conf": 0.58, "status": "filtered", "saved": false, "origin": "auto", "left_h": 43.0, "when": "今天 14:22"],
        ["id": 22, "created_ms": nowMs() - 9 * 3_600_000, "t_ms": at(11, 8), "who": "me", "source": "solo", "topic": "内容选题", "title": "视频别先讲参数，直接放一天",
         "quote": "下次拍视频别先讲技术参数，直接放我带着它走一天、最后生成 3 条洞察的画面。", "conf": 0.52, "status": "filtered", "saved": false, "origin": "auto", "left_h": 39.0, "when": "今天 11:08"],
        ["id": 23, "created_ms": nowMs() - 22 * 3_600_000, "t_ms": at(21, 46) - 86_400_000, "who": "other", "source": "chat", "topic": "生活思考", "title": "慢就是快",
         "quote": "慢就是快，把信息入口收窄比做十个功能都重要。", "conf": 0.47, "status": "filtered", "saved": false, "origin": "auto", "left_h": 26.0, "when": "昨天 21:46"],
    ]

    static let focus: [String: Any] = [
        "topics": [["label": "余音产品", "on": true], ["label": "内容选题", "on": true], ["label": "生活思考", "on": true], ["label": "健康与体态", "on": false], ["label": "独立开发", "on": false]],
        "insight_cap": 3, "spark_ttl_h": 48, "filter_media": true, "today_focus_only": false, "default_xray": false]

    private static func observability() -> [String: Any] {
        let a = at(7, 20), e = min(nowMs(), at(19, 42))
        return ["date": dayKey(), "from": a, "to": e,
                "coverage": ["pend": 94, "watch": 98, "phone": 100, "cal": 3],
                "lanes": ["pend": [[a, at(17, 42)], [at(18, 0), e]], "watch": [[a, e]], "phone": [[a, e]], "wake": a, "end": e],
                "cal": [["a": at(10, 30), "b": at(11, 0), "title": "版本范围讨论"], ["a": at(14, 0), "b": at(14, 40), "title": "跨组方案评审"], ["a": at(16, 0), "b": at(16, 30), "title": "周会"]],
                "gaps": [["a": at(17, 42), "b": at(18, 0), "min": 18, "why": "吊坠放回底座充电", "open": false]],
                "funnel": ["recorded_ms": 31_000_000, "speech_ms": 6_840_000, "scenes": 6, "sparks": 5, "insights": 3, "noise_pct": 88],
                "rescue": rescue,
                "server": ["version": "0.18", "engine": "accurate", "model": "claude-sonnet", "retain_days": 30, "asr": "Qwen3-ASR"]]
    }
}
