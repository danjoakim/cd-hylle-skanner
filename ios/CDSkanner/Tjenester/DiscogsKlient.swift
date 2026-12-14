import Foundation

enum DiscogsFeil: LocalizedError {
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .http(let kode, let melding):
            return "Discogs svarte med HTTP \(kode): \(melding)"
        }
    }
}

/// Treff på en strekkode. Flere utgaver kan dele samme kode.
struct Strekkodetreff {
    let treff: DiscogsTreff
    let antallUtgaver: Int
}

/// Discogs-oppslag. Discogs tillater 60 autentiserte kall over et glidende minutt.
/// Klienten følger telleren Discogs sender med, og går ned til ett kall i sekundet nær grensen.
actor DiscogsKlient {
    private let token: String
    private let valuta: String
    /// Når neste kall tidligst kan gå. Settes før ventingen, så samtidige kall får hver sin plass i køen.
    private var nesteLedige = Date.distantPast
    /// Discogs måler 60 kall over et glidende minutt, og sier i hvert svar hvor mange som er igjen.
    /// Er det god margin, går kallene tett; nærmer vi oss grensen, ett i sekundet.
    private var gjenstaende = 0
    private var minsteIntervall: TimeInterval { gjenstaende > 8 ? 0.2 : 1.1 }

    init(token: String, valuta: String) {
        self.token = token
        self.valuta = valuta
    }

    // MARK: Oppslag

    /// Finner beste utgivelse for en artist/album-kombinasjon.
    /// `format` er Discogs sitt formatnavn («CD», «Vinyl», «Cassette»). Utgaver i det formatet foretrekkes.
    /// Med `katalognummer` (lest på ryggen) prøves det først, fordi det skiller utgaver av samme album.
    func finnUtgivelse(artist: String, album: String, format: String?, katalognummer: String? = nil) async throws -> DiscogsTreff? {
        let type = URLQueryItem(name: "type", value: "release")
        let perSide = URLQueryItem(name: "per_page", value: "10")
        let formatfilter = format.map { [URLQueryItem(name: "format", value: $0)] } ?? []
        var forsok: [[URLQueryItem]] = []

        if let katalognummer, !katalognummer.isEmpty {
            var sporring = [type, perSide, URLQueryItem(name: "catno", value: katalognummer)]
            if !artist.isEmpty { sporring.append(URLQueryItem(name: "artist", value: artist)) }
            forsok.append(sporring)
        }

        if !artist.isEmpty && !album.isEmpty {
            let grunnlag = [type, perSide,
                            URLQueryItem(name: "artist", value: artist),
                            URLQueryItem(name: "release_title", value: album)]
            if !formatfilter.isEmpty {
                forsok.append(grunnlag + formatfilter)
            }
            forsok.append(grunnlag)
        }
        let fritekst = "\(artist) \(album)".trimmingCharacters(in: .whitespaces)
        forsok.append([type, perSide, URLQueryItem(name: "q", value: fritekst)] + formatfilter)

        for sporring in forsok {
            let data = try await hent("/database/search", sporring)
            let resultater = (try? JSONDecoder().decode(Sokesvar.self, from: data))?.results ?? []
            let kandidater = resultater.compactMap(DiscogsTreff.init(sokeresultat:))

            // Ved like gode treff vinner utgaver som er vanlige i norske butikker.
            let rangert = kandidater
                .map { ($0, poeng(for: $0, artist: artist, album: album, format: format)) }
                .max { $0.1 + DiscogsKlient.landbonus($0.0.land) < $1.1 + DiscogsKlient.landbonus($1.0.land) }

            if let rangert, rangert.1 >= 0.6 {
                return rangert.0
            }
        }
        return nil
    }

    /// Finner utgaven bare ut fra katalognummer og artist, når albumtittelen ikke kunne leses.
    func finnKatalognummer(_ katalognummer: String, artist: String, format: String?) async throws -> DiscogsTreff? {
        var sporring = [URLQueryItem(name: "type", value: "release"),
                        URLQueryItem(name: "per_page", value: "10"),
                        URLQueryItem(name: "catno", value: katalognummer)]
        if !artist.isEmpty { sporring.append(URLQueryItem(name: "artist", value: artist)) }
        let data = try await hent("/database/search", sporring)
        let kandidater = ((try? JSONDecoder().decode(Sokesvar.self, from: data))?.results ?? [])
            .compactMap(DiscogsTreff.init(sokeresultat:))
            .filter { artist.isEmpty || Tekst.likhet($0.artist, artist) >= 0.8 }
        // Foretrekk riktig format når flere utgaver deler nummeret.
        if let format, let riktig = kandidater.first(where: { $0.format.contains(format) }) {
            return riktig
        }
        return kandidater.first
    }

    /// Slår opp en strekkode (EAN/UPC). Gir nøyaktig utgave, ikke bare riktig album.
    /// UPC-A leses som EAN-13 med 0 foran, så den prøves også uten nullen.
    func finnStrekkode(_ kode: String, format: String?) async throws -> Strekkodetreff? {
        var varianter = [kode]
        if kode.count == 13, kode.hasPrefix("0") {
            varianter.append(String(kode.dropFirst()))
        }

        for variant in varianter {
            let data = try await hent("/database/search", [
                URLQueryItem(name: "type", value: "release"),
                URLQueryItem(name: "barcode", value: variant),
                URLQueryItem(name: "per_page", value: "25"),
            ])
            let resultater = (try? JSONDecoder().decode(Sokesvar.self, from: data))?.results ?? []
            let kandidater = resultater.compactMap(DiscogsTreff.init(sokeresultat:))
            guard !kandidater.isEmpty else { continue }

            // Flere pressinger kan dele strekkode. Velg riktig format først, så utgaver
            // som er vanlige i norske butikker (Norge, Skandinavia, Europa).
            let iRiktigFormat = format.map { onsket in
                kandidater.filter { k in k.format.contains { $0.caseInsensitiveCompare(onsket) == .orderedSame } }
            } ?? []
            let utvalg = iRiktigFormat.isEmpty ? kandidater : iRiktigFormat
            let beste = utvalg.enumerated().max { a, b in
                // Ved lik landbonus vinner den Discogs rangerte først.
                (DiscogsKlient.landbonus(a.element.land), -a.offset) < (DiscogsKlient.landbonus(b.element.land), -b.offset)
            }!.element
            return Strekkodetreff(treff: beste, antallUtgaver: kandidater.count)
        }
        return nil
    }

    /// Når bare artisten kan leses: hent riktig stavemåte fra Discogs.
    func finnArtist(_ navn: String) async throws -> String? {
        let data = try await hent("/database/search", [
            URLQueryItem(name: "type", value: "artist"),
            URLQueryItem(name: "q", value: navn),
            URLQueryItem(name: "per_page", value: "5"),
        ])
        let resultater = (try? JSONDecoder().decode(Sokesvar.self, from: data))?.results ?? []
        let beste = resultater
            .compactMap { $0.title }
            .map { (Tekst.rensDiscogsNavn($0), Tekst.likhet($0, navn)) }
            .max { $0.1 < $1.1 }
        guard let beste, beste.1 >= 0.8 else { return nil }
        return beste.0
    }

    /// Laveste pris for akkurat denne utgaven på Discogs Marketplace.
    func pris(releaseId: Int) async throws -> Pris {
        let data = try await hent("/marketplace/stats/\(releaseId)", [
            URLQueryItem(name: "curr_abbr", value: valuta),
        ])
        let statistikk = try JSONDecoder().decode(Markedsstatistikk.self, from: data)
        return Pris(
            laveste: statistikk.lowest_price?.value,
            valuta: statistikk.lowest_price?.currency ?? valuta,
            antallTilSalgs: statistikk.num_for_sale
        )
    }

    // MARK: Hjelpere

    /// Liten fordel for utgaver som typisk står i norske bruktbutikker. Brukes bare til å
    /// velge mellom like gode treff, aldri til å gjøre et svakt treff godt nok.
    static func landbonus(_ land: String?) -> Double {
        switch land ?? "" {
        case "Norway": return 0.04
        case "Scandinavia", "Europe", "Sweden", "Denmark", "Finland": return 0.03
        case "UK", "UK & Europe", "Germany", "Netherlands", "EU", "Austria": return 0.02
        default: return 0
        }
    }

    private func poeng(for treff: DiscogsTreff, artist: String, album: String, format: String?) -> Double {
        var verdi: Double
        switch (artist.isEmpty, album.isEmpty) {
        case (false, false):
            verdi = 0.5 * Tekst.likhet(treff.artist, artist) + 0.5 * Tekst.likhet(treff.album, album)
        case (false, true):
            verdi = Tekst.likhet(treff.artist, artist)
        case (true, false):
            verdi = Tekst.likhet(treff.album, album)
        case (true, true):
            verdi = 0
        }
        if let format, treff.format.contains(where: { $0.caseInsensitiveCompare(format) == .orderedSame }) {
            verdi += 0.05
        }
        // Singler, promoer og EP-er har ofte samme tittel som albumet (Simple Minds –
        // «Glittering Prize» er både singel og samlealbum). I hyllene er det som regel albumet.
        let smaautgaver: Set<String> = ["single", "maxi-single", "mini", "promo", "ep", "7\"", "12\"", "sampler"]
        if treff.format.contains(where: { smaautgaver.contains($0.lowercased()) }) {
            verdi -= 0.15
        }
        return verdi
    }

    // MARK: Samling og ønskeliste (krever token for kontoen det gjelder)

    /// Brukernavnet til den som eier tokenet.
    func brukernavn() async throws -> String {
        let data = try await hent("/oauth/identity", [])
        return try JSONDecoder().decode(Identitet.self, from: data).username
    }

    /// Alle utgivelser i samlingen (mappe 0 = «All»), 100 per side.
    func hentSamling(bruker: String) async throws -> [Samlingselement] {
        var alle: [Samlingselement] = []
        var side = 1
        var antallSider = 1
        repeat {
            let data = try await hent("/users/\(stikomponent(bruker))/collection/folders/0/releases", [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(side)),
            ])
            let svar = try JSONDecoder().decode(Samlingsside.self, from: data)
            let datoleser = ISO8601DateFormatter()
            alle += svar.releases.map { utgivelse in
                let info = utgivelse.basic_information
                let master = info?.master_id ?? 0
                let aar = info?.year ?? 0
                return Samlingselement(
                    releaseId: utgivelse.id,
                    masterId: master > 0 ? master : nil,
                    artist: (info?.artists ?? []).map { Tekst.rensDiscogsNavn($0.name) }.joined(separator: " & "),
                    album: info?.title ?? "",
                    aar: aar > 0 ? String(aar) : nil,
                    format: (info?.formats ?? []).map(\.name),
                    miniatyr: (info?.thumb).flatMap { $0.isEmpty ? nil : URL(string: $0) },
                    omslag: (info?.cover_image).flatMap { $0.isEmpty ? nil : URL(string: $0) },
                    lagtTil: utgivelse.date_added.flatMap { datoleser.date(from: $0) }
                )
            }
            antallSider = svar.pagination?.pages ?? 1
            side += 1
        } while side <= antallSider
        return alle
    }

    /// Sjanger, stil, sporliste og merknader for én utgave.
    func utgave(_ releaseId: Int) async throws -> Utgavedetaljer {
        let data = try await hent("/releases/\(releaseId)", [])
        return try JSONDecoder().decode(Utgavedetaljer.self, from: data)
    }

    /// Artistprofilen på Discogs, brukt når Wikipedia ikke har noe om albumet eller artisten.
    func artistprofil(_ artistId: Int) async throws -> Artistprofil {
        let data = try await hent("/artists/\(artistId)", [])
        return try JSONDecoder().decode(Artistprofil.self, from: data)
    }

    /// Legger utgivelsen i samlingen, i mappen «Uncategorized» (1).
    func leggISamling(bruker: String, releaseId: Int) async throws {
        _ = try await hent("/users/\(stikomponent(bruker))/collection/folders/1/releases/\(releaseId)", [], metode: "POST")
    }

    // MARK: - Utgavevelger

    /// Alle utgivelser med strekkoden, også de uoffisielle (piratplater kopierer ofte koden).
    func utgaverMedStrekkode(_ kode: String) async throws -> [Utgave] {
        var varianter = [kode]
        if kode.count == 13, kode.hasPrefix("0") { varianter.append(String(kode.dropFirst())) }
        var alle: [Utgave] = []
        for variant in varianter {
            let data = try await hent("/database/search", [
                URLQueryItem(name: "type", value: "release"),
                URLQueryItem(name: "barcode", value: variant),
                URLQueryItem(name: "per_page", value: "50"),
            ])
            let svar = try JSONDecoder().decode(Utgavesok.self, from: data)
            for r in svar.results ?? [] where !alle.contains(where: { $0.id == r.id }) {
                alle.append(r.utgave)
            }
            if !alle.isEmpty { break }
        }
        return alle
    }

    /// Én side med utgaver av albumet (versjonene under Discogs-masteren).
    /// Kjente album har hundrevis av utgaver, og dette kallet er tregt hos Discogs,
    /// så det hentes én side om gangen, helst bare i ett format.
    func versjoner(master: Int, artist: String, format: String?, side: Int) async throws -> (utgaver: [Utgave], flereSider: Bool) {
        var sporring = [URLQueryItem(name: "per_page", value: "50"),
                        URLQueryItem(name: "page", value: "\(side)")]
        if let format { sporring.append(URLQueryItem(name: "format", value: format)) }
        let data = try await hent("/masters/\(master)/versions", sporring)
        let svar = try JSONDecoder().decode(Versjonssvar.self, from: data)
        return ((svar.versions ?? []).map { $0.utgave(master: master, artist: artist) },
                side < (svar.pagination?.pages ?? 1))
    }

    /// Fritt søk etter utgaver, for eksempel «Pink Floyd Division Bell» eller «CD EMD 1055».
    func sokUtgaver(_ tekst: String) async throws -> [Utgave] {
        let data = try await hent("/database/search", [
            URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "q", value: tekst),
            URLQueryItem(name: "per_page", value: "50"),
        ])
        return (try JSONDecoder().decode(Utgavesok.self, from: data).results ?? []).map(\.utgave)
    }

    /// Når albumet ikke har master: søk på artist og tittel.
    func utgaverMedTittel(artist: String, album: String) async throws -> [Utgave] {
        let data = try await hent("/database/search", [
            URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "release_title", value: album),
            URLQueryItem(name: "per_page", value: "50"),
        ])
        return (try JSONDecoder().decode(Utgavesok.self, from: data).results ?? []).map(\.utgave)
    }

    /// Fjerner ett eksemplar av utgivelsen fra samlingen, uansett mappe.
    /// Gir false hvis utgivelsen ikke lå i samlingen.
    func fjernFraSamling(bruker: String, releaseId: Int) async throws -> Bool {
        let data = try await hent("/users/\(stikomponent(bruker))/collection/releases/\(releaseId)", [])
        struct Svar: Decodable {
            struct Eksemplar: Decodable {
                let instance_id: Int
                let folder_id: Int
            }
            let releases: [Eksemplar]?
        }
        guard let eksemplar = try JSONDecoder().decode(Svar.self, from: data).releases?.first else { return false }
        _ = try await hent("/users/\(stikomponent(bruker))/collection/folders/\(eksemplar.folder_id)/releases/\(releaseId)/instances/\(eksemplar.instance_id)",
                           [], metode: "DELETE")
        return true
    }

    /// Legger utgivelsen i ønskelisten (wantlist) på Discogs.
    func leggIOnskeliste(bruker: String, releaseId: Int) async throws {
        _ = try await hent("/users/\(stikomponent(bruker))/wants/\(releaseId)", [], metode: "PUT")
    }

    private func stikomponent(_ tekst: String) -> String {
        tekst.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? tekst
    }

    private func hent(_ sti: String, _ sporring: [URLQueryItem], metode: String = "GET", forsok: Int = 0) async throws -> Data {
        let start = max(Date(), nesteLedige)
        nesteLedige = start.addingTimeInterval(minsteIntervall)
        let vent = start.timeIntervalSinceNow
        if vent > 0 {
            try await Task.sleep(nanoseconds: UInt64(vent * 1_000_000_000))
        }

        var komponenter = URLComponents(string: "https://api.discogs.com\(sti)")!
        komponenter.queryItems = sporring.isEmpty ? nil : sporring
        var foresporsel = URLRequest(url: komponenter.url!, timeoutInterval: 30)
        foresporsel.httpMethod = metode
        foresporsel.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        foresporsel.setValue("CDSkanner/2.0 +https://github.com/danjoakim/cd-hylle-skanner", forHTTPHeaderField: "User-Agent")
        foresporsel.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, svar) = try await URLSession.shared.data(for: foresporsel)
        let http = svar as? HTTPURLResponse
        let kode = http?.statusCode ?? 0
        if let igjen = http?.value(forHTTPHeaderField: "X-Discogs-Ratelimit-Remaining").flatMap(Int.init) {
            gjenstaende = igjen
        }

        if kode == 429 && forsok < 3 {
            gjenstaende = 0
            try await Task.sleep(nanoseconds: 8_000_000_000)
            return try await hent(sti, sporring, metode: metode, forsok: forsok + 1)
        }
        guard (200..<300).contains(kode) else {
            throw DiscogsFeil.http(kode, HTTP.feiltekst(data))
        }
        return data
    }
}

