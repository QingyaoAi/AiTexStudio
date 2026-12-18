import AppKit
import CoreFoundation
import Foundation

// MARK: - Multi-Encoding Document Support

public enum DocumentEncoding: String, CaseIterable, Identifiable, Sendable {
    case utf8 = "UTF-8"
    case utf16 = "UTF-16"
    case isoLatin1 = "ISO-8859-1"
    case macOSRoman = "MacOS Roman"
    case gb18030 = "GB18030"

    public var id: String { rawValue }

    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8: return .utf8
        case .utf16: return .utf16
        case .isoLatin1: return .isoLatin1
        case .macOSRoman: return .macOSRoman
        case .gb18030:
            let cfEnc = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
        }
    }

    public static func fromMagicName(_ raw: String?) -> DocumentEncoding? {
        guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !name.isEmpty else {
            return nil
        }
        if name.contains("utf-8") || name.contains("utf8") { return .utf8 }
        if name.contains("utf-16") || name.contains("utf16") { return .utf16 }
        if name.contains("latin") || name.contains("8859-1") || name.contains("iso-8859") { return .isoLatin1 }
        if name.contains("mac") || name.contains("applemac") { return .macOSRoman }
        if name.contains("gb18030") || name.contains("gbk") || name.contains("gb2312") { return .gb18030 }
        return nil
    }

    /// Reads file bytes with smart encoding detection (BOM -> UTF-8 -> magic encoding hint -> GB18030 -> ISO-Latin-1).
    public static func read(url: URL) -> (text: String, encoding: DocumentEncoding)? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        // 1. UTF-16 BOM check
        if data.count >= 2 && ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF)) {
            if let s = String(data: data, encoding: .utf16) {
                return (s, .utf16)
            }
        }
        // 2. UTF-8 (handles UTF-8 BOM too)
        if let s = String(data: data, encoding: .utf8) {
            return (s, .utf8)
        }
        // 3. Probe ASCII header for `%! TeX encoding = ...`
        let head = String(decoding: data.prefix(512), as: UTF8.self)
        let magic = LatexStructureParser.parseMagicComments(from: head)
        if let hint = fromMagicName(magic.encoding), let s = String(data: data, encoding: hint.stringEncoding) {
            return (s, hint)
        }
        // 4. Fallback chain: GB18030 -> ISO-Latin-1 -> MacOS Roman
        for enc in [DocumentEncoding.gb18030, .isoLatin1, .macOSRoman] {
            if let s = String(data: data, encoding: enc.stringEncoding) {
                return (s, enc)
            }
        }
        return nil
    }

    public static func write(_ text: String, to url: URL, encoding: DocumentEncoding) throws {
        guard let data = text.data(using: encoding.stringEncoding) ?? text.data(using: .utf8) else {
            throw NSError(domain: "AiTexStudio.Encoding", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode text as \(encoding.rawValue)"])
        }
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - Prose Span Extraction (LaTeX-Aware)

public struct ProseSpan: Equatable, Sendable {
    public let utf16Range: NSRange
    public let line: Int
    public let text: String
}

public struct LatexSpellingIssue: Identifiable, Equatable, Sendable {
    public let id: String
    public let word: String
    public let utf16Range: NSRange
    public let line: Int
    public let suggestions: [String]

    public init(word: String, utf16Range: NSRange, line: Int, suggestions: [String]) {
        self.id = "\(line):\(utf16Range.location):\(word)"
        self.word = word
        self.utf16Range = utf16Range
        self.line = line
        self.suggestions = suggestions
    }
}

public struct WordFrequencyItem: Identifiable, Equatable, Sendable {
    public var id: String { word }
    public let word: String
    public let count: Int
}

public struct WordRepetition: Identifiable, Equatable, Sendable {
    public let id: String
    public let word: String
    public let firstLine: Int
    public let secondLine: Int
    public let wordDistance: Int

    public init(word: String, firstLine: Int, secondLine: Int, wordDistance: Int) {
        self.id = "\(word):\(firstLine)->\(secondLine)"
        self.word = word
        self.firstLine = firstLine
        self.secondLine = secondLine
        self.wordDistance = wordDistance
    }
}

public struct TextAnalysisReport: Equatable, Sendable {
    public let wordCount: Int
    public let characterCount: Int
    public let sentenceCount: Int
    public let paragraphCount: Int
    public let uniqueWordCount: Int
    public let readingTimeMinutes: Double
    public let topWords: [WordFrequencyItem]
    public let repetitions: [WordRepetition]
}

/// LaTeX-aware prose extractor, macOS spellchecker, LanguageTool grammar checker,
/// text analysis / word repetition engine, hard wrapper, Paste-as-LaTeX, and HTML/Plaintext exporter.
public struct LatexProseAnalyzer: Sendable {
    private static let nonProseCommands: Set<String> = [
        "\\documentclass", "\\usepackage", "\\RequirePackage", "\\begin", "\\end",
        "\\label", "\\ref", "\\eqref", "\\autoref", "\\cref", "\\Cref", "\\pageref", "\\nameref",
        "\\cite", "\\citep", "\\citet", "\\citealt", "\\citealp", "\\citeauthor", "\\citeyear",
        "\\parencite", "\\textcite", "\\autocite", "\\footcite", "\\nocite",
        "\\input", "\\include", "\\subfile", "\\bibliography", "\\addbibresource", "\\bibliographystyle",
        "\\includegraphics", "\\url", "\\color", "\\textcolor", "\\definecolor", "\\usetheme",
        "\\usecolortheme", "\\usetikzlibrary", "\\newcommand", "\\renewcommand", "\\providecommand",
        "\\DeclareMathOperator", "\\setlength", "\\addtolength", "\\vspace", "\\hspace",
        "\\setcounter", "\\pagestyle", "\\thispagestyle", "\\geometry", "\\hypersetup"
    ]

    private static let nonProseEnvs: Set<String> = [
        "equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*",
        "eqnarray", "eqnarray*", "flalign", "flalign*", "math", "displaymath",
        "verbatim", "verbatim*", "lstlisting", "minted", "tikzpicture", "pgfpicture", "comment"
    ]

    private static let stopWords: Set<String> = [
        "the", "and", "for", "that", "with", "this", "from", "are", "was", "were", "have", "has",
        "had", "not", "but", "can", "will", "into", "their", "they", "them", "our", "out", "use",
        "used", "using", "also", "more", "than", "then", "when", "where", "which", "while", "each",
        "such", "both", "between", "through", "over", "under", "into", "about", "been", "being",
        "these", "those", "there", "here", "only", "very", "most", "some", "many", "all", "any"
    ]

    /// Extracts human-readable prose spans from LaTeX while skipping comments, math, commands, and non-prose arguments.
    public static func extractProseSpans(from text: String) -> [ProseSpan] {
        let ns = text as NSString
        let len = ns.length
        guard len > 0 else { return [] }

        var spans: [ProseSpan] = []
        var i = 0
        var line = 1
        var skipEnv: String?
        var inInlineMath = false
        var inDisplayMath = false
        var inParenMath = false
        var inBracketMath = false

        var curStart: Int?
        var curLine = 1

        func flushSpan(upTo end: Int) {
            guard let start = curStart, end > start else {
                curStart = nil
                return
            }
            let r = NSRange(location: start, length: end - start)
            let sub = ns.substring(with: r)
            if sub.contains(where: \.isLetter) {
                spans.append(ProseSpan(utf16Range: r, line: curLine, text: sub))
            }
            curStart = nil
        }

        func isLetter(_ u: unichar) -> Bool {
            (u >= 65 && u <= 90) || (u >= 97 && u <= 122)
        }

        func skipBalancedBrace(from pos: Int) -> Int {
            var p = pos
            while p < len && (ns.character(at: p) == 32 || ns.character(at: p) == 9) { p += 1 }
            // Skip optional [...]
            while p < len && ns.character(at: p) == 0x5B {
                var d = 0
                while p < len {
                    let c = ns.character(at: p)
                    if c == 10 { line += 1 }
                    if c == 0x5B { d += 1 }
                    else if c == 0x5D {
                        d -= 1
                        if d == 0 { p += 1; break }
                    }
                    p += 1
                }
                while p < len && (ns.character(at: p) == 32 || ns.character(at: p) == 9) { p += 1 }
            }
            guard p < len && ns.character(at: p) == 0x7B else { return pos }
            var depth = 0
            while p < len {
                let c = ns.character(at: p)
                if c == 10 { line += 1 }
                if c == 0x5C { p += 2; continue }
                if c == 0x7B { depth += 1 }
                else if c == 0x7D {
                    depth -= 1
                    if depth == 0 { return p + 1 }
                }
                p += 1
            }
            return p
        }

        while i < len {
            let ch = ns.character(at: i)

            if ch == 10 { // \n
                flushSpan(upTo: i)
                line += 1
                i += 1
                continue
            }

            // Inside skipped non-prose environment
            if let env = skipEnv {
                let endMarker = "\\end{\(env)}"
                let rem = NSRange(location: i, length: len - i)
                let found = ns.range(of: endMarker, options: [], range: rem)
                if found.location == NSNotFound {
                    break
                }
                // Count newlines skipped
                let skipped = ns.substring(with: NSRange(location: i, length: NSMaxRange(found) - i))
                line += skipped.filter { $0 == "\n" }.count
                i = NSMaxRange(found)
                skipEnv = nil
                continue
            }

            // Comment
            if ch == 0x25 { // %
                flushSpan(upTo: i)
                while i < len && ns.character(at: i) != 10 { i += 1 }
                continue
            }

            // Display math $$...$$ or inline $...$
            if ch == 0x24 { // $
                flushSpan(upTo: i)
                if i + 1 < len && ns.character(at: i + 1) == 0x24 {
                    inDisplayMath.toggle()
                    i += 2
                } else {
                    if !inDisplayMath { inInlineMath.toggle() }
                    i += 1
                }
                continue
            }

            // Backslash command or math delimiter
            if ch == 0x5C { // \
                flushSpan(upTo: i)
                if i + 1 < len {
                    let next = ns.character(at: i + 1)
                    if next == 0x5B { inBracketMath = true; i += 2; continue }  // \[
                    if next == 0x5D { inBracketMath = false; i += 2; continue } // \]
                    if next == 0x28 { inParenMath = true; i += 2; continue }    // \(
                    if next == 0x29 { inParenMath = false; i += 2; continue }   // \)
                    if !isLetter(next) {
                        // Escaped punctuation like \% \& \$ \\ \~
                        i += 2
                        continue
                    }
                }
                let start = i
                i += 1
                while i < len && isLetter(ns.character(at: i)) { i += 1 }
                if i < len && ns.character(at: i) == 42 { i += 1 } // *
                let cmd = ns.substring(with: NSRange(location: start, length: i - start))

                if cmd == "\\begin" {
                    let argEnd = skipBalancedBrace(from: i)
                    let argRaw = ns.substring(with: NSRange(location: i, length: max(0, argEnd - i)))
                    if let ob = argRaw.firstIndex(of: "{"), let cb = argRaw.lastIndex(of: "}") {
                        let envName = String(argRaw[argRaw.index(after: ob)..<cb]).trimmingCharacters(in: .whitespaces)
                        if nonProseEnvs.contains(envName) {
                            skipEnv = envName
                        }
                    }
                    i = argEnd
                    continue
                }
                if cmd == "\\href" {
                    // Skip first arg (URL), keep second arg (display text)
                    i = skipBalancedBrace(from: i)
                    continue
                }
                if nonProseCommands.contains(cmd) {
                    i = skipBalancedBrace(from: i)
                    // Some commands take 2 non-prose args (\newcommand{\a}{...}, \setlength{\a}{...})
                    if cmd == "\\newcommand" || cmd == "\\renewcommand" || cmd == "\\providecommand"
                        || cmd == "\\DeclareMathOperator" || cmd == "\\setlength" || cmd == "\\addtolength" || cmd == "\\setcounter" {
                        i = skipBalancedBrace(from: i)
                    }
                    continue
                }
                continue
            }

            if inInlineMath || inDisplayMath || inParenMath || inBracketMath {
                i += 1
                continue
            }

            // Braces / brackets / tildes act as span separators so words inside \textbf{word} spellcheck cleanly
            if ch == 0x7B || ch == 0x7D || ch == 0x5B || ch == 0x5D || ch == 0x7E || ch == 0x26 {
                flushSpan(upTo: i)
                i += 1
                continue
            }

            if curStart == nil {
                curStart = i
                curLine = line
            }
            i += 1
        }

        flushSpan(upTo: len)
        return spans
    }

    // MARK: - LaTeX-Aware Native macOS Spellcheck

    @MainActor
    public static func spellCheck(
        text: String,
        language: String? = nil,
        maxIssues: Int = 200
    ) -> [LatexSpellingIssue] {
        let checker = NSSpellChecker.shared
        let spans = extractProseSpans(from: text)
        var issues: [LatexSpellingIssue] = []

        for span in spans {
            if issues.count >= maxIssues { break }
            let nsSpan = span.text as NSString
            var offset = 0
            while offset < nsSpan.length && issues.count < maxIssues {
                let bad = checker.checkSpelling(
                    of: span.text,
                    startingAt: offset,
                    language: language,
                    wrap: false,
                    inSpellDocumentWithTag: 0,
                    wordCount: nil
                )
                if bad.location == NSNotFound || bad.length == 0 { break }
                let word = nsSpan.substring(with: bad)
                // Skip all-caps acronyms (e.g. LLM, SIGIR, GPU) and words with digits
                let isAcronym = word.count >= 2 && word.allSatisfy { $0.isUppercase }
                let hasDigit = word.contains(where: \.isNumber)
                if !isAcronym && !hasDigit && word.count >= 2 {
                    let guesses = checker.guesses(forWordRange: bad, in: span.text, language: language, inSpellDocumentWithTag: 0) ?? []
                    let absRange = NSRange(location: span.utf16Range.location + bad.location, length: bad.length)
                    issues.append(LatexSpellingIssue(
                        word: word,
                        utf16Range: absRange,
                        line: span.line,
                        suggestions: Array(guesses.prefix(5))
                    ))
                }
                offset = NSMaxRange(bad)
            }
        }
        return issues
    }

    // MARK: - Text Analysis & Word Repetitions

    public static func analyzeText(_ text: String, repetitionWindowWords: Int = 25, minWordLength: Int = 4) -> TextAnalysisReport {
        let spans = extractProseSpans(from: text)
        var totalWords = 0
        var totalChars = 0
        var sentenceCount = 0
        var freq: [String: Int] = [:]
        var recentWords: [(word: String, line: Int, index: Int)] = []
        var repetitions: [WordRepetition] = []
        var seenRepKeys: Set<String> = []

        for span in spans {
            totalChars += span.text.count
            for ch in span.text {
                if ch == "." || ch == "!" || ch == "?" { sentenceCount += 1 }
            }
            let words = span.text.split { !$0.isLetter && $0 != "'" && $0 != "-" }
            for rawWord in words {
                let clean = rawWord.trimmingCharacters(in: CharacterSet(charactersIn: "'-")).lowercased()
                guard clean.contains(where: \.isLetter) else { continue }
                totalWords += 1
                if clean.count >= 3 && !stopWords.contains(clean) {
                    freq[clean, default: 0] += 1
                }
                if clean.count >= minWordLength && !stopWords.contains(clean) {
                    // Check repetition within sliding window
                    if let prev = recentWords.last(where: { $0.word == clean && (totalWords - $0.index) <= repetitionWindowWords }) {
                        let key = "\(clean):\(prev.line):\(span.line)"
                        if seenRepKeys.insert(key).inserted {
                            repetitions.append(WordRepetition(
                                word: clean,
                                firstLine: prev.line,
                                secondLine: span.line,
                                wordDistance: totalWords - prev.index
                            ))
                        }
                    }
                    recentWords.append((clean, span.line, totalWords))
                    if recentWords.count > repetitionWindowWords + 5 {
                        recentWords.removeFirst()
                    }
                }
            }
        }

        // Estimate paragraph count from blank-line separated non-empty blocks
        let paragraphs = text.components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count

        let topWords = freq
            .map { WordFrequencyItem(word: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.word) > ($1.count, $0.word) }

        return TextAnalysisReport(
            wordCount: totalWords,
            characterCount: totalChars,
            sentenceCount: max(sentenceCount, totalWords > 0 ? 1 : 0),
            paragraphCount: max(paragraphs, totalWords > 0 ? 1 : 0),
            uniqueWordCount: freq.count,
            readingTimeMinutes: Double(totalWords) / 220.0,
            topWords: Array(topWords.prefix(100)),
            repetitions: Array(repetitions.prefix(100))
        )
    }

    // MARK: - LanguageTool HTTP Grammar Checker

    public static func checkLanguageTool(
        text: String,
        fileURL: URL?,
        endpointURL: String,
        language: String = "en-US"
    ) async throws -> [LatexDiagnostic] {
        let trimmedEndpoint = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedEndpoint) else {
            throw NSError(domain: "AiTexStudio.LanguageTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid LanguageTool URL: \(trimmedEndpoint)"])
        }

        let spans = extractProseSpans(from: text)
        guard !spans.isEmpty else { return [] }

        // Concatenate prose spans with line-mapping table
        var joined = ""
        var mapping: [(start: Int, end: Int, line: Int)] = []
        for span in spans {
            let start = joined.count
            joined += span.text
            let end = joined.count
            mapping.append((start, end, span.line))
            joined += "\n"
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "text", value: String(joined.prefix(40_000))),
            URLQueryItem(name: "language", value: language)
        ]
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "AiTexStudio.LanguageTool", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "LanguageTool HTTP \(http.statusCode)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let matches = json["matches"] as? [[String: Any]] else {
            return []
        }

        let fileName = fileURL?.lastPathComponent ?? "Untitled.tex"
        var diags: [LatexDiagnostic] = []
        for m in matches {
            let offset = (m["offset"] as? Int) ?? 0
            let msg = (m["message"] as? String) ?? "Grammar issue"
            let replacements = (m["replacements"] as? [[String: Any]])?.prefix(3).compactMap { $0["value"] as? String } ?? []
            let repHint = replacements.isEmpty ? "" : " (Suggestions: \(replacements.joined(separator: ", ")))"
            let line = mapping.first(where: { offset >= $0.start && offset <= $0.end })?.line ?? 1
            diags.append(LatexDiagnostic(
                severity: .warning,
                fileURL: fileURL,
                fileName: fileName,
                line: line,
                message: "[Grammar] \(msg)\(repHint)"
            ))
        }
        return diags
    }

    // MARK: - Text Transformations & Exporters

    /// Escapes plain text characters for safe insertion into LaTeX (`Paste as LaTeX` / `Convert to LaTeX`).
    public static func escapeForLatex(_ plain: String) -> String {
        var out = ""
        out.reserveCapacity(plain.count + 16)
        for ch in plain {
            switch ch {
            case "\\": out.append("\\textbackslash{}")
            case "{": out.append("\\{")
            case "}": out.append("\\}")
            case "$": out.append("\\$")
            case "&": out.append("\\&")
            case "#": out.append("\\#")
            case "_": out.append("\\_")
            case "%": out.append("\\%")
            case "~": out.append("\\textasciitilde{}")
            case "^": out.append("\\textasciicircum{}")
            default: out.append(ch)
            }
        }
        return out
    }

    /// Reflows prose paragraphs cleanly to `columnWidth` without breaking single long words or LaTeX commands.
    public static func hardWrap(_ text: String, columnWidth: Int = 80) -> String {
        let width = max(30, columnWidth)
        let paragraphs = text.components(separatedBy: "\n\n")
        let wrapped = paragraphs.map { para -> String in
            let trimmed = para.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("%") || trimmed.hasPrefix("\\begin{") || trimmed.hasPrefix("\\end{") {
                return para
            }
            let indent = String(para.prefix(while: { $0 == " " || $0 == "\t" }))
            let words = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
            var lines: [String] = []
            var current = indent
            for w in words {
                if current == indent {
                    current += w
                } else if current.count + 1 + w.count <= width {
                    current += " " + w
                } else {
                    lines.append(current)
                    current = indent + w
                }
            }
            if !current.isEmpty { lines.append(current) }
            return lines.joined(separator: "\n")
        }
        return wrapped.joined(separator: "\n\n")
    }

    public static func toSmartTitleCase(_ text: String) -> String {
        let minorWords: Set<String> = [
            "a", "an", "and", "as", "at", "but", "by", "for", "from", "in",
            "into", "nor", "of", "on", "or", "over", "per", "the", "to", "via", "with"
        ]
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        return words.enumerated().map { idx, w in
            if w.hasPrefix("\\") { return w }
            let lower = w.lowercased()
            if idx > 0 && idx < words.count - 1 && minorWords.contains(lower) {
                return lower
            }
            return w.prefix(1).uppercased() + w.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    /// Exports clean abridged plaintext (preserving section titles & prose paragraphs, stripping LaTeX commands).
    public static func exportPlaintext(_ tex: String) -> String {
        var outLines: [String] = []
        let lines = tex.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var inBody = !tex.contains("\\begin{document}")

        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("\\begin{document}") { inBody = true; continue }
            if trimmed.contains("\\end{document}") { break }
            guard inBody else { continue }
            if trimmed.hasPrefix("%") { continue }
            if trimmed.isEmpty {
                if outLines.last != "" { outLines.append("") }
                continue
            }
            if let heading = extractSimpleHeading(trimmed) {
                if outLines.last != "" { outLines.append("") }
                outLines.append(heading.title.uppercased())
                outLines.append(String(repeating: "-", count: min(60, heading.title.count)))
                continue
            }
            let cleaned = stripInlineLatex(trimmed)
            if !cleaned.isEmpty {
                outLines.append(cleaned)
            }
        }
        return outLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Exports a clean standalone HTML5 document with MathJax support for equations.
    public static func exportHTML(_ tex: String, title: String = "AiTexStudio Export") -> String {
        var htmlBody: [String] = []
        let lines = tex.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var inBody = !tex.contains("\\begin{document}")
        var inList = false
        var paraBuf: [String] = []

        func flushPara() {
            let joined = paraBuf.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            paraBuf.removeAll()
            guard !joined.isEmpty else { return }
            htmlBody.append("<p>\(inlineLatexToHTML(joined))</p>")
        }

        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("\\begin{document}") { inBody = true; continue }
            if trimmed.contains("\\end{document}") { flushPara(); break }
            guard inBody else { continue }
            if trimmed.hasPrefix("%") || trimmed == "\\maketitle" { continue }

            if trimmed.isEmpty {
                flushPara()
                continue
            }
            if let heading = extractSimpleHeading(trimmed) {
                flushPara()
                let tag = "h\(min(6, max(1, heading.level)))"
                htmlBody.append("<\(tag)>\(escapeHTML(heading.title))</\(tag)>")
                continue
            }
            if trimmed.hasPrefix("\\begin{itemize}") {
                flushPara(); inList = true; htmlBody.append("<ul>"); continue
            }
            if trimmed.hasPrefix("\\end{itemize}") {
                flushPara(); inList = false; htmlBody.append("</ul>"); continue
            }
            if trimmed.hasPrefix("\\begin{enumerate}") {
                flushPara(); inList = true; htmlBody.append("<ol>"); continue
            }
            if trimmed.hasPrefix("\\end{enumerate}") {
                flushPara(); inList = false; htmlBody.append("</ol>"); continue
            }
            if inList && trimmed.hasPrefix("\\item") {
                let rest = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                htmlBody.append("<li>\(inlineLatexToHTML(rest))</li>")
                continue
            }
            paraBuf.append(trimmed)
        }
        flushPara()

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>\(escapeHTML(title))</title>
          <script>window.MathJax = { tex: { inlineMath: [['$', '$'], ['\\\\(', '\\\\)']] } };</script>
          <script defer src="https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-mml-chtml.js"></script>
          <style>
            body { max-width: 780px; margin: 2.5rem auto; padding: 0 1.25rem; font-family: -apple-system, Georgia, serif; line-height: 1.65; color: #1c1e26; }
            h1, h2, h3 { font-family: -apple-system, BlinkMacSystemFont, sans-serif; margin-top: 1.8rem; }
            code { background: #f3f4f6; padding: 0.1em 0.35em; border-radius: 4px; font-size: 0.92em; }
          </style>
        </head>
        <body>
        \(htmlBody.joined(separator: "\n"))
        </body>
        </html>
        """
    }

    private static func extractSimpleHeading(_ line: String) -> (title: String, level: Int)? {
        let map: [(String, Int)] = [
            ("\\title{", 1), ("\\chapter{", 1), ("\\section{", 2), ("\\section*{", 2),
            ("\\subsection{", 3), ("\\subsection*{", 3), ("\\subsubsection{", 4)
        ]
        for (prefix, lvl) in map {
            if line.hasPrefix(prefix), let close = line.lastIndex(of: "}") {
                let start = line.index(line.startIndex, offsetBy: prefix.count)
                if start < close {
                    return (String(line[start..<close]), lvl)
                }
            }
        }
        return nil
    }

    private static func stripInlineLatex(_ s: String) -> String {
        var res = s
        for cmd in ["\\textbf{", "\\textit{", "\\emph{", "\\texttt{", "\\underline{"] {
            while let r = res.range(of: cmd) {
                let after = r.upperBound
                if let close = res[after...].firstIndex(of: "}") {
                    let inner = String(res[after..<close])
                    res.replaceSubrange(r.lowerBound...close, with: inner)
                } else { break }
            }
        }
        // Strip remaining \label{...}
        if let rx = try? NSRegularExpression(pattern: #"\\(label|centering|toprule|midrule|bottomrule|hline|maketitle)\b(\{[^}]*\})?"#) {
            res = rx.stringByReplacingMatches(in: res, range: NSRange(location: 0, length: (res as NSString).length), withTemplate: "")
        }
        return res.trimmingCharacters(in: .whitespaces)
    }

    private static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func inlineLatexToHTML(_ s: String) -> String {
        var res = escapeHTML(s)
        let replacements: [(String, String)] = [
            (#"\\textbf\{([^}]*)\}"#, "<strong>$1</strong>"),
            (#"\\textit\{([^}]*)\}"#, "<em>$1</em>"),
            (#"\\emph\{([^}]*)\}"#, "<em>$1</em>"),
            (#"\\texttt\{([^}]*)\}"#, "<code>$1</code>"),
            (#"\\cite\{([^}]*)\}"#, "[$1]"),
            (#"\\ref\{([^}]*)\}"#, "[$1]"),
            (#"\\label\{[^}]*\}"#, "")
        ]
        for (pat, tmpl) in replacements {
            if let rx = try? NSRegularExpression(pattern: pat) {
                res = rx.stringByReplacingMatches(in: res, range: NSRange(location: 0, length: (res as NSString).length), withTemplate: tmpl)
            }
        }
        return res
    }
}
