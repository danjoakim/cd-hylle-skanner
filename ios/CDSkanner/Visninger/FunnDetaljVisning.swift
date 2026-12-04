import SwiftUI

struct FunnDetaljVisning: View {
    let id: UUID

    @Environment(Skanner.self) private var skanner
    @Environment(Onskeliste.self) private var onskeliste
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

            if funn.strekkode == nil {
                Section("Lest fra ryggen") {
                    LabeledContent("Artist", value: funn.lestArtist.isEmpty ? "–" : funn.lestArtist)
                    LabeledContent("Album", value: funn.lestAlbum.isEmpty ? "–" : funn.lestAlbum)
                    if let format = funn.lestFormat {
                        LabeledContent("Format", value: format)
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
        .navigationTitle(funn.album.isEmpty ? funn.artist : funn.album)
        .navigationBarTitleDisplayMode(.inline)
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
