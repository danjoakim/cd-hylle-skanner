import Foundation
import Observation
import UIKit

/// Ett bilde i økten og hvor langt analysen har kommet.
struct BildeJobb: Identifiable {
    enum Tilstand: Equatable {
        case venter
        case analyserer
        case ferdig(rygger: Int, uleselige: Int, lest: Int)
        /// Bildet hadde strekkode(r) som ble funnet på Discogs. Bildemodellen ble ikke brukt.
        case strekkode(antall: Int)
        case feilet(String)
    }

    let id = UUID()
    let miniatyr: UIImage?
    var tilstand: Tilstand = .venter
}

/// Holder styr på en skanneøkt: bilder inn, funn ut.
/// Funn fra flere bilder slås sammen, så du kan ta flere bilder fra ulike vinkler
/// når gjenskinn gjør noen rygger uleselige.
@MainActor
@Observable
final class Skanner {
    private(set) var funn: [Funn] = []
    private(set) var bilder: [BildeJobb] = []

    private let innstillinger: Innstillinger
    private var bildedata: [UUID: Data] = [:]
    private var analyseko: [UUID] = []
    private var analyserer = false
    private var soker = false
    private var discogs: DiscogsKlient?

    private let fil: URL = {
        let mappe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return mappe.appendingPathComponent("okt.json")
    }()

    init(innstillinger: Innstillinger) {
        self.innstillinger = innstillinger
        if let data = try? Data(contentsOf: fil),
           let lagret = try? JSONDecoder().decode([Funn].self, from: data) {
            funn = lagret.map { f in
                var kopi = f
                if kopi.status == .soker { kopi.status = .venter }
                return kopi
            }
        }
        startDiscogs()
    }

    // MARK: - Bilder

    func leggTil(_ nyeBilder: [UIImage]) {
        for bilde in nyeBilder {
            guard let data = Bildeforberedelse.jpeg(bilde) else { continue }
            let jobb = BildeJobb(miniatyr: bilde.preparingThumbnail(of: CGSize(width: 200, height: 200)))
            bilder.append(jobb)
            bildedata[jobb.id] = data
            analyseko.append(jobb.id)
        }
        startAnalyse()
    }

    func provIgjen(_ id: UUID) {
        guard bildedata[id] != nil, !analyseko.contains(id) else { return }
        oppdaterBilde(id) { $0.tilstand = .venter }
        analyseko.append(id)
        startAnalyse()
    }

    private func startAnalyse() {
        guard !analyserer, !analyseko.isEmpty else { return }
        analyserer = true
        Task { await kjorAnalyseko() }
    }

    private func kjorAnalyseko() async {
        while !analyseko.isEmpty {
            let id = analyseko.removeFirst()
            guard let data = bildedata[id] else { continue }
            oppdaterBilde(id) { $0.tilstand = .analyserer }

            // Strekkode først: gir nøyaktig utgave, er gratis og trenger ingen bildemodell.
            let antallFraKode = await slaOppStrekkoder(i: data)
            if antallFraKode > 0 {
                bildedata[id] = nil
                oppdaterBilde(id) { $0.tilstand = .strekkode(antall: antallFraKode) }
                lagre()
                continue
            }

            do {
                let klient = try innstillinger.lagBildeklient()
                let instruks = Skanneprompt.instruks(for: innstillinger.formatvalg)
                let svar = try await klient.analyser(jpeg: data, instruks: instruks)
                if svar.serTomtUt {
                    // Behold bildet, så det kan prøves på nytt, og vis hva modellen faktisk svarte.
                    let utdrag = svar.raatekst.isEmpty ? "(tomt svar)" : svar.raatekst
                    oppdaterBilde(id) { $0.tilstand = .feilet("Modellen fant ingen rygger. Svaret var: \(utdrag)") }
                    lagre()
                    continue
                }
                bildedata[id] = nil
                slaSammen(svar.plater)
                let lest = svar.plater.count
                let uleselige = svar.uleselige ?? 0
                let rygger = max(svar.ryggerSett ?? 0, lest + uleselige)
                oppdaterBilde(id) { $0.tilstand = .ferdig(rygger: rygger, uleselige: uleselige, lest: lest) }
            } catch {
                oppdaterBilde(id) { $0.tilstand = .feilet(error.localizedDescription) }
            }
            lagre()
            startDiscogs()
        }
        analyserer = false
    }

