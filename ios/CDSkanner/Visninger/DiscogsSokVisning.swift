import SwiftUI

/// Legg inn plater uten strekkode: søk på Discogs (artist, tittel eller katalognummer)
/// og trykk på utgaven du har. Den regnes som bekreftet, siden du har valgt den selv.
struct DiscogsSokVisning: View {
    @Environment(Samling.self) private var samling
    @Environment(Skanner.self) private var skanner
    @Environment(\.dismiss) private var lukk

    @State private var sok = ""
    @State private var treff: [Utgave] = []
    @State private var soker = false
    @State private var feil: String?
    @State private var beskjed: (tekst: String, erVarsel: Bool)?
    @State private var lagtInn: Set<Int> = []

    var body: some View {
        NavigationStack {
            List {
                if let beskjed {
                    Label(beskjed.tekst, systemImage: beskjed.erVarsel ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(beskjed.erVarsel ? Color.aksent : Color(red: 0.184, green: 0.42, blue: 0.31))
                }
                if soker {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Søker på Discogs …").foregroundStyle(.secondary)
                    }
                }
                if let feil {
                    Text("Søket feilet: \(feil)").foregroundStyle(Color.aksent)
                }
                if treff.isEmpty && !soker {
                    Text("Søk på artist og tittel, gjerne med katalognummeret fra ryggen eller etiketten, for eksempel «Popol Vuh Stamina» eller «Polydor 2382 107».")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(treff) { utgave in
                    Button {
                        leggInn(utgave)
                    } label: {
                        rad(utgave)
                    }
                    .disabled(lagtInn.contains(utgave.id))
                }
            }
            .searchable(text: $sok, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Artist, tittel eller katalognummer")
            .onSubmit(of: .search) { Task { await sokNa() } }
            .navigationTitle("Søk etter plate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { lukk() }
                }
            }
        }
    }

    private func rad(_ utgave: Utgave) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: utgave.treff.miniatyr) { bilde in
                bilde.resizable().scaledToFill()
            } placeholder: {
                Color(.secondarySystemBackground)
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(utgave.treff.album).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                Text(utgave.treff.artist).font(.subheadline).foregroundStyle(.secondary)
                Text(utgave.beskrivelse).font(.caption).foregroundStyle(.secondary)
                let selskap = [utgave.plateselskap, utgave.katalognummer]
                    .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " – ")
                if !selskap.isEmpty {
                    Text(selskap).font(.caption).foregroundStyle(.secondary)
                }
                if utgave.uoffisiell {
                    Text("Uoffisiell utgave").font(.caption2.weight(.bold)).foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
            if lagtInn.contains(utgave.id) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.aksent)
            }
        }
    }

    private func sokNa() async {
        let tekst = sok.trimmingCharacters(in: .whitespaces)
        guard !tekst.isEmpty else { return }
        soker = true
        feil = nil
        defer { soker = false }
        do {
            // Offisielle utgaver først.
            treff = try await skanner.discogsKlient().sokUtgaver(tekst).sorted { !$0.uoffisiell && $1.uoffisiell }
        } catch {
            feil = error.localizedDescription
        }
    }

    private func leggInn(_ utgave: Utgave) {
        var plate = Samlingsplate(treff: utgave.treff)
        plate.utgaveBekreftet = true
        Task {
            beskjed = await samling.leggInn(plate, discogs: skanner.speilklient())
            if beskjed?.erVarsel == false || beskjed?.tekst == "Du har denne fra før" {
                lagtInn.insert(utgave.id)
            }
        }
    }
}
