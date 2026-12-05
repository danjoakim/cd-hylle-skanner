import SwiftUI

/// Din terning ved siden av terningkastene fra norske anmeldere.
struct KritikerSeksjon<Plate: Vurderbar>: View {
    let plate: Plate
    var aar: String?

    @Environment(Kritikere.self) private var kritikere
    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Innstillinger.self) private var innstillinger

    var body: some View {
        Section {
            HStack {
                Text("Du").fontWeight(.semibold)
                Spacer()
                if let egen = vurderinger.terning(for: plate) {
                    terning(egen, egen: true)
                } else {
                    Text("Ingen terning ennå").foregroundStyle(.secondary)
                }
            }

            if let oppslag = kritikere.oppslag(for: plate) {
                ForEach(oppslag.karakterer) { karakter in
                    Link(destination: karakter.lenke) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(karakter.medium).foregroundStyle(Color.primary)
                                if let aar = karakter.aar {
                                    Text(aar).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            terning(karakter.terning, egen: false)
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                if oppslag.karakterer.isEmpty {
                    Text("Fant ingen norske terningkast for dette albumet.")
                        .foregroundStyle(.secondary)
                }
            }

            if kritikere.soker(plate) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Søker etter norske anmeldelser … Kan ta opptil et minutt.").foregroundStyle(.secondary)
                }
            } else {
                Button {
                    Task { await kritikere.finn(for: plate, aar: aar, innstillinger: innstillinger) }
                } label: {
                    Label(kritikere.oppslag(for: plate) == nil ? "Finn norske terningkast" : "Søk på nytt",
                          systemImage: "magnifyingglass")
                }
                .disabled(innstillinger.geminiNokkel.isEmpty || plate.album.isEmpty)
            }

            if let feil = kritikere.feilmelding(for: plate) {
                Text("Søket feilet: \(feil)")
                    .font(.footnote)
                    .foregroundStyle(Color.aksent)
            }
        } header: {
            Text("Norske anmeldere")
        } footer: {
            if innstillinger.geminiNokkel.isEmpty {
                Text("Søket bruker Gemini med Google-søk, så det trengs en Gemini-nøkkel.")
            } else {
                Text("Prøveversjon. Søket gjøres med Gemini og Google. Trykk på en anmelder for å sjekke at karakteren stemmer.")
            }
        }
    }

    private func terning(_ verdi: Int, egen: Bool) -> some View {
        Image(systemName: "die.face.\(verdi).fill")
            .font(.title2)
            .foregroundStyle(egen ? Color.aksent : Color.primary.opacity(0.75))
            .accessibilityLabel("Terningkast \(verdi)")
    }
}