    // MARK: - Strekkoder

    /// Leser strekkoder i bildet og slår dem opp på Discogs. Returnerer antall plater som ble funnet.
    private func slaOppStrekkoder(i jpeg: Data) async -> Int {
        guard innstillinger.harDiscogs else { return 0 }
        let koder = await Strekkodeleser.finnKoder(i: jpeg)
        guard !koder.isEmpty else { return 0 }

        let klient = discogsKlient()
        var antall = 0
        for kode in koder {
            guard let resultat = try? await klient.finnStrekkode(kode, format: innstillinger.formatvalg.discogsFormat) else {
                continue
            }
            let pris = try? await klient.pris(releaseId: resultat.treff.releaseId)
            leggTilStrekkodefunn(resultat, kode: kode, pris: pris)
            antall += 1
        }
        return antall
    }

    /// Svar til live-skanneren for én strekkode.
    enum Kodestatus: Equatable {
        case soker(String)
        case funnet(UUID)
        /// Bippet rett inn i samlingen (id-en er platen i samlingen).
        case iSamlingen(UUID)
        case alleredeSkannet(String)
        case ikkeFunnet(String)
        case ingenToken
        case feil(String)
    }

    enum Strekkodeoppslag {
        case funnet(Strekkodetreff)
        case ikkeFunnet
        case ingenToken
        case feil(String)
    }

    /// Slår opp en strekkode uten å legge den i økten. Brukes når platene bippes inn i samlingen,
    /// og da gjelder alle formater uansett hva du leter etter i butikken.
    func slaOppStrekkode(_ kode: String) async -> Strekkodeoppslag {
        guard innstillinger.harDiscogs else { return .ingenToken }
        do {
            guard let resultat = try await discogsKlient().finnStrekkode(kode, format: nil) else { return .ikkeFunnet }
            return .funnet(resultat)
        } catch {
            return .feil(error.localizedDescription)
        }
    }

    /// Slår opp en kode fra live-skanneren. Prisen hentes etterpå, så svaret kommer raskt.
    func slaOppSkannetKode(_ kode: String) async -> Kodestatus {
        guard innstillinger.harDiscogs else { return .ingenToken }
        let klient = discogsKlient()
        do {
            guard let resultat = try await klient.finnStrekkode(kode, format: innstillinger.formatvalg.discogsFormat) else {
                return .ikkeFunnet(kode)
            }
            let id = leggTilStrekkodefunn(resultat, kode: kode, pris: nil)
            lagre()
            Task {
                let pris = try? await klient.pris(releaseId: resultat.treff.releaseId)
                oppdaterFunn(id) { $0.pris = pris }
                lagre()
            }
            return .funnet(id)
        } catch {
            return .feil(error.localizedDescription)
        }
    }

    @discardableResult
    private func leggTilStrekkodefunn(_ resultat: Strekkodetreff, kode: String, pris: Pris?) -> UUID {
        let treff = resultat.treff
        let format = treff.format.first

        // Samme utgave allerede i listen: tell den bare én gang til.
        if let i = funn.firstIndex(where: { $0.treff?.releaseId == treff.releaseId }) {
            funn[i].antallGangerSett += 1
            funn[i].strekkode = kode
            funn[i].utgaverMedKoden = resultat.antallUtgaver
            if let pris { funn[i].pris = pris }
            return funn[i].id
        }

        // Platen er allerede funnet i hylla uten kode: gi den nøyaktig utgave.
        if let i = funn.firstIndex(where: { $0.strekkode == nil && erSamme($0, artist: treff.artist, album: treff.album, format: format ?? "") }) {
            funn[i].treff = treff
            funn[i].status = .funnet
            funn[i].pris = pris
            funn[i].strekkode = kode
            funn[i].utgaverMedKoden = resultat.antallUtgaver
            funn[i].lestFormat = format ?? funn[i].lestFormat
            return funn[i].id
        }

        var nytt = Funn(lestArtist: treff.artist, lestAlbum: treff.album, sikkerhet: "høy", merknad: "", lestFormat: format)
        nytt.status = .funnet
        nytt.treff = treff
        nytt.pris = pris
        nytt.strekkode = kode
        nytt.utgaverMedKoden = resultat.antallUtgaver
        funn.append(nytt)
        return nytt.id
    }

    // MARK: - Sammenslåing

