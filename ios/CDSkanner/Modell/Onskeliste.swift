import Foundation
import Observation

struct OnskeElement: Identifiable, Codable, Hashable {
    var id = UUID()
    var artist: String
    var album: String
}

/// Artister (eventuelt bestemte album) du ser etter. Lagres lokalt på telefonen.
@Observable
final class Onskeliste {
    var elementer: [OnskeElement] = []

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("onskeliste.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode([OnskeElement].self, from: data) {
            elementer = lagret
        } else {
            // Startliste fra Python-prototypen.
            elementer = [
                OnskeElement(artist: "Vamp", album: ""),
                OnskeElement(artist: "Sissel", album: ""),
                OnskeElement(artist: "16 Horsepower", album: ""),
                OnskeElement(artist: "Melissa Horn", album: ""),
            ]
        }
    }

    func leggTil(artist: String, album: String = "") {
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty else { return }
        let finnes = elementer.contains {
            Tekst.normaliser($0.artist) == Tekst.normaliser(a) && Tekst.normaliser($0.album) == Tekst.normaliser(b)
        }
        guard !finnes else { return }
        elementer.append(OnskeElement(artist: a, album: b))
        lagre()
    }

    func fjern(at indekser: IndexSet) {
        elementer.remove(atOffsets: indekser)
        lagre()
    }

    func inneholderArtist(_ artist: String) -> Bool {
        elementer.contains { $0.album.isEmpty && Tekst.likhet($0.artist, artist) >= 0.85 }
    }

    func treffer(_ funn: Funn) -> Bool {
        elementer.contains { element in
            let artistLik = [funn.artist, funn.lestArtist].contains {
                !$0.isEmpty && Tekst.likhet($0, element.artist) >= 0.85
            }
            guard artistLik else { return false }
            if element.album.isEmpty { return true }
            return [funn.album, funn.lestAlbum].contains {
                !$0.isEmpty && Tekst.likhet($0, element.album) >= 0.8
            }
        }
    }

    private func lagre() {
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(elementer) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
