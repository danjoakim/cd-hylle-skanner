import Foundation
import Observation

/// Om du eier en plate fra før, ifølge samlingen din.
enum Eierstatus {
    /// Akkurat denne utgaven er i samlingen.
    case harUtgaven
    /// Albumet er i samlingen, men i en annen utgave eller uten kjent utgave.
    case harAlbumet
    case nei
}

/// Én plate du eier.
struct Samlingsplate: Identifiable, Codable, Hashable {
    var id = UUID()
    var artist: String
    var album: String
    /// «CD», «LP», «Kassett» eller tom.
    var format: String
    var aar: String?
    var releaseId: Int?
    var masterId: Int?
    var miniatyr: URL?
    var omslag: URL?
    var strekkode: String?
    var lagtTil = Date()
    /// true: utgaven er sikker (strekkode eller hentet fra Discogs-samlingen).
    /// false: utgaven er gjettet ut fra tittelen og legges ikke på Discogs før den er bekreftet.
    /// nil: lagt inn før dette ble registrert, eller skrevet inn for hånd.
    var utgaveBekreftet: Bool?

    init(artist: String, album: String, format: String, aar: String? = nil, releaseId: Int? = nil,
         masterId: Int? = nil, miniatyr: URL? = nil, omslag: URL? = nil, strekkode: String? = nil,
         lagtTil: Date = Date(), utgaveBekreftet: Bool? = nil) {
        self.artist = artist
        self.album = album
        self.format = format
        self.aar = aar
        self.releaseId = releaseId
        self.masterId = masterId
        self.miniatyr = miniatyr
        self.omslag = omslag
        self.strekkode = strekkode
        self.lagtTil = lagtTil
        self.utgaveBekreftet = utgaveBekreftet
    }

    init(treff: DiscogsTreff, strekkode: String? = nil) {
        self.init(artist: treff.artist, album: treff.album,
                  format: Formatvalg.merke(for: treff.format.first ?? "") ?? "",
                  aar: treff.aar, releaseId: treff.releaseId, masterId: treff.masterId,
                  miniatyr: treff.miniatyr, omslag: treff.omslag, strekkode: strekkode,
                  utgaveBekreftet: strekkode != nil)
    }

    /// Bytter til en annen utgave av albumet. Beholder plass i samlingen og når den ble lagt til.
    mutating func bytt(til treff: DiscogsTreff, strekkode: String?, bekreftet: Bool = false) {
        artist = treff.artist
        album = treff.album
        format = Formatvalg.merke(for: treff.format.first ?? "") ?? format
        aar = treff.aar
        releaseId = treff.releaseId
        masterId = treff.masterId ?? masterId
        miniatyr = treff.miniatyr ?? miniatyr
        omslag = treff.omslag ?? omslag
        self.strekkode = strekkode ?? self.strekkode
        utgaveBekreftet = (strekkode != nil || bekreftet) ? true : utgaveBekreftet
    }

    init(funn: Funn) {
        if let treff = funn.treff {
            self.init(treff: treff, strekkode: funn.strekkode)
        } else {
            self.init(artist: funn.artist, album: funn.album, format: funn.formatmerke ?? "")
        }
    }

    var discogsSide: URL? {
        releaseId.flatMap { URL(string: "https://www.discogs.com/release/\($0)") }
    }

    /// Til dublettsjekk når utgaven ikke er kjent.
    var tekstnokkel: String { Samling.tekstnokkel(artist: artist, album: album) }
}

/// Platene du eier. Lagres på telefonen (og dermed i iCloud-sikkerhetskopien),
/// så dublettsjekken virker uten dekning og uten Discogs-konto.
@MainActor
@Observable
final class Samling {
    private(set) var plater: [Samlingsplate] = []
    /// Discogs-kontoen samlingen er hentet fra eller speiles til, hvis noen.
    private(set) var discogsBruker: String?
    private(set) var sistImportert: Date?
    private(set) var importerer = false
    private(set) var feilmelding: String?

    private var releaseIds: Set<Int> = []
    private var masterIds: Set<Int> = []
    private var tekstnokler: Set<String> = []

    private struct Lagret: Codable {
        var plater: [Samlingsplate]
        var discogsBruker: String?
        var sistImportert: Date?
    }

