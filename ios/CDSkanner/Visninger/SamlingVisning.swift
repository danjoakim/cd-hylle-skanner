import SwiftUI

/// Min samling: platene du eier, med søk, filtre, sortering og terningkast.
struct SamlingVisning: View {
    @Environment(Samling.self) private var samling
    @Environment(Vurderinger.self) private var vurderinger
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Skanner.self) private var skanner
    @Environment(Albumlister.self) private var albumlister

    @State private var sok = ""
    @State private var filter: Samlingsfilter = .alle
    // Ny nøkkel, så alle starter alfabetisk etter artist.
    @AppStorage("samlingSortering2") private var sortering: Samlingssortering = .artist
    @AppStorage("samlingSomRutenett") private var somRutenett = true

    @State private var visStrekkode = false
    @State private var visNyPlate = false
    @State private var visDiscogsSok = false
    @State private var visInnstillinger = false
    @State private var manglerDiscogs = false
    @State private var importbeskjed: String?

    private var utvalg: [Samlingsplate] {
        let sokeord = Tekst.normaliser(sok)
        let filtrert = samling.plater.filter { plate in
            switch filter {
            case .alle: break
            case .cd: if plate.format != "CD" { return false }
            case .lp: if plate.format != "LP" { return false }
            case .kassett: if plate.format != "Kassett" { return false }
            case .utenTerning: if vurderinger.terning(for: plate) != nil { return false }
            case .rs500, .tusen, .norske:
                let id = filter == .rs500 ? "rs500" : filter == .tusen ? "1001" : "norske-klassikere"
                if !albumlister.treff(for: plate).contains(where: { $0.listeId == id }) { return false }
            }
            guard !sokeord.isEmpty else { return true }
            return Tekst.normaliser("\(plate.artist) \(plate.album)").contains(sokeord)
        }
        switch sortering {
        case .sistLagtTil:
            return filtrert.sorted { $0.lagtTil > $1.lagtTil }
        case .artist:
            return filtrert
                .map { (plate: $0, navn: Alfabet.sortnavn($0.artist), tittel: Alfabet.sortnavn($0.album, utenThe: false)) }
                .sorted { a, b in
                    let r = Alfabet.sammenlign(a.navn, b.navn)
                    if r != .orderedSame { return r == .orderedAscending }
                    // Samme artist: eldste plate først, slik de står i hylla.
                    let aa = a.plate.aar ?? "9999", ab = b.plate.aar ?? "9999"
                    if aa != ab { return aa < ab }
                    return Alfabet.sammenlign(a.tittel, b.tittel) == .orderedAscending
                }
                .map(\.plate)
        case .album:
            return filtrert
                .map { (plate: $0, tittel: Alfabet.sortnavn($0.album, utenThe: false), navn: Alfabet.sortnavn($0.artist)) }
                .sorted { a, b in
                    let r = Alfabet.sammenlign(a.tittel, b.tittel)
                    if r != .orderedSame { return r == .orderedAscending }
                    return Alfabet.sammenlign(a.navn, b.navn) == .orderedAscending
                }
                .map(\.plate)
        case .terning:
            return filtrert.sorted { (vurderinger.terning(for: $0) ?? 0) > (vurderinger.terning(for: $1) ?? 0) }
        }
    }

    /// Platene delt i bolker med overskrift: én per bokstav, eller én per terningkast.
    /// «Sist lagt til» har bare én bolk uten overskrift.
    private func seksjoner(_ plater: [Samlingsplate]) -> [Samlingsseksjon] {
        let nokkel: (Samlingsplate) -> String
        switch sortering {
        case .sistLagtTil:
            return [Samlingsseksjon(id: "alle", tittel: nil, plater: plater)]
        case .artist:
            nokkel = { Alfabet.bokstav(for: Alfabet.sortnavn($0.artist)) }
        case .album:
            nokkel = { Alfabet.bokstav(for: Alfabet.sortnavn($0.album, utenThe: false)) }
        case .terning:
            nokkel = { plate in vurderinger.terning(for: plate).map { "\($0)" } ?? "–" }
        }
        var bolker: [Samlingsseksjon] = []
        for plate in plater {
            let id = nokkel(plate)
            if bolker.last?.id == id {
                bolker[bolker.count - 1].plater.append(plate)
            } else {
                let tittel = sortering == .terning ? (id == "–" ? "Uten terning" : "Terningkast \(id)") : id
                bolker.append(Samlingsseksjon(id: id, tittel: tittel, plater: [plate]))
            }
        }
        return bolker
    }

    private var antallMedTerning: Int {
        samling.plater.filter { vurderinger.terning(for: $0) != nil }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if samling.erTom {
                    TomSamling(bippInn: bippInn, skrivInn: { visNyPlate = true },
                               hentFraDiscogs: hentFraDiscogs, importbeskjed: importbeskjed)
                } else {
                    innhold
                }
            }
            .navigationTitle("Min samling")
            .navigationDestination(for: UUID.self) { id in
                SamlingsplateVisning(id: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(action: bippInn) {
                            Label("Bipp inn med strekkode", systemImage: "barcode.viewfinder")
                        }
                        Button {
                            if innstillinger.harDiscogs { visDiscogsSok = true } else { manglerDiscogs = true }
                        } label: {
                            Label("Søk etter plate", systemImage: "magnifyingglass")
                        }
                        Button { visNyPlate = true } label: {
                            Label("Skriv inn selv", systemImage: "square.and.pencil")
                        }
                        Button(action: hentFraDiscogs) {
                            Label("Hent fra Discogs", systemImage: "arrow.down.circle")
                        }
                        .disabled(samling.importerer)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Legg til plater")
                }
            }
            .fullScreenCover(isPresented: $visStrekkode) {
                StrekkodeVisning(samlingsmodus: true)
            }
            .sheet(isPresented: $visNyPlate) {
                NyPlateVisning()
            }
            .sheet(isPresented: $visDiscogsSok) {
                DiscogsSokVisning()
            }
            .sheet(isPresented: $visInnstillinger, onDismiss: { skanner.innstillingerEndret() }) {
                InnstillingerVisning()
            }
            .alert("Mangler Discogs-token", isPresented: $manglerDiscogs) {
                Button("Gå til innstillinger") { visInnstillinger = true }
                Button("Ikke nå", role: .cancel) {}
            } message: {
                Text("Strekkoder slås opp på Discogs, så det trengs et Discogs-token. Du lager det gratis på discogs.com under Settings → Developers. Du kan også skrive inn platene selv.")
            }
        }
    }

    /// Bokstavregisteret langs høyre kant, som i Kontakter. Bare ved alfabetisk sortering.
    private var visRegister: Bool {
        (sortering == .artist || sortering == .album) && samling.antall >= 20
    }

    @ViewBuilder
    private func bolkInnhold(_ plater: [Samlingsplate]) -> some View {
        let artistForst = sortering == .artist
        if somRutenett {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 16) {
                ForEach(plater) { plate in
                    NavigationLink(value: plate.id) {
                        PlateRute(plate: plate, terning: vurderinger.terning(for: plate),
                                  lister: albumlister.treff(for: plate), artistForst: artistForst)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 16)
        } else {
            ForEach(plater) { plate in
                NavigationLink(value: plate.id) {
                    PlateRad(plate: plate, terning: vurderinger.terning(for: plate),
                             lister: albumlister.treff(for: plate), artistForst: artistForst)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }

    private var innhold: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(oppsummering)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if !albumlister.lister.isEmpty {
                        HStack(spacing: 10) {
                            ForEach(albumlister.lister) { liste in
                                NavigationLink {
                                    ListeOversiktVisning(liste: liste)
                                } label: {
                                    Listefremdrift(liste: liste,
                                                   eide: albumlister.eide(liste, i: samling.plater).count)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 4)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Samlingsfilter.allCases) { valg in
                                Button {
                                    filter = valg
                                } label: {
                                    Text(valg.navn)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .foregroundStyle(filter == valg ? Color.white : Color.primary)
                                        .background(filter == valg ? Color.aksent : Color(.secondarySystemBackground),
                                                    in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(filter == valg ? .isSelected : [])
                            }
                        }
                    }

                    HStack {
                        Menu {
                            Picker("Sorter", selection: $sortering) {
                                ForEach(Samlingssortering.allCases) { valg in
                                    Text(valg.navn).tag(valg)
                                }
                            }
                        } label: {
                            Label(sortering.navn, systemImage: "arrow.up.arrow.down")
                                .font(.subheadline)
                        }
                        Spacer()
                        Picker("Visning", selection: $somRutenett) {
                            Image(systemName: "square.grid.3x3").tag(true).accessibilityLabel("Rutenett")
                            Image(systemName: "list.bullet").tag(false).accessibilityLabel("Liste")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 100)
                    }

                    let plater = utvalg
                    if plater.isEmpty {
                        ContentUnavailableView.search(text: sok)
                            .padding(.top, 30)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(seksjoner(plater)) { bolk in
                                Section {
                                    bolkInnhold(bolk.plater)
                                } header: {
                                    if let tittel = bolk.tittel {
                                        Text(tittel)
                                            .font(.headline)
                                            .foregroundStyle(Color.aksent)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.vertical, 6)
                                            .background(Color(.systemBackground))
                                            .accessibilityAddTraits(.isHeader)
                                    }
                                }
                                .id(bolk.id)
                            }
                        }
                    }
                }
                .padding(.leading)
                .padding(.trailing, visRegister ? 26 : 16)
                .padding(.bottom)
            }
            .overlay(alignment: .trailing) {
                if visRegister {
                    Alfabetregister(bokstaver: seksjoner(utvalg).map(\.id)) { bokstav in
                        proxy.scrollTo(bokstav, anchor: .top)
                    }
                    .padding(.trailing, 2)
                }
            }
        }
        .searchable(text: $sok, prompt: "Søk i samlingen")
    }

    private var oppsummering: String {
        var deler = [samling.antall == 1 ? "1 plate" : "\(samling.antall) plater"]
        let formater = ["CD", "LP", "Kassett"].compactMap { format -> String? in
            let n = samling.plater.filter { $0.format == format }.count
            return n == 0 ? nil : "\(n) \(format)"
        }
        // Fordelingen sier bare noe når samlingen har mer enn ett format.
        if formater.count > 1 { deler += formater }
        if antallMedTerning > 0 { deler.append("\(antallMedTerning) med terning") }
        return deler.joined(separator: " · ")
    }

    private func bippInn() {
        if innstillinger.harDiscogs {
            visStrekkode = true
        } else {
            manglerDiscogs = true
        }
    }

    private func hentFraDiscogs() {
        guard innstillinger.harDiscogs else {
            manglerDiscogs = true
            return
        }
        importbeskjed = nil
        Task {
            if let nye = await samling.hentFraDiscogs(med: skanner.discogsKlient()) {
                importbeskjed = nye == 0 ? "Ingen nye plater på Discogs" : "\(nye) plater hentet fra Discogs"
            } else if let feil = samling.feilmelding {
                importbeskjed = "Det gikk ikke: \(feil)"
            }
        }
    }
}

