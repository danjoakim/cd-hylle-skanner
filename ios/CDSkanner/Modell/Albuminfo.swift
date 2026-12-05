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
    /// Discogs-delen kom ikke med (kø eller tidsavbrudd), så den prøves igjen neste gang.
    var discogsMangler: Bool?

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
        return mappe.appendingPathComponent("albuminfo-2.json")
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

    /// Discogs-delen og Wikipedia-delen som fortsatt hentes.
    private(set) var venterPaWiki: Set<Int> = []
    private(set) var venterPaDiscogs: Set<Int> = []

    /// Starter hentingen. Den kjører uavhengig av visningen, så den ikke avbrytes
    /// når visningen bytter fra «Henter …» til innhold, eller når du blar bort.
    /// `discogs` er nil når det ikke er token. Da hentes bare Wikipedia-omtalen.
    func start(releaseId: Int, masterId: Int?, discogs: DiscogsKlient?) {
        if let lagret = alle[releaseId], Date().timeIntervalSince(lagret.hentet) < levetid,
           lagret.discogsMangler != true || discogs == nil {
            return
        }
        guard !henter.contains(releaseId) else { return }
        henter.insert(releaseId)
        feilet.remove(releaseId)
        Task { await hent(releaseId: releaseId, masterId: masterId, discogs: discogs) }
    }

    /// Wikipedia og Discogs hentes samtidig, og hver del vises så snart den kommer.
    /// Etter 25 sekunder gir vi opp det som gjenstår og viser det vi har.
    private func hent(releaseId: Int, masterId: Int?, discogs: DiscogsKlient?) async {
        defer {
            henter.remove(releaseId)
            venterPaWiki.remove(releaseId)
            venterPaDiscogs.remove(releaseId)
        }

        enum Del {
            case omtale(Wikiklient.Omtale?, lyktes: Bool)
            case discogs(Utgavedetaljer?)
            case tidsavbrudd
        }

        var info = alle[releaseId] ?? Albuminfo()
        info.hentet = Date()
        var wikiOk = false
        var discogsOk = false
        var gjenstar = discogs == nil ? 1 : 2
        venterPaWiki.insert(releaseId)
        if discogs != nil { venterPaDiscogs.insert(releaseId) }

        await withTaskGroup(of: Del.self) { gruppe in
            gruppe.addTask {
                do {
                    return .omtale(try await Wikiklient.omtale(masterId: masterId, releaseId: releaseId), lyktes: true)
                } catch {
                    return .omtale(nil, lyktes: false)
                }
            }
            if let discogs {
                gruppe.addTask { .discogs(try? await discogs.utgave(releaseId)) }
            }
            gruppe.addTask {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                return .tidsavbrudd
            }

            lopp: for await del in gruppe {
                switch del {
                case .omtale(let omtale, let lyktes):
                    venterPaWiki.remove(releaseId)
                    wikiOk = lyktes
                    if lyktes { info.omtale = omtale }
                    gjenstar -= 1
                case .discogs(let detaljer):
                    venterPaDiscogs.remove(releaseId)
                    gjenstar -= 1
                    if let detaljer {
                        discogsOk = true
                        info.sjangre = detaljer.genres ?? []
                        info.stiler = detaljer.styles ?? []
                        info.spor = (detaljer.tracklist ?? [])
                            .filter { ($0.type_ ?? "track") == "track" }
                            .map { Albuminfo.Spor(posisjon: $0.position ?? "", tittel: $0.title ?? "", varighet: $0.duration ?? "") }
                        info.merknader = Albuminfolager.rensMerknader(detaljer.notes)
                    }
                case .tidsavbrudd:
                    gruppe.cancelAll()
                    break lopp
                }
                if wikiOk || discogsOk {
                    alle[releaseId] = info
                }
                if gjenstar == 0 {
                    gruppe.cancelAll()
                    break lopp
                }
            }
        }

        if wikiOk || discogsOk {
            info.discogsMangler = discogs != nil && !discogsOk
            alle[releaseId] = info
            lagre()
        } else if alle[releaseId] == nil {
            // Trolig ingen dekning. Kan prøves igjen med knappen.
            feilet.insert(releaseId)
        }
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
