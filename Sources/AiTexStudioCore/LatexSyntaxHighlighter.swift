import Foundation
#if canImport(AppKit)
import AppKit
#endif

public enum LatexTokenKind: Equatable, Sendable {
    case comment
    case sectionCommand
    case environmentKeyword
    case environmentName
    case citationOrRefCommand
    case citationOrRefArg
    case command
    case mathDelimiter
    case mathContent
    case brace
    case bibEntry
    case bibField
}

public struct LatexToken: Equatable, Sendable {
    public let range: NSRange
    public let kind: LatexTokenKind

    public init(range: NSRange, kind: LatexTokenKind) {
        self.range = range
        self.kind = kind
    }
}

/// High-speed, zero-regex, single-pass UTF-16 LaTeX & BibTeX tokenizer.
/// Designed for sub-millisecond incremental paragraph highlighting on large papers.
public struct LatexTokenizer: Sendable {
    private static let sectionCommands: Set<String> = [
        "\\part", "\\chapter", "\\section", "\\subsection", "\\subsubsection",
        "\\paragraph", "\\subparagraph", "\\title", "\\author", "\\maketitle",
        "\\documentclass", "\\usepackage", "\\RequirePackage", "\\input",
        "\\include", "\\subfile", "\\bibliography", "\\addbibresource", "\\frametitle"
    ]

    private static let citationRefCommands: Set<String> = [
        "\\cite", "\\citep", "\\citet", "\\citealt", "\\citealp", "\\citeauthor",
        "\\citeyear", "\\parencite", "\\textcite", "\\autocite", "\\footcite",
        "\\nocite", "\\ref", "\\eqref", "\\autoref", "\\cref", "\\Cref",
        "\\pageref", "\\nameref", "\\label", "\\vref"
    ]

    public static func tokenize(_ text: NSString, in range: NSRange? = nil, isBibTeX: Bool = false) -> [LatexToken] {
        let fullLen = text.length
        guard fullLen > 0 else { return [] }
        let target = range.map { NSIntersectionRange($0, NSRange(location: 0, length: fullLen)) }
            ?? NSRange(location: 0, length: fullLen)
        guard target.length > 0 else { return [] }

        var chars = [unichar](repeating: 0, count: target.length)
        text.getCharacters(&chars, range: target)

        if isBibTeX {
            return tokenizeBibTeX(chars: chars, baseOffset: target.location)
        }
        return tokenizeLatex(chars: chars, baseOffset: target.location)
    }

    private static func tokenizeLatex(chars: [unichar], baseOffset: Int) -> [LatexToken] {
        var tokens: [LatexToken] = []
        tokens.reserveCapacity(chars.count / 12)

        let n = chars.count
        var i = 0
        var inInlineMath = false
        var inDisplayMath = false
        var mathStart = -1

        @inline(__always)
        func isAsciiLetter(_ c: unichar) -> Bool {
            (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 64 // A-Z a-z @
        }

        while i < n {
            let c = chars[i]

            // Newline resets unclosed single-line inline math defensively
            if c == 10 || c == 13 {
                if inInlineMath && mathStart >= 0 && i > mathStart {
                    tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: i - mathStart), kind: .mathContent))
                    mathStart = i + 1
                }
                i += 1
                continue
            }