enum Samlingsfilter: String, CaseIterable, Identifiable {
    case alle, cd, lp, kassett, utenTerning, rs500, tusen, norske
    var id: String { rawValue }
    var navn: String {
        switch self {
        case .alle: return "Alle"
        case .cd: return "CD"
        case .lp: return "LP"
        case .kassett: return "Kassett"
        case .utenTerning: return "Uten terning"
        case .rs500: return "RS 500"
        case .tusen: return "1001"
        case .norske: return "Norske klassikere"
        }
    }
}

enum Samlingssortering: String, CaseIterable, Identifiable {
    case artist, album, sistLagtTil, terning
    var id: String { rawValue }
    var navn: String {
        switch self {
        case .sistLagtTil: return "Sist lagt til"
        case .artist: return "Artist"
        case .album: return "Album"
        case .terning: return "Terningkast"
        }
    }
}

struct Samlingsseksjon: Identifiable {
    let id: String
    let tittel: String?
    var plater: [Samlingsplate]
}

/// Bokstavene langs høyre kant. Trykk eller dra fingeren for å hoppe.
private struct Alfabetregister: View {
    let bokstaver: [String]
    let hopp: (String) -> Void
    @State private var aktiv: String?

    private let hoyde: CGFloat = 15

    var body: some View {
        VStack(spacing: 0) {
            ForEach(bokstaver, id: \.self) { bokstav in
                Text(bokstav)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(aktiv == bokstav ? Color.primary : Color.aksent)
                    .frame(width: 20, height: hoyde)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { verdi in
                    guard !bokstaver.isEmpty else { return }
                    let i = min(max(Int((verdi.location.y - 4) / hoyde), 0), bokstaver.count - 1)
                    if bokstaver[i] != aktiv {
                        aktiv = bokstaver[i]
                        hopp(bokstaver[i])
                    }
                }
                .onEnded { _ in aktiv = nil }
        )
        .sensoryFeedback(.selection, trigger: aktiv) { _, ny in ny != nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bokstavregister")
        .accessibilityValue(aktiv ?? "")
        .accessibilityAdjustableAction { retning in
            let i = aktiv.flatMap { bokstaver.firstIndex(of: $0) } ?? -1
            let ny = retning == .increment ? i + 1 : i - 1
            guard bokstaver.indices.contains(ny) else { return }
            aktiv = bokstaver[ny]
            hopp(bokstaver[ny])
        }
    }
}

// MARK: - Tom samling

private struct TomSamling: View {
    @Environment(Samling.self) private var samling
    let bippInn: () -> Void
    let skrivInn: () -> Void
    let hentFraDiscogs: () -> Void
    let importbeskjed: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image("Jeger")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 28))
                    .accessibilityHidden(true)
                Text("Hylla er tom, foreløpig")
                    .font(.title2.weight(.bold))
                Text("Legg inn platene du eier, så vet jegeren hva du har fra før når du står i butikken.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(spacing: 10) {
                    Button(action: bippInn) {
                        Label("Bipp inn platene", systemImage: "barcode.viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button(action: hentFraDiscogs) {
                        if samling.importerer {
                            HStack { ProgressView(); Text("Henter fra Discogs …") }
                                .frame(maxWidth: .infinity)
                        } else {
                            Label("Hent fra Discogs", systemImage: "arrow.down.circle")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(samling.importerer)
                    Button("Skriv inn selv", action: skrivInn)
                        .padding(.top, 2)
                }
                .controlSize(.large)
                .padding(.top, 6)

                if let importbeskjed {
                    Text(importbeskjed)
                        .font(.footnote)
                        .foregroundStyle(Color.aksent)
                }

                Label("Samlingen lagres på telefonen og kommer med i iCloud-sikkerhetskopien. Du trenger ingen Discogs-konto.",
                      systemImage: "icloud")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
            .padding(24)
        }
    }
}

// MARK: - Rute og rad

/// Omslag, eller en fargeflate med tittelen når omslaget mangler.
struct PlateOmslag: View {
    let plate: Samlingsplate
    var hjorne: CGFloat = 8

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url = plate.omslag ?? plate.miniatyr {
                    AsyncImage(url: url) { bilde in
                        bilde.resizable().scaledToFill()
                    } placeholder: {
                        erstatning
                    }
                } else {
                    erstatning
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: hjorne))
    }

    private var erstatning: some View {
        ZStack(alignment: .bottomLeading) {
            farge
            Text(plate.album.isEmpty ? plate.artist : plate.album)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .padding(6)
        }
    }

    /// Fast farge per plate, så den ikke bytter hver gang appen åpnes.
    private var farge: Color {
        let fargene: [Color] = [
            Color(red: 0.18, green: 0.36, blue: 0.27), Color(red: 0.71, green: 0.25, blue: 0.06),
            Color(red: 0.20, green: 0.29, blue: 0.45), Color(red: 0.45, green: 0.31, blue: 0.20),
            Color(red: 0.42, green: 0.22, blue: 0.40), Color(red: 0.30, green: 0.30, blue: 0.32),
        ]
        let sum = plate.tekstnokkel.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return fargene[sum % fargene.count]
    }
}

