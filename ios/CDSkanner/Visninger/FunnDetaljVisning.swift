import SwiftUI

struct FunnDetaljVisning: View {
    let id: UUID

    @Environment(Skanner.self) private var skanner
    @Environment(Onskeliste.self) private var onskeliste
    @Environment(Samling.self) private var samling
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Albumlister.self) private var albumlister
    @State private var jobber = false
    @State private var beskjed: String?
    @Environment(\.dismiss) private var lukk

    var body: some View {
        if let funn = skanner.funn.first(where: { $0.id == id }) {
            innhold(funn)
        } else {
            ContentUnavailableView("Fjernet", systemImage: "opticaldisc")
        }
    }

    private func innhold(_ funn: Funn) -> some View {
        List {
            if let treff = funn.treff {
                Section {
                    if let omslag = treff.omslag ?? treff.miniatyr {
                        AsyncImage(url: omslag) { bilde in
                            bilde.resizable().scaledToFit()
                        } placeholder: {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 200)
                        }
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets())
                    }
                }

                Section("Discogs") {
                    LabeledContent("Artist", value: treff.artist)
                    LabeledContent("Album", value: treff.album)
                    if let aar = treff.aar {
                        LabeledContent("År", value: aar)
                    }
                    if let land = treff.land {
                        LabeledContent("Land", value: land)
                    }
                    if !treff.format.isEmpty {
                        LabeledContent("Format", value: treff.format.joined(separator: ", "))
                    }
                    if let pris = funn.pris {
                        LabeledContent("Billigste til salgs", value: pris.tekst ?? "Ingen til salgs")
                        if let antall = pris.antallTilSalgs {
                            LabeledContent("Til salgs nå", value: "\(antall)")
                        }
                    }
                    if funn.strekkode == nil && funn.lestKatalognummer == nil {
                        Text("Utgaven er valgt ut fra tittelen, så land, år og pris kan gjelde en annen utgave enn din. Strekkoden på baksiden gir riktig utgave.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if funn.antattSelvtitulert == true {
                        Text("Bare bandnavnet sto på ryggen, så appen antar at det er albumet med samme navn som bandet. Sjekk omslaget.")
                            .font(.footnote)
                            .foregroundStyle(Color.aksent)
                    }
                    if let kode = funn.strekkode {
                        LabeledContent("Strekkode", value: kode)
                        if let antall = funn.utgaverMedKoden, antall > 1 {
                            Text("\(antall) utgaver på Discogs har samme strekkode. Sjekk katalognummeret på plata mot Discogs.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let side = treff.side {
                        Link(destination: side) {
                            Label("Åpne på Discogs", systemImage: "safari")
                        }
                    }
                }
            } else {
                Section {
                    Text(statusforklaring(funn))
                        .foregroundStyle(.secondary)
                }
            }

            ListeSeksjon(treff: albumlister.treff(for: funn))

            if let treff = funn.treff {
                AlbuminfoSeksjon(releaseId: treff.releaseId, masterId: treff.masterId)
            }

            terningseksjon(funn)

            if !funn.album.isEmpty {
                KritikerSeksjon(plate: funn, aar: funn.treff?.aar)
            }

            if !funn.album.isEmpty {
                samlingsseksjon(funn)
            }

            if funn.strekkode == nil {
                Section("Lest fra ryggen") {
                    LabeledContent("Artist", value: funn.lestArtist.isEmpty ? "–" : funn.lestArtist)
                    LabeledContent("Album", value: funn.lestAlbum.isEmpty ? "–" : funn.lestAlbum)
                    if let format = funn.lestFormat {
                        LabeledContent("Format", value: format)
                    }
                    if let katalognummer = funn.lestKatalognummer {
                        LabeledContent("Katalognummer", value: katalognummer)
                    }
                    LabeledContent("Sikkerhet", value: funn.sikkerhet)
                    if funn.antallGangerSett > 1 {
                        LabeledContent("Sett", value: "\(funn.antallGangerSett) ganger")
                    }
                    if !funn.merknad.isEmpty {
                        Text(funn.merknad)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                if !funn.artist.isEmpty && !onskeliste.inneholderArtist(funn.artist) {
                    Button {
                        onskeliste.leggTil(artist: funn.artist)
                    } label: {
                        Label("Legg \(funn.artist) i ønskelisten", systemImage: "star")
                    }
                }
                Button(role: .destructive) {
                    skanner.fjern(funn.id)
                    lukk()
                } label: {
                    Label("Fjern (feillest)", systemImage: "trash")
                }
            }
        }
        .hentAlbuminfo(releaseId: funn.treff?.releaseId, masterId: funn.treff?.masterId)
        .navigationTitle(funn.album.isEmpty ? funn.artist : funn.album)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func terningseksjon(_ funn: Funn) -> some View {
        let valgt = vurderinger.terning(for: funn)
        return Section {
            HStack(spacing: 0) {
                ForEach(1...6, id: \.self) { verdi in
                    Button {
                        vurderinger.settTerning(verdi, for: funn)
                    } label: {
                        Image(systemName: verdi == valgt ? "die.face.\(verdi).fill" : "die.face.\(verdi)")
                            .font(.system(size: 34))
                            .foregroundStyle(verdi == valgt ? Color.aksent : Color.secondary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Terningkast \(verdi)")
                    .accessibilityAddTraits(verdi == valgt ? .isSelected : [])
                }
            }
            NavigationLink {
                AnmeldelseVisning(funn: funn)
            } label: {
                let tekst = vurderinger.vurdering(for: funn)?.kommentar ?? ""
                if tekst.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label("Skriv anmeldelse", systemImage: "square.and.pencil")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tekst)
                            .lineLimit(4)
                        Text("Les eller rediger anmeldelsen")
                            .font(.footnote)
                            .foregroundStyle(Color.aksent)
                    }
                }
            }
        } header: {
            Text("Din terning og anmeldelse")
        } footer: {
            Text("Gjelder albumet, uansett utgave. Trykk på samme terning igjen for å fjerne den.")
        }
    }

    @ViewBuilder
    private func samlingsseksjon(_ funn: Funn) -> some View {
        Section {
            switch samling.eierstatus(for: funn) {
            case .harUtgaven:
                Label("Denne utgaven er i samlingen din", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.aksent)
            case .harAlbumet:
                Label("Du har albumet fra før", systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(Color.aksent)
                leggISamlingKnapp(funn)
            case .nei:
                leggISamlingKnapp(funn)
            }
            if let treff = funn.treff, innstillinger.harDiscogs {
                Button {
                    utfor("Lagt i ønskelisten på Discogs") {
                        try await samling.leggIOnskeliste(treff, med: skanner.discogsKlient())
                    }
                } label: {
                    Label("Legg i ønskelisten på Discogs", systemImage: "heart")
                }
                .disabled(jobber)
            }
            if let beskjed {
                Text(beskjed)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Min samling")
        }
    }

    private func leggISamlingKnapp(_ funn: Funn) -> some View {
        Button {
            jobber = true
            beskjed = nil
            Task {
                beskjed = await samling.leggInn(Samlingsplate(funn: funn), discogs: skanner.speilklient()).tekst
                jobber = false
            }
        } label: {
            Label("Legg i samlingen", systemImage: "plus.circle")
        }
        .disabled(jobber)
    }

    private func utfor(_ ferdigtekst: String, _ handling: @escaping () async throws -> Void) {
        jobber = true
        beskjed = nil
        Task {
            do {
                try await handling()
                beskjed = ferdigtekst
            } catch {
                beskjed = "Det gikk ikke: \(error.localizedDescription)"
            }
            jobber = false
        }
    }

    private func statusforklaring(_ funn: Funn) -> String {
        switch funn.status {
        case .venter, .soker: return "Sjekker Discogs …"
        case .bareArtist: return "Bare artisten kunne leses, så det er ikke slått opp et bestemt album."
        case .ikkeFunnet: return "Fant ingen sikker match på Discogs. Lesingen kan være feil, eller utgivelsen mangler i arkivet."
        case .ingenToken: return "Legg inn et Discogs-token under Innstillinger for å slå opp år, pris og omslag."
        case .feil: return "Discogs-oppslaget feilet. Det prøves igjen neste gang du lagrer innstillingene."
        case .funnet: return ""
        }
    }
}
