import Foundation
import Observation

/// Om du eier en plate fra før, ifølge Discogs-samlingen din.
enum Eierstatus {
    /// Akkurat denne utgaven er i samlingen.
    case harUtgaven
    /// Albumet er i samlingen, men i en annen utgave (samme master på Discogs).
    case harAlbumet
    case nei
}

/// Kopi av Discogs-samlingen din, lagret på telefonen så dublettsjekken virker
/// også med dårlig dekning i butikken.
@MainActor
@Observable
final class Samling {
    private(set) var brukernavn: String?
    private(set) var releaseIds: Set<Int> = []
    private(set) var masterIds: Set<Int> = []
    private(set) var antall = 0
    private(set) var sistOppdatert: Date?
    private(set) var oppdaterer = false
    private(set) var feilmelding: String?

    private struct Lagret: Codable {
        var brukernavn: String?
        var elementer: [Samlingselement]
        var sistOppdatert: Date?
    }

    private var elementer: [Samlingselement] = []

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("samling.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode(Lagret.self, from: data) {
            brukernavn = lagret.brukernavn
            sistOppdatert = lagret.sistOppdatert
            sett(lagret.elementer)
        }
    }

    var erKoblet: Bool { brukernavn != nil }

    func eierstatus(for funn: Funn) -> Eierstatus {
        guard let treff = funn.treff else { return .nei }
        if releaseIds.contains(treff.releaseId) { return .harUtgaven }
        if let master = treff.masterId, masterIds.contains(master) { return .harAlbumet }
        return .nei
    }

    /// Henter hele samlingen på nytt fra Discogs.
    func oppdater(med klient: DiscogsKlient) async {
        guard !oppdaterer else { return }
        oppdaterer = true
        feilmelding = nil
        do {
            let bruker = try await klient.brukernavn()
            let nye = try await klient.hentSamling(bruker: bruker)
            brukernavn = bruker
            sistOppdatert = Date()
            sett(nye)
            lagre()
        } catch {
            feilmelding = error.localizedDescription
        }
        oppdaterer = false
    }

    func leggTil(_ treff: DiscogsTreff, med klient: DiscogsKlient) async throws {
        let bruker = try await sikreBrukernavn(klient)
        try await klient.leggISamling(bruker: bruker, releaseId: treff.releaseId)
        sett(elementer + [Samlingselement(releaseId: treff.releaseId, masterId: treff.masterId)])
        lagre()
    }

    func leggIOnskeliste(_ treff: DiscogsTreff, med klient: DiscogsKlient) async throws {
        let bruker = try await sikreBrukernavn(klient)
        try await klient.leggIOnskeliste(bruker: bruker, releaseId: treff.releaseId)
    }

    /// Når tokenet byttes, kan det tilhøre en annen konto.
    func glem() {
        brukernavn = nil
        sistOppdatert = nil
        sett([])
        try? FileManager.default.removeItem(at: fil)
    }

    // MARK: - Hjelpere

    private func sikreBrukernavn(_ klient: DiscogsKlient) async throws -> String {
        if let brukernavn { return brukernavn }
        let bruker = try await klient.brukernavn()
        brukernavn = bruker
        lagre()
        return bruker
    }

    private func sett(_ nye: [Samlingselement]) {
        elementer = nye
        releaseIds = Set(nye.map(\.releaseId))
        masterIds = Set(nye.compactMap(\.masterId))
        antall = nye.count
    }

    private func lagre() {
        let lagret = Lagret(brukernavn: brukernavn, elementer: elementer, sistOppdatert: sistOppdatert)
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(lagret) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
