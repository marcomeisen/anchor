import AppKit
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Setzt eine Überschrift über eine App-Aufnahme — für die Store-Bildschirmfotos.
// Wird von `Scripts/store-screenshots.sh` aufgerufen, kann aber auch einzeln laufen:
//
//     swift Scripts/frame-screenshots.swift <eingang.png> <ausgang.jpg> "<Überschrift>"
//
// Warum: Im Store entscheidet man sich in den ersten zwei Bildern. Eine nackte Aufnahme zeigt
// eine Liste mit Nummern; erst der Satz darüber sagt, was ein Anker ist und warum es nur vier
// sind. Die App selbst bleibt unverändert, die Aufnahme wird nur verkleinert und eingerahmt.
//
// Das Ergebnis hat **genau die Pixelgröße der Aufnahme** (App Store Connect prüft die Formate),
// ist JPEG ohne Alphakanal und folgt „Blatt": kühles Hellgrau, Tinte, Systemschrift, eine
// Haarlinie um die Aufnahme. Kein Verlauf, kein Schatten, kein Gerätrahmen. Gezeichnet wird über
// reines CoreGraphics und CoreText, nicht über `NSImage.draw`.

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("Aufruf: swift Scripts/frame-screenshots.swift <eingang> <ausgang.jpg> \"<Überschrift>\"\n".utf8))
    exit(2)
}
let inputURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments[2])
let caption = arguments[3]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("frame-screenshots: \(message)\n".utf8))
    exit(1)
}

guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let screenshot = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fail("\(inputURL.path) nicht lesbar")
}

let width = screenshot.width
let height = screenshot.height
let size = CGSize(width: width, height: height)
let isLandscape = width > height

// Farben aus `AnkerColor` (hell): Grund, Tinte, Haarlinie.
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ red: Int, _ green: Int, _ blue: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [CGFloat(red) / 255, CGFloat(green) / 255, CGFloat(blue) / 255, alpha])!
}
let ground = color(0xEE, 0xEF, 0xF1)
let ink = color(0x14, 0x16, 0x1A)
let hairline = color(0x14, 0x16, 0x1A, 0.14)

guard let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else { fail("Zeichenfläche nicht anlegbar") }

context.setFillColor(ground)
context.fill(CGRect(origin: .zero, size: size))

// Aufteilung: oben die Überschrift, darunter die verkleinerte Aufnahme. CoreGraphics zählt
// von unten, deshalb wird die Aufnahme von unten her gesetzt.
let captionHeight = size.height * (isLandscape ? 0.17 : 0.16)
let bottomMargin = size.height * (isLandscape ? 0.04 : 0.025)
let sideMargin = size.width * (isLandscape ? 0.08 : 0.07)
let scale = min((size.height - captionHeight - bottomMargin) / size.height,
                (size.width - 2 * sideMargin) / size.width)
let shotSize = CGSize(width: size.width * scale, height: size.height * scale)
let shotRect = CGRect(x: (size.width - shotSize.width) / 2, y: bottomMargin,
                      width: shotSize.width, height: shotSize.height)
// Das iPad hat flachere Ecken als das iPhone; mit dem iPhone-Radius schnitt die Ecke die Uhrzeit an.
let isTablet = !isLandscape && Double(width) / Double(height) > 0.6
let radius = shotSize.width * (isLandscape ? 0.012 : (isTablet ? 0.018 : 0.07))

// Kontinuierliche Ecke wie in der App, nicht `CGPath(roundedRect:)`.
let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: shotRect).cgPath
context.saveGState()
context.addPath(path)
context.clip()
context.interpolationQuality = .high
context.draw(screenshot, in: shotRect)
context.restoreGState()

context.addPath(path)
context.setStrokeColor(hairline)
context.setLineWidth(max(1, size.width / 600))
context.strokePath()

// Die Überschrift: Systemschrift, halbfett, zentriert, höchstens zwei Zeilen.
let fontSize = isLandscape ? size.height * 0.052 : size.width * 0.064
let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold) as CTFont
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
paragraph.lineBreakMode = .byWordWrapping
paragraph.lineHeightMultiple = 1.05
// Ausgewogen umbrechen: Passt die Überschrift nicht in eine Zeile, bricht sie an dem
// Leerzeichen um, das die beiden Zeilen am gleichsten lang macht — kein einzelnes Wort
// („Woche.") allein in der zweiten Zeile.
func singleLineWidth(_ text: String) -> CGFloat {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
    ]))
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}
let availableWidth = size.width - 2 * sideMargin
var balancedCaption = caption
if !caption.contains("\n"), singleLineWidth(caption) > availableWidth {
    let spaces = caption.indices.filter { caption[$0] == " " }
    let candidates = spaces.compactMap { index -> (String, CGFloat)? in
        let first = String(caption[..<index])
        let second = String(caption[caption.index(after: index)...])
        let widths = (singleLineWidth(first), singleLineWidth(second))
        guard max(widths.0, widths.1) <= availableWidth else { return nil }
        // Ein Wort mit Komma gehört ans Ende der ersten Zeile, nicht an den Anfang der zweiten
        // („entscheidest / du, was …" liest sich schlechter als „… du, / was …").
        let splitsAfterComma = second.split(separator: " ").first?.hasSuffix(",") ?? false
        return (first + "\n" + second, abs(widths.0 - widths.1) + (splitsAfterComma ? availableWidth : 0))
    }
    if let best = candidates.min(by: { $0.1 < $1.1 }) { balancedCaption = best.0 }
}

let attributed = NSAttributedString(string: balancedCaption, attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
    .paragraphStyle: paragraph,
])
let framesetter = CTFramesetterCreateWithAttributedString(attributed)
let textWidth = size.width - 2 * sideMargin
let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
    framesetter, CFRange(location: 0, length: 0), nil,
    CGSize(width: textWidth, height: captionHeight), nil
)
let textTop = size.height - (captionHeight - fitted.height) / 2 - bottomMargin * 0.4
let textRect = CGRect(x: sideMargin, y: textTop - fitted.height, width: textWidth, height: ceil(fitted.height))
let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: textRect, transform: nil), nil)
CTFrameDraw(frame, context)

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
    fail("\(outputURL.path) nicht schreibbar")
}
CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
guard CGImageDestinationFinalize(destination) else { fail("JPEG nicht geschrieben") }
