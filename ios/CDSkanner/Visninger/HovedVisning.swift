import PhotosUI
import SwiftUI
import UIKit

struct HovedVisning: View {
    @Environment(Skanner.self) private var skanner
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Onskeliste.self) private var onskeliste
    @Environment(Samling.self) private var samling
    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Albumlister.self) private var albumlister

    @State private var visKamera = false
    @State private var visStrekkode = false
    /// Hva som mangler når en knapp trykkes før innstillingene er fylt ut.
    @State private var mangler: Mangler?

    private enum Mangler: String, Identifiable {
        case bildenokkel, discogs
        var id: String { rawValue }
        var tittel: String {
            switch self {
            case .bildenokkel: return "Mangler API-nøkkel"
            case .discogs: return "Mangler Discogs-token"
            }
        }
        var melding: String {
            switch self {
            case .bildenokkel: return "For å lese platene på bildet trenger appen en nøkkel til bildemodellen (Gemini eller Mistral)."
            case .discogs: return "For å slå opp strekkoder trenger appen et Discogs-token. Du lager det gratis på discogs.com under Settings → Developers."
            }
        }
    }
    @State private var visInnstillinger = false
    @State private var bekreftNyOkt = false
    @State private var valgteBilder: [PhotosPickerItem] = []
    /// Bilderullen ligger i ⋯-menyen: nyttig for testing hjemme og i simulatoren, men ikke i butikken.
    @State private var visBildevelger = false

    private var kameraFinnes: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    private var formatBinding: Binding<Formatvalg> {
        Binding(get: { innstillinger.formatvalg }, set: { innstillinger.settFormat($0) })
    }

    /// Formatmerket i listen trengs bare når alle formater er med.
    private var visFormat: Bool { innstillinger.formatvalg == .alle }

    /// Ønskelisten ligger i bakgrunnen: et funn får stjerne bare hvis du ikke har albumet fra før.
    private func erOnsket(_ funn: Funn) -> Bool {
        onskeliste.treffer(funn) && samling.eierstatus(for: funn) == .nei
    }

    private var sorterteFunn: [Funn] {
        skanner.funn.sorted {
            $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending
        }
    }

    /// Funn fra ønskelisten står øverst, for seg.
    private var onskeFunn: [Funn] { sorterteFunn.filter(erOnsket) }
    private var vanligeFunn: [Funn] { sorterteFunn.filter { !erOnsket($0) } }
    private var onskeIder: Set<UUID> { Set(onskeFunn.map(\.id)) }
    /// Ønskefunn det allerede er plinget for.
    @State private var plinget: Set<UUID>?

    private func funnlenke(_ funn: Funn) -> some View {
        NavigationLink(value: funn.id) {
            FunnRad(funn: funn, erOnsket: erOnsket(funn), visFormat: visFormat,
                    eier: samling.eierstatus(for: funn), terning: vurderinger.terning(for: funn),
                    lister: albumlister.treff(for: funn))
        }
        .swipeActions {
            Button("Fjern", role: .destructive) {
                skanner.fjern(funn.id)
            }
        }
    }

    /// Ett pling per nytt ønskefunn. Funnene som lå der da appen startet, plinger ikke.
    private func plingForNye(_ ider: Set<UUID>) {
        guard let tidligere = plinget else {
            plinget = ider
            return
        }
        for _ in ider.subtracting(tidligere) {
            Bipper.delt.pling(medLyd: innstillinger.bippelyd)
        }
        plinget = tidligere.union(ider)
    }

    var body: some View {
        NavigationStack {
            List {
                if !innstillinger.harBildeNokkel {
                    Section {
                        Button {
                            visInnstillinger = true
                        } label: {
                            Label("Legg inn API-nøkkel for å komme i gang", systemImage: "key.fill")
                        }
                    }
                }

                Section {
                    Picker("Leter etter", selection: formatBinding) {
                        ForEach(Formatvalg.allCases) { valg in
                            Text(valg.navn).tag(valg)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } header: {
                    Text("Leter etter")
                }

                if !skanner.bilder.isEmpty {
                    Section("Bilder i denne økten") {
                        Bildestripe()
                        if let hint = skanner.hint {
                            Text(hint)
                                .font(.footnote)
                                .foregroundStyle(Color.aksent)
                        }
                    }
                }

                if skanner.funn.isEmpty {
                    if skanner.bilder.isEmpty {
                        Section {
                            Tomtilstand()
                        }
                    }
                } else {
                    if !onskeFunn.isEmpty {
                        Section {
                            ForEach(onskeFunn) { funn in funnlenke(funn) }
                        } header: {
                            Label(onskeFunn.count == 1 ? "Fra ønskelisten!" : "Fra ønskelisten! (\(onskeFunn.count))",
                                  systemImage: "star.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.aksent)
                                .textCase(nil)
                        }
                    }
                    Section {
                        ForEach(vanligeFunn) { funn in funnlenke(funn) }
                    } header: {
                        HStack {
                            Text("Funnet (\(skanner.funn.count))")
                            Spacer()
                            Button("Tøm listen") { bekreftNyOkt = true }
                                .font(.subheadline.weight(.semibold))
                                .textCase(nil)
                        }
                    }
                }
            }
            .animation(.snappy, value: onskeIder)
            .onAppear { plingForNye(onskeIder) }
            .onChange(of: onskeIder) { _, ny in plingForNye(ny) }
            .navigationTitle("Skivejeger")
            .navigationDestination(for: UUID.self) { id in
                FunnDetaljVisning(id: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image("Logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .accessibilityLabel("Skivejeger")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: skanner.delbarTekst) {
                            Label("Del listen", systemImage: "square.and.arrow.up")
                        }
                        .disabled(skanner.funn.isEmpty)
                        Button {
                            visBildevelger = true
                        } label: {
                            Label("Bilde fra bilderullen", systemImage: "photo.on.rectangle")
                        }
                        .disabled(!innstillinger.harBildeNokkel)
                        Button(role: .destructive) {
                            bekreftNyOkt = true
                        } label: {
                            Label("Ny økt", systemImage: "trash")
                        }
                        Divider()
                        Button {
                            visInnstillinger = true
                        } label: {
                            Label("Innstillinger", systemImage: "gearshape")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                handlingsknapper
            }
            .confirmationDialog("Tømme listen og starte på nytt?", isPresented: $bekreftNyOkt, titleVisibility: .visible) {
                Button("Tøm listen", role: .destructive) {
                    skanner.nyOkt()
                }
            } message: {
                Text("Alle funn og bilder i denne økten fjernes. Ønskelisten beholdes.")
            }
            .fullScreenCover(isPresented: $visKamera) {
                Kamera { bilde in
                    skanner.leggTil([bilde])
                } ferdig: {
                    visKamera = false
                }
                .ignoresSafeArea()
            }
            .alert(item: $mangler) { hva in
                Alert(
                    title: Text(hva.tittel),
                    message: Text(hva.melding),
                    primaryButton: .default(Text("Gå til innstillinger")) { visInnstillinger = true },
                    secondaryButton: .cancel(Text("Ikke nå"))
                )
            }
            .fullScreenCover(isPresented: $visStrekkode) {
                StrekkodeVisning()
            }
            .sheet(isPresented: $visInnstillinger, onDismiss: {
                skanner.innstillingerEndret()
            }) {
                InnstillingerVisning()
            }
            .photosPicker(isPresented: $visBildevelger, selection: $valgteBilder, maxSelectionCount: 10, matching: .images)
            .onChange(of: valgteBilder) { _, nye in
                guard !nye.isEmpty else { return }
                Task {
                    var lastet: [UIImage] = []
                    for element in nye {
                        if let data = try? await element.loadTransferable(type: Data.self),
                           let bilde = UIImage(data: data) {
                            lastet.append(bilde)
                        }
                    }
                    valgteBilder = []
                    skanner.leggTil(lastet)
                }
            }
        }
    }

    private var handlingsknapper: some View {
        HStack(spacing: 10) {
            Button {
                if !innstillinger.harBildeNokkel {
                    mangler = .bildenokkel
                } else if kameraFinnes {
                    visKamera = true
                } else {
                    // Simulatoren har ikke kamera.
                    visBildevelger = true
                }
            } label: {
                Label(skanner.bilder.isEmpty ? "Ta bilde" : "Ta et bilde til", systemImage: "camera.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                if innstillinger.harDiscogs {
                    visStrekkode = true
                } else {
                    mangler = .discogs
                }
            } label: {
                Label("Strekkode", systemImage: "barcode.viewfinder")
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

// MARK: - Bildestripe

private struct Bildestripe: View {
    @Environment(Skanner.self) private var skanner

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(skanner.bilder) { jobb in
                    BildeMiniatyr(jobb: jobb)
                        .onTapGesture {
                            if case .feilet = jobb.tilstand {
                                skanner.provIgjen(jobb.id)
                            }
                        }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct BildeMiniatyr: View {
    let jobb: BildeJobb

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if let miniatyr = jobb.miniatyr {
                    Image(uiImage: miniatyr)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.secondary.opacity(0.2)
                }
                overlegg
            }
            .frame(width: 72, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(statustekst)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 80)
    }

    @ViewBuilder
    private var overlegg: some View {
        switch jobb.tilstand {
        case .venter, .analyserer:
            Color.black.opacity(0.35)
            ProgressView().tint(.white)
        case .ferdig, .strekkode:
            EmptyView()
        case .feilet:
            Color.black.opacity(0.45)
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.title)
                .foregroundStyle(.white)
        }
    }

    private var statustekst: String {
        switch jobb.tilstand {
        case .venter: return "I kø"
        case .analyserer: return "Leser …"
        case .ferdig(let rygger, _, let lest): return "\(lest) av \(rygger)"
        case .strekkode(let antall): return antall == 1 ? "Strekkode" : "\(antall) koder"
        case .feilet: return "Feilet"
        }
    }
}

// MARK: - Rad og tom tilstand

struct FunnRad: View {
    let funn: Funn
    let erOnsket: Bool
    var visFormat = false
    var eier: Eierstatus = .nei
    var terning: Int?
    var lister: [Albumlister.Treff] = []

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: funn.treff?.miniatyr) { bilde in
                bilde.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "opticaldisc")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)
            .background(Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(funn.album.isEmpty ? "Ukjent album" : funn.album)
                    .font(.headline)
                    .lineLimit(2)
                Text(funn.artist.isEmpty ? "Ukjent artist" : funn.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                statuslinje
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !lister.isEmpty {
                    Listemerker(treff: lister, liten: true)
                }
            }

            Spacer(minLength: 0)

            if let terning {
                Image(systemName: "die.face.\(terning).fill")
                    .font(.title3)
                    .foregroundStyle(Color.aksent)
                    .accessibilityLabel("Terningkast \(terning)")
            }

            if erOnsket {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
            }
        }
    }

    @ViewBuilder
    private var statuslinje: some View {
        HStack(spacing: 4) {
            switch funn.status {
            case .venter, .soker:
                ProgressView().controlSize(.mini)
                Text("Sjekker Discogs")
            case .funnet:
                if funn.strekkode != nil {
                    Image(systemName: "barcode")
                        .accessibilityLabel("Funnet via strekkode")
                }
                Text([funn.treff?.aar, funn.pris?.tekst].compactMap { $0 }.joined(separator: " · "))
            case .bareArtist:
                Text("Bare artisten kunne leses")
            case .ikkeFunnet:
                Image(systemName: "questionmark.circle")
                Text("Ikke funnet på Discogs")
            case .ingenToken:
                Text("Discogs er ikke satt opp")
            case .feil:
                Image(systemName: "exclamationmark.triangle")
                Text("Discogs-feil")
            }
            if visFormat, let merke = funn.formatmerke {
                Text("· \(merke)")
            }
            switch eier {
            case .harUtgaven:
                Text("· Har fra før")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.aksent)
            case .harAlbumet:
                Text("· Har albumet")
                    .foregroundStyle(Color.aksent)
            case .nei:
                EmptyView()
            }
            if funn.antattSelvtitulert == true {
                Text("· antatt selvtitulert")
                    .foregroundStyle(Color.aksent)
            }
            if funn.erUsikker {
                Text("· usikker lesing")
                    .foregroundStyle(Color.aksent)
            }
        }
    }
}

private struct Tomtilstand: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Label("Ta bilde av ryggene", systemImage: "camera.viewfinder")
                .font(.headline)
            Text("Hylle, kasse eller bunke spiller ingen rolle, så lenge ryggene er synlige. Ta gjerne flere bilder fra litt ulike vinkler. Da blir gjenskinn mindre et problem, og funnene slås sammen automatisk. Et bilde av ett omslag fungerer også. Tar du bilde av baksiden, finner strekkoden nøyaktig riktig utgave.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}