            // Comment: unescaped '%'
            if c == 37 { // '%'
                if (inInlineMath || inDisplayMath) && mathStart >= 0 && i > mathStart {
                    tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: i - mathStart), kind: .mathContent))
                }
                let start = i
                while i < n && chars[i] != 10 && chars[i] != 13 {
                    i += 1
                }
                tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: i - start), kind: .comment))
                if inInlineMath || inDisplayMath {
                    mathStart = i
                }
                continue
            }

            // Dollar sign math: $ or $$
            if c == 36 { // '$'
                let isDouble = (i + 1 < n && chars[i + 1] == 36)
                let delimLen = isDouble ? 2 : 1
                if isDouble {
                    if inDisplayMath {
                        if mathStart >= 0 && i > mathStart {
                            tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: i - mathStart), kind: .mathContent))
                        }
                        inDisplayMath = false
                        mathStart = -1
                    } else if !inInlineMath {
                        inDisplayMath = true
                        mathStart = i + delimLen
                    }
                } else {
                    if inInlineMath {
                        if mathStart >= 0 && i > mathStart {
                            tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: i - mathStart), kind: .mathContent))
                        }
                        inInlineMath = false
                        mathStart = -1
                    } else if !inDisplayMath {
                        inInlineMath = true
                        mathStart = i + delimLen
                    }
                }
                tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: delimLen), kind: .mathDelimiter))
                i += delimLen
                continue
            }

            // Backslash command or math delimiter \( \) \[ \]
            if c == 92 { // '\'
                if i + 1 < n {
                    let next = chars[i + 1]
                    // \( \) \[ \]
                    if next == 40 || next == 41 || next == 91 || next == 93 {
                        let opening = (next == 40 || next == 91)
                        if !opening && (inInlineMath || inDisplayMath) && mathStart >= 0 && i > mathStart {
                            tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: i - mathStart), kind: .mathContent))
                            mathStart = -1
                        }
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 2), kind: .mathDelimiter))
                        if next == 40 { inInlineMath = true; mathStart = i + 2 }
                        else if next == 41 { inInlineMath = false; mathStart = -1 }
                        else if next == 91 { inDisplayMath = true; mathStart = i + 2 }
                        else if next == 93 { inDisplayMath = false; mathStart = -1 }
                        i += 2
                        continue
                    }

                    // Flush math content before command so command gets distinct color if desired, or keep inside math
                    let start = i
                    i += 1
                    if isAsciiLetter(chars[i]) {
                        while i < n && isAsciiLetter(chars[i]) {
                            i += 1
                        }
                        if i < n && chars[i] == 42 { // '*'
                            i += 1
                        }
                    } else {
                        i += 1 // single-char escaped symbol like \%, \$, \\, \,
                    }

                    let cmdLen = i - start
                    if inInlineMath || inDisplayMath {
                        // Inside math, highlight the span as mathContent, with subtle command token on top
                        if mathStart >= 0 && start > mathStart {
                            tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: start - mathStart), kind: .mathContent))
                        }
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: cmdLen), kind: .command))
                        mathStart = i
                        continue
                    }

                    // Identify special command categories
                    let rawCmd = String(utf16CodeUnits: Array(chars[start..<i]), count: cmdLen)
                    let baseCmd = rawCmd.hasSuffix("*") ? String(rawCmd.dropLast()) : rawCmd

                    if baseCmd == "\\begin" || baseCmd == "\\end" {
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: cmdLen), kind: .environmentKeyword))
                        // Highlight {envname} immediately following
                        if i < n && chars[i] == 123 { // '{'
                            tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 1), kind: .brace))
                            let envStart = i + 1
                            var j = envStart
                            while j < n && chars[j] != 125 && chars[j] != 10 { j += 1 }
                            if j > envStart {
                                tokens.append(LatexToken(range: NSRange(location: baseOffset + envStart, length: j - envStart), kind: .environmentName))
                            }
                            if j < n && chars[j] == 125 {
                                tokens.append(LatexToken(range: NSRange(location: baseOffset + j, length: 1), kind: .brace))
                                i = j + 1
                            } else {
                                i = j
                            }
                        }
                        continue
                    } else if sectionCommands.contains(baseCmd) {
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: cmdLen), kind: .sectionCommand))
                        continue
                    } else if citationRefCommands.contains(baseCmd) {
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: cmdLen), kind: .citationOrRefCommand))
                        // Skip optional [...] arguments, then highlight {key}
                        var scan = i
                        while scan < n && chars[scan] == 91 { // '['
                            while scan < n && chars[scan] != 93 && chars[scan] != 10 { scan += 1 }
                            if scan < n && chars[scan] == 93 { scan += 1 }
                        }
                        if scan < n && chars[scan] == 123 { // '{'
                            let argStart = scan + 1
                            var endBrace = argStart
                            while endBrace < n && chars[endBrace] != 125 && chars[endBrace] != 10 { endBrace += 1 }
                            if endBrace > argStart {
                                tokens.append(LatexToken(range: NSRange(location: baseOffset + scan, length: 1), kind: .brace))
                                tokens.append(LatexToken(range: NSRange(location: baseOffset + argStart, length: endBrace - argStart), kind: .citationOrRefArg))
                                if endBrace < n && chars[endBrace] == 125 {
                                    tokens.append(LatexToken(range: NSRange(location: baseOffset + endBrace, length: 1), kind: .brace))
                                    i = endBrace + 1
                                } else {
                                    i = endBrace
                                }
                                continue
                            }
                        }
                        continue
                    } else {
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: cmdLen), kind: .command))
                        continue
                    }
                } else {
                    tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 1), kind: .command))
                    i += 1
                    continue
                }
            }

            // Braces & brackets outside math
            if !inInlineMath && !inDisplayMath && (c == 123 || c == 125 || c == 91 || c == 93) {
                tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 1), kind: .brace))
                i += 1
                continue
            }

            i += 1
        }

        if (inInlineMath || inDisplayMath) && mathStart >= 0 && n > mathStart {
            tokens.append(LatexToken(range: NSRange(location: baseOffset + mathStart, length: n - mathStart), kind: .mathContent))
        }

        return tokens
    }

    private static func tokenizeBibTeX(chars: [unichar], baseOffset: Int) -> [LatexToken] {
        var tokens: [LatexToken] = []
        let n = chars.count
        var i = 0

        while i < n {
            let c = chars[i]
            if c == 37 { // '%'
                let start = i
                while i < n && chars[i] != 10 && chars[i] != 13 { i += 1 }
                tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: i - start), kind: .comment))
                continue
            }
            if c == 64 { // '@'
                let start = i
                i += 1
                while i < n && ((chars[i] >= 65 && chars[i] <= 90) || (chars[i] >= 97 && chars[i] <= 122)) {
                    i += 1
                }
                tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: i - start), kind: .bibEntry))
                if i < n && (chars[i] == 123 || chars[i] == 40) {
                    tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 1), kind: .brace))
                    let keyStart = i + 1
                    var j = keyStart
                    while j < n && chars[j] != 44 && chars[j] != 125 && chars[j] != 10 { j += 1 }
                    if j > keyStart {
                        tokens.append(LatexToken(range: NSRange(location: baseOffset + keyStart, length: j - keyStart), kind: .citationOrRefArg))
                    }
                    i = j
                }
                continue
            }
            if c == 123 || c == 125 {
                tokens.append(LatexToken(range: NSRange(location: baseOffset + i, length: 1), kind: .brace))
                i += 1
                continue
            }
            // Field name before '=' on a line
            if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) {
                let start = i
                while i < n && ((chars[i] >= 65 && chars[i] <= 90) || (chars[i] >= 97 && chars[i] <= 122) || (chars[i] >= 48 && chars[i] <= 57) || chars[i] == 45 || chars[i] == 95) {
                    i += 1
                }
                var look = i
                while look < n && (chars[look] == 32 || chars[look] == 9) { look += 1 }
                if look < n && chars[look] == 61 { // '='
                    tokens.append(LatexToken(range: NSRange(location: baseOffset + start, length: i - start), kind: .bibField))
                }
                continue
            }
            i += 1
        }
        return tokens
    }
}

