import Foundation
import Observation

/// Norske terningkast per album, hentet når du ber om det og lagret på telefonen.
@MainActor
@Observable
final class Kritikere {
    struct Oppslag: Codable {
        var karakterer: [Kritikerkarakter]
        var hentet: Date
    }

    private(set) var alle: [String: Oppslag] = [:]
    private(set) var henter: Set<String> = []
    private(set) var feil: [String: String] = [:]

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("kritikere.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode([String: Oppslag].self, from: data) {
            alle = lagret
        }
    }

    /// Samme nøkkel som vurderingene, så karakterene gjelder albumet uansett utgave.
    func oppslag(for plate: some Vurderbar) -> Oppslag? {
        alle[Vurderinger.nokkel(for: plate)]
    }

    func soker(_ plate: some Vurderbar) -> Bool { henter.contains(Vurderinger.nokkel(for: plate)) }
    func feilmelding(for plate: some Vurderbar) -> String? { feil[Vurderinger.nokkel(for: plate)] }

    func finn(for plate: some Vurderbar, aar: String?, innstillinger: Innstillinger) async {
        let nokkel = Vurderinger.nokkel(for: plate)
        guard !henter.contains(nokkel) else { return }
        henter.insert(nokkel)
        feil[nokkel] = nil
        defer { henter.remove(nokkel) }
        do {
            let karakterer = try await Anmelderklient.finn(
                artist: plate.artist, album: plate.album, aar: aar,
                nokkel: innstillinger.geminiNokkel, modell: innstillinger.geminiModell)
            alle[nokkel] = Oppslag(karakterer: karakterer.sorted { $0.terning > $1.terning }, hentet: Date())
            lagre()
        } catch {
            feil[nokkel] = error.localizedDescription
        }
    }

    private func lagre() {
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(alle) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}
