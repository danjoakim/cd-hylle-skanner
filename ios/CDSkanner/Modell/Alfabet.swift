import Foundation

/// Alfabetisk ordning slik en platebutikk gjør det: «The» teller ikke,
/// Discogs-tall som «(2)» fjernes, Æ, Ø og Å kommer etter Z, og tall og tegn samles under #.
enum Alfabet {
    static let bokstaver: [String] = (UInt8(65)...UInt8(90)).map { String(UnicodeScalar($0)) } + ["Æ", "Ø", "Å", "#"]

    private static let norsk = Locale(identifier: "nb_NO")

    /// Navnet platen sorteres på. «The Cure» blir «Cure», «Madrugada (2)» blir «Madrugada».
    static func sortnavn(_ navn: String, utenThe: Bool = true) -> String {
        var t = navn.replacingOccurrences(of: #"\s*\(\d+\)\s*$"#, with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if utenThe, t.count > 4, t.lowercased().hasPrefix("the ") {
            t = String(t.dropFirst(4))
        }
        return t
    }

    /// Bokstaven platen havner under. Ö og É følger O og E, men Æ, Ø og Å er egne bokstaver.
    static func bokstav(for sortnavn: String) -> String {
        guard let forste = sortnavn.first else { return "#" }
        let stor = String(forste).uppercased(with: norsk)
        if ["Æ", "Ø", "Å"].contains(stor) { return stor }
        let foldet = stor.folding(options: [.diacriticInsensitive], locale: norsk)
        return bokstaver.dropLast().contains(foldet) ? foldet : "#"
    }

    static func rekkefolge(_ bokstav: String) -> Int {
        bokstaver.firstIndex(of: bokstav) ?? bokstaver.count
    }

    /// Sammenligner to navn: først etter bokstav (så # havner sist), så etter norsk alfabet.
    static func sammenlign(_ a: String, _ b: String) -> ComparisonResult {
        let ra = rekkefolge(bokstav(for: a)), rb = rekkefolge(bokstav(for: b))
        if ra != rb { return ra < rb ? .orderedAscending : .orderedDescending }
        return a.compare(b, options: [.caseInsensitive, .numeric], range: nil, locale: norsk)
    }
}