    private func slaSammen(_ plater: [ModellPlate]) {
        for plate in plater {
            let artist = plate.artist
            let album = plate.album
            if artist.isEmpty && album.isEmpty { continue }
            if album.isEmpty && Tekst.normaliser(artist) == "ukjent" { continue }

            let format = plate.format.isEmpty && innstillinger.formatvalg != .alle
                ? innstillinger.formatvalg.navn
                : plate.format

            let katalognummer = plate.katalognummer.isEmpty ? nil : plate.katalognummer

            if let i = funn.firstIndex(where: { erSamme($0, artist: artist, album: album, format: format, katalognummer: katalognummer) }) {
                funn[i].antallGangerSett += 1
                // Et nytt bilde kan ha lest katalognummeret, som gir riktig utgave.
                if funn[i].lestKatalognummer == nil, let katalognummer, funn[i].treff == nil {
                    funn[i].lestKatalognummer = katalognummer
                    funn[i].status = .venter
                }
                // Et nytt bilde kan ha lest albumtittelen som manglet.
                if funn[i].lestAlbum.isEmpty, !album.isEmpty, funn[i].treff == nil {
                    funn[i].lestAlbum = album
                    funn[i].status = .venter
                }
                if Funn.sikkerhetsrang(plate.sikkerhet) > Funn.sikkerhetsrang(funn[i].sikkerhet) {
                    funn[i].sikkerhet = plate.sikkerhet
                    funn[i].merknad = plate.merknad
                }
            } else {
                funn.append(Funn(lestArtist: artist, lestAlbum: album, sikkerhet: plate.sikkerhet,
                                 merknad: plate.merknad, lestFormat: format.isEmpty ? nil : format,
                                 lestKatalognummer: katalognummer))
            }
        }
    }

    private func erSamme(_ f: Funn, artist: String, album: String, format: String, katalognummer: String? = nil) -> Bool {
        // Ulike katalognumre betyr ulike utgaver, for eksempel Thriller og Thriller 25.
        if let a = katalognummer, let b = f.lestKatalognummer, Skanner.katalognokkel(a) != Skanner.katalognokkel(b) {
            return false
        }
        // Samme album på CD og LP er to ulike funn.
        if let a = Formatvalg.discogsFormat(forLest: format),
           let b = f.lestFormat.flatMap(Formatvalg.discogsFormat(forLest:)),
           a != b {
            return false
        }

        func albumLik() -> Bool {
            max(Tekst.likhet(f.lestAlbum, album), Tekst.likhet(f.album, album)) >= 0.85
        }

        if artist.isEmpty || f.lestArtist.isEmpty {
            guard !album.isEmpty, !f.lestAlbum.isEmpty else { return false }
            return albumLik()
        }

        let artistLik = max(Tekst.likhet(f.lestArtist, artist), Tekst.likhet(f.artist, artist)) >= 0.88
        guard artistLik else { return false }
        if album.isEmpty || f.lestAlbum.isEmpty { return true }
        return albumLik()
    }

