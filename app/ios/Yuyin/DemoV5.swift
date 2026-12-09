import Foundation

/// 演示模式下 v5 接口的回答（不连家里）：曲线用演示那一天的心率现算，洞察 / 灵感 / 观测台是编好的（人名、事情都是编的，照原型 design/v5-*）。
/// 录屏、截图用；真数据时一行都不走。
enum DemoV5 {
    static var on = Config.demo

    /// 演示里的自由文字各有一份英文（界面是英文时用）。标签、主题、时段这些固定名称照旧写中文，显示时由 `displayName` 翻译。
    private static func t(_ zh: String, _ en: String) -> String { L10n.zh ? zh : en }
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
        case ("GET", "/v1/marks"): o = ["date": dayKey(), "marks": [["t": at(10, 18), "scene": t("科技园工位", "Desk at the office"), "a": at(9, 30), "doing": t("一个人梳理设计稿", "Working through the design alone")]]]
        case ("GET", "/v1/prefs/focus"): o = focus
        case ("PUT", "/v1/prefs/focus"): o = focus.merging(json) { $1 }
        case ("POST", "/v1/ask"):
            o = ["q": json["q"] ?? "", "answer": t("你这几天反复在说同一件事：主界面要安静，想查证据时再一键透视 [1]。午饭时林峰也补了一句：要能看到 AI 过滤掉了什么 [2]。", "You keep coming back to one idea these days: the main screen stays quiet, and one tap shows the evidence when you want it [1]. At lunch Finn added: you should be able to see what the AI filtered out [2]."),
                 "quotes": [["n": 1, "id": 1, "t": at(10, 18), "when": t("今天 10:18", "Today 10:18"), "who": t("我", "Me"), "text": t("主界面不用放一堆开关，做一个像透视镜一样的切换。", "The main screen doesn't need a pile of switches. Make one toggle that works like an X-ray.")],
                            ["n": 2, "id": 2, "t": at(12, 41), "when": t("今天 12:41", "Today 12:41"), "who": t("别人", "Other"), "text": t("要能看到 AI 过滤掉了什么，不然老担心好点子被扔。", "I need to see what the AI filtered out, or I'll keep worrying it threw away a good idea.")]],
                 "spark": t("主界面安静，证据按需透视", "Quiet main screen, evidence on demand")]
        case ("POST", "/v1/sparks/synthesize"):
            o = ["title": t("安静的界面，透明的 AI", "A quiet interface, a transparent AI"), "text": t("这几条想法连起来是一个原则：平时只给结论，证据和被过滤的东西随时能翻。\n· 首页只放判断，X-Ray 一键看依据（12-08）\n· 灵感 48 小时自动清，收藏才留（12-08）\n· 打捞池让人不怕 AI 漏掉好点子（12-07）", "These ideas add up to one principle: show conclusions by default, and keep the evidence and everything filtered out one tap away.\n· Home shows only the verdict; X-Ray shows the basis in one tap (Dec 8)\n· Sparks clear after 48 hours unless saved (Dec 8)\n· A rescue pool, so you never fear the AI dropped a good idea (Dec 7)"), "n": 2]
        case ("POST", _): o = ["ok": true]
        default: o = nil
        }
        return o.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    // MARK: 演示那一天的「今日」：家里 /v1/day 会给的场景叙事和一句话（和 demo-day 里的对话对得上；人名、事情都是编的）

    static var dayAI: DayAI {
        DayAI(headline: t("上午很稳，下午的排期评审是今天的压力峰值，傍晚散步时你自己复盘了。", "A steady morning. The afternoon schedule review was today's stress peak, and you worked through it on the evening walk."),
              highlights: [t("上传重试做完了，两小时没丢", "Upload retry is done: two hours, nothing lost"), t("评审定了：砍掉导出，其他不动", "Review outcome: export is cut, the rest stays"), t("周六十点去攀岩", "Climbing on Saturday at ten")],
              tip: t("明天开口反驳前，先停两秒。", "Tomorrow, pause two seconds before you push back."))
    }

    /// base：那一天零点的毫秒数。
    static func scenes(day base: Double) -> [SceneData] {
        func at(_ h: Int, _ m: Int) -> Int { Int(base) + (h * 60 + m) * 60_000 }
        func sc(_ a: Int, _ b: Int, _ scene: String, place: String? = nil, mode: String? = nil, doing: String, gist: String,
                quote: (String, String)? = nil, good: String? = nil, improve: String? = nil, stress: Int, sparks: Int = 0) -> [String: Any] {
            var v5: [String: Any] = ["stress": stress, "sparks": sparks]
            if let q = quote { v5["quote"] = ["who": q.0, "text": q.1] }
            if let good { v5["good"] = good }
            if let improve { v5["improve"] = improve }
            var o: [String: Any] = ["a": a, "b": b, "scene": scene, "source": "guess", "trust": "full", "judge": ["doing": doing], "summ": ["title": doing, "gist": gist],
                                    "cov": ["audio": 0.94, "hr": 0.98, "phone": 1.0], "v5": v5]
            if let place { o["place"] = place }
            if let mode { o["mode"] = mode }
            return o
        }
        let home = t("青枫苑", "Maple Court"), office = t("星桥大厦", "Starbridge Tower")
        let list: [[String: Any]] = [
            sc(at(7, 20), at(8, 22), "在家", place: home, doing: t("出门前商量晚饭", "Planning dinner before heading out"),
               gist: t("降温了，提醒带外套。晚上定了番茄牛腩；咖啡豆周末买。", "It turned colder, so a reminder to take a jacket. Dinner is tomato beef stew; coffee beans go on the weekend list."),
               quote: ("me", t("那就番茄牛腩，再炒个青菜。", "Tomato beef stew then, and some stir-fried greens.")), stress: 12),
            sc(at(8, 22), at(8, 46), "路上", mode: "walking", doing: t("走路上班，路上通了个电话", "Walking to work, one call on the way"),
               gist: t("给老陈打电话，提前说了评审材料第三页的排期有风险。", "Called Dan ahead of the review to flag the schedule on page three as risky."), stress: 30),
            sc(at(8, 46), at(12, 6), "办公室", place: office, doing: t("周进度同步，然后一个人梳理设计稿", "Weekly progress sync, then design work alone"),
               gist: t("上传重试做完了，测了两小时没丢。耗电偏快：先调采样间隔，周三看数据。之后一个人安静地过设计稿。", "Upload retry is done, two hours with nothing lost. Battery drains fast: adjust the sampling interval first and check the data on Wednesday. Then quiet solo work on the design."),
               quote: ("other", t("做完了，断网再连上会自动补传，昨天测了两小时没丢。", "Done. It re-sends by itself once the network is back. I tested for two hours yesterday and lost nothing.")),
               good: t("先问进度再定下一步，会开得短。", "You asked for status first and then set next steps, so the meeting stayed short."), stress: 18, sparks: 2),
            sc(at(12, 6), at(13, 0), "吃饭", place: t("禾里小馆", "Hari's Diner"), doing: t("和同事午饭", "Lunch with a colleague"),
               gist: t("聊了搬家看房和周六去攀岩，很放松。", "Talked about apartment hunting and climbing on Saturday. Relaxed."),
               quote: ("me", t("来啊，我都两个月没动了。", "I'm in. I haven't moved in two months.")), stress: 15, sparks: 2),
            sc(at(13, 0), at(14, 2), "办公室", place: office, doing: t("午后回到工位", "Back at the desk after lunch"),
               gist: t("没有对话，心率平稳。", "No conversation. Heart rate steady."), stress: 10),
            sc(at(14, 2), at(14, 38), "开会", place: office, doing: t("跨组排期评审，吵起来了", "Cross-team schedule review. It got heated."),
               gist: t("你反对压缩测试时间，提了上次上线第二天回滚的事。结论：砍掉导出，其他不动。心率到 104。", "You pushed back on cutting test time and brought up the rollback after the last launch. Outcome: export is cut, the rest stays. Heart rate reached 104."),
               quote: ("me", t("要么砍功能，要么往后挪一周，二选一。", "Either cut features or push it back a week. Pick one.")),
               good: t("给了两个明确的选项，会开出了结论。", "You offered two clear options, so the meeting reached a decision."),
               improve: t("语气急了，连着打断两次。下次先停两秒。", "Your tone got sharp and you interrupted twice in a row. Next time, pause two seconds first."), stress: 71),
            sc(at(14, 38), at(18, 28), "办公室", place: office, doing: t("改排期，约好周六攀岩", "Revising the schedule; Saturday climbing arranged"),
               gist: t("把改完的排期发了出去。四点多和大刘通电话，定了周六十点岩馆门口见。", "Sent out the revised schedule. A call with Leo after four settled Saturday: ten o'clock at the climbing gym."),
               quote: ("other", t("十点岩馆门口见，我带粉袋。", "Ten at the gym entrance. I'll bring the chalk bag.")), stress: 20),
            sc(at(18, 28), at(19, 58), "路上", place: t("湖边步道", "Lakeside Trail"), mode: "walking", doing: t("沿湖散步，复盘下午的会", "A walk by the lake, thinking over the afternoon"),
               gist: t("边走边聊下午的评审：知道自己语气急了，决定下次先私下沟通。", "Talked through the review while walking: you know you were sharp, and decided to raise things in private first next time."),
               quote: ("me", t("嗯，你说得对，下次我先私下聊。", "Yeah, you're right. Next time I'll talk to them in private first.")),
               good: t("当天就复盘，还定了下次怎么做。", "You reviewed it the same day and decided what to do differently."), stress: 22, sparks: 1),
            sc(at(19, 58), at(22, 10), "在家", place: home, doing: t("晚上在家", "Evening at home"),
               gist: t("走了一万多步，腿有点酸。找到了周六攀岩的鞋。", "Over ten thousand steps, legs a bit sore. Found the climbing shoes for Saturday."), stress: 8),
        ]
        guard let d = try? JSONSerialization.data(withJSONObject: list) else { return [] }
        return (try? JSONDecoder().decode([SceneData].self, from: d)) ?? []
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
            ["kind": "focus", "a": at(9, 30), "b": at(11, 0), "t": at(10, 15), "label": t("一个人梳理设计稿 · 低压平稳", "Design work alone · calm and steady"), "stress": 8, "metric": t("心率 66 · ✦ 2 想法", "HR 66 · ✦ 2 ideas")],
            ["kind": "social", "a": at(12, 18), "b": at(12, 47), "t": at(12, 32), "label": t("和林峰午饭 · 放松发散", "Lunch with Finn · relaxed, wide-ranging"), "stress": 22, "metric": t("心率 74 · ✦ 2 想法", "HR 74 · ✦ 2 ideas")],
            ["kind": "peak", "a": at(14, 2), "b": at(14, 38), "t": at(14, 20), "label": t("跨组方案评审 · 压力峰值", "Cross-team review · stress peak"), "stress": 71, "metric": t("心率 98 · 1 处可改进", "HR 98 · 1 thing to improve")],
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
        ["id": 1, "tag": "规律", "span": t("近 14 天跨天发现", "Across the last 14 days"), "short": t("下午评审易高压抢话，上午独自口述最清晰", "Afternoon reviews run hot; solo mornings are your clearest"),
         "title": t("上午独自口述时条理最清晰，下午跨组大讨论最易触发高压与抢话", "You think most clearly talking to yourself in the morning; big cross-team afternoons are where stress and interrupting spike"), "sub": t("近 7 天 3 次心率冲高都在 15:00 后的评审会", "All 3 heart-rate spikes this week came in reviews after 3 pm"),
         "evidence": [t("12-08 14:05 跨组方案评审 · 心率到 98（平时 64），连续打断 2 次", "Dec 8 14:05 Cross-team review · HR hit 98 (usual 64), interrupted twice in a row"), t("12-06 15:40 排期对齐会 · 心率最高 94", "Dec 6 15:40 Schedule sync · HR peaked at 94"), t("对比 · 12-08 09:30 工位独自梳理 · 心率稳在 66", "Compare · Dec 8 09:30 Working alone at your desk · HR steady at 66")],
         "tip": t("下次 15:00 后开评审会前，给自己留一句提醒：听到质疑先停 2 秒再回应。", "Before the next review after 3 pm, leave yourself one reminder: when challenged, pause 2 seconds before you answer."), "can_done": false],
        ["id": 2, "tag": "汇聚", "span": t("近 5 天 3 次提及", "Mentioned 3 times in 5 days"), "short": t("反复打磨同一原则：透视开关解耦极简与透明", "One principle keeps returning: an X-ray toggle keeps it minimal yet transparent"),
         "title": t("你在反复打磨同一个设计原则：用「透视开关」解耦极简与可观测", "You keep refining one design principle: an “X-ray toggle” that separates a minimal screen from full observability"), "sub": t("串起 12-05 散步独白、今天工位独白和午饭聊天", "Links your Dec 5 walk, today's desk monologue and the lunch chat"),
         "evidence": [t("12-05 21:40 散步独白：「只给纠错的复盘会让人逃避」", "Dec 5 21:40 Walking monologue: “A review that only lists mistakes makes people avoid it”"), t("12-08 10:18 工位独白：「做一个像透视镜一样的切换」", "Dec 8 10:18 Desk monologue: “Make one toggle that works like an X-ray”"), t("12-08 12:41 和林峰午饭：「要能看到 AI 过滤掉了什么」", "Dec 8 12:41 Lunch with Finn: “I need to see what the AI filtered out”")],
         "tip": t("这三条已经是一篇完整的方法论短文，可以收藏后一键汇总成草稿。", "These three already make a complete short essay. Save them and turn them into a draft in one tap."), "can_done": false],
        ["id": 3, "tag": "跟进", "span": t("还剩 2 天", "2 days left"), "short": t("周四前审完周舟的新接口文档", "Review Zoe's new API doc by Thursday"),
         "title": t("答应周四前审完周舟的新接口文档，还剩 2 天", "You promised to review Zoe's new API doc by Thursday. 2 days left"), "sub": t("来自昨天上午的版本范围讨论 · 勾掉后自动消失", "From yesterday morning's scope discussion · disappears once you tick it off"),
         "evidence": [t("12-07 10:32 周舟：「周四前把新接口文档发群里，你帮我看一眼字段命名？」", "Dec 7 10:32 Zoe: “I'll post the new API doc to the group by Thursday. Can you check the field names?”"), t("12-07 10:33 你：「行，周四下午我审完直接批注给你。」", "Dec 7 10:33 You: “Sure, I'll review it Thursday afternoon and send you comments.”")],
         "tip": t("排进周四上午的专注窗口，15 分钟就能审完。", "Put it in Thursday morning's focus window. It takes 15 minutes."), "can_done": true],
    ]

    static let sparks: [[String: Any]] = [
        ["id": 11, "created_ms": nowMs() - 6 * 3_600_000, "t_ms": at(10, 18), "dur_ms": 11000, "who": "me", "source": "solo", "place": t("科技园工位", "Desk at the office"), "topic": "余音产品",
         "title": t("用「X-Ray 透视开关」拆开极简和全量可观测", "An “X-Ray toggle” to separate minimal from fully observable"), "quote": t("主界面不用放一堆开关，做一个像透视镜一样的切换，想查证据一键透视。", "The main screen doesn't need a pile of switches. Make one toggle that works like an X-ray: one tap when you want the evidence."), "conf": 0.94, "status": "recent", "saved": true, "origin": "auto", "when": t("今天 10:18", "Today 10:18")],
        ["id": 12, "created_ms": nowMs() - 8 * 3_600_000, "t_ms": at(12, 32), "dur_ms": 14000, "who": "me", "source": "chat", "place": t("咖啡馆", "Café"), "topic": "余音产品",
         "title": t("未收藏的灵感 48 小时自动清理，收藏才进长期库", "Unsaved sparks clear after 48 hours; only saved ones go to the library"), "quote": t("如果 AI 每天丢进 20 条灵感又全留着，一周就成垃圾山了；留 2 天让人随手淘金刚好。", "If the AI drops in 20 sparks a day and keeps them all, it's a landfill within a week. Two days is just right for picking out the gold."), "conf": 0.92, "status": "recent", "saved": false, "origin": "auto", "left_h": 40.0, "when": t("今天 12:32", "Today 12:32")],
        ["id": 13, "created_ms": nowMs() - 2 * 3_600_000, "t_ms": at(18, 58), "dur_ms": 9000, "who": "me", "source": "solo", "place": t("沿江散步", "Riverside walk"), "topic": "内容选题",
         "title": t("视频钩子：左右对比「满屏仪表盘」和「只讲结论的 AI」", "Video hook: side by side, a “wall of dashboards” and an “AI that only gives conclusions”"), "quote": t("下期视频直接左右放两套界面，观众 3 秒就懂为什么 AI 软件越用越累。", "Next video, just put the two interfaces side by side. In 3 seconds people get why AI apps wear you out."), "conf": 0.95, "status": "recent", "saved": false, "origin": "auto", "left_h": 46.0, "when": t("今天 18:58", "Today 18:58")],
        ["id": 14, "created_ms": nowMs() - 40 * 3_600_000, "t_ms": at(18, 45) - 86_400_000, "dur_ms": 12000, "who": "me", "source": "chat", "place": t("书房", "Study"), "topic": "余音产品",
         "title": t("给 AI 过滤层加一个隐藏的打捞池", "Give the AI filter a hidden rescue pool"), "quote": t("平时不要给我看被滤掉的废话，但我要知道它有个池子随时能翻。", "Don't show me the filtered-out noise day to day, but I want to know there's a pool I can dig through any time."), "conf": 0.88, "status": "recent", "saved": false, "origin": "auto", "left_h": 8.0, "when": t("昨天 18:45", "Yesterday 18:45")],
    ]

    static let rescue: [[String: Any]] = [
        ["id": 21, "created_ms": nowMs() - 5 * 3_600_000, "t_ms": at(14, 22), "who": "me", "source": "solo", "topic": "余音产品", "title": t("充电底座加个磁吸指示灯", "A magnetic status light on the charging dock"),
         "quote": t("其实可以在吊坠充电底座上加个磁吸指示灯，一放上去就知道今天同步完了。", "Actually, the charging dock could have a little magnetic light, so the moment you drop the pendant on it you know today's sync is done."), "conf": 0.58, "status": "filtered", "saved": false, "origin": "auto", "left_h": 43.0, "when": t("今天 14:22", "Today 14:22")],
        ["id": 22, "created_ms": nowMs() - 9 * 3_600_000, "t_ms": at(11, 8), "who": "me", "source": "solo", "topic": "内容选题", "title": t("视频别先讲参数，直接放一天", "Skip the specs in the video; show a whole day"),
         "quote": t("下次拍视频别先讲技术参数，直接放我带着它走一天、最后生成 3 条洞察的画面。", "Next time don't open with technical specs. Just show me wearing it for a day and the 3 insights it ends with."), "conf": 0.52, "status": "filtered", "saved": false, "origin": "auto", "left_h": 39.0, "when": t("今天 11:08", "Today 11:08")],
        ["id": 23, "created_ms": nowMs() - 22 * 3_600_000, "t_ms": at(21, 46) - 86_400_000, "who": "other", "source": "chat", "topic": "生活思考", "title": t("慢就是快", "Slow is fast"),
         "quote": t("慢就是快，把信息入口收窄比做十个功能都重要。", "Slow is fast. Narrowing where information comes in matters more than building ten features."), "conf": 0.47, "status": "filtered", "saved": false, "origin": "auto", "left_h": 26.0, "when": t("昨天 21:46", "Yesterday 21:46")],
    ]

    static let focus: [String: Any] = [
        "topics": [["label": "余音产品", "on": true], ["label": "内容选题", "on": true], ["label": "生活思考", "on": true], ["label": "健康与体态", "on": false], ["label": "独立开发", "on": false]],
        "insight_cap": 3, "spark_ttl_h": 48, "filter_media": true, "today_focus_only": false, "default_xray": false]

    private static func observability() -> [String: Any] {
        let a = at(7, 20), e = min(nowMs(), at(19, 42))
        return ["date": dayKey(), "from": a, "to": e,
                "coverage": ["pend": 94, "watch": 98, "phone": 100, "cal": 3],
                "lanes": ["pend": [[a, at(17, 42)], [at(18, 0), e]], "watch": [[a, e]], "phone": [[a, e]], "wake": a, "end": e],
                "cal": [["a": at(10, 30), "b": at(11, 0), "title": t("版本范围讨论", "Scope discussion")], ["a": at(14, 0), "b": at(14, 40), "title": t("跨组方案评审", "Cross-team review")], ["a": at(16, 0), "b": at(16, 30), "title": t("周会", "Weekly sync")]],
                "gaps": [["a": at(17, 42), "b": at(18, 0), "min": 18, "why": t("吊坠放回底座充电", "Pendant back on its dock to charge"), "open": false]],
                "funnel": ["recorded_ms": 31_000_000, "speech_ms": 6_840_000, "scenes": 6, "sparks": 5, "insights": 3, "noise_pct": 88],
                "rescue": rescue,
                "server": ["version": "0.18", "engine": "accurate", "model": "claude-sonnet", "retain_days": 30, "asr": "Qwen3-ASR"]]
    }
}
