import Testing
@testable import CopeteCore

@Suite struct LanguageTests {
    @Test(arguments: [
        (["es-ES", "en"], true), (["es-419"], true), (["en-GB", "es-ES"], false),
        (["ca-ES", "es-ES", "en"], true), (["fr-FR"], false), ([], false),
    ])
    func firstSupportedLanguageDecides(languages: [String], spanish: Bool) {
        #expect(Language.isSpanish(languages) == spanish)
    }
}
