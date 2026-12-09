import Foundation

/// 吊坠电量怎么显示（0.12.2，用户 12-01：「不要充着电时电量显示有问题」）。
/// 固件每 15 秒按电池电压查表给一个百分比：平时会上下差 1–3；充电时电压被充电器抬高，读数虚高很多
/// （12-01 实测 12 分钟从 3% 读到 25%，其实只充进去约 8%）；开机第一下也常常不准（读到 100，15 秒后变 0）。
/// 这里：平时取最近几下的中位数，没在充电时不往上涨；读数几分钟里往上涨 = 在充电，改用「插上前的电量 + 按 100mA 充进去的」估一个数；
/// 一分钟里在 50 和 99 之间来回跳 = 电池没接上（12-01 那次是充电时开关关着）。
struct BatteryGauge: Codable {
    struct P: Codable { let t: Double; let v: Int }
    private(set) var pts: [P] = []                 // 最近 40 分钟的原始读数
    private(set) var shown: Int?                   // 平时显示的电量
    private(set) var charging = false
    private(set) var chargeStart: Double?          // 估计的插上时间
    private(set) var chargeBase: Int?              // 插上前的电量
    private(set) var fullSince: Double?            // 充电时读数到 100 的时刻
    private(set) var reachedFull = false           // 这次充电读数到过 100（之后掉到 97 以下 = 拔掉了）
    private(set) var unplugAt: Double?             // 刚拔掉的时刻：之后一小时读数偏高（电池表面电压还没退），不当成「在别处充过电」
    var owner: String?                             // 0.13：这份记录是哪个吊坠的（系统蓝牙标识）。换了吊坠就从头算，不然会把上一个的「充电中」带过来

    static let ratePerHour = 40.0                  // 100mA 充 250mAh：每小时约 40%
    private static let key = "batteryGauge"
    var testNow: Double? = nil                     // 测试用：假装现在是几点
    private var now: Double { testNow ?? Date().timeIntervalSince1970 }

