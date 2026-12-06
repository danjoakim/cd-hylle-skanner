import Foundation

/// Sender anmeldelser til WordPress (tillegget «Olavesen anmeldelser») som utkast.
/// Bruker WordPress sitt eget REST-API med et applikasjonspassord, så det trengs ingen egen server.
struct Nettsideklient {
    let adresse: String
    let bruker: String
    let passord: String

    struct Anmeldelse {
        var artist: String
        var album: String
        var aar: String?
        var format: String?
        var terning: Int?
        var discogs: URL?
        var tekst: String
    }

    enum Feil: LocalizedError {
        case ugyldigAdresse
        case ikkeInnlogget
        case manglerTillegg
        case http(Int, String)

        var errorDescription: String? {
            switch self {
            case .ugyldigAdresse: return "Adressen til nettsiden er ikke gyldig."
            case .ikkeInnlogget: return "Feil brukernavn eller applikasjonspassord."
            case .manglerTillegg: return "Fant ikke anmeldelser på nettsiden. Er tillegget «Olavesen anmeldelser» aktivert?"
            case .http(let kode, let tekst): return "Nettsiden svarte \(kode): \(tekst)"
            }
        }
    }

    private var rot: URL? {
        var tekst = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tekst.hasPrefix("http") { tekst = "https://" + tekst }
        while tekst.hasSuffix("/") { tekst.removeLast() }
        return URL(string: tekst)
    }

    func redigeringslenke(id: Int) -> URL? {
        rot.flatMap { URL(string: "\($0.absoluteString)/wp-admin/post.php?post=\(id)&action=edit") }
    }

    /// Lager et nytt utkast, eller oppdaterer det som allerede er sendt (status endres ikke,
    /// så en publisert anmeldelse forblir publisert). Gir innleggets id.
    func send(_ anmeldelse: Anmeldelse, eksisterendeId: Int?) async throws -> Int {
        guard let rot else { throw Feil.ugyldigAdresse }
        let sti = eksisterendeId.map { "/wp-json/wp/v2/anmeldelser/\($0)" } ?? "/wp-json/wp/v2/anmeldelser"
        guard let url = URL(string: rot.absoluteString + sti) else { throw Feil.ugyldigAdresse }

        var meta: [String: Any] = [
            "olavesen_artist": anmeldelse.artist,
            "olavesen_album": anmeldelse.album,
            "olavesen_terningkast": anmeldelse.terning ?? 0,
        ]
        if let aar = anmeldelse.aar { meta["olavesen_aar"] = aar }
        if let format = anmeldelse.format { meta["olavesen_format"] = format }
        if let discogs = anmeldelse.discogs { meta["olavesen_discogs"] = discogs.absoluteString }

        var kropp: [String: Any] = [
            "title": "\(anmeldelse.artist) – \(anmeldelse.album)",
            "content": Nettsideklient.html(anmeldelse.tekst),
            "excerpt": Nettsideklient.ingress(anmeldelse.tekst),
            "meta": meta,
        ]
        if eksisterendeId == nil { kropp["status"] = "draft" }

        var foresporsel = URLRequest(url: url, timeoutInterval: 30)
        foresporsel.httpMethod = "POST"
        foresporsel.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let innlogging = Data("\(bruker):\(passord)".utf8).base64EncodedString()
        foresporsel.setValue("Basic \(innlogging)", forHTTPHeaderField: "Authorization")
        foresporsel.httpBody = try JSONSerialization.data(withJSONObject: kropp)

        let (data, svar) = try await URLSession.shared.data(for: foresporsel)
        let kode = (svar as? HTTPURLResponse)?.statusCode ?? 0
        switch kode {
        case 200..<300:
            struct Innlegg: Decodable { let id: Int }
            return try JSONDecoder().decode(Innlegg.self, from: data).id
        case 401, 403:
            throw Feil.ikkeInnlogget
        case 404:
            // Utkastet kan være slettet i WordPress: lag et nytt.
            if eksisterendeId != nil { return try await send(anmeldelse, eksisterendeId: nil) }
            throw Feil.manglerTillegg
        default:
            throw Feil.http(kode, HTTP.feiltekst(data))
        }
    }

    /// Avsnitt blir <p>, enkle linjeskift <br>. Teksten escapes, så den vises slik du skrev den.
    static func html(_ tekst: String) -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        return tekst.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { "<p>" + escape($0).replacingOccurrences(of: "\n", with: "<br>") + "</p>" }
            .joined(separator: "\n\n")
    }

    /// Første setninger, opptil ca. 155 tegn, til ingress og metabeskrivelse.
    static func ingress(_ tekst: String) -> String {
        let flat = tekst.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard flat.count > 155 else { return flat }
        let kutt = flat.prefix(155)
        if let punktum = kutt.lastIndex(where: { ".!?".contains($0) }), kutt.distance(from: kutt.startIndex, to: punktum) > 60 {
            return String(kutt[...punktum])
        }
        return String(kutt[..<(kutt.lastIndex(of: " ") ?? kutt.endIndex)]) + " …"
    }
}
