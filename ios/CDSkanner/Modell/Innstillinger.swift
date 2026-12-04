import Foundation
import Observation

enum Leverandor: String, CaseIterable, Identifiable {
    case gemini
    case mistral

    var id: String { rawValue }

    var navn: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .mistral: return "Mistral (EU)"
        }
    }
}

@Observable
final class Innstillinger {
    static let standardGeminiModell = "gemini-3.8-flash"
    static let standardMistralModell = "mistral-medium-latest"
    static let valutaer = ["EUR", "USD", "GBP", "SEK"]

    var leverandor: Leverandor
    var geminiModell: String
    var mistralModell: String
    var valuta: String
    var geminiNokkel: String
    var mistralNokkel: String
    var discogsToken: String

    private let lager = UserDefaults.standard

    init() {
        leverandor = Leverandor(rawValue: lager.string(forKey: "leverandor") ?? "") ?? .gemini
        geminiModell = lager.string(forKey: "geminiModell") ?? Innstillinger.standardGeminiModell
        mistralModell = lager.string(forKey: "mistralModell") ?? Innstillinger.standardMistralModell
        valuta = lager.string(forKey: "valuta") ?? "EUR"
        geminiNokkel = Nokkelring.les("gemini")
        mistralNokkel = Nokkelring.les("mistral")
        discogsToken = Nokkelring.les("discogs")
    }

    func lagre() {
        lager.set(leverandor.rawValue, forKey: "leverandor")
        lager.set(geminiModell.trimmingCharacters(in: .whitespaces), forKey: "geminiModell")
        lager.set(mistralModell.trimmingCharacters(in: .whitespaces), forKey: "mistralModell")
        lager.set(valuta, forKey: "valuta")
        Nokkelring.skriv(geminiNokkel, konto: "gemini")
        Nokkelring.skriv(mistralNokkel, konto: "mistral")
        Nokkelring.skriv(discogsToken, konto: "discogs")
    }

    var harBildeNokkel: Bool {
        switch leverandor {
        case .gemini: return !geminiNokkel.isEmpty
        case .mistral: return !mistralNokkel.isEmpty
        }
    }

    var harDiscogs: Bool { !discogsToken.isEmpty }

    var modellnavn: String {
        switch leverandor {
        case .gemini: return geminiModell
        case .mistral: return mistralModell
        }
    }

    func lagBildeklient() throws -> Bildeklient {
        switch leverandor {
        case .gemini:
            guard !geminiNokkel.isEmpty else { throw AnalyseFeil.manglerNokkel("Gemini") }
            return GeminiKlient(nokkel: geminiNokkel, modell: geminiModell)
        case .mistral:
            guard !mistralNokkel.isEmpty else { throw AnalyseFeil.manglerNokkel("Mistral") }
            return MistralKlient(nokkel: mistralNokkel, modell: mistralModell)
        }
    }
}
