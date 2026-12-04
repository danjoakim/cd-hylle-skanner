import Foundation
import Vision

/// Leser EAN/UPC-strekkoder bak på plateomslag. Kjører lokalt på telefonen med Apples Vision,
/// uten nett og uten bildemodell.
enum Strekkodeleser {
    /// Returnerer strekkodene som finnes i bildet, uten duplikater.
    static func finnKoder(i jpeg: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            let foresporsel = VNDetectBarcodesRequest()
            // UPC-A leses som EAN-13 med 0 foran.
            foresporsel.symbologies = [.ean13, .ean8, .upce]
            let behandler = VNImageRequestHandler(data: jpeg, options: [:])
            do {
                try behandler.perform([foresporsel])
            } catch {
                return []
            }
            var koder: [String] = []
            for resultat in foresporsel.results ?? [] {
                guard let kode = resultat.payloadStringValue,
                      kode.allSatisfy(\.isNumber),
                      !koder.contains(kode)
                else { continue }
                koder.append(kode)
            }
            return koder
        }.value
    }
}
