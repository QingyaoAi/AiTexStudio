import AppKit

/// Shared typography resolver for Editor, Left Panel (Sidebar), and Editor Tab Titles.
public enum AppFontResolver {
    public static let systemFontName = "System"
    public static let systemRoundedFontName = "System Rounded"
    public static let systemSerifFontName = "System Serif"
    public static let sfMonoFontName = "SF Mono"

    public static let editorFontPresets: [String] = [
        "SF Mono", "Menlo", "Monaco", "JetBrains Mono", "Fira Code", "Courier New"
    ]

    public static let uiFontPresets: [String] = [
        "System", "System Rounded", "System Serif",
        "Helvetica Neue", "Avenir Next", "Optima", "Georgia",
        "SF Mono", "Menlo", "Monaco", "PingFang SC"
    ]

    public static let minEditorFontSize: Double = 10.0
    public static let maxEditorFontSize: Double = 24.0
    public static let defaultEditorFontSize: Double = 13.5

    public static let minUIFontSize: Double = 9.0
    public static let maxUIFontSize: Double = 24.0
    public static let defaultSidebarFontSize: Double = 13.5
    public static let defaultTabTitleFontSize: Double = 14.0

    public static func clampedEditorFontSize(_ value: Double) -> Double {
        min(maxEditorFontSize, max(minEditorFontSize, value))
    }

    public static func clampedUIFontSize(_ value: Double) -> Double {
        min(maxUIFontSize, max(minUIFontSize, value))
    }

    /// Resolves a user-selected UI font family/preset with the requested point size and weight.
    public static func font(
        named name: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        monospacedDigits: Bool = false
    ) -> NSFont {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSize = max(8.0, size)

        if trimmed.isEmpty || trimmed == systemFontName {
            return monospacedDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: effectiveSize, weight: weight)
                : NSFont.systemFont(ofSize: effectiveSize, weight: weight)
        }
        if trimmed == systemRoundedFontName {
            let base = NSFont.systemFont(ofSize: effectiveSize, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let f = NSFont(descriptor: desc, size: effectiveSize) {
                return f
            }
            return base
        }
        if trimmed == systemSerifFontName {
            let base = NSFont.systemFont(ofSize: effectiveSize, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.serif),
               let f = NSFont(descriptor: desc, size: effectiveSize) {
                return f
            }
            return base
        }
        if trimmed == sfMonoFontName {
            return NSFont.monospacedSystemFont(ofSize: effectiveSize, weight: weight)
        }

        let fmWeight: Int
        switch weight {
        case .bold, .heavy, .black: fmWeight = 9
        case .semibold: fmWeight = 8
        case .medium: fmWeight = 6
        default: fmWeight = 5
        }

        if let f = NSFontManager.shared.font(withFamily: trimmed, traits: [], weight: fmWeight, size: effectiveSize) {
            return f
        }
        if weight.rawValue >= NSFont.Weight.semibold.rawValue,
           let f = NSFontManager.shared.font(withFamily: trimmed, traits: .boldFontMask, weight: fmWeight, size: effectiveSize) {
            return f
        }
        if let f = NSFontManager.shared.font(withFamily: trimmed, traits: [], weight: 5, size: effectiveSize) {
            return f
        }
        if let exact = NSFont(name: trimmed, size: effectiveSize) {
            if weight.rawValue >= NSFont.Weight.semibold.rawValue {
                return NSFontManager.shared.convert(exact, toHaveTrait: .boldFontMask)
            }
            return exact
        }

        return monospacedDigits
            ? NSFont.monospacedDigitSystemFont(ofSize: effectiveSize, weight: weight)
            : NSFont.systemFont(ofSize: effectiveSize, weight: weight)
    }

    /// Resolves a monospace/editor font, falling back cleanly to SF Mono.
    public static func editorFont(named name: String, size: CGFloat) -> NSFont {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSize = max(8.0, size)
        if trimmed.isEmpty || trimmed == sfMonoFontName {
            return NSFont.monospacedSystemFont(ofSize: effectiveSize, weight: .regular)
        }
        if let f = NSFont(name: trimmed, size: effectiveSize) {
            return f
        }
        if let f = NSFontManager.shared.font(withFamily: trimmed, traits: [], weight: 5, size: effectiveSize) {
            return f
        }
        return NSFont.monospacedSystemFont(ofSize: effectiveSize, weight: .regular)
    }

    /// Resolves a code-oriented font inside UI panels (e.g. symbol commands, git hashes, search previews).
    /// Uses SF Mono when the default "System" font is active; respects explicit custom font families.
    public static func codeFont(
        forUIFontName name: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular
    ) -> NSFont {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSize = max(8.0, size)
        if trimmed.isEmpty || trimmed == systemFontName {
            return NSFont.monospacedSystemFont(ofSize: effectiveSize, weight: weight)
        }
        return font(named: trimmed, size: effectiveSize, weight: weight)
    }

    /// Computes a font's natural single-line height from its metrics.
    public static func lineHeight(of font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    /// Converts an `NSFont` chosen from macOS's `NSFontPanel` into a clean persisted preset/family name.
    public static func storedName(for font: NSFont) -> String {
        let family = font.familyName ?? font.fontName
        switch family {
        case ".AppleSystemUIFont": return systemFontName
        case ".AppleSystemUIFontRounded": return systemRoundedFontName
        case ".AppleSystemUIFontSerif": return systemSerifFontName
        case ".AppleSystemUIFontMonospaced": return sfMonoFontName
        default: return family
        }
    }
}
