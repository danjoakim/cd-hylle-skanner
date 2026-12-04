import Foundation

/// Normalisering og fuzzy sammenligning av artist- og albumnavn.
enum Tekst {
    /// Små bokstaver, uten aksenter, tegnsetting, Discogs-nummerering og «The» foran.
    static func normaliser(_ tekst: String) -> String {
        var t = tekst.replacingOccurrences(of: #"\(\d+\)"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "&", with: " and ")
        t = t.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "nb_NO"))
        t = t.lowercased()
        let renset = String(t.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " })
        var ord = renset.split(separator: " ").map(String.init)
        if ord.count > 1, ord.first == "the" {
            ord.removeFirst()
        }
        return ord.joined(separator: " ")
    }

    /// Likhet mellom 0 og 1. Et helt ord-for-ord-utdrag (minst 4 tegn) gir 0,9,
    /// slik at «Horn» matcher «Melissa Horn», men ikke «16 Horsepower».
    static func likhet(_ a: String, _ b: String) -> Double {
        let x = normaliser(a)
        let y = normaliser(b)
        if x.isEmpty || y.isEmpty { return x == y ? 1 : 0 }
        if x == y { return 1 }

        let kortest = x.count <= y.count ? x : y
        let lengst = x.count <= y.count ? y : x
        if kortest.count >= 4, " \(lengst) ".contains(" \(kortest) ") {
            return 0.9
        }

        let d = avstand(x, y)
        return 1 - Double(d) / Double(max(x.count, y.count))
    }

    /// Levenshtein-avstand.
    static func avstand(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }

        var forrige = Array(0...y.count)
        var gjeldende = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            gjeldende[0] = i
            for j in 1...y.count {
                let kostnad = x[i - 1] == y[j - 1] ? 0 : 1
                gjeldende[j] = min(forrige[j] + 1, gjeldende[j - 1] + 1, forrige[j - 1] + kostnad)
            }
            swap(&forrige, &gjeldende)
        }
        return forrige[y.count]
    }

    /// Fjerner Discogs sine «(2)» og «*» fra artistnavn.
    static func rensDiscogsNavn(_ navn: String) -> String {
        var t = navn.replacingOccurrences(of: #"\s*\(\d+\)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "*", with: "")
        return t.trimmingCharacters(in: .whitespaces)
    }
}
