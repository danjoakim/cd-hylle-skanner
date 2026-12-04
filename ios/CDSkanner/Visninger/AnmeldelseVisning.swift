import SwiftUI

/// Full skrivevisning for en anmeldelse, så lang du vil. Lagres mens du skriver.
struct AnmeldelseVisning<Plate: Vurderbar>: View {
    let funn: Plate

    @Environment(Vurderinger.self) private var vurderinger
    @State private var tekst = ""
    @State private var lastet = false
    @FocusState private var skriver: Bool

    private var antallOrd: Int {
        tekst.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(funn.album.isEmpty ? "Ukjent album" : funn.album)
                    .font(.title2.weight(.bold))
                Text(funn.artist)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(1...6, id: \.self) { verdi in
                    let valgt = vurderinger.terning(for: funn) == verdi
                    Button {
                        vurderinger.settTerning(verdi, for: funn)
                    } label: {
                        Image(systemName: valgt ? "die.face.\(verdi).fill" : "die.face.\(verdi)")
                            .font(.system(size: 28))
                            .foregroundStyle(valgt ? Color.aksent : Color.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Terningkast \(verdi)")
                    .accessibilityAddTraits(valgt ? .isSelected : [])
                }
            }

            ZStack(alignment: .topLeading) {
                if tekst.isEmpty {
                    Text("Skriv så mye du vil: hva du likte, hva som skuffet, beste spor, hvordan den står seg i dag …")
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $tekst)
                    .focused($skriver)
                    .scrollContentBackground(.hidden)
            }
            .padding(8)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            Text(antallOrd == 1 ? "1 ord" : "\(antallOrd) ord")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .navigationTitle("Anmeldelse")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                HStack {
                    Spacer()
                    Button("Ferdig") { skriver = false }
                }
            }
        }
        .onAppear {
            guard !lastet else { return }
            lastet = true
            tekst = vurderinger.vurdering(for: funn)?.kommentar ?? ""
            if tekst.isEmpty { skriver = true }
        }
        .onChange(of: tekst) { _, ny in
            vurderinger.settKommentar(ny, for: funn)
        }
    }
}
