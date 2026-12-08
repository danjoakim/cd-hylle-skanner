import Foundation

// MARK: - Format

/// Hva brukeren leter etter. Styrer instruksen til bildemodellen og Discogs-søket.
enum Formatvalg: String, CaseIterable, Identifiable {
    case alle
    case cd
    case lp
    case kassett

    var id: String { rawValue }

    var navn: String {
        switch self {
        case .alle: return "Alle"
        case .cd: return "CD"
        case .lp: return "LP"
        case .kassett: return "Kassett"
        }
    }

    /// Instruks som legges til etter skanneprompt.txt.
    var instrukstillegg: String {
        switch self {
        case .alle:
            return "Brukeren leter etter alle formater. Oppgi formatet for hver plate."
        case .cd:
            return "Brukeren leter bare etter CD-er. Ta bare med CD-er."
        case .lp:
            return "Brukeren leter bare etter LP-er og andre vinylplater. Ta bare med vinyl."
        case .kassett:
            return "Brukeren leter bare etter kassetter. Ta bare med kassetter."
        }
    }

    /// Discogs sitt navn på formatet, til søkefilteret.
    var discogsFormat: String? {
        switch self {
        case .alle: return nil
        case .cd: return "CD"
        case .lp: return "Vinyl"
        case .kassett: return "Cassette"
        }
    }

    /// Kort merke til visning: «CD», «LP» eller «Kassett». Tar både lest format og Discogs-navn.
    static func merke(for kilde: String) -> String? {
        switch discogsFormat(forLest: kilde) ?? kilde {
        case "CD": return "CD"
        case "Vinyl": return "LP"
        case "Cassette": return "Kassett"
        default: return nil
        }
    }

    /// Discogs-format for et format modellen har lest («CD», «LP», «kassett»).
    static func discogsFormat(forLest lest: String) -> String? {
        switch Tekst.normaliser(lest) {
        case "cd": return "CD"
        case "lp", "vinyl", "ep", "singel", "single": return "Vinyl"
        case "kassett", "cassette", "mc": return "Cassette"
        default: return nil
        }
    }
}

// MARK: - Svar fra bildemodellen

/// Én plate slik bildemodellen leste den fra ryggen.
struct ModellPlate: Decodable {
    var artist: String
    var album: String
    var format: String
    /// Katalognummeret på ryggen, for eksempel «EPC 85930». Skiller utgaver av samme album.
    var katalognummer: String
    var sikkerhet: String
    var merknad: String

    enum CodingKeys: String, CodingKey {
        case artist, album, format, katalognummer, sikkerhet, merknad
        case tittel, title, band
    }

