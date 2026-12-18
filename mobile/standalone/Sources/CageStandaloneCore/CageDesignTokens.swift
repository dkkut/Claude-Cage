import SwiftUI

/// Native equivalents of the existing desktop workbench design tokens.
/// Values are copied from ui/src/style.css and ui/src/appearance-presets.mjs;
/// mobile layouts may change geometry, but should not invent a separate visual language.
public struct CageDesignTokens: Sendable {
    public let paper: Color
    public let chrome: Color
    public let chromeDark: Color
    public let line: Color
    public let accent: Color
    public let ink: Color
    public let strong: Color
    public let muted: Color
    public let hover: Color
    public let selected: Color
    public let selection: Color
    public let button: Color
    public let buttonInk: Color
    public let success: Color
    public let warning: Color
    public let danger: Color

    public let radiusXS: CGFloat = 5
    public let radiusSM: CGFloat = 7
    public let radiusMD: CGFloat = 10
    public let radiusLG: CGFloat = 14
    public let radiusXL: CGFloat = 18
    public let minimumTouchTarget: CGFloat = 44
    public let compactControlHeight: CGFloat = 34
    public let mobileControlHeight: CGFloat = 44
    public let workspaceHeaderHeight: CGFloat = 46

    public init(colorScheme: ColorScheme) {
        switch colorScheme {
        case .dark:
            // Desktop Codex dark preset: appearance-presets.mjs.
            paper = Color(hex: 0x181818)
            chrome = Color(hex: 0x181818)
            chromeDark = Color(hex: 0x111111)
            line = Color(hex: 0x3C3C3C)
            accent = Color(hex: 0x339CFF)
            ink = Color(hex: 0xFFFFFF)
            strong = Color(hex: 0xFFFFFF)
            muted = Color(hex: 0x9D9D9D)
            hover = Color(hex: 0x2B2B2B)
            selected = Color(hex: 0x353535)
            selection = Color(hex: 0x264F78)
            button = Color(hex: 0x339CFF)
            buttonInk = Color(hex: 0xFFFFFF)
            success = Color(hex: 0x89D185)
            warning = Color(hex: 0xDCDCaa)
            danger = Color(hex: 0xF48771)
        default:
            // Neutral desktop workbench defaults: ui/src/style.css.
            paper = Color(hex: 0xFFFFFF)
            chrome = Color(hex: 0xF7F7F7)
            chromeDark = Color(hex: 0xF0F0F0)
            line = Color(hex: 0xE8E8E8)
            accent = Color(hex: 0x343434)
            ink = Color(hex: 0x363636)
            strong = Color(hex: 0x202020)
            muted = Color(hex: 0x6C6E70)
            hover = Color(hex: 0xEEEEEE)
            selected = Color(hex: 0xE9E9E9)
            selection = Color(hex: 0xD5E5FF)
            button = Color(hex: 0x242424)
            buttonInk = Color(hex: 0xFFFFFF)
            success = Color(hex: 0x27835C)
            warning = Color(hex: 0xAF7A22)
            danger = Color(hex: 0xC43D3D)
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
