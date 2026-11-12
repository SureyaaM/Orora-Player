// Settings.swift — visualizer theme + physics, persisted
import SwiftUI
import Foundation

struct VisualTheme: Codable, Hashable {
    var mainColHex: String
    var peakColHex: String
}

final class VisualizerSettings: ObservableObject {
    @AppStorage("theme") var theme: String = "aurora"
    @AppStorage("customMainHex") var customMainHex: String = "#00E5FF"
    @AppStorage("customPeakHex") var customPeakHex: String = "#0B3B8C"
    @AppStorage("hangMs") var hangMs: Double = 150        // 0…500 ms
    @AppStorage("accel") var accel: Double = 0.8          // points/frame², default 0.8
    @AppStorage("shuffle") var shuffle: Bool = false
    @AppStorage("blend") var blend: Bool = true
    @AppStorage("blendSecs") var blendSecs: Double = 1.2
    @AppStorage("repeatRaw") var repeatRaw: Int = 0
    var repeatMode: RepeatMode {
        get { RepeatMode(rawValue: repeatRaw) ?? .off }
        set { repeatRaw = newValue.rawValue }
    }

    static let presets: [(id: String, name: String, main: String, peak: String, bg: String)] = [
        ("aurora",  "Aurora VFD (cyan / dark blue)", "#00E5FF", "#0B3B8C", "#070D14"),
        ("amber",   "Amber Terminal",               "#FFB300", "#5C3A00", "#120E07"),
        ("green",   "Green Phosphor",               "#3CFF6E", "#0A5C2A", "#07120C"),
        ("plasma",  "Plasma Purple",                "#C77DFF", "#3D1B8F", "#0D0814"),
        ("ruby",    "Ruby",                         "#FF5470", "#6E0F26", "#120810"),
        ("custom",  "Custom",                       "",         "",        "#0A0E14")
    ]

    var mainColor: Color {
        let hex = theme == "custom" ? customMainHex : Self.presets.first(where: { $0.id == theme })?.main ?? "#00E5FF"
        return Color(hex: hex)
    }
    var peakColor: Color {
        let hex = theme == "custom" ? customPeakHex : Self.presets.first(where: { $0.id == theme })?.peak ?? "#0B3B8C"
        return Color(hex: hex)
    }
    var accent: Color { mainColor }

    // Whole-app colors derived from the active theme, so a theme change
    // re-tints the window background, panels and borders — not just the bars.
    var bgBase: Color {
        Color(hex: Self.presets.first { $0.id == theme }?.bg ?? "#0A0E14")
    }
    var bgTop: Color { mainColor.blend(with: bgBase, amount: 0.16) }
    var bgBottom: Color { bgBase }
    var panelColor: Color { mainColor.blend(with: bgBase, amount: 0.07) }
    var panelBorder: Color { mainColor.blend(with: bgBase, amount: 0.24) }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v & 0xFF0000) >> 16) / 255
        let g = Double((v & 0x00FF00) >> 8) / 255
        let b = Double(v & 0x0000FF) / 255
        self.init(red: r, green: g, blue: b)
    }
    var hexString: String {
        guard let ns = self.cgColor else { return "#000000" }
        let comps = ns.components ?? [0, 0, 0, 1]
        func c2(_ x: Double) -> String { String(format: "%02X", Int((x * 255).rounded())) }
        return "#\(c2(comps[0]))\(c2(comps[1]))\(c2(comps.count > 2 ? comps[2] : 0))"
    }
    /// Mix toward `other`: amount = share of `self` (1 = self, 0 = other).
    func blend(with other: Color, amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(
            red:   Double(a.redComponent   * amount + b.redComponent   * (1 - amount)),
            green: Double(a.greenComponent * amount + b.greenComponent * (1 - amount)),
            blue:  Double(a.blueComponent  * amount + b.blueComponent  * (1 - amount))
        )
    }
}
