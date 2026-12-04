import SwiftUI
import UIKit

/// Systemkameraet, med blits av som standard (blits gir mest gjenskinn på plastomslag).
struct Kamera: UIViewControllerRepresentable {
    let tattBilde: (UIImage) -> Void
    let ferdig: () -> Void

    init(tattBilde: @escaping (UIImage) -> Void, ferdig: @escaping () -> Void) {
        self.tattBilde = tattBilde
        self.ferdig = ferdig
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let velger = UIImagePickerController()
        velger.sourceType = .camera
        velger.cameraCaptureMode = .photo
        velger.cameraFlashMode = .off
        velger.delegate = context.coordinator
        return velger
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Koordinator {
        Koordinator(tattBilde: tattBilde, ferdig: ferdig)
    }

    final class Koordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let tattBilde: (UIImage) -> Void
        let ferdig: () -> Void

        init(tattBilde: @escaping (UIImage) -> Void, ferdig: @escaping () -> Void) {
            self.tattBilde = tattBilde
            self.ferdig = ferdig
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let bilde = info[.originalImage] as? UIImage {
                tattBilde(bilde)
            }
            ferdig()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            ferdig()
        }
    }
}
