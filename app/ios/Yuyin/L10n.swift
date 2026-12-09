import Foundation
import UIKit
import UserNotifications

/// 界面语言：中文（zh-Hans）是源语言，手机设成英文时显示英文。界面上的字在 Localizable.xcstrings，
/// 家里传来的固定中文名（场景、移动方式、睡眠阶段、锻炼…）的译名在 Canonical.xcstrings。
enum L10n {
    /// App 实际在用的界面语言（zh-Hans / en）
    static let lang: String = Bundle.main.preferredLocalizations.first ?? "zh-Hans"
    static var zh: Bool { lang.hasPrefix("zh") }
    /// 日期、星期跟着界面语言走（不跟系统地区：界面是英文时不会出现「星期二」）
    static let locale: Locale = {
        if zh { return Locale(identifier: "zh_CN") }
        return Locale.current.language.languageCode?.identifier == "en" ? Locale.current : Locale(identifier: "en_US")
    }()

    /// 日期：中文照原来的写法（比如 "M 月 d 日 EEE"），别的语言按模板本地化（"MMMdEEE" → "Tue, Dec 8"）。
    static func date(_ d: Date, zh zhFormat: String, en template: String) -> String {
        let f = DateFormatter()
        f.locale = locale
        if zh { f.dateFormat = zhFormat } else { f.setLocalizedDateFormatFromTemplate(template) }
        return f.string(from: d)
    }
}

/// 设置 → 语言：跟随系统 / 简体中文 / English。存在 App 自己的 `AppleLanguages` 里（和 iPhone 设置里给单个 App 选语言是同一个地方），
/// 所以要重新打开 App 才生效：界面文字在启动时就按语言定好了。
enum AppLanguage {
    static let options = ["system", "zh-Hans", "en"]
    /// 现在选的是哪个。只看 App 自己存的，不看系统的语言表。
    static var choice: String {
        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] as? [String]
        guard let first = own?.first else { return "system" }
        return first.hasPrefix("zh") ? "zh-Hans" : first.hasPrefix("en") ? "en" : "system"
    }
    static func name(_ c: String) -> String { c == "zh-Hans" ? "简体中文" : c == "en" ? "English" : String(localized: "跟随系统") }
    static func set(_ c: String) {
        if c == "system" { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([c], forKey: "AppleLanguages") }
        UserDefaults.standard.synchronize()
    }
    /// 关掉 App，让下次打开用新语言。先发一条 1.5 秒后的通知（开了通知的话，点它就重新打开），再退到主屏幕、退出。
    static func closeToApply() {
        let c = UNMutableNotificationContent()
        let to = choice
        c.body = to == "en" ? "Language changed. Tap here to reopen Yuyin." : to == "zh-Hans" ? "语言换好了，点这里重新打开余音。" : String(localized: "语言换好了，点这里重新打开余音。")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "lang-restart", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1.5, repeats: false)))
        UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { exit(0) }
    }
}

/// 家里传来的固定中文名（「在家」「路上 · 驾乘」「深睡」「走路」…）只在显示时翻译；逻辑里照旧比中文原文。
/// 认不出的（你自己起的地名、AI 写的标题）原样返回。
func displayName(_ canonical: String) -> String {
    if L10n.zh || canonical.isEmpty { return canonical }
    if canonical.contains(" · ") { return canonical.components(separatedBy: " · ").map(displayName).joined(separator: " · ") }
    let t = canonical.trimmingCharacters(in: .whitespaces)
    return Bundle.main.localizedString(forKey: t, value: canonical, table: "Canonical")
}
func displayName(_ canonical: String?) -> String? { canonical.map { displayName($0) } }
