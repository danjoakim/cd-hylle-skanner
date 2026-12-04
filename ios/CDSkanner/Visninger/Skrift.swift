import CoreText
import UIKit

/// Playfair Display Black Italic til navnet «Skivejeger» (SIL Open Font License, se Skrift/PlayfairDisplay-OFL.txt).
enum Skrift {
    static let tittelnavn = "PlayfairDisplayItalic-BlackItalic"

    /// Registrerer skriften fra app-pakken og bruker den i store titler i navigasjonslinjen.
    /// Kalles én gang ved oppstart.
    static func settOpp() {
        if let url = Bundle.main.url(forResource: "PlayfairDisplay-BlackItalic", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        guard let stor = UIFont(name: tittelnavn, size: 36) else { return }
        // Bare hovedskjermen har stor tittel; små titler i andre visninger beholder systemskriften.
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: stor, .foregroundColor: UIColor.label]
    }
}