    private static let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private let fil = Samling.mappe.appendingPathComponent("min-samling.json")

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode(Lagret.self, from: data) {
            plater = lagret.plater
            discogsBruker = lagret.discogsBruker
            sistImportert = lagret.sistImportert
        }
        // Den gamle kopien av Discogs-samlingen hadde bare ID-er. Den erstattes av «Hent fra Discogs».
        try? FileManager.default.removeItem(at: Samling.mappe.appendingPathComponent("samling.json"))
        byggOppslag()
    }

    var antall: Int { plater.count }
    var erTom: Bool { plater.isEmpty }

    nonisolated static func tekstnokkel(artist: String, album: String) -> String {
        "\(Tekst.normaliser(artist))|\(Tekst.normaliser(album))"
    }

    func eierstatus(for funn: Funn) -> Eierstatus {
        if let treff = funn.treff {
            if releaseIds.contains(treff.releaseId) { return .harUtgaven }
            if let master = treff.masterId, masterIds.contains(master) { return .harAlbumet }
        }
        guard !funn.album.isEmpty else { return .nei }
        return tekstnokler.contains(Samling.tekstnokkel(artist: funn.artist, album: funn.album)) ? .harAlbumet : .nei
    }

    // MARK: - Endringer

    /// Legger platen i samlingen. Gir false hvis akkurat den utgaven er der fra før.
    @discardableResult
    func leggTil(_ plate: Samlingsplate) -> Bool {
        if let release = plate.releaseId, releaseIds.contains(release) { return false }
        plater.append(plate)
        byggOppslag()
        lagre()
        return true
    }

    func oppdater(_ plate: Samlingsplate) {
        guard let i = plater.firstIndex(where: { $0.id == plate.id }) else { return }
        plater[i] = plate
        byggOppslag()
        lagre()
    }

    func fjern(_ id: UUID) {
        plater.removeAll { $0.id == id }
        byggOppslag()
        lagre()
    }

    // MARK: - Discogs (valgfritt)

    /// Henter Discogs-samlingen og legger inn platene som mangler. Fjerner aldri noe.
    /// Gir antall nye plater.
    @discardableResult
    func hentFraDiscogs(med klient: DiscogsKlient) async -> Int? {
        guard !importerer else { return nil }
        importerer = true
        feilmelding = nil
        defer { importerer = false }
        do {
            let bruker = try await klient.brukernavn()
            let elementer = try await klient.hentSamling(bruker: bruker)
            var nye = 0
            for element in elementer where !releaseIds.contains(element.releaseId) {
                plater.append(Samlingsplate(
                    artist: element.artist, album: element.album,
                    format: element.format.lazy.compactMap { Formatvalg.merke(for: $0) }.first ?? "",
                    aar: element.aar, releaseId: element.releaseId, masterId: element.masterId,
                    miniatyr: element.miniatyr, omslag: element.omslag,
                    lagtTil: element.lagtTil ?? Date(), utgaveBekreftet: true))
                releaseIds.insert(element.releaseId)
                nye += 1
            }
            discogsBruker = bruker
            sistImportert = Date()
            byggOppslag()
            lagre()
            return nye
        } catch {
            feilmelding = error.localizedDescription
            return nil
        }
    }

    /// Legger platen i samlingen, og i Discogs-samlingen også når `discogs` er gitt.
    /// Gir en kort beskjed til brukeren.
    func leggInn(_ plate: Samlingsplate, discogs klient: DiscogsKlient?) async -> (tekst: String, erVarsel: Bool) {
        guard leggTil(plate) else { return ("Du har denne fra før", true) }
        guard let klient, let release = plate.releaseId else { return ("Lagt i samlingen", false) }
        // En gjettet utgave skal ikke havne på Discogs: da får du henvendelser om feil plate.
        guard plate.utgaveBekreftet == true else {
            return ("Lagt i samlingen. Utgaven er gjettet, så den legges på Discogs når du bipper strekkoden.", false)
        }
        do {
            try await leggIDiscogs(releaseId: release, med: klient)
            return ("Lagt i samlingen og på Discogs", false)
        } catch {
            return ("Lagt i samlingen, men ikke på Discogs: \(error.localizedDescription)", true)
        }
    }

    /// Platen med samme album der utgaven bare er gjettet. Den kan rettes med strekkoden.
    /// Treffer også et annet album med nesten samme tittel, for eksempel singelen
    /// «Glittering Prize» som egentlig var samlealbumet «Glittering Prize 81/92».
    func gjettetUtgave(for treff: DiscogsTreff) -> Samlingsplate? {
        let gjettede = plater.filter { $0.utgaveBekreftet == false }
        if let samme = gjettede.first(where: {
            $0.releaseId == treff.releaseId || (treff.masterId != nil && $0.masterId == treff.masterId)
        }) {
            return samme
        }
        return gjettede.first {
            Tekst.likhet($0.artist, treff.artist) >= 0.85 && Tekst.likhet($0.album, treff.album) >= 0.85
        }
    }

    /// Retter platen til utgaven fra strekkoden.
    /// `fjernGammelPaDiscogs` er for plater der den gamle utgaven kan ligge på Discogs
    /// (du ba selv om å bytte). Gjettede utgaver ble aldri lagt på Discogs, så der trengs det ikke.
    /// `strekkode` er nil når du har valgt utgaven selv i utgavevelgeren. Den regnes da som bekreftet.
    func byttUtgave(_ id: UUID, til treff: DiscogsTreff, strekkode: String?, discogs klient: DiscogsKlient?,
                    fjernGammelPaDiscogs: Bool) async -> (tekst: String, erVarsel: Bool) {
        guard let i = plater.firstIndex(where: { $0.id == id }) else { return ("Fant ikke platen", true) }
        let gammelRelease = plater[i].releaseId
        let sammeUtgave = gammelRelease == treff.releaseId
        var nyttTreff = treff
        // Utgavelister mangler ofte artistnavn eller stort omslag; behold det vi har.
        if nyttTreff.artist.isEmpty { nyttTreff.artist = plater[i].artist }
        plater[i].bytt(til: nyttTreff, strekkode: strekkode, bekreftet: true)
        byggOppslag()
        lagre()

        let lokal = sammeUtgave ? "Utgaven er bekreftet" : "Rettet til riktig utgave"
        guard let klient else { return (lokal, false) }
        do {
            if fjernGammelPaDiscogs {
                if sammeUtgave { return (lokal, false) }
                if let gammelRelease {
                    _ = try await fjernFraDiscogs(releaseId: gammelRelease, med: klient)
                }
            }
            try await leggIDiscogs(releaseId: treff.releaseId, med: klient)
            return ("\(lokal), også på Discogs", false)
        } catch {
            return ("\(lokal) i appen, men ikke på Discogs: \(error.localizedDescription)", true)
        }
    }

    /// Du har sjekket utgaven selv (for eksempel katalognummeret mot Discogs).
    /// Platen regnes da som bekreftet og legges på Discogs hvis det er slått på.
    func bekreftUtgave(_ id: UUID, discogs klient: DiscogsKlient?) async -> (tekst: String, erVarsel: Bool) {
        guard let i = plater.firstIndex(where: { $0.id == id }) else { return ("Fant ikke platen", true) }
        let varGjettet = plater[i].utgaveBekreftet == false
        plater[i].utgaveBekreftet = true
        lagre()
        // Plater lagt inn før bekreftelse ble registrert (nil) kan allerede ligge på Discogs.
        guard varGjettet, let klient, let release = plater[i].releaseId else { return ("Utgaven er bekreftet", false) }
        do {
            try await leggIDiscogs(releaseId: release, med: klient)
            return ("Utgaven er bekreftet og lagt på Discogs", false)
        } catch {
            return ("Bekreftet i appen, men ikke lagt på Discogs: \(error.localizedDescription)", true)
        }
    }

    private func fjernFraDiscogs(releaseId: Int, med klient: DiscogsKlient) async throws -> Bool {
        let bruker = try await sikreBrukernavn(klient)
        return try await klient.fjernFraSamling(bruker: bruker, releaseId: releaseId)
    }

    /// Legger utgaven i Discogs-samlingen også.
    func leggIDiscogs(releaseId: Int, med klient: DiscogsKlient) async throws {
        let bruker = try await sikreBrukernavn(klient)
        try await klient.leggISamling(bruker: bruker, releaseId: releaseId)
    }

    func leggIOnskeliste(_ treff: DiscogsTreff, med klient: DiscogsKlient) async throws {
        let bruker = try await sikreBrukernavn(klient)
        try await klient.leggIOnskeliste(bruker: bruker, releaseId: treff.releaseId)
    }

    /// Når tokenet fjernes eller byttes. Platene beholdes, de er dine.
    func glemDiscogs() {
        discogsBruker = nil
        sistImportert = nil
        lagre()
    }

    // MARK: - Hjelpere

    private func sikreBrukernavn(_ klient: DiscogsKlient) async throws -> String {
        if let discogsBruker { return discogsBruker }
        let bruker = try await klient.brukernavn()
        discogsBruker = bruker
        lagre()
        return bruker
    }

    private func byggOppslag() {
        releaseIds = Set(plater.compactMap(\.releaseId))
        masterIds = Set(plater.compactMap(\.masterId))
        tekstnokler = Set(plater.filter { !$0.album.isEmpty }.map(\.tekstnokkel))
    }

    private func lagre() {
        let lagret = Lagret(plater: plater, discogsBruker: discogsBruker, sistImportert: sistImportert)
        try? FileManager.default.createDirectory(at: Samling.mappe, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(lagret) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
