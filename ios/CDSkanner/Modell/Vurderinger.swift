import Foundation
import Observation

/// Ditt terningkast og din kommentar på en plate.
struct Vurdering: Codable, Hashable {
    var terning: Int?
    var kommentar: String
    var artist: String
    var album: String
    var dato: Date
    /// Innlegget på nettsiden, når anmeldelsen er sendt dit.
    var nettsideId: Int?
    var sendtTilNettside: Date?
}

/// Noe som kan få terningkast: et funn i butikken eller en plate i samlingen.
/// Begge gir samme nøkkel for samme album, så vurderingen følger platen hjem.
protocol Vurderbar {
    var artist: String { get }
    var album: String { get }
    var vurderingsMaster: Int? { get }
    var vurderingsRelease: Int? { get }
    /// Til faktaboksen på nettsiden.
    var plateformat: String? { get }
    var plateaar: String? { get }
    var discogslenke: URL? { get }
}

extension Funn: Vurderbar {
    var vurderingsMaster: Int? { treff?.masterId }
    var vurderingsRelease: Int? { treff?.releaseId }
    var plateformat: String? { formatmerke }
    var plateaar: String? { treff?.aar }
    var discogslenke: URL? { treff?.side }
}

extension Samlingsplate: Vurderbar {
    var vurderingsMaster: Int? { masterId }
    var vurderingsRelease: Int? { releaseId }
    var plateformat: String? { format.isEmpty ? nil : format }
    var plateaar: String? { aar }
    var discogslenke: URL? { discogsSide }
}

/// Dine egne vurderinger, lagret på telefonen. Første steg mot terningkast fra mange anmeldere.
///
/// En vurdering gjelder albumet, ikke én utgave, så den følger med fra CD til LP.
/// Nøkkelen er Discogs-masteren når den finnes, ellers utgaven, ellers artist og album.
@Observable
final class Vurderinger {
    private(set) var alle: [String: Vurdering] = [:]

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("vurderinger.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode([String: Vurdering].self, from: data) {
            alle = lagret
        }
    }

    static func nokkel(for funn: some Vurderbar) -> String {
        if let master = funn.vurderingsMaster { return "master:\(master)" }
        if let release = funn.vurderingsRelease { return "release:\(release)" }
        return "tekst:\(Tekst.normaliser(funn.artist))|\(Tekst.normaliser(funn.album))"
    }

    func vurdering(for funn: some Vurderbar) -> Vurdering? {
        alle[Vurderinger.nokkel(for: funn)]
    }

    func terning(for funn: some Vurderbar) -> Int? {
        vurdering(for: funn)?.terning
    }

    /// Trykk på samme terning igjen for å fjerne den.
    func settTerning(_ verdi: Int, for funn: some Vurderbar) {
        var ny = vurdering(for: funn) ?? tom(for: funn)
        ny.terning = ny.terning == verdi ? nil : verdi
        lagre(ny, for: funn)
    }

    func settKommentar(_ tekst: String, for funn: some Vurderbar) {
        var ny = vurdering(for: funn) ?? tom(for: funn)
        ny.kommentar = tekst
        lagre(ny, for: funn)
    }

    func settSendt(id: Int, for funn: some Vurderbar) {
        var ny = vurdering(for: funn) ?? tom(for: funn)
        ny.nettsideId = id
        ny.sendtTilNettside = Date()
        lagre(ny, for: funn)
    }

    private func tom(for funn: some Vurderbar) -> Vurdering {
        Vurdering(terning: nil, kommentar: "", artist: funn.artist, album: funn.album, dato: Date())
    }

    private func lagre(_ vurdering: Vurdering, for funn: some Vurderbar) {
        var ny = vurdering
        ny.dato = Date()
        let nokkel = Vurderinger.nokkel(for: funn)
        if ny.terning == nil && ny.kommentar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            alle[nokkel] = nil
        } else {
            alle[nokkel] = ny
        }
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(alle) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
