import SwiftUI

/// Én plate i samlingen: omslag, detaljer, terningkast og anmeldelse.
struct SamlingsplateVisning: View {
    let id: UUID

    @Environment(Samling.self) private var samling
    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Albumlister.self) private var albumlister
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Skanner.self) private var skanner
    @Environment(\.dismiss) private var lukk
    @State private var rediger = false
    @State private var byttUtgave = false
    @State private var velgUtgave = false
    @State private var bekrefter = false
    @State private var utgavebeskjed: String?
    @State private var bekreftFjern = false

    var body: some View {
        if let plate = samling.plater.first(where: { $0.id == id }) {
            innhold(plate)
        } else {
            ContentUnavailableView("Fjernet fra samlingen", systemImage: "opticaldisc")
        }
    }

    private func innhold(_ plate: Samlingsplate) -> some View {
        List {
            Section {
                PlateOmslag(plate: plate, hjorne: 0)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                LabeledContent("Artist", value: plate.artist.isEmpty ? "–" : plate.artist)
                LabeledContent("Album", value: plate.album.isEmpty ? "–" : plate.album)
                if !plate.format.isEmpty {
                    LabeledContent("Format", value: plate.format)
                }
                if let aar = plate.aar {
                    LabeledContent("År", value: aar)
                }
                if let kode = plate.strekkode {
                    LabeledContent("Strekkode", value: kode)
                }
                LabeledContent("Lagt til", value: plate.lagtTil.formatted(date: .abbreviated, time: .omitted))
                if let side = plate.discogsSide {
                    Link(destination: side) {
                        Label("Åpne på Discogs", systemImage: "safari")
                    }
                }
            }

            if plate.releaseId != nil {
                utgaveseksjon(plate)
            }

            ListeSeksjon(treff: albumlister.treff(for: plate))

            if let release = plate.releaseId {
                AlbuminfoSeksjon(releaseId: release, masterId: plate.masterId)
            }

            TerningSeksjon(plate: plate)

            KritikerSeksjon(plate: plate, aar: plate.aar)

            Section {
                Button(role: .destructive) {
                    bekreftFjern = true
                } label: {
                    Label("Fjern fra samlingen", systemImage: "trash")
                }
            } footer: {
                Text("Fjernes bare i appen, ikke på Discogs. Terningkastet og anmeldelsen beholdes.")
            }
        }
        .hentAlbuminfo(releaseId: plate.releaseId, masterId: plate.masterId)
        .navigationTitle(plate.album.isEmpty ? plate.artist : plate.album)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Rediger") { rediger = true }
            }
        }
        .sheet(isPresented: $rediger) {
            NyPlateVisning(plate: plate)
        }
        .sheet(isPresented: $velgUtgave) {
            UtgavevelgerVisning(plateId: plate.id)
        }
        .fullScreenCover(isPresented: $byttUtgave) {
            StrekkodeVisning(samlingsmodus: true, erstatter: plate.id)
        }
        .confirmationDialog("Fjerne platen fra samlingen?", isPresented: $bekreftFjern, titleVisibility: .visible) {
            Button("Fjern", role: .destructive) {
                samling.fjern(plate.id)
                lukk()
            }
        }
    }
}

