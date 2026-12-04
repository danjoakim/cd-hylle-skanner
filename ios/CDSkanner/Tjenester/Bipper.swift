import AVFoundation
import UIKit

/// Bippelyd og vibrasjon når en strekkode leses, som i kassa på butikken.
/// Lyden følger lydløs-bryteren på telefonen og blander seg med musikk som spiller.
@MainActor
final class Bipper {
    static let delt = Bipper()

    private var spiller: AVAudioPlayer?
    private let haptikk = UINotificationFeedbackGenerator()

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        if let url = Bundle.main.url(forResource: "bipp", withExtension: "wav") {
            spiller = try? AVAudioPlayer(contentsOf: url)
            spiller?.prepareToPlay()
        }
        haptikk.prepare()
    }

    /// Koden er lest.
    func bipp(medLyd: Bool) {
        haptikk.notificationOccurred(.success)
        guard medLyd, let spiller else { return }
        spiller.currentTime = 0
        spiller.play()
    }

    /// Koden finnes ikke på Discogs, eller noe gikk galt.
    func advarsel() {
        haptikk.notificationOccurred(.warning)
    }
}
