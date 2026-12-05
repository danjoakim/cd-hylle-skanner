import SwiftUI

/// Om albumet: omtale fra Wikipedia, sjanger og sporliste fra Discogs. Hentes når platen åpnes.
struct AlbuminfoSeksjon: View {
    let releaseId: Int
    let masterId: Int?

    @Environment(Albuminfolager.self) private var lager
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Skanner.self) private var skanner
    @State private var visSpor = false

    var body: some View {
        let info = lager.info(for: releaseId)
        let henter = lager.henter.contains(releaseId)
        if let info, !info.erTom {
            innhold(info)
        }
        if henter {
            Section {
                if lager.venterPaWiki.contains(releaseId) {
                    ventelinje("Henter omtale fra Wikipedia …")
                }
                if lager.venterPaDiscogs.contains(releaseId) {
                    ventelinje("Henter sporliste fra Discogs …")
                }
            } header: {
                if info?.erTom ?? true { Text("Om albumet") }
            }
        } else if lager.feilet.contains(releaseId) {
            Section("Om albumet") {
                Button("Fikk ikke hentet omtalen. Prøv igjen", action: start)
            }
        } else if let info, info.erTom {
            Section("Om albumet") {
                Text("Fant ingen omtale av dette albumet.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func omtaleseksjon(_ omtale: Wikiklient.Omtale, overskrift: String) -> some View {
        Section {
            // Wikipedia-teksten er ren tekst; bare Discogs-profilen har formatering.
            Avsnitt(tekst: omtale.tekst, markdown: omtale.sprak == "discogs")
                .padding(.vertical, 4)
        } header: {
            Text(overskrift)
        } footer: {
            // Bygges som ferdig streng, så markdown-lenken tolkes.
            let kilde: String = {
                switch omtale.sprak {
                case "no": return "Wikipedia, «\(omtale.tittel)», CC BY-SA 4.0"
                case "en": return "engelsk Wikipedia, «\(omtale.tittel)», CC BY-SA 4.0"
                default: return "artistprofilen på Discogs"
                }
            }()
            if let side = omtale.side {
                Text(LocalizedStringKey("Kilde: [\(kilde)](\(side.absoluteString))."))
            } else {
                Text("Kilde: \(kilde).")
            }
        }
    }

    private func ventelinje(_ tekst: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(tekst).foregroundStyle(.secondary)
        }
    }

    private func start() {
        lager.start(releaseId: releaseId, masterId: masterId,
                    discogs: innstillinger.harDiscogs ? skanner.discogsKlient() : nil)
    }

    @ViewBuilder
    private func innhold(_ info: Albuminfo) -> some View {
        if let omtale = info.omtale {
            omtaleseksjon(omtale, overskrift: "Om albumet")
        } else if let omtale = info.artistomtale {
            omtaleseksjon(omtale, overskrift: "Om \(info.artistnavn ?? omtale.tittel)")
        }

        let sjanger = (info.sjangre + info.stiler).joined(separator: ", ")
        if !sjanger.isEmpty || !info.spor.isEmpty || info.merknader != nil {
            Section {
                if !sjanger.isEmpty {
                    LabeledContent("Sjanger", value: sjanger)
                }
                if !info.spor.isEmpty {
                    DisclosureGroup(isExpanded: $visSpor) {
                        ForEach(Array(info.spor.enumerated()), id: \.offset) { _, spor in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(spor.posisjon)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 26, alignment: .leading)
                                Text(spor.tittel)
                                Spacer(minLength: 4)
                                Text(spor.varighet)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } label: {
                        Text(info.spor.count == 1 ? "1 spor" : "\(info.spor.count) spor")
                    }
                }
                if let merknader = info.merknader {
                    Avsnitt(tekst: merknader, skrift: .footnote, markdown: true)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            } header: {
                Text(info.omtale == nil ? "Om albumet" : "Denne utgaven")
            } footer: {
                Text("Fra Discogs.")
            }
        }
    }
}

/// Starter hentingen av albuminfo når detaljsiden vises. Ligger på hele listen,
/// så den ikke avhenger av hvilken del av seksjonen som vises.
struct HentAlbuminfo: ViewModifier {
    let releaseId: Int?
    let masterId: Int?

    @Environment(Albuminfolager.self) private var lager
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Skanner.self) private var skanner

    func body(content: Content) -> some View {
        content.onAppear(perform: start).onChange(of: releaseId) { _, _ in start() }
    }

    private func start() {
        guard let releaseId else { return }
        lager.start(releaseId: releaseId, masterId: masterId,
                    discogs: innstillinger.harDiscogs ? skanner.discogsKlient() : nil)
    }
}

extension View {
    func hentAlbuminfo(releaseId: Int?, masterId: Int?) -> some View {
        modifier(HentAlbuminfo(releaseId: releaseId, masterId: masterId))
    }
}

/// Tekst delt opp i avsnitt med luft mellom. Fet og kursiv (markdown) vises som det.
struct Avsnitt: View {
    let tekst: String
    var skrift: Font = .body
    var markdown = false

    private var avsnitt: [String] {
        tekst.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(avsnitt.enumerated()), id: \.offset) { _, linje in
                Text(formatert(linje))
                    .font(skrift)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formatert(_ linje: String) -> AttributedString {
        guard markdown else { return AttributedString(linje) }
        let valg = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: linje, options: valg)) ?? AttributedString(linje)
    }
}
