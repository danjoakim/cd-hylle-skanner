import Foundation

enum AnalyseFeil: LocalizedError {
    case manglerNokkel(String)
    case ugyldigModellnavn(String)
    case http(Int, String)
    case tomtSvar
    case ugyldigJSON(String)

    var errorDescription: String? {
        switch self {
        case .manglerNokkel(let tjeneste):
            return "Mangler API-nøkkel for \(tjeneste). Legg den inn under Innstillinger."
        case .ugyldigModellnavn(let navn):
            return "Ugyldig modellnavn: «\(navn)»."
        case .http(let kode, let melding):
            return "Feil fra bildemodellen (HTTP \(kode)): \(melding)"
        case .tomtSvar:
            return "Bildemodellen svarte ikke med noe innhold."
        case .ugyldigJSON(let utdrag):
            return "Klarte ikke å tolke svaret fra bildemodellen: \(utdrag)"
        }
    }
}

/// Felles grensesnitt for bildemodeller som leser platerygger.
protocol Bildeklient {
    func analyser(jpeg: Data, instruks: String) async throws -> ModellSvar
}

/// Instruksen ligger i skanneprompt.txt, slik at appen og tools/sammenlign_modeller.py bruker samme tekst.
enum Skanneprompt {
    static let tekst: String = {
        if let url = Bundle.main.url(forResource: "skanneprompt", withExtension: "txt"),
           let innhold = try? String(contentsOf: url, encoding: .utf8) {
            return innhold
        }
        return """
        Finn alle lesbare plate-rygger i bildet. Svar KUN med JSON: \
        {"rygger_sett": 0, "uleselige": 0, "plater": [{"artist": "", "album": "", "sikkerhet": "høy", "merknad": ""}]}
        """
    }()

    /// Grunninstruksen pluss hva brukeren leter etter.
    static func instruks(for format: Formatvalg) -> String {
        tekst + "\n\n" + format.instrukstillegg
    }
}

enum JSONTolker {
    /// Henter ut JSON-objektet fra modellsvaret, også om det er pakket inn i ```json … ```.
    static func tolk(_ tekst: String) throws -> ModellSvar {
        guard let start = tekst.firstIndex(where: { $0 == "{" || $0 == "[" }),
              let slutt = tekst.lastIndex(where: { $0 == "}" || $0 == "]" }),
              start <= slutt
        else {
            throw AnalyseFeil.ugyldigJSON(String(tekst.prefix(200)))
        }

        let utdrag = String(tekst[start...slutt])
        let data = Data(utdrag.utf8)
        var svar: ModellSvar
        do {
            if utdrag.hasPrefix("[") {
                // Enten en liste med plater, eller hele svaret pakket i en liste.
                if let hele = try? JSONDecoder().decode([ModellSvar].self, from: data),
                   let forste = hele.first, !forste.serTomtUt {
                    svar = forste
                } else {
                    let plater = try JSONDecoder().decode([ModellPlate].self, from: data)
                    svar = ModellSvar(ryggerSett: nil, uleselige: nil, plater: plater)
                }
            } else {
                svar = try JSONDecoder().decode(ModellSvar.self, from: data)
            }
        } catch {
            throw AnalyseFeil.ugyldigJSON(String(utdrag.prefix(200)))
        }
        svar.raatekst = String(utdrag.prefix(300))
        return svar
    }
}

enum HTTP {
    static func postJSON(_ url: URL, kropp: [String: Any], headere: [String: String],
                         tidsgrense: TimeInterval = 180) async throws -> Data {
        var foresporsel = URLRequest(url: url, timeoutInterval: tidsgrense)
        foresporsel.httpMethod = "POST"
        foresporsel.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (navn, verdi) in headere {
            foresporsel.setValue(verdi, forHTTPHeaderField: navn)
        }
        foresporsel.httpBody = try JSONSerialization.data(withJSONObject: kropp)

        let (data, svar) = try await URLSession.shared.data(for: foresporsel)
        let kode = (svar as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(kode) else {
            throw AnalyseFeil.http(kode, feiltekst(data))
        }
        return data
    }

    static func feiltekst(_ data: Data) -> String {
        if let objekt = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let feil = objekt["error"] as? [String: Any], let melding = feil["message"] as? String {
                return melding
            }
            if let melding = objekt["message"] as? String { return melding }
            if let detalj = objekt["detail"] as? String { return detalj }
        }
        return String(decoding: data.prefix(300), as: UTF8.self)
    }
}