// MARK: - Discogs-JSON

struct Utgavedetaljer: Decodable {
    struct Spor: Decodable {
        let position: String?
        let title: String?
        let duration: String?
        let type_: String?
    }
    struct Artist: Decodable {
        let id: Int?
        let name: String?
    }
    let genres: [String]?
    let styles: [String]?
    let tracklist: [Spor]?
    let notes: String?
    let artists: [Artist]?
}

struct Artistprofil: Decodable {
    let name: String?
    let profile: String?
}

struct Samlingselement: Hashable {
    let releaseId: Int
    let masterId: Int?
    let artist: String
    let album: String
    let aar: String?
    let format: [String]
    let miniatyr: URL?
    let omslag: URL?
    let lagtTil: Date?
}

private struct Identitet: Decodable {
    let username: String
}

private struct Samlingsside: Decodable {
    struct Sideinfo: Decodable {
        let pages: Int?
    }
    struct Utgivelse: Decodable {
        struct Navn: Decodable {
            let name: String
        }
        struct Grunninfo: Decodable {
            let master_id: Int?
            let title: String?
            let year: Int?
            let thumb: String?
            let cover_image: String?
            let artists: [Navn]?
            let formats: [Navn]?
        }
        let id: Int
        let date_added: String?
        let basic_information: Grunninfo?
    }
    let pagination: Sideinfo?
    let releases: [Utgivelse]
}

