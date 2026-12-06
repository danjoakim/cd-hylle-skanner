import SwiftUI

/// Velg utgaven du faktisk har, når appen har valgt feil (feil land, piratplate med samme
/// strekkode, singel i stedet for album …). Viser utgavene med samme strekkode og alle
/// utgavene av albumet, og bytter platen i samlingen (og på Discogs hvis det er slått på).
/// Kan også åpnes for et funn i jakten (resultatkortet etter bipp), som da byttes i listen.
struct UtgavevelgerVisning: View {
    enum Kilde: Hashable {
        case samling(UUID)
        case funn(UUID)
    }

    let kilde: Kilde

    init(plateId: UUID) { kilde = .samling(plateId) }
    init(funnId: UUID) { kilde = .funn(funnId) }

    @Environment(Samling.self) private var samling
    @Environment(Skanner.self) private var skanner
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(\.dismiss) private var lukk

    @State private var medStrekkode: [Utgave] = []
    @State private var alleUtgaver: [Utgave] = []
    @State private var henterStrekkode = false
    @State private var henterUtgaver = false
    @State private var feil: String?
    @State private var master: Int?
    @State private var nesteSide = 1
    @State private var flereSider = false
    /// Discogs-formatet utgavene filtreres på («CD», «Vinyl», «Cassette»), nil for alle.
    @State private var formatfilter: String?
    @State private var sok = ""
    @State private var valgt: Utgave?
    @State private var sokeresultat: [Utgave] = []
    @State private var soker = false
    @State private var bytter = false

    /// Platen det gjelder. For et funn lages en midlertidig samlingsplate, så resten av
    /// visningen (strekkode, master, format) virker likt.
    private var plate: Samlingsplate? {
        switch kilde {
        case .samling(let id):
            return samling.plater.first { $0.id == id }
        case .funn(let id):
            return skanner.funn.first { $0.id == id }.map(Samlingsplate.init(funn:))
        }
    }

