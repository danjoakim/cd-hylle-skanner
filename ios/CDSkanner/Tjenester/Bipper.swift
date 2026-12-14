import AVFoundation
import UIKit

/// Bippelyd og vibrasjon når en strekkode leses, som i kassa på butikken.
/// Lyden følger lydløs-bryteren på telefonen og blander seg med musikk som spiller.
@MainActor
final class Bipper {
    static let delt = Bipper()

    private var spiller: AVAudioPlayer?
    private var plingspiller: AVAudioPlayer?
    /// Når neste pling tidligst kan spilles, så flere funn på rad gir hvert sitt pling.
    private var nestePling = Date.distantPast
    private let haptikk = UINotificationFeedbackGenerator()

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        if let url = Bundle.main.url(forResource: "bipp", withExtension: "wav") {
            spiller = try? AVAudioPlayer(contentsOf: url)
            spiller?.prepareToPlay()
        }
        if let url = Bundle.main.url(forResource: "pling", withExtension: "wav") {
            plingspiller = try? AVAudioPlayer(contentsOf: url)
            plingspiller?.prepareToPlay()
        }
        haptikk.prepare()
    }

    /// Et funn fra ønskelisten. Flere på rad spilles med litt mellomrom, ett pling per funn.
    func pling(medLyd: Bool) {
        let naa = Date()
        let start = max(naa, nestePling)
        nestePling = start.addingTimeInterval(0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + start.timeIntervalSince(naa)) { [weak self] in
            guard let self else { return }
            self.haptikk.notificationOccurred(.success)
            guard medLyd, let spiller = self.plingspiller else { return }
            spiller.currentTime = 0
            spiller.play()
        }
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