private struct Sokesvar: Decodable {
    let results: [Sokeresultat]
}

struct Sokeresultat: Decodable {
    let id: Int
    let master_id: Int?
    let title: String?
    let year: String?
    let country: String?
    let format: [String]?
    let thumb: String?
    let cover_image: String?

    enum CodingKeys: String, CodingKey {
        case id, master_id, title, year, country, format, thumb, cover_image
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        master_id = try? c.decode(Int.self, forKey: .master_id)
        title = try? c.decode(String.self, forKey: .title)
        // Discogs leverer år som tekst, men vær tolerant for tall.
        if let tekst = try? c.decode(String.self, forKey: .year) {
            year = tekst
        } else if let tall = try? c.decode(Int.self, forKey: .year) {
            year = String(tall)
        } else {
            year = nil
        }
        country = try? c.decode(String.self, forKey: .country)
        format = try? c.decode([String].self, forKey: .format)
        thumb = try? c.decode(String.self, forKey: .thumb)
        cover_image = try? c.decode(String.self, forKey: .cover_image)
    }
}

private struct Markedsstatistikk: Decodable {
    struct Belop: Decodable {
        let value: Double?
        let currency: String?
    }
    let lowest_price: Belop?
    let num_for_sale: Int?
}

extension DiscogsTreff {
    /// Discogs-titler har formen «Artist - Album».
    init?(sokeresultat r: Sokeresultat) {
        guard let tittel = r.title, !tittel.isEmpty else { return nil }
        let deler = tittel.components(separatedBy: " - ")
        let artist = deler.count > 1 ? deler[0] : ""
        let album = deler.count > 1 ? deler.dropFirst().joined(separator: " - ") : tittel

        self.init(
            releaseId: r.id,
            masterId: (r.master_id ?? 0) > 0 ? r.master_id : nil,
            artist: Tekst.rensDiscogsNavn(artist),
            album: album.trimmingCharacters(in: .whitespaces),
            aar: (r.year?.isEmpty == false && r.year != "0") ? r.year : nil,
            land: r.country,
            format: r.format ?? [],
            miniatyr: r.thumb.flatMap { $0.isEmpty ? nil : URL(string: $0) },
            omslag: r.cover_image.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        )
    }
}

