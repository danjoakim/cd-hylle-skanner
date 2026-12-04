import Foundation

// MARK: - Svar fra bildemodellen

/// Én plate slik bildemodellen leste den fra ryggen.
struct ModellPlate: Decodable {
    var artist: String
    var album: String
    var sikkerhet: String
    var merknad: String

    enum CodingKeys: String, CodingKey {
        case artist, album, sikkerhet, merknad
    }

    init(artist: String, album: String, sikkerhet: String, merknad: String) {
        self.artist = artist
        self.album = album
        self.sikkerhet = sikkerhet
        self.merknad = merknad
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artist = ((try? c.decode(String.self, forKey: .artist)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        album = ((try? c.decode(String.self, forKey: .album)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sikkerhet = (try? c.decode(String.self, forKey: .sikkerhet)) ?? "middels"
        merknad = (try? c.decode(String.self, forKey: .merknad)) ?? ""
    }
}

/// Hele svaret for ett bilde.
struct ModellSvar: Decodable {
    var ryggerSett: Int?
    var uleselige: Int?
    var plater: [ModellPlate]

    enum CodingKeys: String, CodingKey {
        case ryggerSett = "rygger_sett"
        case uleselige
        case plater
    }

    init(ryggerSett: Int?, uleselige: Int?, plater: [ModellPlate]) {
        self.ryggerSett = ryggerSett
        self.uleselige = uleselige
        self.plater = plater
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ryggerSett = try? c.decode(Int.self, forKey: .ryggerSett)
        uleselige = try? c.decode(Int.self, forKey: .uleselige)
        plater = (try? c.decode([ModellPlate].self, forKey: .plater)) ?? []
    }
}

// MARK: - Discogs

struct DiscogsTreff: Codable, Hashable {
    var releaseId: Int
    var masterId: Int?
    var artist: String
    var album: String
    var aar: String?
    var land: String?
    var format: [String]
    var miniatyr: URL?
    var omslag: URL?

    var side: URL? { URL(string: "https://www.discogs.com/release/\(releaseId)") }
}

struct Pris: Codable, Hashable {
    var laveste: Double?
    var valuta: String?
    var antallTilSalgs: Int?

    var tekst: String? {
        guard let laveste else { return nil }
        let belop = laveste.formatted(.number.precision(.fractionLength(2)))
        return "\(belop) \(valuta ?? "")".trimmingCharacters(in: .whitespaces)
    }
}

enum DiscogsStatus: String, Codable {
    case venter
    case soker
    case funnet
    case bareArtist
    case ikkeFunnet
    case ingenToken
    case feil
}

// MARK: - Funn i økten

/// En plate som er funnet i ett eller flere bilder, eventuelt bekreftet mot Discogs.
struct Funn: Identifiable, Codable, Hashable {
    var id = UUID()
    var lestArtist: String
    var lestAlbum: String
    var sikkerhet: String
    var merknad: String
    var antallGangerSett = 1
    var status: DiscogsStatus = .venter
    var treff: DiscogsTreff?
    var korrigertArtist: String?
    var pris: Pris?

    var artist: String { treff?.artist ?? korrigertArtist ?? lestArtist }
    var album: String { treff?.album ?? lestAlbum }
    var erUsikker: Bool { sikkerhet.lowercased() == "lav" }

    static func sikkerhetsrang(_ verdi: String) -> Int {
        switch verdi.lowercased() {
        case "høy", "hoy", "high": return 2
        case "middels", "medium": return 1
        default: return 0
        }
    }
}
