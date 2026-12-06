import SwiftUI

/// Full skrivevisning for en anmeldelse, så lang du vil. Lagres mens du skriver.
struct AnmeldelseVisning<Plate: Vurderbar>: View {
    let funn: Plate

    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Innstillinger.self) private var innstillinger
    @State private var tekst = ""
    @State private var sender = false
    @State private var sendebeskjed: String?
    @State private var sendefeil = false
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

            HStack {
                Text(antallOrd == 1 ? "1 ord" : "\(antallOrd) ord")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                nettsideknapp
            }
            if let sendebeskjed {
                Text(sendebeskjed)
                    .font(.footnote)
                    .foregroundStyle(sendefeil ? Color.aksent : .secondary)
            }
            if let id = vurderinger.vurdering(for: funn)?.nettsideId, innstillinger.harNettside,
               let lenke = klient.redigeringslenke(id: id) {
                Link("Åpne utkastet i WordPress", destination: lenke)
                    .font(.footnote.weight(.semibold))
            }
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

    private var klient: Nettsideklient {
        Nettsideklient(adresse: innstillinger.nettside, bruker: innstillinger.nettsideBruker,
                       passord: innstillinger.nettsidePassord)
    }

    @ViewBuilder
    private var nettsideknapp: some View {
        if innstillinger.harNettside {
            let sendtFor = vurderinger.vurdering(for: funn)?.nettsideId != nil
            Button {
                send()
            } label: {
                if sender {
                    ProgressView()
                } else {
                    Label(sendtFor ? "Oppdater på nettsiden" : "Send til nettsiden", systemImage: "paperplane")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .disabled(sender || tekst.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else {
            Text("Nettside: legg inn i Innstillinger")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }

    private func send() {
        skriver = false
        sender = true
        sendebeskjed = nil
        let vurdering = vurderinger.vurdering(for: funn)
        let anmeldelse = Nettsideklient.Anmeldelse(
            artist: funn.artist, album: funn.album, aar: funn.plateaar, format: funn.plateformat,
            terning: vurdering?.terning, discogs: funn.discogslenke, tekst: tekst)
        Task {
            do {
                let id = try await klient.send(anmeldelse, eksisterendeId: vurdering?.nettsideId)
                let forste = vurdering?.nettsideId == nil
                vurderinger.settSendt(id: id, for: funn)
                sendefeil = false
                sendebeskjed = forste
                    ? "Sendt som utkast. Legg til bilde og publiser i WordPress."
                    : "Oppdatert på nettsiden."
            } catch {
                sendefeil = true
                sendebeskjed = error.localizedDescription
            }
            sender = false
        }
    }
}
