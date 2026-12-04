import Foundation
import Observation

/// Ditt terningkast og din kommentar på en plate.
struct Vurdering: Codable, Hashable {
    var terning: Int?
    var kommentar: String
    var artist: String
    var album: String
    var dato: Date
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

    static func nokkel(for funn: Funn) -> String {
        if let master = funn.treff?.masterId { return "master:\(master)" }
        if let release = funn.treff?.releaseId { return "release:\(release)" }
        return "tekst:\(Tekst.normaliser(funn.artist))|\(Tekst.normaliser(funn.album))"
    }

    func vurdering(for funn: Funn) -> Vurdering? {
        alle[Vurderinger.nokkel(for: funn)]
    }

    func terning(for funn: Funn) -> Int? {
        vurdering(for: funn)?.terning
    }

    /// Trykk på samme terning igjen for å fjerne den.
    func settTerning(_ verdi: Int, for funn: Funn) {
        var ny = vurdering(for: funn) ?? tom(for: funn)
        ny.terning = ny.terning == verdi ? nil : verdi
        lagre(ny, for: funn)
    }

    func settKommentar(_ tekst: String, for funn: Funn) {
        var ny = vurdering(for: funn) ?? tom(for: funn)
        ny.kommentar = tekst
        lagre(ny, for: funn)
    }

    private func tom(for funn: Funn) -> Vurdering {
        Vurdering(terning: nil, kommentar: "", artist: funn.artist, album: funn.album, dato: Date())
    }

    private func lagre(_ vurdering: Vurdering, for funn: Funn) {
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