struct PlateRute: View {
    let plate: Samlingsplate
    var terning: Int?
    var lister: [Albumlister.Treff] = []
    /// Ved sortering på artist står artisten øverst, så rekkefølgen er lett å følge.
    var artistForst = false

    private var albumnavn: String { plate.album.isEmpty ? "Ukjent album" : plate.album }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PlateOmslag(plate: plate)
                .overlay(alignment: .topLeading) {
                    if !plate.format.isEmpty {
                        Text(plate.format)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 4))
                            .padding(4)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let terning {
                        Image(systemName: "die.face.\(terning).fill")
                            .font(.title3)
                            .foregroundStyle(Color.aksent, Color.white)
                            .padding(4)
                            .accessibilityLabel("Terningkast \(terning)")
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !lister.isEmpty {
                        Listelapper(treff: lister)
                            .padding(4)
                    }
                }
            Text(artistForst ? plate.artist : albumnavn)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(artistForst ? albumnavn : plate.artist)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct PlateRad: View {
    let plate: Samlingsplate
    var terning: Int?
    var lister: [Albumlister.Treff] = []
    /// Ved sortering på artist står artisten øverst, så rekkefølgen er lett å følge.
    var artistForst = false

    private var albumnavn: String { plate.album.isEmpty ? "Ukjent album" : plate.album }

    var body: some View {
        HStack(spacing: 12) {
            PlateOmslag(plate: plate, hjorne: 6)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(artistForst ? plate.artist : albumnavn)
                    .font(.headline)
                    .lineLimit(1)
                Text(artistForst ? albumnavn : plate.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                let detaljer = [plate.format.isEmpty ? nil : plate.format, plate.aar].compactMap { $0 }
                if !detaljer.isEmpty || !lister.isEmpty {
                    HStack(spacing: 6) {
                        if !detaljer.isEmpty {
                            Text(detaljer.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // Listene som stille tekst, ikke merker, så raden holder seg rolig.
                        if !lister.isEmpty {
                            Text(lister.map(\.merke).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(Color.aksent)
                                .lineLimit(1)
                                .accessibilityLabel(lister.map { t in t.nr.map { "Nummer \($0) på \(t.navn)" } ?? "På \(t.navn)" }.joined(separator: ", "))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let terning {
                Image(systemName: "die.face.\(terning).fill")
                    .font(.title3)
                    .foregroundStyle(Color.aksent)
                    .accessibilityLabel("Terningkast \(terning)")
            }
        }
    }
}

/// Runde lapper øverst til høyre på omslaget, som prislappene i bruktbutikken.
/// Én per liste, litt skjeve og lagt delvis over hverandre.
struct Listelapper: View {
    let treff: [Albumlister.Treff]

    private static let skjevhet: [Double] = [-8, 6, -3]

    var body: some View {
        HStack(spacing: -7) {
            // Første liste lengst til høyre og øverst, de neste stikker ut til venstre bak den.
            ForEach(Array(treff.prefix(3).enumerated().reversed()), id: \.element.id) { i, t in
                lapp(t)
                    .rotationEffect(.degrees(Self.skjevhet[i]))
                    .offset(y: CGFloat(i) * 4)
                    .zIndex(Double(-i))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(treff.map { t in t.nr.map { "Nummer \($0) på \(t.navn)" } ?? "På \(t.navn)" }.joined(separator: ", "))
    }

    private func lapp(_ t: Albumlister.Treff) -> some View {
        let stor = t.listeId == "rs500" ? "500" : t.listeId == "norske-klassikere" ? "NAK" : t.kort
        return VStack(spacing: -1) {
            Text(stor)
                .font(.system(size: stor.count > 3 ? 7.5 : 9.5, weight: .heavy))
                .tracking(-0.2)
            if let nr = t.nr {
                Text("#\(nr)")
                    .font(.system(size: 6, weight: .semibold))
            }
        }
        .minimumScaleFactor(0.7)
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(width: 25, height: 25)
        .background(Self.farge(t.listeId), in: Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
    }

    static func farge(_ listeId: String) -> Color {
        switch listeId {
        case "rs500": return Color(red: 0.78, green: 0.25, blue: 0.10)
        case "norske-klassikere": return Color(red: 0.11, green: 0.25, blue: 0.55)
        default: return Color(red: 0.10, green: 0.10, blue: 0.10)
        }
    }
}

/// Kort med fremdrift på en albumliste: navn, «x / 500» og en tynn linje.
private struct Listefremdrift: View {
    let liste: Albumlister.Liste
    let eide: Int

    private var andel: Double {
        liste.album.isEmpty ? 0 : Double(eide) / Double(liste.album.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(liste.kortnavn)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.aksent)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(eide)")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.primary)
                Text("/ \(liste.album.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.aksent.opacity(0.15))
                    // Minst en prikk synes, så første plate gir synlig fremgang.
                    Capsule().fill(Color.aksent)
                        .frame(width: eide == 0 ? 0 : max(6, geo.size.width * andel))
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator).opacity(0.5), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(liste.navn): \(eide) av \(liste.album.count)")
    }
}
