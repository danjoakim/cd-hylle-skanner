import SwiftUI
import VisionKit

/// Live strekkodeskanning: hold platen foran kameraet, så bipper det og platen havner i listen.
/// I samlingsmodus går platene rett inn i Min samling i stedet for i jakten.
struct StrekkodeVisning: View {
    var samlingsmodus = false
    /// Platen i samlingen som skal byttes til utgaven du bipper (feil utgave).
    var erstatter: UUID? = nil
    @State private var velgUtgaveFor: UUID?
    /// Samlingsmodus: platen i samlingen som skal få riktig utgave.
    @State private var velgUtgaveForPlate: UUID?
    @State private var releaseForValg: Int?

    @Environment(Skanner.self) private var skanner
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Onskeliste.self) private var onskeliste
    @Environment(Samling.self) private var samling
    @Environment(Albumlister.self) private var albumlister
    @Environment(\.dismiss) private var lukk

    @State private var sisteStatus: Skanner.Kodestatus?
    @State private var skannetIRunden: [String] = []
    @State private var sisteKode: (kode: String, tid: Date)?
    /// Beskjed om samlingen under resultatet, f.eks. «Du har denne fra før».
    @State private var samlingsbeskjed: (tekst: String, erVarsel: Bool)?
    /// For når du kommer hjem og vil bippe nye plater rett inn i samlingen.
    @AppStorage("leggRettISamling") private var leggRettISamling = false
    /// Funn som ble bippet rett inn i samlingen i denne runden. De hører ikke hjemme i jakten,
    /// og fjernes derfra når skanneren lukkes.
    @State private var bippetTilSamlingen: Set<UUID> = []

    private var stottes: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        ZStack {
            if stottes {
                LiveStrekkodeskanner(lestKode: haandter)
                    .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
                ContentUnavailableView(
                    "Live-skanning er ikke tilgjengelig",
                    systemImage: "barcode.viewfinder",
                    description: Text("Den krever en iPhone med kamera og tilgang til kameraet. I simulatoren kan du i stedet hente et bilde av baksiden fra bilderullen.")
                )
                .foregroundStyle(.white)
            }

            VStack(spacing: 12) {
                HStack {
                    Text(overskrift)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Button("Ferdig") { lukk() }
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                if !samlingsmodus {
                    Toggle("Legg rett i samlingen", isOn: $leggRettISamling)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                Spacer()
                if let sisteStatus {
                    resultatkort(sisteStatus)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
        }
        .animation(.snappy, value: sisteStatus)
        .onDisappear {
            for id in bippetTilSamlingen { skanner.fjern(id) }
            bippetTilSamlingen = []
        }
        // Resultatkortet viser et funn i jakten, ikke en plate i samlingen.
        .sheet(item: Binding(get: { velgUtgaveFor.map(Plateid.init) }, set: { velgUtgaveFor = $0?.id }),
               onDismiss: {
                   // Byttet utgave: beskjeden om samlingen gjaldt den gamle.
                   if case .some(.funnet(let id)) = sisteStatus,
                      skanner.funn.first(where: { $0.id == id })?.treff?.releaseId != releaseForValg {
                       samlingsbeskjed = nil
                   }
               }) { valgt in
            UtgavevelgerVisning(funnId: valgt.id)
        }
        // Resultatkortet i samlingsmodus viser en plate i samlingen.
        .sheet(item: Binding(get: { velgUtgaveForPlate.map(Plateid.init) }, set: { velgUtgaveForPlate = $0?.id }),
               onDismiss: { samlingsbeskjed = nil }) { valgt in
            UtgavevelgerVisning(plateId: valgt.id)
        }
    }

    private struct Plateid: Identifiable { let id: UUID }

    private func haandter(_ kode: String) {
        // Samme kode blir sett mange ganger i sekundet mens den er i bildet.
        if let sisteKode, sisteKode.kode == kode, Date().timeIntervalSince(sisteKode.tid) < 3 {
            return
        }
        sisteKode = (kode, Date())

        if skannetIRunden.contains(kode) {
            sisteStatus = .alleredeSkannet(kode)
            return
        }

        Bipper.delt.bipp(medLyd: innstillinger.bippelyd)
        skannetIRunden.append(kode)
        sisteStatus = .soker(kode)
        samlingsbeskjed = nil

        Task {
            if samlingsmodus {
                let (status, beskjed) = await leggISamlingen(kode)
                if case .iSamlingen = status, beskjed?.erVarsel != true {
                    // Gikk fint, bippet holder.
                } else {
                    Bipper.delt.advarsel()
                }
                if sisteKode?.kode == kode {
                    sisteStatus = status
                    samlingsbeskjed = beskjed
                }
                return
            }
            let fraFor = Set(skanner.funn.map(\.id))
            let status = await skanner.slaOppSkannetKode(kode)
            let beskjed = await sjekkSamlingen(status)
            // Bippet rett i samlingen: et nytt funn skal ikke bli liggende i jakten.
            if leggRettISamling, case .funnet(let id) = status, !fraFor.contains(id) {
                bippetTilSamlingen.insert(id)
            }
            if case .funnet = status {
                if beskjed?.erVarsel == true { Bipper.delt.advarsel() }
            } else {
                Bipper.delt.advarsel()
            }
            // Vis bare svaret hvis det fortsatt er den siste koden.
            if sisteKode?.kode == kode {
                sisteStatus = status
                samlingsbeskjed = beskjed
            }
        }
    }

    private var overskrift: String {
        if erstatter != nil {
            return "Bipp strekkoden på platen din"
        }
        if skannetIRunden.isEmpty {
            return samlingsmodus ? "Bipp inn platene du eier" : "Hold strekkoden foran kameraet"
        }
        return samlingsmodus ? "\(skannetIRunden.count) bippet inn" : "\(skannetIRunden.count) skannet"
    }

    /// Samlingsmodus: slå opp koden og legg platen i samlingen, uten å røre jakten.
    private func leggISamlingen(_ kode: String) async -> (Skanner.Kodestatus, (tekst: String, erVarsel: Bool)?) {
        switch await skanner.slaOppStrekkode(kode) {
        case .ingenToken:
            return (.ingenToken, nil)
        case .ikkeFunnet:
            return (.ikkeFunnet(kode), nil)
        case .feil(let melding):
            return (.feil(melding), nil)
        case .funnet(let resultat):
            let treff = resultat.treff
            // Bytt utgave på platen du valgte.
            if let erstatter {
                let beskjed = await samling.byttUtgave(erstatter, til: treff, strekkode: kode,
                                                        discogs: skanner.speilklient(), fjernGammelPaDiscogs: true)
                Task {
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    lukk()
                }
                return (.iSamlingen(erstatter), beskjed)
            }
            // Samme album der utgaven var gjettet: rett den.
            if let gjettet = samling.gjettetUtgave(for: treff) {
                let beskjed = await samling.byttUtgave(gjettet.id, til: treff, strekkode: kode,
                                                        discogs: skanner.speilklient(), fjernGammelPaDiscogs: false)
                return (.iSamlingen(gjettet.id), beskjed)
            }
            let plate = Samlingsplate(treff: treff, strekkode: kode)
            if let finnes = samling.plater.first(where: { $0.releaseId == plate.releaseId }) {
                return (.iSamlingen(finnes.id), ("Du har denne fra før", true))
            }
            // Duplikatvarsel: albumet finnes fra før i en annen utgave. Legges inn (du kan eie
            // flere utgaver), men med varsel så du ser det hvis det var en feil.
            let annenUtgave = samling.plater.first { annen in
                (treff.masterId != nil && annen.masterId == treff.masterId) || annen.tekstnokkel == plate.tekstnokkel
            }
            let beskjed = await samling.leggInn(plate, discogs: skanner.speilklient())
            if let annenUtgave, !beskjed.erVarsel {
                let utgave = [annenUtgave.format, annenUtgave.aar].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
                return (.iSamlingen(plate.id),
                        ("Lagt inn, men du har albumet fra før i en annen utgave\(utgave.isEmpty ? "" : " (\(utgave))")", true))
            }
            return (.iSamlingen(plate.id), beskjed)
        }
    }

    /// Dublettsjekk mot samlingen, og eventuelt legg platen rett inn.
    private func sjekkSamlingen(_ status: Skanner.Kodestatus) async -> (tekst: String, erVarsel: Bool)? {
        guard case .funnet(let id) = status,
              let funn = skanner.funn.first(where: { $0.id == id }),
              let treff = funn.treff
        else { return nil }

        // Albumet ligger i samlingen med gjettet utgave: strekkoden retter den.
        if leggRettISamling, let kode = funn.strekkode,
           let gjettet = samling.gjettetUtgave(for: treff) {
            return await samling.byttUtgave(gjettet.id, til: treff, strekkode: kode,
                                            discogs: skanner.speilklient(), fjernGammelPaDiscogs: false)
        }

        switch samling.eierstatus(for: funn) {
        case .harUtgaven:
            return ("Du har denne fra før", true)
        case .harAlbumet:
            if leggRettISamling {
                return ("Du har albumet i en annen utgave. Ikke lagt inn.", true)
            }
            return ("Du har albumet i en annen utgave", true)
        case .nei:
            guard leggRettISamling else { return nil }
            return await samling.leggInn(Samlingsplate(treff: treff, strekkode: funn.strekkode),
                                         discogs: skanner.speilklient())
        }
    }

    @ViewBuilder
    private func resultatkort(_ status: Skanner.Kodestatus) -> some View {
        Group {
            switch status {
            case .soker(let kode):
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Slår opp \(kode) på Discogs …")
                }
            case .funnet(let id):
                VStack(alignment: .leading, spacing: 8) {
                    if let funn = skanner.funn.first(where: { $0.id == id }) {
                        FunnRad(funn: funn, erOnsket: onskeliste.treffer(funn) && samling.eierstatus(for: funn) == .nei, visFormat: true,
                                lister: albumlister.treff(for: funn))
                    } else {
                        Text("Lagt i listen")
                    }
                    if let samlingsbeskjed {
                        Label(samlingsbeskjed.tekst,
                              systemImage: samlingsbeskjed.erVarsel ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(samlingsbeskjed.erVarsel ? Color.aksent : Color(red: 0.184, green: 0.42, blue: 0.31))
                    }
                    Button("Feil plate? Velg utgaven du har") {
                        releaseForValg = skanner.funn.first(where: { $0.id == id })?.treff?.releaseId
                        velgUtgaveFor = id
                    }
                        .font(.subheadline.weight(.semibold))
                }
            case .iSamlingen(let id):
                VStack(alignment: .leading, spacing: 8) {
                    if let plate = samling.plater.first(where: { $0.id == id }) {
                        PlateRad(plate: plate, lister: albumlister.treff(for: plate))
                    }
                    if let samlingsbeskjed {
                        Label(samlingsbeskjed.tekst,
                              systemImage: samlingsbeskjed.erVarsel ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(samlingsbeskjed.erVarsel ? Color.aksent : Color(red: 0.184, green: 0.42, blue: 0.31))
                    }
                    if samling.plater.contains(where: { $0.id == id }) {
                        Button("Feil plate? Velg utgaven du har") { velgUtgaveForPlate = id }
                            .font(.subheadline.weight(.semibold))
                    }
                }
            case .alleredeSkannet:
                Label("Allerede skannet", systemImage: "checkmark.circle")
            case .ikkeFunnet(let kode):
                VStack(alignment: .leading, spacing: 4) {
                    Label("Fant ikke \(kode) på Discogs", systemImage: "questionmark.circle")
                        .font(.headline)
                    Text(samlingsmodus ? "Legg den inn for hånd fra Min samling." : "Ta et vanlig bilde av forsiden eller ryggen i stedet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            case .ingenToken:
                Label("Legg inn Discogs-token under Innstillinger for å slå opp strekkoder.", systemImage: "key")
            case .feil(let melding):
                Label(melding, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Apples live-skanner (VisionKit), satt opp for strekkoder på plateomslag.
struct LiveStrekkodeskanner: UIViewControllerRepresentable {
    let lestKode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let skanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        skanner.delegate = context.coordinator
        return skanner
    }

    func updateUIViewController(_ skanner: DataScannerViewController, context: Context) {
        if !skanner.isScanning {
            try? skanner.startScanning()
        }
    }

    static func dismantleUIViewController(_ skanner: DataScannerViewController, coordinator: Koordinator) {
        skanner.stopScanning()
    }

    func makeCoordinator() -> Koordinator {
        Koordinator(lestKode: lestKode)
    }

    final class Koordinator: NSObject, DataScannerViewControllerDelegate {
        let lestKode: (String) -> Void

        init(lestKode: @escaping (String) -> Void) {
            self.lestKode = lestKode
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for element in addedItems {
                if case .barcode(let strekkode) = element,
                   let kode = strekkode.payloadStringValue,
                   kode.allSatisfy(\.isNumber) {
                    lestKode(kode)
                }
            }
        }
    }
}
