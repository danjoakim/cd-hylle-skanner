import Foundation

/// Terningkast fra én norsk anmelder.
struct Kritikerkarakter: Codable, Hashable, Identifiable {
    var medium: String
    var terning: Int
    var lenke: URL
    var aar: String?

    var id: String { lenke.absoluteString }
}

/// Finner norske terningkast for et album med Gemini og Google-søk.
///
/// Modellen må oppgi lenke til anmeldelsen, og lenken må ligge på et nettsted som faktisk
/// dukket opp i søket (groundingMetadata). Det luker bort karakterer modellen har funnet på.
enum Anmelderklient {
    static func finn(artist: String, album: String, aar: String?, nokkel: String, modell: String) async throws -> [Kritikerkarakter] {
        let navn = modell.trimmingCharacters(in: .whitespaces)
        guard !navn.isEmpty,
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(navn):generateContent")
        else { throw AnalyseFeil.ugyldigModellnavn(modell) }

        let utgitt = aar.map { " (utgitt \($0))" } ?? ""
        let instruks = """
        Søk etter anmeldelser av albumet «\(album)» av \(artist)\(utgitt) i norske medier: aviser, NRK, \
        radio, magasiner og norske musikknettsteder.

        Ta bare med anmeldelser der terningkastet (1–6) står i kilden du fant i søket. Ikke gjett, \
        og ikke ta med karakterer fra utenlandske medier, andre album, singler eller konserter. \
        Nyutgivelser og jubileumsutgaver av samme album er greit.

        Svar bare med JSON, uten annen tekst:
        {"anmeldelser":[{"medium":"NRK P3","terningkast":5,"url":"https://…","aar":"2011"}]}
        Bruk adressen til selve anmeldelsen. Gi en tom liste hvis du ikke finner noen.
        """

        let melding: [String: Any] = ["role": "user", "parts": [["text": instruks]]]
        let verktoy: [[String: Any]] = [["google_search": [String: Any]()]]
        let kropp: [String: Any] = [
            "contents": [melding],
            "tools": verktoy,
            "generationConfig": ["temperature": 0.0],
        ]

        let data = try await HTTP.postJSON(url, kropp: kropp, headere: ["x-goog-api-key": nokkel],
                                         tidsgrense: 60)
        let svar = try JSONDecoder().decode(Soksvar.self, from: data)
        guard let kandidat = svar.candidates?.first else { return [] }

        let tekst = (kandidat.content?.parts ?? []).filter { $0.thought != true }.compactMap(\.text).joined()
        let nettsteder = Set((kandidat.groundingMetadata?.groundingChunks ?? []).compactMap { $0.web?.title?.lowercased() })
        guard !nettsteder.isEmpty,
              let start = tekst.firstIndex(of: "{"), let slutt = tekst.lastIndex(of: "}"), start < slutt,
              let funnet = try? JSONDecoder().decode(Funnet.self, from: Data(tekst[start...slutt].utf8))
        else { return [] }

        var resultat: [Kritikerkarakter] = []
        for anmeldelse in funnet.anmeldelser ?? [] {
            guard let terning = anmeldelse.terningkast, (1...6).contains(terning),
                  let medium = anmeldelse.medium?.trimmingCharacters(in: .whitespaces), !medium.isEmpty,
                  let lenke = anmeldelse.url.flatMap(URL.init(string:)),
                  let vert = lenke.host?.lowercased(),
                  fantesISoket(vert, nettsteder),
                  !resultat.contains(where: { $0.lenke == lenke })
            else { continue }
            resultat.append(Kritikerkarakter(medium: medium, terning: terning, lenke: lenke, aar: anmeldelse.aar))
        }
        return resultat
    }

    /// Søketreffene oppgir nettstedet som tittel, for eksempel «nrk.no».
    private static func fantesISoket(_ vert: String, _ nettsteder: Set<String>) -> Bool {
        let rent = vert.hasPrefix("www.") ? String(vert.dropFirst(4)) : vert
        return nettsteder.contains { sted in
            let s = sted.hasPrefix("www.") ? String(sted.dropFirst(4)) : sted
            return rent == s || rent.hasSuffix("." + s) || s.hasSuffix("." + rent)
        }
    }

    private struct Funnet: Decodable {
        struct Anmeldelse: Decodable {
            let medium: String?
            let terningkast: Int?
            let url: String?
            let aar: String?

            enum CodingKeys: String, CodingKey { case medium, terningkast, url, aar }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                medium = try? c.decode(String.self, forKey: .medium)
                url = try? c.decode(String.self, forKey: .url)
                terningkast = (try? c.decode(Int.self, forKey: .terningkast))
                    ?? (try? c.decode(String.self, forKey: .terningkast)).flatMap { Int($0) }
                aar = (try? c.decode(String.self, forKey: .aar)) ?? (try? c.decode(Int.self, forKey: .aar)).map(String.init)
            }
        }
        let anmeldelser: [Anmeldelse]?
    }

    private struct Soksvar: Decodable {
        struct Kandidat: Decodable {
            struct Innhold: Decodable {
                struct Del: Decodable {
                    let text: String?
                    let thought: Bool?
                }
                let parts: [Del]?
            }
            struct Forankring: Decodable {
                struct Bit: Decodable {
                    struct Nett: Decodable {
                        let uri: String?
                        let title: String?
                    }
                    let web: Nett?
                }
                let groundingChunks: [Bit]?
            }
            let content: Innhold?
            let groundingMetadata: Forankring?
        }
        let candidates: [Kandidat]?
    }
}