    init(artist: String, album: String, format: String = "", katalognummer: String = "", sikkerhet: String, merknad: String) {
        self.artist = artist
        self.album = album
        self.format = format
        self.katalognummer = katalognummer
        self.sikkerhet = sikkerhet
        self.merknad = merknad
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Godta også navn modellen av og til bruker i stedet for «artist» og «album».
        let lestArtist = (try? c.decode(String.self, forKey: .artist)) ?? (try? c.decode(String.self, forKey: .band)) ?? ""
        let lestAlbum = (try? c.decode(String.self, forKey: .album)) ?? (try? c.decode(String.self, forKey: .tittel))
            ?? (try? c.decode(String.self, forKey: .title)) ?? ""
        artist = lestArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        album = lestAlbum.trimmingCharacters(in: .whitespacesAndNewlines)
        let lestFormat = ((try? c.decode(String.self, forKey: .format)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        format = lestFormat.lowercased() == "ukjent" ? "" : lestFormat
        katalognummer = ((try? c.decode(String.self, forKey: .katalognummer)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sikkerhet = (try? c.decode(String.self, forKey: .sikkerhet)) ?? "middels"
        merknad = (try? c.decode(String.self, forKey: .merknad)) ?? ""
    }
}

/// Hele svaret for ett bilde.
/// Tolkes romslig: modellene bytter av og til navn på feltene eller pakker svaret inn i et ekstra objekt.
struct ModellSvar: Decodable {
    var ryggerSett: Int?
    var uleselige: Int?
    var plater: [ModellPlate]
    /// Råteksten fra modellen, til feilmeldinger når svaret ser tomt ut.
    var raatekst: String = ""

    private struct Nokkel: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// Hopper over plater som ikke lar seg lese, i stedet for å forkaste hele lista.
    private struct Romslig: Decodable {
        let plate: ModellPlate?
        init(from decoder: Decoder) throws { plate = try? ModellPlate(from: decoder) }
    }

    private static let ryggernavn = ["rygger_sett", "ryggerSett", "antall_rygger", "rygger", "spines_seen", "spines"]
    private static let uleseligenavn = ["uleselige", "uleselig", "unreadable"]
    private static let platenavn = ["plater", "plates", "albums", "album", "records", "funn"]
    private static let innpakning = ["resultat", "result", "svar", "data", "response"]

    init(ryggerSett: Int?, uleselige: Int?, plater: [ModellPlate]) {
        self.ryggerSett = ryggerSett
        self.uleselige = uleselige
        self.plater = plater
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.container(keyedBy: Nokkel.self)
        // Svaret pakket inn i {"resultat": {...}}?
        if !Self.platenavn.contains(where: { c.contains(Nokkel($0)) }),
           let navn = Self.innpakning.first(where: { c.contains(Nokkel($0)) }),
           let indre = try? c.nestedContainer(keyedBy: Nokkel.self, forKey: Nokkel(navn)) {
            c = indre
        }
        func tall(_ navn: [String]) -> Int? {
            for n in navn {
                if let v = try? c.decode(Int.self, forKey: Nokkel(n)) { return v }
                if let t = try? c.decode(String.self, forKey: Nokkel(n)), let v = Int(t) { return v }
            }
            return nil
        }
        ryggerSett = tall(Self.ryggernavn)
        uleselige = tall(Self.uleseligenavn)
        plater = []
        for n in Self.platenavn {
            if let liste = try? c.decode([Romslig].self, forKey: Nokkel(n)) {
                plater = liste.compactMap(\.plate).filter { !$0.artist.isEmpty || !$0.album.isEmpty }
                break
            }
        }
    }

    /// Ingen rygger og ingen plater: enten et tomt bilde eller et svar vi ikke forsto.
    var serTomtUt: Bool { plater.isEmpty && (ryggerSett ?? 0) == 0 && (uleselige ?? 0) == 0 }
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
    /// Formatet modellen leste («CD», «LP», «kassett»). Valgfri, så eldre lagrede økter kan leses.
    var lestFormat: String?
    var antallGangerSett = 1
    var status: DiscogsStatus = .venter
    var treff: DiscogsTreff?
    var korrigertArtist: String?
    var pris: Pris?
    /// Satt når utgaven er funnet via strekkoden bak på omslaget.
    var strekkode: String?
    /// Hvor mange Discogs-utgaver som deler strekkoden (som regel 1).
    var utgaverMedKoden: Int?
    /// Katalognummeret modellen leste på ryggen, hvis noe.
    var lestKatalognummer: String?
    /// Bare bandnavnet sto på ryggen, og vi fant et selvtitulert album.
    var antattSelvtitulert: Bool?

    var artist: String { treff?.artist ?? korrigertArtist ?? lestArtist }
    var album: String { treff?.album ?? lestAlbum }
    var erUsikker: Bool { sikkerhet.lowercased() == "lav" }

    /// Kort formatmerke til listen: «CD», «LP» eller «Kassett».
    var formatmerke: String? {
        Formatvalg.merke(for: treff?.format.first ?? lestFormat ?? "")
    }

    static func sikkerhetsrang(_ verdi: String) -> Int {
        switch verdi.lowercased() {
        case "høy", "hoy", "high": return 2
        case "middels", "medium": return 1
        default: return 0
        }
    }
}
