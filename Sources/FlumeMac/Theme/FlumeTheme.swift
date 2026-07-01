import Foundation
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct FlumeTheme: Identifiable, Hashable {
    let id: String
    var name: String
    var accent: Color
    var sidebarTint: Color
    var transcriptTint: Color
    var mentionTint: Color

    static let presets: [FlumeTheme] = [
        FlumeTheme(
            id: "graphite",
            name: "Graphite",
            accent: Color(red: 0.39, green: 0.57, blue: 0.86),
            sidebarTint: Color(red: 0.12, green: 0.13, blue: 0.15),
            transcriptTint: Color(red: 0.08, green: 0.09, blue: 0.10),
            mentionTint: Color(red: 0.94, green: 0.68, blue: 0.32)
        ),
        FlumeTheme(
            id: "moss",
            name: "Moss",
            accent: Color(red: 0.38, green: 0.67, blue: 0.45),
            sidebarTint: Color(red: 0.09, green: 0.13, blue: 0.11),
            transcriptTint: Color(red: 0.07, green: 0.09, blue: 0.08),
            mentionTint: Color(red: 0.80, green: 0.75, blue: 0.38)
        ),
        FlumeTheme(
            id: "crimson",
            name: "Crimson",
            accent: Color(red: 0.83, green: 0.31, blue: 0.42),
            sidebarTint: Color(red: 0.14, green: 0.10, blue: 0.11),
            transcriptTint: Color(red: 0.10, green: 0.08, blue: 0.09),
            mentionTint: Color(red: 0.95, green: 0.67, blue: 0.42)
        )
    ]
}

struct CustomFlumeTheme: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var accent: ThemeColor
    var sidebarTint: ThemeColor
    var transcriptTint: ThemeColor
    var mentionTint: ThemeColor

    init(
        id: String = "custom-\(UUID().uuidString)",
        name: String,
        accent: ThemeColor,
        sidebarTint: ThemeColor,
        transcriptTint: ThemeColor,
        mentionTint: ThemeColor
    ) {
        self.id = id
        self.name = name
        self.accent = accent
        self.sidebarTint = sidebarTint
        self.transcriptTint = transcriptTint
        self.mentionTint = mentionTint
    }

    init(theme: FlumeTheme, name: String? = nil) {
        id = theme.id.hasPrefix("custom-") ? theme.id : "custom-\(UUID().uuidString)"
        self.name = name ?? theme.name
        accent = ThemeColor(theme.accent)
        sidebarTint = ThemeColor(theme.sidebarTint)
        transcriptTint = ThemeColor(theme.transcriptTint)
        mentionTint = ThemeColor(theme.mentionTint)
    }

    var theme: FlumeTheme {
        FlumeTheme(
            id: id,
            name: name,
            accent: accent.color,
            sidebarTint: sidebarTint.color,
            transcriptTint: transcriptTint.color,
            mentionTint: mentionTint.color
        )
    }
}

struct ThemeColor: Codable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var opacity: Double

    init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    init(_ color: Color) {
        #if os(macOS)
        let platformColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
        red = Double(platformColor.redComponent)
        green = Double(platformColor.greenComponent)
        blue = Double(platformColor.blueComponent)
        opacity = Double(platformColor.alphaComponent)
        #else
        let platformColor = UIColor(color)
        var redComponent: CGFloat = 0
        var greenComponent: CGFloat = 0
        var blueComponent: CGFloat = 0
        var alphaComponent: CGFloat = 0
        platformColor.getRed(&redComponent, green: &greenComponent, blue: &blueComponent, alpha: &alphaComponent)
        red = Double(redComponent)
        green = Double(greenComponent)
        blue = Double(blueComponent)
        opacity = Double(alphaComponent)
        #endif
    }

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: opacity)
    }
}

private struct FlumeThemeKey: EnvironmentKey {
    static let defaultValue = FlumeTheme.presets[0]
}

extension EnvironmentValues {
    var flumeTheme: FlumeTheme {
        get { self[FlumeThemeKey.self] }
        set { self[FlumeThemeKey.self] = newValue }
    }
}
