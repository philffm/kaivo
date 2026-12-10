import AVFoundation
import SwiftUI
import VisionKit

/// "Scan code": the camera inside the app, for the code of a library that Kaivou on the computer shows. Only such a code
/// is taken; the picture goes nowhere.
struct CodeScanner: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// Whether the camera may be used; nil while it is asked.
    @State private var allowed: Bool?

    var body: some View {
        NavigationStack {
            Group {
                if !DataScannerViewController.isSupported {
                    ContentUnavailableView("This device cannot scan codes here.", systemImage: "camera",
                                           description: Text("Use the Camera app, or paste the code."))
                } else if allowed == false {
                    ContentUnavailableView {
                        Label("Kaivou may not use the camera.", systemImage: "camera")
                    } actions: {
                        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    }
                } else if allowed == true {
                    Camera { code in
                        found(code)
                        dismiss()
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) {
                        Text("Point the camera at the code on your computer.")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                            .padding(24)
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Scan code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task { if DataScannerViewController.isSupported { allowed = await AVCaptureDevice.requestAccess(for: .video) } }
    }

    private struct Camera: UIViewControllerRepresentable {
        let found: (String) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(found: found) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            // once it is on the screen
            Task { @MainActor in try? scanner.startScanning() }
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
            if !scanner.isScanning { try? scanner.startScanning() }
        }

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
            scanner.stopScanning()
        }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            private let found: (String) -> Void
            private var done = false

            init(found: @escaping (String) -> Void) { self.found = found }

            func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
                for case .barcode(let barcode) in added {
                    guard !done, let text = barcode.payloadStringValue, text.hasPrefix("aish-library://") else { continue }
                    done = true
                    found(text)
                }
            }
        }
    }
}
