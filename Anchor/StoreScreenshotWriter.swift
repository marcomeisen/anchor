#if os(macOS) && DEBUG
import AppKit
import SwiftUI

/// Fotografiert für den Store das echte App-Fenster im in-memory UI-Testmodus.
struct StoreScreenshotWriter: NSViewRepresentable {
    let path: String

    func makeNSView(context: Context) -> WriterView {
        WriterView(path: path)
    }

    func updateNSView(_ view: WriterView, context: Context) {}

    final class WriterView: NSView {
        private let path: String
        private var captureScheduled = false

        init(path: String) {
            self.path = path
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !captureScheduled else { return }
            captureScheduled = true
            // Store-Bilder bleiben unabhängig vom Farbmodus des aufnehmenden Macs hell.
            window.appearance = NSAppearance(named: .aqua)
            window.setContentSize(NSSize(width: 1440, height: 900))
            window.center()

            // Die Auswahl im Startargument kann zunächst ein Blatt auf dem Wochenfenster öffnen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak window] in
                guard let self, let content = window?.contentView else { return }
                self.save(content)
            }
        }

        private func save(_ content: NSView) {
            content.layoutSubtreeIfNeeded()
            let bounds = content.bounds
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: bounds) else {
                NSLog("Anchorit Store-Aufnahme: Fensterpuffer fehlt.")
                NSApp.terminate(nil)
                return
            }
            content.cacheDisplay(in: bounds, to: bitmap)
            do {
                if let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.95]) {
                    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                }
            } catch {
                NSLog("Anchorit Store-Aufnahme: %@", error.localizedDescription)
            }
            NSApp.terminate(nil)
        }
    }
}
#endif