    /// Samme Discogs-utgivelse (eller master) funnet via to ulike lesninger: slå dem sammen.
    /// Katalognumre skrives ulikt («EPC 85930», «EPC-85930»). Sammenlign uten mellomrom og tegn.
    static func katalognokkel(_ nummer: String) -> String {
        nummer.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func slaSammenDuplikat(_ id: UUID) {
        guard let i = funn.firstIndex(where: { $0.id == id }), let treff = funn[i].treff else { return }
        let duplikat = funn.firstIndex { annen in
            guard annen.id != id, let annetTreff = annen.treff else { return false }
            if annetTreff.releaseId == treff.releaseId { return true }
            // Samme album, men begge har eget katalognummer: to ulike utgaver, behold begge.
            if annen.lestKatalognummer != nil && funn[i].lestKatalognummer != nil { return false }
            if let a = annetTreff.masterId, let b = treff.masterId { return a == b }
            return false
        }
        guard let j = duplikat else { return }
        funn[j].antallGangerSett += funn[i].antallGangerSett
        funn.remove(at: i)
    }

    // MARK: - Discogs

    /// Kalles når innstillingene er lagret, f.eks. etter at Discogs-token er lagt inn.
    func innstillingerEndret() {
        discogs = nil
        for i in funn.indices where funn[i].status == .ingenToken || funn[i].status == .feil {
            funn[i].status = .venter
        }
        startDiscogs()
        startAnalyse()
    }

    private func startDiscogs() {
        guard !soker else { return }
        guard funn.contains(where: { $0.status == .venter }) else { return }
        guard innstillinger.harDiscogs else {
            for i in funn.indices where funn[i].status == .venter {
                funn[i].status = .ingenToken
            }
            return
        }

        soker = true
        let klient = discogsKlient()
        Task { await kjorDiscogs(klient) }
    }

    /// Funn der prisen er forsøkt hentet i denne økten, så de ikke spørres om igjen.
    private var prisForsokt: Set<UUID> = []

    /// Discogs tillater ett kall i sekundet. Alle funn slås opp først, så listen fylles raskt;
    /// prisene hentes etterpå. Nye funn fra et nytt bilde går foran prisene.
    private func kjorDiscogs(_ klient: DiscogsKlient) async {
        while true {
            guard let f = funn.first(where: { $0.status == .venter }) else {
                guard let manglerPris = funn.first(where: {
                    $0.treff != nil && $0.pris == nil && !prisForsokt.contains($0.id)
                }), let release = manglerPris.treff?.releaseId else { break }
                prisForsokt.insert(manglerPris.id)
                let pris = try? await klient.pris(releaseId: release)
                oppdaterFunn(manglerPris.id) { $0.pris = pris }
                lagre()
                continue
            }
            let id = f.id
            oppdaterFunn(id) { $0.status = .soker }

            do {
                if f.lestAlbum.isEmpty {
                    let navn = try await klient.finnArtist(f.lestArtist)
                    // Står bare bandnavnet på ryggen, er albumet ofte selvtitulert
                    // (Rage Against the Machine, Madrugada, Jimmy Eat World …).
                    let artist = navn ?? f.lestArtist
                    let format = f.lestFormat.flatMap(Formatvalg.discogsFormat(forLest:)) ?? innstillinger.formatvalg.discogsFormat
                    // Katalognummeret på ryggen gir utgaven selv uten tittel.
                    var fraKatalog: DiscogsTreff?
                    if let katalognummer = f.lestKatalognummer {
                        fraKatalog = try await klient.finnKatalognummer(katalognummer, artist: artist, format: format)
                    }
                    var selvtitulert: DiscogsTreff?
                    if fraKatalog == nil, !artist.isEmpty,
                       let treff = try await klient.finnUtgivelse(artist: artist, album: artist, format: format),
                       Tekst.likhet(treff.album, artist) >= 0.85 {
                        selvtitulert = treff
                    }
                    if let treff = fraKatalog ?? selvtitulert {
                        oppdaterFunn(id) {
                            $0.korrigertArtist = navn
                            $0.treff = treff
                            $0.status = .funnet
                            $0.antattSelvtitulert = selvtitulert != nil ? true : nil
                        }
                        slaSammenDuplikat(id)
                    } else {
                        oppdaterFunn(id) {
                            $0.korrigertArtist = navn
                            $0.status = navn == nil ? .ikkeFunnet : .bareArtist
                        }
                    }
                } else if let treff = try await klient.finnUtgivelse(
                    artist: f.lestArtist,
                    album: f.lestAlbum,
                    format: f.lestFormat.flatMap(Formatvalg.discogsFormat(forLest:)) ?? innstillinger.formatvalg.discogsFormat,
                    katalognummer: f.lestKatalognummer
                ) {
                    oppdaterFunn(id) {
                        $0.treff = treff
                        $0.status = .funnet
                    }
                    slaSammenDuplikat(id)
                } else {
                    oppdaterFunn(id) { $0.status = .ikkeFunnet }
                }
            } catch {
                oppdaterFunn(id) { $0.status = .feil }
            }
            lagre()
        }
        soker = false
    }

    // MARK: - Redigering og økt

    func fjern(_ id: UUID) {
        funn.removeAll { $0.id == id }
        lagre()
    }

    /// Du har valgt riktig utgave selv i utgavevelgeren. Strekkoden beholdes (det er den du bippet),
    /// og prisen hentes på nytt for den nye utgaven.
    func byttUtgave(_ id: UUID, til treff: DiscogsTreff) {
        guard let i = funn.firstIndex(where: { $0.id == id }) else { return }
        var nyttTreff = treff
        // Utgavelister mangler ofte artistnavn; behold det vi har.
        if nyttTreff.artist.isEmpty { nyttTreff.artist = funn[i].artist }
        funn[i].treff = nyttTreff
        funn[i].status = .funnet
        funn[i].pris = nil
        funn[i].lestFormat = treff.format.first ?? funn[i].lestFormat
        lagre()
        guard innstillinger.harDiscogs else { return }
        let klient = discogsKlient()
        Task {
            let pris = try? await klient.pris(releaseId: treff.releaseId)
            oppdaterFunn(id) { $0.pris = pris }
            lagre()
        }
    }

    func nyOkt() {
        funn = []
        bilder = []
        bildedata = [:]
        analyseko = []
        lagre()
    }

    var harAktivitet: Bool { analyserer || soker }

    /// Råd til brukeren basert på hvordan bildene gikk.
    var hint: String? {
        var uleselige = 0
        var feilet = 0
        var sisteFeil: String?
        for jobb in bilder {
            switch jobb.tilstand {
            case .ferdig(_, let u, _): uleselige += u
            case .feilet(let melding):
                feilet += 1
                sisteFeil = melding
            default: break
            }
        }
        if feilet > 0, let sisteFeil {
            let antall = feilet == 1 ? "Ett bilde" : "\(feilet) bilder"
            return "\(antall) feilet. Trykk på bildet for å prøve igjen. \(sisteFeil)"
        }
        if uleselige > 0 {
            let antall = uleselige == 1 ? "1 rygg" : "\(uleselige) rygger"
            return "\(antall) kunne ikke leses. Ta et bilde til fra en litt annen vinkel, uten blits."
        }
        return nil
    }

    /// Listen som tekst, til deling eller eksport (semikolonseparert, åpnes i Excel/Numbers).
    var delbarTekst: String {
        var linjer = ["Artist;Album;År;Laveste pris;Discogs"]
        for f in funn {
            let felt = [
                f.artist,
                f.album,
                f.treff?.aar ?? "",
                f.pris?.tekst ?? "",
                f.treff?.side?.absoluteString ?? "",
            ].map { $0.replacingOccurrences(of: ";", with: ",") }
            linjer.append(felt.joined(separator: ";"))
        }
        return linjer.joined(separator: "\n")
    }

    // MARK: - Hjelpere

    /// Én felles klient, så alle Discogs-kall i appen deler samme kø.
    /// Klienten når nye plater i samlingen også skal til Discogs, ellers nil.
    func speilklient() -> DiscogsKlient? {
        innstillinger.harDiscogs && innstillinger.speilTilDiscogs ? discogsKlient() : nil
    }

    func discogsKlient() -> DiscogsKlient {
        if let discogs { return discogs }
        let ny = DiscogsKlient(token: innstillinger.discogsToken, valuta: innstillinger.valuta)
        discogs = ny
        return ny
    }

    private func oppdaterBilde(_ id: UUID, _ endring: (inout BildeJobb) -> Void) {
        guard let i = bilder.firstIndex(where: { $0.id == id }) else { return }
        endring(&bilder[i])
    }

    private func oppdaterFunn(_ id: UUID, _ endring: (inout Funn) -> Void) {
        guard let i = funn.firstIndex(where: { $0.id == id }) else { return }
        endring(&funn[i])
    }

    private func lagre() {
        try? FileManager.default.createDirectory(at: fil.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(funn) {
            try? data.write(to: fil, options: .atomic)
        }
    }
}

enum Bildeforberedelse {
    /// Skalerer ned til maks 2560 px på lengste side. Det holder for å lese ryggene,
    /// og gjør opplastingen over mobilnett raskere.
    static func jpeg(_ bilde: UIImage, maksSide: CGFloat = 2560, kvalitet: CGFloat = 0.8) -> Data? {
        let storrelse = bilde.size
        guard storrelse.width > 0, storrelse.height > 0 else { return nil }
        let skala = min(1, maksSide / max(storrelse.width, storrelse.height))
        let ny = CGSize(width: (storrelse.width * skala).rounded(), height: (storrelse.height * skala).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let tegner = UIGraphicsImageRenderer(size: ny, format: format)
        let skalert = tegner.image { _ in
            bilde.draw(in: CGRect(origin: .zero, size: ny))
        }
        return skalert.jpegData(compressionQuality: kvalitet)
    }
}
