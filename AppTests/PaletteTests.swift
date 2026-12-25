import SwiftUI
import Testing
import UIKit
@testable import Sleep

/// DESIGN.md: 4.5:1 for all text and 3:1 for chart marks, on both surfaces, light and dark.
@MainActor
struct PaletteTests {
    private func components(_ color: Color, _ style: UIUserInterfaceStyle) -> [Double] {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a]
    }

    /// WCAG 2.2 contrast ratio, after compositing a translucent foreground.
    private func contrast(_ front: Color, on back: Color, _ style: UIUserInterfaceStyle) -> Double {
        let (f, b) = (components(front, style), components(back, style))
        func luminance(_ rgb: [Double]) -> Double {
            let linear = rgb.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        let blended = (0..<3).map { f[$0] * f[3] + b[$0] * (1 - f[3]) }
        let pair = [luminance(blended), luminance(b)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    @Test func blackOnWhiteIsTwentyOne() {
        #expect(abs(contrast(.black, on: .white, .light) - 21) < 0.001)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func textIsReadable(_ style: UIUserInterfaceStyle) {
        for surface in [Palette.surface, Palette.background, Palette.inset] {
            for text in [Color.primary, Palette.secondaryText, Palette.accent] {
                #expect(contrast(text, on: surface, style) >= 4.5)
            }
        }
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func buttonTextIsReadable(_ style: UIUserInterfaceStyle) {
        #expect(contrast(Palette.onInk, on: Palette.ink, style) >= 4.5)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func chartMarksAreVisible(_ style: UIUserInterfaceStyle) {
        for mark in [Palette.sleep, Palette.thread] {
            for ground in [Palette.background, Palette.surface, Palette.inset] { #expect(contrast(mark, on: ground, style) >= 3) }
        }
    }

    /// The countdown beside the next event is written in the colour of the yarn.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func threadIsReadableAsText(_ style: UIUserInterfaceStyle) {
        for ground in [Palette.background, Palette.surface] { #expect(contrast(Palette.thread, on: ground, style) >= 4.5) }
    }

    /// The blanket keeps its own colours in both appearances, so every yarn has to stand out from its undyed ground.
    @Test func yarnStandsOutFromTheGround() {
        for shade in Knit.Yarn.shades { #expect(contrast(Color(hex: shade), on: Color(hex: Knit.Yarn.ground), .light) >= 3) }
    }

    /// The yarns are read against the key, so the closest two must still look different (distance in Oklab).
    @Test func neighbouringYarnsLookDifferent() {
        func lab(_ hex: UInt32) -> [Double] {
            let c = [hex >> 16 & 255, hex >> 8 & 255, hex & 255].map { v -> Double in
                let v = Double(v) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            let l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2])
            let m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
            let s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
            return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
                    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s]
        }
        for (a, b) in zip(Knit.Yarn.shades, Knit.Yarn.shades.dropFirst()) {
            let distance = zip(lab(a), lab(b)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
            #expect(distance >= 0.085)
        }
    }

    /// A misspelt or missing face falls back to the system font without a word.
    @Test func theLabelFaceIsInstalled() { #expect(UIFont(name: "Rockwell-Bold", size: 12) != nil) }
}