    private var erFunn: Bool {
        if case .funn = kilde { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            List {
                if let plate {
                    Section {
                        PlateRad(plate: plate)
                    } header: {
                        Text(erFunn ? "Skannet" : "Nå i samlingen")
                    }
                }

                if let feil {
                    Text("Fikk ikke hentet utgavene: \(feil)").foregroundStyle(Color.aksent)
                }

                // Feil album helt? Søk på Discogs med teksten i søkefeltet.
                if !sok.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        Button {
                            Task { await sokPaDiscogs() }
                        } label: {
                            Label("Søk på Discogs etter «\(sok)»", systemImage: "magnifyingglass")
                        }
                        .disabled(soker)
                        if soker { ventelinje("Søker …") }
                        ForEach(sokeresultat) { rad($0) }
                    } header: {
                        Text("Søk på Discogs")
                    } footer: {
                        Text("For eksempel «Pink Floyd Division Bell» eller katalognummeret «CD EMD 1055».")
                    }
                }

                // Vises med en gang de kommer: strekkodesøket er raskt, utgavelisten tregere.
                let kode = filtrert(medStrekkode)
                if henterStrekkode || !kode.isEmpty {
                    Section {
                        if henterStrekkode { ventelinje("Henter utgaver med samme strekkode …") }
                        ForEach(kode) { rad($0) }
                    } header: {
                        Text("Samme strekkode (\(kode.count))")
                    } footer: {
                        Text("Uoffisielle utgaver er ofte piratplater som har kopiert strekkoden.")
                    }
                }

                let resten = filtrert(alleUtgaver.filter { u in !medStrekkode.contains { $0.id == u.id } })
                Section {
                    ForEach(resten) { rad($0) }
                    if henterUtgaver {
                        ventelinje("Henter utgaver av albumet …")
                    } else if flereSider {
                        Button("Hent flere utgaver") { Task { await hentSide() } }
                    } else if resten.isEmpty && !henterStrekkode {
                        Text(sok.isEmpty ? "Fant ingen flere utgaver." : "Ingen utgaver passer «\(sok)».")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(formatfilter.map { "Utgaver av albumet på \($0 == "Vinyl" ? "LP" : $0 == "Cassette" ? "kassett" : $0)" }
                         ?? "Alle utgaver av albumet")
                } footer: {
                    if formatfilter != nil, master != nil {
                        Button("Vis alle formater") {
                            formatfilter = nil
                            alleUtgaver = []
                            nesteSide = 1
                            Task { await hentSide() }
                        }
                        .font(.footnote)
                    }
                }
            }
            .searchable(text: $sok, prompt: "Filtrer, eller søk på Discogs")
            .navigationTitle("Velg utgave")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { lukk() }
                }
            }
            .task { await hentUtgaver() }
            .confirmationDialog(bekreftTittel, isPresented: Binding(get: { valgt != nil }, set: { if !$0 { valgt = nil } }),
                                titleVisibility: .visible, presenting: valgt) { utgave in
                Button("Bytt til denne utgaven") { bytt(til: utgave) }
            } message: { _ in
                if erFunn {
                    Text("Platen byttes i listen. Hvis den ble lagt rett i samlingen, byttes den der også.")
                } else if skanner.speilklient() != nil {
                    Text("Den gamle utgaven fjernes fra Discogs-samlingen din, og denne legges inn. Terningkast og anmeldelse beholdes.")
                } else {
                    Text("Terningkast og anmeldelse beholdes.")
                }
            }
            .overlay {
                if bytter {
                    ProgressView("Bytter utgave …")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var bekreftTittel: String {
        guard let valgt else { return "" }
        return "Bytte til \(valgt.beskrivelse)?"
    }

    private func rad(_ utgave: Utgave) -> some View {
        let erNaa = utgave.id == plate?.releaseId
        return Button {
            if !erNaa { valgt = utgave }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                AsyncImage(url: utgave.treff.miniatyr) { bilde in
                    bilde.resizable().scaledToFill()
                } placeholder: {
                    Color(.secondarySystemBackground)
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 3) {
                    Text(utgave.beskrivelse.isEmpty ? utgave.treff.album : utgave.beskrivelse)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    let selskap = [utgave.plateselskap, utgave.katalognummer]
                        .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " – ")
                    if !selskap.isEmpty {
                        Text(selskap).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if erNaa {
                            Text("Din nå").merke(Color.aksent)
                        }
                        if utgave.uoffisiell {
                            Text("Uoffisiell").merke(.red)
                        }
                        if let eiere = utgave.eiere {
                            Text("\(eiere) eier den på Discogs").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .disabled(erNaa || bytter)
    }

    private func filtrert(_ utgaver: [Utgave]) -> [Utgave] {
        let ord = sok.lowercased().split(separator: " ").map(String.init)
        guard !ord.isEmpty else { return utgaver }
        return utgaver.filter { u in
            let tekst = [u.beskrivelse, u.plateselskap ?? "", u.katalognummer ?? "", u.treff.album]
                .joined(separator: " ").lowercased()
            return ord.allSatisfy { tekst.contains($0) }
        }
    }

    /// Offisielle først, så samme format som platen, så flest eiere.
    private func sortert(_ utgaver: [Utgave]) -> [Utgave] {
        let format = plate?.format ?? ""
        return utgaver.sorted { a, b in
            if a.uoffisiell != b.uoffisiell { return !a.uoffisiell }
            let aFormat = Formatvalg.merke(for: a.treff.format.first ?? "") == format
            let bFormat = Formatvalg.merke(for: b.treff.format.first ?? "") == format
            if aFormat != bFormat { return aFormat }
            return (a.eiere ?? 0) > (b.eiere ?? 0)
        }
    }

    private func erSamleplate(_ u: Utgave) -> Bool {
        u.treff.artist.lowercased() == "various" || u.treff.format.contains("Compilation")
    }

    private func ventelinje(_ tekst: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(tekst).foregroundStyle(.secondary)
        }
    }

    private func hentUtgaver() async {
        guard let plate else { return }
        guard innstillinger.harDiscogs else {
            feil = "Utgavevelgeren trenger Discogs-token."
            return
        }
        formatfilter = Formatvalg.discogsFormat(forLest: plate.format)
        // En piratsamler («Various») i samlingen skal ikke styre hvilke utgaver som vises.
        master = plate.artist.lowercased() == "various" ? nil : plate.masterId
        henterUtgaver = true

        // Strekkodesøket og utgavelisten hentes samtidig, og vises hver for seg.
        await withTaskGroup(of: Void.self) { gruppe in
            if let kode = plate.strekkode {
                henterStrekkode = true
                gruppe.addTask { await hentStrekkode(kode) }
            }
            if master != nil {
                gruppe.addTask { await hentSide() }
            }
        }
        // Uten master: bruk masteren fra strekkodetreffet, ellers søk på artist og tittel.
        if master == nil {
            // Også uoffisielle treff: en piratkopi av Division Bell hører fortsatt til Division Bell.
            let fraKode = medStrekkode.first(where: { !$0.uoffisiell && $0.treff.masterId != nil })?.treff.masterId
                ?? medStrekkode.first(where: { $0.treff.masterId != nil && !erSamleplate($0) })?.treff.masterId
            if let fraKode {
                master = fraKode
                await hentSide()
            } else if !plate.album.isEmpty {
                do {
                    alleUtgaver = sortert(try await skanner.discogsKlient()
                        .utgaverMedTittel(artist: plate.artist, album: plate.album))
                } catch {
                    feil = error.localizedDescription
                }
            }
        }
        henterUtgaver = false
    }

    @MainActor
    private func sokPaDiscogs() async {
        soker = true
        defer { soker = false }
        do {
            sokeresultat = sortert(try await skanner.discogsKlient().sokUtgaver(sok))
        } catch {
            feil = error.localizedDescription
        }
    }

    @MainActor
    private func hentStrekkode(_ kode: String) async {
        do {
            medStrekkode = sortert(try await skanner.discogsKlient().utgaverMedStrekkode(kode))
        } catch {
            feil = error.localizedDescription
        }
        henterStrekkode = false
    }

    @MainActor
    private func hentSide() async {
        guard let master, let plate else { return }
        henterUtgaver = true
        defer { henterUtgaver = false }
        do {
            // Utgavelisten har ikke artistnavn. Ta det fra strekkodetreffet på samme album,
            // ikke fra «Various» hvis det er en piratsamler som ligger i samlingen nå.
            let artist = medStrekkode.first(where: { $0.treff.masterId == master && !$0.treff.artist.isEmpty })?.treff.artist
                ?? (plate.artist.lowercased() == "various" ? "" : plate.artist)
            let svar = try await skanner.discogsKlient()
                .versjoner(master: master, artist: artist, format: formatfilter, side: nesteSide)
            alleUtgaver = sortert(alleUtgaver + svar.utgaver.filter { u in !alleUtgaver.contains { $0.id == u.id } })
            flereSider = svar.flereSider
            nesteSide += 1
        } catch {
            feil = error.localizedDescription
        }
    }

    private func bytt(til utgave: Utgave) {
        bytter = true
        Task {
            switch kilde {
            case .samling(let id):
                _ = await samling.byttUtgave(id, til: utgave.treff, strekkode: nil,
                                             discogs: skanner.speilklient(), fjernGammelPaDiscogs: true)
            case .funn(let id):
                let gammel = skanner.funn.first { $0.id == id }
                skanner.byttUtgave(id, til: utgave.treff)
                // Ble platen lagt rett i samlingen fra denne strekkoden, rettes den der også.
                if let kode = gammel?.strekkode, let gammelRelease = gammel?.treff?.releaseId,
                   let iSamlingen = samling.plater.first(where: { $0.releaseId == gammelRelease && $0.strekkode == kode }) {
                    _ = await samling.byttUtgave(iSamlingen.id, til: utgave.treff, strekkode: nil,
                                                 discogs: skanner.speilklient(), fjernGammelPaDiscogs: true)
                }
            }
            bytter = false
            lukk()
        }
    }
}

private extension Text {
    func merke(_ farge: Color) -> some View {
        self.font(.caption2.weight(.bold))
            .foregroundStyle(farge)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(Capsule().stroke(farge.opacity(0.6), lineWidth: 1))
    }
}
