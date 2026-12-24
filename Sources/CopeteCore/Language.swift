import Foundation

/// The app and the tool speak Spanish on a Mac in Spanish, and English everywhere else.
public enum Language {
    /// `COPETE_LANG=en` or `es` forces a language, for tests and screenshots.
    private static let forced = ProcessInfo.processInfo.environment["COPETE_LANG"]

    /// The language chosen only for Copete in System Settings, which the tool follows too. Without one,
    /// this gives the languages of the Mac. In the app it is nil, because its own domain needs no suite.
    private static let chosen = UserDefaults(suiteName: Shared.bundleID)?.stringArray(forKey: "AppleLanguages")

    public static let isSpanish = isSpanish(forced.map { [$0] } ?? chosen ?? Locale.preferredLanguages)

    /// The first language that Copete has decides, as in any other app.
    static func isSpanish(_ languages: [String]) -> Bool {
        languages.first { $0.hasPrefix("en") || $0.hasPrefix("es") }?.hasPrefix("es") ?? false
    }

    /// For dates and numbers.
    public static let locale = forced.map(Locale.init(identifier:)) ?? .current
}

/// Both texts are kept together, so that none can be left without translation.
public func tr(_ english: String, _ spanish: String) -> String {
    Language.isSpanish ? spanish : english
}
