import Foundation
import Observation

/// Kjente albumlister (Rolling Stone 500, 1001 album du må høre før du dør) med merker på
/// platene dine. Listene følger med appen i lister.json, hentet fra MusicBrainz.
@Observable
final class Albumlister {
    struct Oppforing: Decodable, Hashable {
        let artist: String
        let album: String
        let nr: Int?
        let aar: String?
        let master: Int?
    }

    struct Liste: Decodable, Identifiable {
        let id: String
        let navn: String
        let kort: String
        let album: [Oppforing]

        /// Navn som får plass på et kort, f.eks. «1001 album».
        var kortnavn: String {
            if let r = navn.range(of: " du ") { return String(navn[..<r.lowerBound]) }
            return navn
        }
    }

    /// Ett treff: platen står på listen, eventuelt med plassering.
    struct Treff: Hashable, Identifiable {
        let listeId: String
        let kort: String
        let navn: String
        let nr: Int?
        let indeks: Int

        var id: String { "\(listeId):\(indeks)" }
        var merke: String { nr.map { "\(kort) #\($0)" } ?? kort }
    }

    private(set) var lister: [Liste] = []
    private var etterMaster: [Int: [Treff]] = [:]
    private var etterTekst: [String: [Treff]] = [:]

    init() {
        // lister.json (fra MusicBrainz) og liste-*.json (for eksempel Norske albumklassikere).
        struct Fil: Decodable { let lister: [Liste] }
        let filer = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent == "lister.json" || $0.lastPathComponent.hasPrefix("liste-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for url in filer {
            guard let data = try? Data(contentsOf: url),
                  let fil = try? JSONDecoder().decode(Fil.self, from: data) else { continue }
            lister += fil.lister
        }
        for liste in lister {
            for (i, album) in liste.album.enumerated() {
                let treff = Treff(listeId: liste.id, kort: liste.kort, navn: liste.navn, nr: album.nr, indeks: i)
                if let master = album.master {
                    etterMaster[master, default: []].append(treff)
                }
                etterTekst[Albumlister.tekstnokkel(album.artist, album.album), default: []].append(treff)
            }
        }
    }

    static func tekstnokkel(_ artist: String, _ album: String) -> String {
        "\(Tekst.normaliser(artist))|\(Tekst.normaliser(album))"
    }

    /// Listene platen står på. Discogs-masteren først, ellers artist og tittel.
    func treff(master: Int?, artist: String, album: String) -> [Treff] {
        var resultat: [Treff] = []
        if let master, let funnet = etterMaster[master] {
            resultat = funnet
        }
        if !album.isEmpty, let funnet = etterTekst[Albumlister.tekstnokkel(artist, album)] {
            for t in funnet where !resultat.contains(where: { $0.listeId == t.listeId }) {
                resultat.append(t)
            }
        }
        return resultat.sorted { $0.listeId < $1.listeId }
    }

    func treff(for plate: Samlingsplate) -> [Treff] {
        treff(master: plate.masterId, artist: plate.artist, album: plate.album)
    }

    func treff(for funn: Funn) -> [Treff] {
        treff(master: funn.treff?.masterId, artist: funn.artist, album: funn.album)
    }

    /// Hvilke oppføringer på listen du eier, med platen i samlingen.
    func eide(_ liste: Liste, i plater: [Samlingsplate]) -> [Int: Samlingsplate] {
        var eide: [Int: Samlingsplate] = [:]
        for plate in plater {
            for t in treff(for: plate) where t.listeId == liste.id && eide[t.indeks] == nil {
                eide[t.indeks] = plate
            }
        }
        return eide
    }
}