#if canImport(AppKit)
public struct LatexSyntaxTheme: Sendable {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    public var baseTextColor: NSColor {
        isDark ? NSColor(calibratedWhite: 0.90, alpha: 1.0) : NSColor(calibratedWhite: 0.12, alpha: 1.0)
    }

    public var backgroundColor: NSColor {
        isDark ? NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
               : NSColor(calibratedRed: 0.995, green: 0.995, blue: 0.99, alpha: 1.0)
    }

    public var currentLineColor: NSColor {
        isDark ? NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.23, alpha: 0.75)
               : NSColor(calibratedRed: 0.92, green: 0.95, blue: 1.0, alpha: 0.75)
    }

    public var gutterBackgroundColor: NSColor {
        isDark ? NSColor(calibratedRed: 0.095, green: 0.105, blue: 0.13, alpha: 1.0)
               : NSColor(calibratedRed: 0.96, green: 0.965, blue: 0.975, alpha: 1.0)
    }

    public var gutterTextColor: NSColor {
        isDark ? NSColor(calibratedWhite: 0.48, alpha: 1.0) : NSColor(calibratedWhite: 0.52, alpha: 1.0)
    }

    public func color(for kind: LatexTokenKind) -> NSColor {
        if isDark {
            switch kind {
            case .comment: return NSColor(calibratedRed: 0.48, green: 0.54, blue: 0.62, alpha: 1.0)
            case .sectionCommand: return NSColor(calibratedRed: 0.45, green: 0.78, blue: 1.0, alpha: 1.0)
            case .environmentKeyword: return NSColor(calibratedRed: 0.78, green: 0.58, blue: 0.98, alpha: 1.0)
            case .environmentName: return NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.46, alpha: 1.0)
            case .citationOrRefCommand: return NSColor(calibratedRed: 0.40, green: 0.85, blue: 0.78, alpha: 1.0)
            case .citationOrRefArg: return NSColor(calibratedRed: 0.62, green: 0.93, blue: 0.62, alpha: 1.0)
            case .command: return NSColor(calibratedRed: 0.54, green: 0.72, blue: 0.98, alpha: 1.0)
            case .mathDelimiter: return NSColor(calibratedRed: 0.98, green: 0.68, blue: 0.40, alpha: 1.0)
            case .mathContent: return NSColor(calibratedRed: 0.56, green: 0.88, blue: 0.62, alpha: 1.0)
            case .brace: return NSColor(calibratedRed: 0.68, green: 0.72, blue: 0.78, alpha: 1.0)
            case .bibEntry: return NSColor(calibratedRed: 0.78, green: 0.58, blue: 0.98, alpha: 1.0)
            case .bibField: return NSColor(calibratedRed: 0.45, green: 0.78, blue: 1.0, alpha: 1.0)
            }
        } else {
            switch kind {
            case .comment: return NSColor(calibratedRed: 0.45, green: 0.50, blue: 0.55, alpha: 1.0)
            case .sectionCommand: return NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.74, alpha: 1.0)
            case .environmentKeyword: return NSColor(calibratedRed: 0.52, green: 0.16, blue: 0.68, alpha: 1.0)
            case .environmentName: return NSColor(calibratedRed: 0.68, green: 0.36, blue: 0.04, alpha: 1.0)
            case .citationOrRefCommand: return NSColor(calibratedRed: 0.04, green: 0.48, blue: 0.48, alpha: 1.0)
            case .citationOrRefArg: return NSColor(calibratedRed: 0.12, green: 0.50, blue: 0.22, alpha: 1.0)
            case .command: return NSColor(calibratedRed: 0.16, green: 0.38, blue: 0.72, alpha: 1.0)
            case .mathDelimiter: return NSColor(calibratedRed: 0.76, green: 0.36, blue: 0.06, alpha: 1.0)
            case .mathContent: return NSColor(calibratedRed: 0.10, green: 0.48, blue: 0.24, alpha: 1.0)
            case .brace: return NSColor(calibratedRed: 0.38, green: 0.42, blue: 0.48, alpha: 1.0)
            case .bibEntry: return NSColor(calibratedRed: 0.52, green: 0.16, blue: 0.68, alpha: 1.0)
            case .bibField: return NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.74, alpha: 1.0)
            }
        }
    }

    public func isBold(for kind: LatexTokenKind) -> Bool {
        kind == .sectionCommand || kind == .environmentKeyword || kind == .bibEntry
    }

    public func isItalic(for kind: LatexTokenKind) -> Bool {
        kind == .comment
    }

    /// Computes paragraph style and vertical baseline centering for crisp, evenly padded editor lines.
    public static func lineSpacingAttributes(font: NSFont, lineHeightMultiple: CGFloat) -> (paragraphStyle: NSParagraphStyle, baselineOffset: CGFloat) {
        let clamped = max(1.0, min(2.5, lineHeightMultiple))
        let naturalHeight = ceil(font.ascender - font.descender + font.leading)
        let targetHeight = ceil(naturalHeight * clamped)
        let extra = max(0, targetHeight - naturalHeight)
        let para = NSMutableParagraphStyle()
        para.minimumLineHeight = targetHeight
        para.maximumLineHeight = targetHeight
        // AppKit adds minimumLineHeight padding above the baseline; lifting by extra/2 centers text cleanly inside each line fragment.
        return (para, extra * 0.45)
    }

    /// Applies syntax colors onto an `NSTextStorage` incrementally for `targetRange`.
    public func apply(
        to storage: NSTextStorage,
        in targetRange: NSRange? = nil,
        font: NSFont,
        lineHeightMultiple: CGFloat = 1.45,
        isBibTeX: Bool = false
    ) {
        let nsString = storage.string as NSString
        let fullRange = NSRange(location: 0, length: nsString.length)
        guard fullRange.length > 0 else { return }

        let rangeToColor: NSRange
        if let requested = targetRange {
            let clamped = NSIntersectionRange(requested, fullRange)
            rangeToColor = nsString.paragraphRange(for: clamped)
        } else {
            rangeToColor = fullRange
        }
        guard rangeToColor.length > 0 else { return }

        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        let spacing = Self.lineSpacingAttributes(font: font, lineHeightMultiple: lineHeightMultiple)
        let tokens = LatexTokenizer.tokenize(nsString, in: rangeToColor, isBibTeX: isBibTeX)

        storage.beginEditing()
        storage.setAttributes([
            .font: font,
            .foregroundColor: baseTextColor,
            .paragraphStyle: spacing.paragraphStyle,
            .baselineOffset: spacing.baselineOffset
        ], range: rangeToColor)

        for token in tokens {
            storage.addAttribute(.foregroundColor, value: color(for: token.kind), range: token.range)
            if isBold(for: token.kind) {
                storage.addAttribute(.font, value: boldFont, range: token.range)
            } else if isItalic(for: token.kind) {
                storage.addAttribute(.font, value: italicFont, range: token.range)
            }
        }
        storage.endEditing()
    }
}
#endif
