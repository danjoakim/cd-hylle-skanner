import SwiftUI
import VisionKit

/// Live strekkodeskanning: hold platen foran kameraet, så bipper det og platen havner i listen.
struct StrekkodeVisning: View {
    @Environment(Skanner.self) private var skanner
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Onskeliste.self) private var onskeliste
    @Environment(\.dismiss) private var lukk

    @State private var sisteStatus: Skanner.Kodestatus?
    @State private var skannetIRunden: [String] = []
    @State private var sisteKode: (kode: String, tid: Date)?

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
                    Text(skannetIRunden.isEmpty ? "Hold strekkoden foran kameraet" : "\(skannetIRunden.count) skannet")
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
                Spacer()
                if let sisteStatus {
                    resultatkort(sisteStatus)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
        }
        .animation(.snappy, value: sisteStatus)
    }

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

        Task {
            let status = await skanner.slaOppSkannetKode(kode)
            if case .funnet = status {} else {
                Bipper.delt.advarsel()
            }
            // Vis bare svaret hvis det fortsatt er den siste koden.
            if sisteKode?.kode == kode {
                sisteStatus = status
            }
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
                if let funn = skanner.funn.first(where: { $0.id == id }) {
                    FunnRad(funn: funn, erOnsket: onskeliste.treffer(funn), visFormat: true)
                } else {
                    Text("Lagt i listen")
                }
            case .alleredeSkannet:
                Label("Allerede skannet", systemImage: "checkmark.circle")
            case .ikkeFunnet(let kode):
                VStack(alignment: .leading, spacing: 4) {
                    Label("Fant ikke \(kode) på Discogs", systemImage: "questionmark.circle")
                        .font(.headline)
                    Text("Ta et vanlig bilde av forsiden eller ryggen i stedet.")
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
