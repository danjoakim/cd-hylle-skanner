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
        Group {
            if let info = lager.info(for: releaseId) {
                if info.erTom && lager.henter.contains(releaseId) {
                    Section("Om albumet") {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Henter omtale …").foregroundStyle(.secondary)
                        }
                    }
                } else if info.erTom {
                    Section("Om albumet") {
                        Text("Fant ingen omtale av dette albumet.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    innhold(info)
                }
            } else if lager.feilet.contains(releaseId) && !lager.henter.contains(releaseId) {
                Section("Om albumet") {
                    Button("Fikk ikke hentet omtalen. Prøv igjen") { Task { await hent() } }
                }
            } else {
                // Må alltid vise noe her: uten innhold blir .task under aldri kjørt.
                Section("Om albumet") {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Henter omtale …").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: releaseId) { await hent() }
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

    private func hent() async {
        await lager.hent(releaseId: releaseId, masterId: masterId,
                         discogs: innstillinger.harDiscogs ? skanner.discogsKlient() : nil)
    }
}
