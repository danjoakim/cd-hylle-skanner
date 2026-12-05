import SwiftUI

/// Små merker som «RS 500 #42» og «1001».
struct Listemerker: View {
    let treff: [Albumlister.Treff]
    var liten = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(treff) { t in
                Text(t.merke)
                    .font((liten ? Font.caption2 : Font.caption).weight(.bold))
                    .foregroundStyle(Color.aksent)
                    .padding(.horizontal, liten ? 4 : 6)
                    .padding(.vertical, 1)
                    .overlay(Capsule().stroke(Color.aksent.opacity(0.6), lineWidth: 1))
                    .accessibilityLabel(t.nr.map { "Nummer \($0) på \(t.navn)" } ?? "På \(t.navn)")
            }
        }
    }
}

/// Seksjon på detaljsiden: hvilke lister albumet står på.
struct ListeSeksjon: View {
    let treff: [Albumlister.Treff]

    var body: some View {
        if !treff.isEmpty {
            Section("På listene") {
                ForEach(treff) { t in
                    LabeledContent(t.navn, value: t.nr.map { "Nr. \($0)" } ?? "Med")
                }
            }
        }
    }
}

/// Én liste: hvor mange du eier, og hvilke.
struct ListeOversiktVisning: View {
    let liste: Albumlister.Liste

    @Environment(Albumlister.self) private var albumlister
    @Environment(Samling.self) private var samling
    @State private var visning: Utvalg = .har

    enum Utvalg: String, CaseIterable, Identifiable {
        case har, mangler, alle
        var id: String { rawValue }
        var navn: String {
            switch self {
            case .har: return "Har"
            case .mangler: return "Mangler"
            case .alle: return "Alle"
            }
        }
    }

    var body: some View {
        let eide = albumlister.eide(liste, i: samling.plater)
        let rader = liste.album.enumerated().filter { i, _ in
            switch visning {
            case .har: return eide[i] != nil
            case .mangler: return eide[i] == nil
            case .alle: return true
            }
        }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Du har \(eide.count) av \(liste.album.count)")
                        .font(.title3.weight(.semibold))
                    ProgressView(value: Double(eide.count), total: Double(max(liste.album.count, 1)))
                        .tint(Color.aksent)
                }
                .padding(.vertical, 4)
                Picker("Vis", selection: $visning) {
                    ForEach(Utvalg.allCases) { Text($0.navn).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                ForEach(rader, id: \.offset) { i, album in
                    if let plate = eide[i] {
                        NavigationLink(value: plate.id) { rad(album, eier: true) }
                    } else {
                        rad(album, eier: false)
                    }
                }
            } footer: {
                if visning == .har && eide.isEmpty {
                    Text("Ingen av platene i samlingen står på denne listen ennå.")
                }
            }
        }
        .navigationTitle(liste.kort)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func rad(_ album: Albumlister.Oppforing, eier: Bool) -> some View {
        HStack(spacing: 12) {
            if let nr = album.nr {
                Text("\(nr)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(album.album).lineLimit(1)
                Text([album.artist, album.aar].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if eier {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.aksent)
                    .accessibilityLabel("I samlingen")
            }
        }
    }
}
