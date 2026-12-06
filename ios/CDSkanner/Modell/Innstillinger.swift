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
    /// Velges i hovedskjermen og lagres med en gang (se settFormat).
    private(set) var formatvalg: Formatvalg
    /// Bippelyd når en strekkode leses (vibrasjonen kommer uansett).
    var bippelyd: Bool
    /// Plater du legger i samlingen havner også i Discogs-samlingen, når du har token.
    var speilTilDiscogs: Bool
    var geminiNokkel: String
    var mistralNokkel: String
    var discogsToken: String
    /// Nettsiden anmeldelsene sendes til (WordPress med tillegget «Olavesen anmeldelser»).
    var nettside: String
    var nettsideBruker: String
    /// Applikasjonspassord fra WordPress (Profil → Applikasjonspassord), ikke det vanlige passordet.
    var nettsidePassord: String

    private let lager = UserDefaults.standard

    init() {
        // Lokal kopi: egenskapen `lager` kan ikke leses før alle egenskaper er satt.
        let lager = UserDefaults.standard
        leverandor = Leverandor(rawValue: lager.string(forKey: "leverandor") ?? "") ?? .gemini
        geminiModell = lager.string(forKey: "geminiModell") ?? Innstillinger.standardGeminiModell
        mistralModell = lager.string(forKey: "mistralModell") ?? Innstillinger.standardMistralModell
        valuta = lager.string(forKey: "valuta") ?? "EUR"
        formatvalg = Formatvalg(rawValue: lager.string(forKey: "formatvalg") ?? "") ?? .alle
        bippelyd = lager.object(forKey: "bippelyd") as? Bool ?? true
        speilTilDiscogs = lager.object(forKey: "speilTilDiscogs") as? Bool ?? true
        geminiNokkel = Nokkelring.les("gemini")
        mistralNokkel = Nokkelring.les("mistral")
        discogsToken = Nokkelring.les("discogs")
        nettside = lager.string(forKey: "nettside") ?? "https://olavesen.eu"
        nettsideBruker = lager.string(forKey: "nettsideBruker") ?? ""
        nettsidePassord = Nokkelring.les("nettside")
    }

    func settFormat(_ nytt: Formatvalg) {
        formatvalg = nytt
        lager.set(nytt.rawValue, forKey: "formatvalg")
    }

    func lagre() {
        lager.set(leverandor.rawValue, forKey: "leverandor")
        lager.set(geminiModell.trimmingCharacters(in: .whitespaces), forKey: "geminiModell")
        lager.set(mistralModell.trimmingCharacters(in: .whitespaces), forKey: "mistralModell")
        lager.set(valuta, forKey: "valuta")
        lager.set(bippelyd, forKey: "bippelyd")
        lager.set(speilTilDiscogs, forKey: "speilTilDiscogs")
        Nokkelring.skriv(geminiNokkel, konto: "gemini")
        Nokkelring.skriv(mistralNokkel, konto: "mistral")
        Nokkelring.skriv(discogsToken, konto: "discogs")
        Nokkelring.skriv(nettsidePassord, konto: "nettside")
        lager.set(nettside, forKey: "nettside")
        lager.set(nettsideBruker, forKey: "nettsideBruker")
    }

    var harBildeNokkel: Bool {
        switch leverandor {
        case .gemini: return !geminiNokkel.isEmpty
        case .mistral: return !mistralNokkel.isEmpty
        }
    }

    var harDiscogs: Bool { !discogsToken.isEmpty }
    var harNettside: Bool { !nettside.isEmpty && !nettsideBruker.isEmpty && !nettsidePassord.isEmpty }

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
