import Foundation

/// Albumomtale fra Wikipedia, funnet via Discogs-ID-en i Wikidata.
///
/// Wikidata lagrer Discogs master-ID (P1954) og utgave-ID (P2206) på album. Da treffer vi
/// riktig artikkel uten å gjette på tittelen. Ingen nøkkel trengs.
enum Wikiklient {
    struct Omtale: Codable, Hashable {
        var tekst: String
        var tittel: String
        /// «no» eller «en».
        var sprak: String
        var side: URL?
    }

    private static let brukeragent = "Skivejeger/1.0 (https://github.com/danjoakim/cd-hylle-skanner)"

    /// Norsk artikkel foretrekkes, ellers engelsk. Gir nil når albumet ikke har artikkel.
    static func omtale(masterId: Int?, releaseId: Int?) async throws -> Omtale? {
        var element: String?
        if let masterId {
            element = try await wikidataElement(egenskap: "P1954", verdi: masterId)
        }
        if element == nil, let releaseId {
            element = try await wikidataElement(egenskap: "P2206", verdi: releaseId)
        }
        guard let element else { return nil }

        let lenker = try await artikler(for: element)
        for (sprak, nettsted) in [("no", "nowiki"), ("en", "enwiki")] {
            if let tittel = lenker[nettsted], let omtale = try? await sammendrag(tittel: tittel, sprak: sprak) {
                return omtale
            }
        }
        return nil
    }

    // MARK: - Oppslag

    private static func wikidataElement(egenskap: String, verdi: Int) async throws -> String? {
        var komponenter = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        komponenter.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: "haswbstatement:\(egenskap)=\(verdi)"),
            URLQueryItem(name: "srlimit", value: "1"),
            URLQueryItem(name: "format", value: "json"),
        ]
        struct Svar: Decodable {
            struct Sporring: Decodable {
                struct Treff: Decodable { let title: String }
                let search: [Treff]
            }
            let query: Sporring?
        }
        let svar = try JSONDecoder().decode(Svar.self, from: try await hent(komponenter.url!))
        return svar.query?.search.first?.title
    }

    private static func artikler(for element: String) async throws -> [String: String] {
        var komponenter = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        komponenter.queryItems = [
            URLQueryItem(name: "action", value: "wbgetentities"),
            URLQueryItem(name: "ids", value: element),
            URLQueryItem(name: "props", value: "sitelinks"),
            URLQueryItem(name: "sitefilter", value: "nowiki|enwiki"),
            URLQueryItem(name: "format", value: "json"),
        ]
        struct Svar: Decodable {
            struct Element: Decodable {
                struct Lenke: Decodable { let title: String }
                let sitelinks: [String: Lenke]?
            }
            let entities: [String: Element]?
        }
        let svar = try JSONDecoder().decode(Svar.self, from: try await hent(komponenter.url!))
        return (svar.entities?[element]?.sitelinks ?? [:]).mapValues(\.title)
    }

    private static func sammendrag(tittel: String, sprak: String) async throws -> Omtale? {
        let sti = tittel.replacingOccurrences(of: " ", with: "_")
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? tittel
        guard let url = URL(string: "https://\(sprak).wikipedia.org/api/rest_v1/page/summary/\(sti)") else { return nil }
        struct Svar: Decodable {
            struct Lenker: Decodable {
                struct Side: Decodable { let page: String? }
                let desktop: Side?
            }
            let type: String?
            let title: String?
            let extract: String?
            let content_urls: Lenker?
        }
        let svar = try JSONDecoder().decode(Svar.self, from: try await hent(url))
        guard svar.type != "disambiguation",
              let tekst = svar.extract?.trimmingCharacters(in: .whitespacesAndNewlines), !tekst.isEmpty
        else { return nil }
        return Omtale(tekst: tekst, tittel: svar.title ?? tittel, sprak: sprak,
                      side: svar.content_urls?.desktop?.page.flatMap(URL.init(string:)))
    }

    private static func hent(_ url: URL) async throws -> Data {
        var foresporsel = URLRequest(url: url, timeoutInterval: 20)
        foresporsel.setValue(brukeragent, forHTTPHeaderField: "User-Agent")
        foresporsel.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, svar) = try await URLSession.shared.data(for: foresporsel)
        let kode = (svar as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(kode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