extension SamlingsplateVisning {
    @ViewBuilder
    func utgaveseksjon(_ plate: Samlingsplate) -> some View {
        Section {
            switch plate.utgaveBekreftet {
            case true?:
                Label(plate.strekkode != nil ? "Bekreftet med strekkode" : "Bekreftet",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.aksent)
            case false?:
                Label("Gjettet ut fra tittelen", systemImage: "questionmark.circle")
                    .foregroundStyle(Color.aksent)
            case nil:
                Label("Ikke bekreftet", systemImage: "questionmark.circle")
                    .foregroundStyle(.secondary)
            }
            if plate.utgaveBekreftet != true {
                Button {
                    bekrefter = true
                    Task {
                        utgavebeskjed = await samling.bekreftUtgave(plate.id, discogs: skanner.speilklient()).tekst
                        bekrefter = false
                    }
                } label: {
                    Label("Dette er riktig utgave", systemImage: "checkmark.circle")
                }
                .disabled(bekrefter)
            }
            if let utgavebeskjed {
                Text(utgavebeskjed).font(.footnote).foregroundStyle(.secondary)
            }
            if innstillinger.harDiscogs {
                Button {
                    velgUtgave = true
                } label: {
                    Label("Velg utgaven du har", systemImage: "list.bullet.rectangle")
                }
                Button {
                    byttUtgave = true
                } label: {
                    Label(plate.utgaveBekreftet == true ? "Feil utgave? Bipp strekkoden" : "Bipp strekkoden for riktig utgave",
                          systemImage: "barcode.viewfinder")
                }
            }
        } header: {
            Text("Utgave")
        } footer: {
            if plate.utgaveBekreftet == false {
                Text("Gjettede utgaver legges ikke på Discogs. Sjekk katalognummeret på platen mot «Åpne på Discogs» og trykk «Dette er riktig utgave», eller bipp strekkoden.")
            } else if innstillinger.harDiscogs && innstillinger.speilTilDiscogs {
                Text("Bipper du en annen utgave, byttes den ut her og i Discogs-samlingen din: den gamle fjernes og den riktige legges inn.")
            }
        }
    }
}

/// Terninger og lenke til anmeldelsen. Samme vurdering som når platen ble funnet i butikken.
struct TerningSeksjon<Plate: Vurderbar>: View {
    let plate: Plate
    @Environment(Vurderinger.self) private var vurderinger

    var body: some View {
        let valgt = vurderinger.terning(for: plate)
        Section {
            HStack(spacing: 0) {
                ForEach(1...6, id: \.self) { verdi in
                    Button {
                        vurderinger.settTerning(verdi, for: plate)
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
                AnmeldelseVisning(funn: plate)
            } label: {
                let tekst = vurderinger.vurdering(for: plate)?.kommentar ?? ""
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
}

/// Legg inn en plate for hånd, eller rediger en som finnes.
struct NyPlateVisning: View {
    var plate: Samlingsplate?

    @Environment(Samling.self) private var samling
    @Environment(\.dismiss) private var lukk

    @State private var artist = ""
    @State private var album = ""
    @State private var format = "CD"
    @State private var aar = ""
    @State private var lastet = false
    @State private var beskjed: String?

    private static let formater = ["CD", "LP", "Kassett", ""]

    private var kanLagres: Bool {
        !artist.trimmingCharacters(in: .whitespaces).isEmpty && !album.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Artist", text: $artist)
                    TextField("Album", text: $album)
                    Picker("Format", selection: $format) {
                        ForEach(NyPlateVisning.formater, id: \.self) { valg in
                            Text(valg.isEmpty ? "Annet" : valg).tag(valg)
                        }
                    }
                    TextField("År (valgfritt)", text: $aar)
                        .keyboardType(.numberPad)
                } footer: {
                    if let beskjed {
                        Text(beskjed).foregroundStyle(Color.aksent)
                    } else if plate == nil {
                        Text("Har platen strekkode, er det raskere å bippe den inn. Da kommer omslaget med.")
                    }
                }
            }
            .navigationTitle(plate == nil ? "Ny plate" : "Rediger plate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { lukk() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lagre", action: lagre)
                        .disabled(!kanLagres)
                }
            }
            .onAppear {
                guard !lastet, let plate else { return }
                lastet = true
                artist = plate.artist
                album = plate.album
                format = plate.format
                aar = plate.aar ?? ""
            }
        }
    }

    private func lagre() {
        let renArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let renAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        let renAar = aar.trimmingCharacters(in: .whitespaces)
        if var endret = plate {
            endret.artist = renArtist
            endret.album = renAlbum
            endret.format = format
            endret.aar = renAar.isEmpty ? nil : renAar
            samling.oppdater(endret)
            lukk()
            return
        }
        let ny = Samlingsplate(artist: renArtist, album: renAlbum, format: format, aar: renAar.isEmpty ? nil : renAar)
        if samling.plater.contains(where: { $0.tekstnokkel == ny.tekstnokkel && $0.format == ny.format }) {
            beskjed = "Du har allerede \(renAlbum) på \(format.isEmpty ? "dette formatet" : format)."
            return
        }
        samling.leggTil(ny)
        lukk()
    }
}
