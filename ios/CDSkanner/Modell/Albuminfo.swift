import Foundation
import Observation

/// Bakgrunn om et album: omtale fra Wikipedia og sjanger, spor og merknader fra Discogs.
struct Albuminfo: Codable, Hashable {
    struct Spor: Codable, Hashable {
        var posisjon: String
        var tittel: String
        var varighet: String
    }

    var omtale: Wikiklient.Omtale?
    var sjangre: [String] = []
    var stiler: [String] = []
    var spor: [Spor] = []
    var merknader: String?
    var hentet = Date()

    var erTom: Bool { omtale == nil && sjangre.isEmpty && stiler.isEmpty && spor.isEmpty && merknader == nil }
}

/// Henter albuminfo første gang en plate åpnes, og husker den, så den også vises uten dekning.
@MainActor
@Observable
final class Albuminfolager {
    private(set) var alle: [Int: Albuminfo] = [:]
    private(set) var henter: Set<Int> = []
    private(set) var feilet: Set<Int> = []

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("albuminfo.json")
    }()

    /// Hvor lenge en lagret omtale gjelder før den hentes på nytt.
    private let levetid: TimeInterval = 60 * 60 * 24 * 90

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode([Int: Albuminfo].self, from: data) {
            alle = lagret
        }
    }

    func info(for releaseId: Int) -> Albuminfo? { alle[releaseId] }

    /// `discogs` er nil når det ikke er token. Da hentes bare Wikipedia-omtalen.
    func hent(releaseId: Int, masterId: Int?, discogs: DiscogsKlient?) async {
        if let lagret = alle[releaseId], Date().timeIntervalSince(lagret.hentet) < levetid { return }
        guard !henter.contains(releaseId) else { return }
        henter.insert(releaseId)
        feilet.remove(releaseId)
        defer { henter.remove(releaseId) }

        async let omtale = try? Wikiklient.omtale(masterId: masterId, releaseId: releaseId)
        var info = Albuminfo()
        var discogsFeilet = false
        if let discogs {
            do {
                let detaljer = try await discogs.utgave(releaseId)
                info.sjangre = detaljer.genres ?? []
                info.stiler = detaljer.styles ?? []
                info.spor = (detaljer.tracklist ?? [])
                    .filter { ($0.type_ ?? "track") == "track" }
                    .map { Albuminfo.Spor(posisjon: $0.position ?? "", tittel: $0.title ?? "", varighet: $0.duration ?? "") }
                info.merknader = Albuminfolager.rensMerknader(detaljer.notes)
            } catch {
                discogsFeilet = true
            }
        }
        info.omtale = await omtale ?? nil

        if discogsFeilet && info.omtale == nil {
            // Trolig ingen dekning. Prøv igjen neste gang platen åpnes.
            feilet.insert(releaseId)
            return
        }
        alle[releaseId] = info
        lagre()
    }

    /// Discogs bruker koder som [a=Artist] og [l12345] i merknadene.
    static func rensMerknader(_ tekst: String?) -> String? {
        guard var t = tekst?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        t = t.replacingOccurrences(of: #"\[[a-z]=([^\]]+)\]"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[[a-z]\d+\]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[url=[^\]]*\]([^\[]*)\[/url\]"#, with: "$1", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func lagre() {
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(alle) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
