import SwiftUI

struct OnskelisteVisning: View {
    @Environment(Onskeliste.self) private var onskeliste
    @Environment(\.dismiss) private var lukk

    @State private var nyArtist = ""
    @State private var nyttAlbum = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Artist", text: $nyArtist)
                    TextField("Album (valgfritt)", text: $nyttAlbum)
                    Button("Legg til") {
                        onskeliste.leggTil(artist: nyArtist, album: nyttAlbum)
                        nyArtist = ""
                        nyttAlbum = ""
                    }
                    .disabled(nyArtist.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    Text("Uten album matcher alle plater med artisten. Små skrivefeil i lesingen tåles.")
                }

                Section("Ser etter (\(onskeliste.elementer.count))") {
                    ForEach(onskeliste.elementer) { element in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(element.artist)
                            Text(element.album.isEmpty ? "Alle album" : element.album)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { indekser in
                        onskeliste.fjern(at: indekser)
                    }
                }
            }
            .navigationTitle("Ønskeliste")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { lukk() }
                }
            }
        }
    }
}