    static func load() -> BatteryGauge {
        guard let d = UserDefaults.standard.data(forKey: key), let g = try? JSONDecoder().decode(BatteryGauge.self, from: d) else { return BatteryGauge() }
        return g
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) } }

    /// 偶数个取偏小的那个：开机第一下读到 100、下一下读到 0 时取 0（12-01 实测，开机第一下常常是错的）
    private static func median(_ a: [Int]) -> Int? { a.isEmpty ? nil : a.sorted()[(a.count - 1) / 2] }

    /// 截图、调试用：已经在充电了（-chargefrom 0 -chargeat 秒时间戳）
    mutating func seedCharging(base: Int, at: Double) { charging = true; chargeBase = base; chargeStart = at; fullSince = nil; reachedFull = false; shown = base }
    /// 调试：刚拔掉，现在是 v（-batteryshown 48）
    mutating func seedUnplugged(_ v: Int, at: Double) { charging = false; chargeStart = nil; fullSince = nil; reachedFull = false; shown = v; unplugAt = at }

    mutating func add(_ v: Int, at t0: Double? = nil) {
        let t = t0 ?? Date().timeIntervalSince1970
        if let last = pts.last, t - last.t > 600 { pts = []; fullSince = nil }   // 隔了 10 分钟以上（没连着）：读数重新攒；在不在充电接着算，靠下面的规则判断拔没拔
        let fresh = pts.isEmpty
        pts.append(P(t: t, v: v))
        pts.removeAll { t - $0.t > 2400 }
        let recent = pts.filter { t - $0.t <= 75 }.map(\.v)               // 最近约 5 下
        guard let med = Self.median(recent) else { return }

        if !charging {
            // 读数在涨：最近 2 分钟的中位数比之前 2–15 分钟的最低点高 4 以上；
            // 或者一下跳高：最近两下都比之前 30 秒–10 分钟的中位数高 6 以上（插上那一下电压会马上抬高，12-01 实测 53 → 63）
            let before = pts.filter { (120...900).contains(t - $0.t) }.map(\.v)
            let prior = Self.median(pts.filter { (30...600).contains(t - $0.t) }.map(\.v))
            let two = pts.suffix(2).map(\.v)
            let jumped = prior.map { p in two.count == 2 && two.allSatisfy { $0 >= p + 6 } } ?? false
            if !bouncing, let lo = jumped ? prior : before.min(), let now2 = jumped ? two.min() : Self.median(pts.filter { t - $0.t <= 120 }.map(\.v)), now2 - lo >= 4 {
                charging = true
                // 插上的时刻：最低点最后一次出现之后、第一个比它高的读数（不能往前找到别的高读数）
                let lastLo = pts.lastIndex { $0.t > t - 900 && $0.v == lo } ?? 0
                let firstUp = pts[lastLo...].first { $0.v > lo + 1 }
                chargeStart = (firstUp?.t ?? t) - 15
                chargeBase = min(shown ?? lo, lo)
                fullSince = nil; reachedFull = false; unplugAt = nil
                return
            }
            let settled = unplugAt.map { t - $0 > 3600 } ?? true
            if shown == nil || (fresh && settled) { shown = med }
            else if let s = shown {                                             // 没在充电：只往下走
                let two = pts.suffix(2).map(\.v)                                   // 连着两下都高出 5 以上：算是在别处充过电了（刚拔掉的一小时里不算）
                shown = settled && two.count == 2 && two.allSatisfy({ $0 > s + 5 }) ? two.min() : min(s, med)
            }
        } else {
            if v >= 100 { fullSince = fullSince ?? t; reachedFull = true } else if v < 97 { fullSince = nil }
            // 拔掉了：最近一分钟比前 3 分钟的最高点低 4 以上，而且没满
            let top = pts.filter { (60...240).contains(t - $0.t) }.map(\.v).max() ?? med
            // 一直不涨了：25–30 分钟前和现在差不到 2（没满），也算拔掉了（断开期间拔掉的，回来后看不到那一下下降）
            let old = Self.median(pts.filter { (1500...1800).contains(t - $0.t) }.map(\.v))
            let stale = old.map { med - $0 < 2 } ?? false
            if (top - med >= 4 && med < 97 && !bouncing) || (reachedFull && med < 97) || (stale && med < 97 && !reachedFull) {
                // 拔掉后：读数（电池表面电压还没退，偏高）和按时间估的（电流、容量不准，可能偏低）各取一半
                shown = reachedFull ? med : estimate.map { ($0 + med + 1) / 2 } ?? med
                unplugAt = t
                charging = false; chargeStart = nil; fullSince = nil; reachedFull = false
            }
        }
    }

    /// 充电中估计的真实电量（插上前的 + 按时间充进去的，不超过读数，没满前最多 99）
    var estimate: Int? {
        guard charging, let s = chargeStart, let b = chargeBase else { return nil }
        let e = b + Int((now - s) / 3600 * Self.ratePerHour)
        let raw = Self.median(pts.suffix(3).map(\.v)) ?? 100
        return max(b, min(e, raw, full ? 100 : 99))
    }
    /// 充满了：估计到 99、而且读数到 100 满 20 分钟（充电器转小电流慢慢补满）
    var full: Bool { charging && (fullSince.map { now - $0 > 1200 } ?? false) && (chargeBase.map { b in b + Int((now - (chargeStart ?? 0)) / 3600 * Self.ratePerHour) >= 95 } ?? true) }
    /// 还要多久充满（分钟）：到 95% 按 40%/小时，最后再加 30 分钟慢充
    var minutesToFull: Int? {
        guard charging, !full, let e = estimate else { return nil }
        return max(5, Int(Double(max(0, 95 - e)) / Self.ratePerHour * 60) + 30)
    }
    /// 一分钟里在高低之间来回跳（差 30 以上、来回 2 次以上）：电池没接上
    var bouncing: Bool {
        let r = pts.filter { now - $0.t <= 120 }.map(\.v)
        guard r.count >= 4 else { return false }
        var swings = 0
        for (a, b) in zip(r, r.dropFirst()) where abs(a - b) >= 30 { swings += 1 }
        return swings >= 2
    }
}