// MARK: - Google Gemini

struct GeminiKlient: Bildeklient {
    let nokkel: String
    let modell: String

    func analyser(jpeg: Data, instruks: String) async throws -> ModellSvar {
        let navn = modell.trimmingCharacters(in: .whitespaces)
        guard !navn.isEmpty,
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(navn):generateContent")
        else {
            throw AnalyseFeil.ugyldigModellnavn(modell)
        }

        let bildedel: [String: Any] = [
            "inlineData": ["mimeType": "image/jpeg", "data": jpeg.base64EncodedString()],
        ]
        let deler: [[String: Any]] = [["text": instruks], bildedel]
        let melding: [String: Any] = ["role": "user", "parts": deler]
        // Gemini 3 og nyere: lav tenkning gir mye raskere svar, og Google fraråder temperatur under 1
        // for disse modellene. Eldre modeller beholder lav temperatur.
        let erGemini3 = navn.hasPrefix("gemini-3")
        var oppsett: [String: Any] = ["responseMimeType": "application/json"]
        if erGemini3 {
            oppsett["thinkingConfig"] = ["thinkingLevel": "low"]
        } else {
            oppsett["temperature"] = 0.1
        }
        func kropp(_ oppsett: [String: Any]) -> [String: Any] {
            ["contents": [melding], "generationConfig": oppsett]
        }

        let data: Data
        do {
            data = try await HTTP.postJSON(url, kropp: kropp(oppsett), headere: ["x-goog-api-key": nokkel])
        } catch AnalyseFeil.http(400, let melding) where erGemini3 && melding.lowercased().contains("think") {
            // Modellen godtar ikke tenkenivået: prøv igjen uten.
            oppsett["thinkingConfig"] = nil
            data = try await HTTP.postJSON(url, kropp: kropp(oppsett), headere: ["x-goog-api-key": nokkel])
        }
        let svar = try JSONDecoder().decode(GeminiSvar.self, from: data)
        let svardeler = svar.candidates?.first?.content?.parts ?? []
        let tekst = svardeler.filter { $0.thought != true }.compactMap(\.text).joined()
        guard !tekst.isEmpty else { throw AnalyseFeil.tomtSvar }
        return try JSONTolker.tolk(tekst)
    }
}

private struct GeminiSvar: Decodable {
    struct Kandidat: Decodable {
        struct Innhold: Decodable {
            struct Del: Decodable {
                let text: String?
                let thought: Bool?
            }
            let parts: [Del]?
        }
        let content: Innhold?
    }
    let candidates: [Kandidat]?
}

// MARK: - Mistral

struct MistralKlient: Bildeklient {
    let nokkel: String
    let modell: String

    func analyser(jpeg: Data, instruks: String) async throws -> ModellSvar {
        let navn = modell.trimmingCharacters(in: .whitespaces)
        guard !navn.isEmpty else { throw AnalyseFeil.ugyldigModellnavn(modell) }

        let innhold: [[String: String]] = [
            ["type": "text", "text": instruks],
            ["type": "image_url", "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"],
        ]
        let melding: [String: Any] = ["role": "user", "content": innhold]
        let kropp: [String: Any] = [
            "model": navn,
            "temperature": 0.1,
            "response_format": ["type": "json_object"],
            "messages": [melding],
        ]

        let url = URL(string: "https://api.mistral.ai/v1/chat/completions")!
        let data = try await HTTP.postJSON(url, kropp: kropp, headere: ["Authorization": "Bearer \(nokkel)"])
        let svar = try JSONDecoder().decode(MistralSvar.self, from: data)
        guard let tekst = svar.choices.first?.message.tekst, !tekst.isEmpty else {
            throw AnalyseFeil.tomtSvar
        }
        return try JSONTolker.tolk(tekst)
    }
}

private struct MistralSvar: Decodable {
    struct Valg: Decodable {
        struct Melding: Decodable {
            struct Bit: Decodable {
                let type: String?
                let text: String?
            }

            let tekst: String

            enum CodingKeys: String, CodingKey {
                case content
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                if let streng = try? c.decode(String.self, forKey: .content) {
                    tekst = streng
                } else if let biter = try? c.decode([Bit].self, forKey: .content) {
                    // Modeller med resonnering kan svare med en liste av biter.
                    tekst = biter.filter { $0.type == nil || $0.type == "text" }.compactMap(\.text).joined()
                } else {
                    tekst = ""
                }
            }
        }
        let message: Melding
    }
    let choices: [Valg]
}
