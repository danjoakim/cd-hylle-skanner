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
            Section {
                Text(omtale.tekst)
                    .textSelection(.enabled)
            } header: {
                Text("Om albumet")
            } footer: {
                if let side = omtale.side {
                    // Bygges som ferdig streng, så markdown-lenken tolkes.
                    let kilde = omtale.sprak == "no" ? "Wikipedia" : "engelsk Wikipedia"
                    Text(LocalizedStringKey("Kilde: [\(kilde), «\(omtale.tittel)»](\(side.absoluteString)), CC BY-SA 4.0."))
                } else {
                    Text("Kilde: Wikipedia, «\(omtale.tittel)», CC BY-SA 4.0.")
                }
            }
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
                    Text(merknader)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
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