// MARK: - Utgaver til utgavevelgeren

/// Én utgave av et album, med det som skiller den fra de andre.
struct Utgave: Identifiable, Hashable {
    let treff: DiscogsTreff
    let plateselskap: String?
    let katalognummer: String?
    let eiere: Int?
    let uoffisiell: Bool

    var id: Int { treff.releaseId }

    /// «CD, Album · Norway · 1994»
    var beskrivelse: String {
        [treff.format.prefix(3).joined(separator: ", "), treff.land, treff.aar]
            .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

private struct Utgavesok: Decodable {
    struct Resultat: Decodable {
        struct Fellesskap: Decodable { let have: Int? }
        let id: Int
        let master_id: Int?
        let title: String?
        let year: String?
        let country: String?
        let format: [String]?
        let label: [String]?
        let catno: String?
        let thumb: String?
        let cover_image: String?
        let community: Fellesskap?

        var utgave: Utgave {
            // Tittelen er «Artist - Album».
            let deler = (title ?? "").components(separatedBy: " - ")
            let artist = deler.count > 1 ? Tekst.rensDiscogsNavn(deler[0]) : ""
            let album = deler.count > 1 ? deler.dropFirst().joined(separator: " - ") : (title ?? "")
            let format = self.format ?? []
            let treff = DiscogsTreff(
                releaseId: id, masterId: (master_id ?? 0) > 0 ? master_id : nil,
                artist: artist, album: album, aar: (year?.isEmpty == false && year != "0") ? year : nil,
                land: country, format: format,
                miniatyr: thumb.flatMap { $0.isEmpty ? nil : URL(string: $0) },
                omslag: cover_image.flatMap { $0.isEmpty ? nil : URL(string: $0) })
            return Utgave(treff: treff, plateselskap: label?.first, katalognummer: catno,
                          eiere: community?.have, uoffisiell: format.contains("Unofficial Release"))
        }
    }
    let results: [Resultat]?
}

private struct Versjonssvar: Decodable {
    struct Sider: Decodable { let pages: Int? }
    struct Versjon: Decodable {
        struct Statistikk: Decodable {
            struct Fellesskap: Decodable { let in_collection: Int? }
            let community: Fellesskap?
        }
        let id: Int
        let title: String?
        let format: String?
        let label: String?
        let catno: String?
        let country: String?
        let released: String?
        let thumb: String?
        let stats: Statistikk?

        func utgave(master: Int, artist: String) -> Utgave {
            let format = (self.format ?? "").components(separatedBy: ", ").filter { !$0.isEmpty }
            let aar = released.map { String($0.prefix(4)) }.flatMap { $0.count == 4 && $0 != "0000" ? $0 : nil }
            let bilde = thumb.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            let treff = DiscogsTreff(releaseId: id, masterId: master, artist: artist, album: title ?? "",
                                     aar: aar, land: country, format: format, miniatyr: bilde, omslag: bilde)
            return Utgave(treff: treff, plateselskap: label, katalognummer: catno,
                          eiere: stats?.community?.in_collection,
                          uoffisiell: format.contains("Unofficial Release"))
        }
    }
    let pagination: Sider?
    let versions: [Versjon]?
}
