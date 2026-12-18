import Foundation

// MARK: - Live LaTeX Linter (as-you-type diagnostics)

/// Fast, single-pass live LaTeX linter detecting undefined \ref/\cite, duplicate \label,
/// mismatched/unclosed \begin...\end environments, and unbalanced braces.
public struct LatexLiveLinter: Sendable {
    private static let refCommands: Set<String> = [
        "\\ref", "\\eqref", "\\autoref", "\\cref", "\\Cref", "\\pageref", "\\nameref", "\\vref"
    ]
    private static let citeCommands: Set<String> = [
        "\\cite", "\\citep", "\\citet", "\\citealt", "\\citealp", "\\citeauthor",
        "\\citeyear", "\\parencite", "\\textcite", "\\autocite", "\\footcite", "\\nocite"
    ]
    private static let verbatimEnvs: Set<String> = [
        "verbatim", "verbatim*", "lstlisting", "minted", "comment", "Verbatim"
    ]

    public static func lint(
        text: String,
        fileURL: URL?,
        structure: ProjectStructure
    ) -> [LatexDiagnostic] {
        guard !text.isEmpty else { return [] }
        let fileName = fileURL?.lastPathComponent ?? "Untitled.tex"
        let isBib = fileURL?.pathExtension.lowercased() == "bib"
        if isBib { return [] }

        let knownLabels = Set(structure.labels.map(\.name))
        let knownCitations = Set(structure.bibEntries.map(\.key))
        let checkCitations = !structure.bibEntries.isEmpty || !structure.bibFiles.isEmpty

        var diagnostics: [LatexDiagnostic] = []
        var seenIDs: Set<String> = []
        func add(_ sev: LatexDiagnostic.Severity, line: Int, message: String) {
            let d = LatexDiagnostic(severity: sev, fileURL: fileURL, fileName: fileName, line: line, message: message)
            if !seenIDs.contains(d.id) {
                seenIDs.insert(d.id)
                diagnostics.append(d)
            }
        }

        // Duplicate labels across project
        var labelCounts: [String: Int] = [:]
        for lbl in structure.labels {
            labelCounts[lbl.name, default: 0] += 1
        }
        for lbl in structure.labels where (labelCounts[lbl.name] ?? 0) > 1 {
            if lbl.fileURL == fileURL || fileURL == nil {
                add(.warning, line: lbl.line, message: "Duplicate label '\\label{\(lbl.name)}'")
            }
        }

        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var envStack: [(name: String, line: Int)] = []
        var inVerbatimEnv: String?
        var totalBraceBalance = 0
        var firstUnmatchedOpenBraceLine: Int?

        for (idx, rawSub) in lines.enumerated() {
            let lineNum = idx + 1
            let raw = String(rawSub)
            let code = stripUnescapedComment(raw)
            if code.isEmpty { continue }

            // Handle verbatim environments verbatim
            if let verb = inVerbatimEnv {
                if code.contains("\\end{\(verb)}") {
                    inVerbatimEnv = nil
                    if let lastIdx = envStack.lastIndex(where: { $0.name == verb }) {
                        envStack.remove(at: lastIdx)
                    }
                }
                continue
            }

            // Scan \begin{...}, \end{...}, \ref{...}, \cite{...}, and brace balance
            let chars = Array(code)
            let n = chars.count
            var i = 0
            while i < n {
                let ch = chars[i]
                if ch == "\\" {
                    if i + 1 < n && !chars[i + 1].isLetter {
                        // Escaped symbol (\{, \}, \%, \\, etc.) — skip both chars
                        i += 2
                        continue
                    }
                    let start = i
                    i += 1
                    while i < n && chars[i].isLetter { i += 1 }
                    if i < n && chars[i] == "*" { i += 1 }
                    let cmd = String(chars[start..<i])

                    // Skip \verb|...| inline verbatim
                    if cmd == "\\verb" || cmd == "\\verb*" {
                        if i < n {
                            let delim = chars[i]
                            i += 1
                            while i < n && chars[i] != delim { i += 1 }
                            if i < n { i += 1 }
                        }
                        continue
                    }

                    if cmd == "\\begin" || cmd == "\\end" {
                        if let (arg, afterArg) = readBraceArgument(chars: chars, from: i) {
                            let envName = arg.trimmingCharacters(in: .whitespaces)
                            if cmd == "\\begin" {
                                envStack.append((envName, lineNum))
                                if verbatimEnvs.contains(envName) {
                                    inVerbatimEnv = envName
                                    break
                                }
                            } else {
                                if let last = envStack.last, last.name == envName {
                                    envStack.removeLast()
                                } else if let matchIdx = envStack.lastIndex(where: { $0.name == envName }) {
                                    let unclosed = envStack[(matchIdx + 1)...]
                                    for u in unclosed {
                                        add(.error, line: u.line, message: "Unclosed environment '\\begin{\(u.name)}' (closed by '\\end{\(envName)}' on line \(lineNum))")
                                    }
                                    envStack.removeSubrange(matchIdx...)
                                } else {
                                    add(.error, line: lineNum, message: "Unexpected '\\end{\(envName)}' with no matching '\\begin{\(envName)}'")
                                }
                            }
                            i = afterArg
                            continue
                        }
                    } else if refCommands.contains(cmd) {
                        var j = skipOptionalBrackets(chars: chars, from: i)
                        if let (arg, afterArg) = readBraceArgument(chars: chars, from: j) {
                            for key in arg.split(separator: ",") {
                                let k = key.trimmingCharacters(in: .whitespaces)
                                if !k.isEmpty && !k.contains("#") && !knownLabels.contains(k) {
                                    add(.warning, line: lineNum, message: "Undefined reference '\(k)'")
                                }
                            }
                            j = afterArg
                            i = j
                            continue
                        }
                    } else if citeCommands.contains(cmd), checkCitations {
                        var j = skipOptionalBrackets(chars: chars, from: i)
                        // Some biblatex commands take two optional brackets \parencite[see][p. 2]{key}
                        j = skipOptionalBrackets(chars: chars, from: j)
                        if let (arg, afterArg) = readBraceArgument(chars: chars, from: j) {
                            for key in arg.split(separator: ",") {
                                let k = key.trimmingCharacters(in: .whitespaces)
                                if !k.isEmpty && !k.contains("#") && !knownCitations.contains(k) {
                                    add(.warning, line: lineNum, message: "Undefined citation '\(k)'")
                                }
                            }
                            i = afterArg
                            continue
                        }
                    }
                    continue
                }

                if ch == "{" {
                    if totalBraceBalance == 0 { firstUnmatchedOpenBraceLine = lineNum }
                    totalBraceBalance += 1
                } else if ch == "}" {
                    totalBraceBalance -= 1
                    if totalBraceBalance < 0 {
                        add(.error, line: lineNum, message: "Unmatched closing brace '}'")
                        totalBraceBalance = 0
                    } else if totalBraceBalance == 0 {
                        firstUnmatchedOpenBraceLine = nil
                    }
                }
                i += 1
            }
        }

        for leftover in envStack {
            add(.error, line: leftover.line, message: "Unclosed environment '\\begin{\(leftover.name)}'")
        }
        if totalBraceBalance > 0, let openLine = firstUnmatchedOpenBraceLine {
            add(.error, line: openLine, message: "Unclosed opening brace '{' (\(totalBraceBalance) unclosed)")
        }

        diagnostics.sort {
            if $0.severity != $1.severity { return $0.severity < $1.severity }
            return ($0.line ?? Int.max) < ($1.line ?? Int.max)
        }
        return diagnostics
    }

    private static func stripUnescapedComment(_ line: String) -> String {
        var prevBS = false
        for idx in line.indices {
            let ch = line[idx]
            if ch == "%" && !prevBS {
                return String(line[..<idx])
            }
            prevBS = (ch == "\\") && !prevBS
        }
        return line
    }

    private static func skipOptionalBrackets(chars: [Character], from start: Int) -> Int {
        var i = start
        while i < chars.count && chars[i] == " " { i += 1 }
        if i < chars.count && chars[i] == "[" {
            var depth = 0
            while i < chars.count {
                if chars[i] == "[" { depth += 1 }
                else if chars[i] == "]" {
                    depth -= 1
                    if depth == 0 { return i + 1 }
                }
                i += 1
            }
        }
        return start
    }

    private static func readBraceArgument(chars: [Character], from start: Int) -> (String, Int)? {
        var i = start
        while i < chars.count && chars[i] == " " { i += 1 }
        guard i < chars.count && chars[i] == "{" else { return nil }
        var depth = 0
        let contentStart = i + 1
        while i < chars.count {
            if chars[i] == "{" { depth += 1 }
            else if chars[i] == "}" {
                depth -= 1
                if depth == 0 {
                    return (String(chars[contentStart..<i]), i + 1)
                }
            }
            i += 1
        }
        return nil
    }
}

// MARK: - Bracket, Environment Matcher & Jump-to-Definition Resolver

public struct EnvironmentPairMatch: Equatable, Sendable {
    public let name: String
    public let beginNameRange: NSRange
    public let endNameRange: NSRange
    public let beginTagRange: NSRange
    public let endTagRange: NSRange
}

public enum DefinitionTarget: Equatable, Sendable {
    case label(String)
    case citation(String)
    case file(String)
}

public struct LatexBracketMatcher: Sendable {
    /// Finds matching delimiter pair `{}`, `[]`, `()` adjacent to `cursorUTF16`.
    public static func matchingDelimiter(in nsString: NSString, at cursorUTF16: Int) -> (NSRange, NSRange)? {
        let len = nsString.length
        guard len > 0 else { return nil }

        let openToClose: [unichar: unichar] = [0x7B: 0x7D, 0x5B: 0x5D, 0x28: 0x29] // {, [, (
        let closeToOpen: [unichar: unichar] = [0x7D: 0x7B, 0x5D: 0x5B, 0x29: 0x28] // }, ], )

        func isEscaped(_ pos: Int) -> Bool {
            var bs = 0
            var p = pos - 1
            while p >= 0 && nsString.character(at: p) == 0x5C {
                bs += 1
                p -= 1
            }
            return (bs % 2) == 1
        }

        let probePositions = [cursorUTF16 - 1, cursorUTF16].filter { $0 >= 0 && $0 < len }
        for pos in probePositions {
            if isEscaped(pos) { continue }
            let ch = nsString.character(at: pos)
            if let closer = openToClose[ch] {
                var depth = 0
                var i = pos
                while i < len {
                    let c = nsString.character(at: i)
                    if !isEscaped(i) {
                        if c == ch { depth += 1 }
                        else if c == closer {
                            depth -= 1
                            if depth == 0 {
                                return (NSRange(location: pos, length: 1), NSRange(location: i, length: 1))
                            }
                        }
                    }
                    i += 1
                }
            } else if let opener = closeToOpen[ch] {
                var depth = 0
                var i = pos
                while i >= 0 {
                    let c = nsString.character(at: i)
                    if !isEscaped(i) {
                        if c == ch { depth += 1 }
                        else if c == opener {
                            depth -= 1
                            if depth == 0 {
                                return (NSRange(location: i, length: 1), NSRange(location: pos, length: 1))
                            }
                        }
                    }
                    i -= 1
                }
            }
        }
        return nil
    }

    /// Finds the `\begin{env}` ... `\end{env}` pair containing or under `cursorUTF16`.
    public static func findEnvironmentPair(in nsString: NSString, at cursorUTF16: Int) -> EnvironmentPairMatch? {
        let len = nsString.length
        guard len > 0 else { return nil }
        let cursor = min(max(0, cursorUTF16), len)

        struct Tag {
            let isBegin: Bool
            let name: String
            let nameRange: NSRange
            let tagRange: NSRange
        }

        // Tokenize all \begin{...} and \end{...} tags in UTF-16 coordinates
        var tags: [Tag] = []
        var searchLoc = 0
        while searchLoc < len {
            let rBegin = nsString.range(of: "\\begin{", options: [], range: NSRange(location: searchLoc, length: len - searchLoc))
            let rEnd = nsString.range(of: "\\end{", options: [], range: NSRange(location: searchLoc, length: len - searchLoc))
            let nextRange: NSRange
            let isBegin: Bool
            if rBegin.location == NSNotFound && rEnd.location == NSNotFound { break }
            else if rBegin.location != NSNotFound && (rEnd.location == NSNotFound || rBegin.location < rEnd.location) {
                nextRange = rBegin; isBegin = true
            } else {
                nextRange = rEnd; isBegin = false
            }

            let nameStart = NSMaxRange(nextRange)
            let closeBrace = nsString.range(of: "}", options: [], range: NSRange(location: nameStart, length: len - nameStart))
            if closeBrace.location == NSNotFound { break }
            let nameRange = NSRange(location: nameStart, length: closeBrace.location - nameStart)
            let envName = nsString.substring(with: nameRange).trimmingCharacters(in: .whitespaces)
            let tagRange = NSRange(location: nextRange.location, length: NSMaxRange(closeBrace) - nextRange.location)
            if !envName.isEmpty && !envName.contains("\n") {
                tags.append(Tag(isBegin: isBegin, name: envName, nameRange: nameRange, tagRange: tagRange))
            }
            searchLoc = NSMaxRange(closeBrace)
        }

        // Build matched pairs via stack
        var stack: [Tag] = []
        var pairs: [EnvironmentPairMatch] = []
        for tag in tags {
            if tag.isBegin {
                stack.append(tag)
            } else if let idx = stack.lastIndex(where: { $0.name == tag.name }) {
                let openTag = stack.remove(at: idx)
                pairs.append(EnvironmentPairMatch(
                    name: tag.name,
                    beginNameRange: openTag.nameRange,
                    endNameRange: tag.nameRange,
                    beginTagRange: openTag.tagRange,
                    endTagRange: tag.tagRange
                ))
            }
        }

        // 1. Prefer a pair where cursor is directly on \begin{...} or \end{...}
        for pair in pairs {
            if NSLocationInRange(cursor, NSRange(location: pair.beginTagRange.location, length: pair.beginTagRange.length + 1)) ||
               NSLocationInRange(cursor, NSRange(location: pair.endTagRange.location, length: pair.endTagRange.length + 1)) {
                return pair
            }
        }

        // 2. Otherwise return the innermost enclosing pair (excluding `document` if a closer inner env exists)
        let enclosing = pairs.filter {
            cursor >= $0.beginTagRange.location && cursor <= NSMaxRange($0.endTagRange)
        }.sorted {
            ($0.endTagRange.location - $0.beginTagRange.location) < ($1.endTagRange.location - $1.beginTagRange.location)
        }
        return enclosing.first
    }

    /// Implements TeXstudio's `⌥Return` ("Close latest open delimiter or environment").
    /// Scans before `cursorUTF16` (ignoring comments and escaped delimiters) and returns the closing text
    /// for the innermost unclosed `\begin{env}`, `\[`, `\(`, `{`, `[`, or `(`.
    public static func closingTextForLatestOpen(in nsString: NSString, before cursorUTF16: Int) -> String? {
        let limit = min(max(0, cursorUTF16), nsString.length)
        guard limit > 0 else { return nil }

        enum OpenItem: Equatable {
            case env(String)
            case brace        // { -> }
            case bracket      // [ -> ]
            case paren        // ( -> )
            case displayMath  // \[ -> \]
            case inlineMath   // \( -> \)

            var closer: String {
                switch self {
                case .env(let name): return "\\end{\(name)}"
                case .brace: return "}"
                case .bracket: return "]"
                case .paren: return ")"
                case .displayMath: return "\\]"
                case .inlineMath: return "\\)"
                }
            }
        }

        let prefix = nsString.substring(with: NSRange(location: 0, length: limit))
        let chars = Array(prefix.utf16)
        let n = chars.count
        var stack: [OpenItem] = []
        var i = 0

        while i < n {
            let c = chars[i]
            // Skip comments to end of line
            if c == 0x25 { // %
                while i < n && chars[i] != 0x0A && chars[i] != 0x0D { i += 1 }
                continue
            }
            if c == 0x5C { // '\'
                if i + 1 < n {
                    let next = chars[i + 1]
                    if next == 0x5B { // \[
                        stack.append(.displayMath)
                        i += 2; continue
                    } else if next == 0x5D { // \]
                        if let idx = stack.lastIndex(of: .displayMath) { stack.remove(at: idx) }
                        i += 2; continue
                    } else if next == 0x28 { // \(
                        stack.append(.inlineMath)
                        i += 2; continue
                    } else if next == 0x29 { // \)
                        if let idx = stack.lastIndex(of: .inlineMath) { stack.remove(at: idx) }
                        i += 2; continue
                    } else if next == 0x7B || next == 0x7D || next == 0x5C || next == 0x25 || next == 0x24 {
                        // Escaped delimiter \{ \} \\ \% \$
                        i += 2; continue
                    }
                    // Check \begin{...} or \end{...}
                    let rem = prefix as NSString
                    let remainingRange = NSRange(location: i, length: n - i)
                    if rem.range(of: "\\begin{", options: [.anchored], range: remainingRange).location == i {
                        let nameStart = i + 7
                        let closeR = rem.range(of: "}", options: [], range: NSRange(location: nameStart, length: n - nameStart))
                        if closeR.location != NSNotFound {
                            let envName = rem.substring(with: NSRange(location: nameStart, length: closeR.location - nameStart)).trimmingCharacters(in: .whitespaces)
                            if !envName.isEmpty && !envName.contains("\n") {
                                stack.append(.env(envName))
                            }
                            i = NSMaxRange(closeR)
                            continue
                        }
                    } else if rem.range(of: "\\end{", options: [.anchored], range: remainingRange).location == i {
                        let nameStart = i + 5
                        let closeR = rem.range(of: "}", options: [], range: NSRange(location: nameStart, length: n - nameStart))
                        if closeR.location != NSNotFound {
                            let envName = rem.substring(with: NSRange(location: nameStart, length: closeR.location - nameStart)).trimmingCharacters(in: .whitespaces)
                            if let idx = stack.lastIndex(of: .env(envName)) {
                                stack.removeSubrange(idx...)
                            }
                            i = NSMaxRange(closeR)
                            continue
                        }
                    }
                }
                i += 1
                continue
            }

            switch c {
            case 0x7B: stack.append(.brace)
            case 0x7D: if let idx = stack.lastIndex(of: .brace) { stack.remove(at: idx) }
            case 0x5B: stack.append(.bracket)
            case 0x5D: if let idx = stack.lastIndex(of: .bracket) { stack.remove(at: idx) }
            case 0x28: stack.append(.paren)
            case 0x29: if let idx = stack.lastIndex(of: .paren) { stack.remove(at: idx) }
            default: break
            }
            i += 1
        }

        return stack.last?.closer
    }

    public struct HoverTargetMatch: Equatable, Sendable {
        public let target: DefinitionTarget
        public let tokenRange: NSRange

        public init(target: DefinitionTarget, tokenRange: NSRange) {
            self.target = target
            self.tokenRange = tokenRange
        }
    }

    /// Detects a `\ref{key}`, `\cite{key}`, or `\input{file}` target at `cursorUTF16` (for ⌘+Click Jump to Definition).
    public static func definitionTarget(in nsString: NSString, at cursorUTF16: Int) -> DefinitionTarget? {
        hoverTarget(in: nsString, at: cursorUTF16)?.target
    }

    /// Detects a `\ref{key}`, `\cite{key}`, or `\input{file}` target AND its exact UTF-16 token range at `charIndex`
    /// (supports comma-separated multi-key citations, optional `[...]` arguments, starred commands, and multi-line braces).
    public static func hoverTarget(in nsString: NSString, at charIndex: Int) -> HoverTargetMatch? {
        let totalLen = nsString.length
        guard charIndex >= 0 && charIndex < totalLen else { return nil }

        let refCmds: Set<String> = [
            "\\ref", "\\ref*", "\\eqref", "\\autoref", "\\autoref*",
            "\\cref", "\\cref*", "\\Cref", "\\Cref*",
            "\\pageref", "\\pageref*", "\\nameref", "\\nameref*",
            "\\vref", "\\vpageref", "\\fref", "\\Fref"
        ]
        let citeCmds: Set<String> = [
            "\\cite", "\\cite*", "\\citep", "\\citep*", "\\citet", "\\citet*",
            "\\citealt", "\\citealt*", "\\citealp", "\\citealp*",
            "\\citeauthor", "\\citeauthor*", "\\citeyear", "\\citeyearpar",
            "\\parencite", "\\parencite*", "\\textcite", "\\textcite*",
            "\\autocite", "\\autocite*", "\\footcite", "\\fullcite",
            "\\supercite", "\\smartcite", "\\nocite",
            "\\cites", "\\parencites", "\\textcites", "\\autocites"
        ]
        let fileCmds: Set<String> = [
            "\\input", "\\include", "\\subfile", "\\bibliography", "\\addbibresource"
        ]

        // Bound search window around charIndex so multi-line \cite{a,\n b} works in O(1) time even on huge files
        let winStart = max(0, charIndex - 320)
        let winEnd = min(totalLen, charIndex + 320)

        // Find enclosing `{...}` around charIndex
        var openPos = charIndex
        while openPos >= winStart && nsString.character(at: openPos) != 0x7B { // {
            let ch = nsString.character(at: openPos)
            if ch == 0x7D && openPos != charIndex { return nil } // }
            openPos -= 1
        }
        guard openPos >= winStart && nsString.character(at: openPos) == 0x7B else { return nil }

        var closePos = max(charIndex, openPos + 1)
        while closePos < winEnd && nsString.character(at: closePos) != 0x7D { // }
            if nsString.character(at: closePos) == 0x7B { return nil }
            closePos += 1
        }
        guard closePos < winEnd && nsString.character(at: closePos) == 0x7D else { return nil }

        // Ensure pointer is actually inside `{...}` (not on the braces of an empty `{}`)
        guard closePos > openPos + 1 else { return nil }

        // Walk backward before `{` skipping whitespace and optional `[...]` arguments to find `\command`
        var p = openPos - 1
        while p >= winStart && (nsString.character(at: p) == 0x20 || nsString.character(at: p) == 0x09 || nsString.character(at: p) == 0x0A || nsString.character(at: p) == 0x0D) {
            p -= 1
        }
        while p >= winStart && nsString.character(at: p) == 0x5D { // ]
            var depth = 0
            while p >= winStart {
                let c = nsString.character(at: p)
                if c == 0x5D { depth += 1 }
                else if c == 0x5B {
                    depth -= 1
                    if depth == 0 { p -= 1; break }
                }
                p -= 1
            }
            while p >= winStart && (nsString.character(at: p) == 0x20 || nsString.character(at: p) == 0x09) {
                p -= 1
            }
        }
        let cmdEnd = p + 1
        while p >= winStart {
            let c = nsString.character(at: p)
            if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 42 { p -= 1 }
            else { break }
        }
        guard p >= winStart && nsString.character(at: p) == 0x5C else { return nil }
        let cmd = nsString.substring(with: NSRange(location: p, length: cmdEnd - p))

        // Extract comma-separated item under charIndex inside `{...}` along with its trimmed UTF-16 range
        let argStart = openPos + 1
        let argLen = closePos - argStart
        let relInArg = max(0, min(argLen, charIndex - argStart))

        var tokStart = relInArg
        while tokStart > 0 && nsString.character(at: argStart + tokStart - 1) != 0x2C { tokStart -= 1 }
        var tokEnd = relInArg
        while tokEnd < argLen && nsString.character(at: argStart + tokEnd) != 0x2C { tokEnd += 1 }

        // Trim leading/trailing whitespace & newlines from the hovered token
        func isWS(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }
        while tokStart < tokEnd && isWS(nsString.character(at: argStart + tokStart)) { tokStart += 1 }
        while tokEnd > tokStart && isWS(nsString.character(at: argStart + tokEnd - 1)) { tokEnd -= 1 }
        guard tokEnd > tokStart else { return nil }

        let tokenRange = NSRange(location: argStart + tokStart, length: tokEnd - tokStart)
        let selectedKey = nsString.substring(with: tokenRange)

        if refCmds.contains(cmd) {
            return HoverTargetMatch(target: .label(selectedKey), tokenRange: tokenRange)
        }
        if citeCmds.contains(cmd) {
            return HoverTargetMatch(target: .citation(selectedKey), tokenRange: tokenRange)
        }
        if fileCmds.contains(cmd) {
            return HoverTargetMatch(target: .file(selectedKey), tokenRange: tokenRange)
        }
        return nil
    }
}

// MARK: - Code Folding Region Scanner

public struct FoldRegion: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case section
        case environment
    }

    public let startLine: Int
    public let endLine: Int
    public let title: String
    public let kind: Kind
    /// UTF-16 range of the collapsible body (from end of `startLine` through end of `endLine` excluding final newline).
    public let hiddenUTF16Range: NSRange

    public init(startLine: Int, endLine: Int, title: String, kind: Kind, hiddenUTF16Range: NSRange) {
        self.startLine = startLine
        self.endLine = endLine
        self.title = title
        self.kind = kind
        self.hiddenUTF16Range = hiddenUTF16Range
    }
}

public struct LatexFoldEngine: Sendable {
    private static let sectionCommands: [(prefix: String, level: Int)] = [
        ("\\part", 0), ("\\chapter", 1), ("\\section", 2),
        ("\\subsection", 3), ("\\subsubsection", 4)
    ]

    /// Computes foldable multi-line `\begin{...}...\end{...}` blocks and `\section` blocks.
    public static func foldableRegions(in text: String) -> [FoldRegion] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }

        struct LineMeta {
            let lineNum: Int
            let contentRange: NSRange // without trailing \n
            let text: String
        }

        var lines: [LineMeta] = []
        var offset = 0
        var lineNum = 1
        while offset <= ns.length {
            let lr = ns.lineRange(for: NSRange(location: min(offset, ns.length), length: 0))
            var contentLen = lr.length
            if contentLen > 0 && ns.character(at: lr.location + contentLen - 1) == 10 { contentLen -= 1 }
            if contentLen > 0 && ns.character(at: lr.location + contentLen - 1) == 13 { contentLen -= 1 }
            let cr = NSRange(location: lr.location, length: contentLen)
            lines.append(LineMeta(lineNum: lineNum, contentRange: cr, text: ns.substring(with: cr)))
            if NSMaxRange(lr) <= offset { break }
            offset = NSMaxRange(lr)
            lineNum += 1
            if offset == ns.length { break }
        }

        var regions: [FoldRegion] = []
        var envStack: [(name: String, startIdx: Int)] = []
        var openSections: [(level: Int, title: String, startIdx: Int)] = []
        var docEndIdx: Int?

        for (idx, meta) in lines.enumerated() {
            let trimmed = meta.text.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }

            if trimmed.hasPrefix("\\end{document}") {
                docEndIdx = idx - 1
            }

            // Section start detection
            for (cmd, lvl) in sectionCommands {
                if trimmed.hasPrefix(cmd) {
                    let after = trimmed.dropFirst(cmd.count)
                    if after.first == "{" || after.first == "*" || after.first == "[" {
                        // Close any open section of >= level
                        while let top = openSections.last, top.level >= lvl {
                            openSections.removeLast()
                            let endIdx = max(top.startIdx, idx - 1)
                            if endIdx > top.startIdx {
                                let startEnd = NSMaxRange(lines[top.startIdx].contentRange)
                                let endEnd = NSMaxRange(lines[endIdx].contentRange)
                                if endEnd > startEnd {
                                    regions.append(FoldRegion(
                                        startLine: lines[top.startIdx].lineNum,
                                        endLine: lines[endIdx].lineNum,
                                        title: top.title,
                                        kind: .section,
                                        hiddenUTF16Range: NSRange(location: startEnd, length: endEnd - startEnd)
                                    ))
                                }
                            }
                        }
                        openSections.append((lvl, trimmed, idx))
                        break
                    }
                }
            }

            // Environment start/end detection
            if let bRange = trimmed.range(of: "\\begin{"),
               let close = trimmed[bRange.upperBound...].firstIndex(of: "}") {
                let name = String(trimmed[bRange.upperBound..<close])
                if name != "document" && !trimmed.contains("\\end{\(name)}") {
                    envStack.append((name, idx))
                }
            }
            if let eRange = trimmed.range(of: "\\end{"),
               let close = trimmed[eRange.upperBound...].firstIndex(of: "}") {
                let name = String(trimmed[eRange.upperBound..<close])
                if let match = envStack.lastIndex(where: { $0.name == name }) {
                    let opened = envStack.remove(at: match)
                    if idx > opened.startIdx {
                        let startEnd = NSMaxRange(lines[opened.startIdx].contentRange)
                        let endEnd = NSMaxRange(lines[idx].contentRange)
                        if endEnd > startEnd {
                            regions.append(FoldRegion(
                                startLine: lines[opened.startIdx].lineNum,
                                endLine: lines[idx].lineNum,
                                title: "\\begin{\(name)}",
                                kind: .environment,
                                hiddenUTF16Range: NSRange(location: startEnd, length: endEnd - startEnd)
                            ))
                        }
                    }
                }
            }
        }

        let finalSecEnd = docEndIdx ?? (lines.count - 1)
        for sec in openSections {
            if finalSecEnd > sec.startIdx {
                let startEnd = NSMaxRange(lines[sec.startIdx].contentRange)
                let endEnd = NSMaxRange(lines[finalSecEnd].contentRange)
                if endEnd > startEnd {
                    regions.append(FoldRegion(
                        startLine: lines[sec.startIdx].lineNum,
                        endLine: lines[finalSecEnd].lineNum,
                        title: sec.title,
                        kind: .section,
                        hiddenUTF16Range: NSRange(location: startEnd, length: endEnd - startEnd)
                    ))
                }
            }
        }

        regions.sort { $0.startLine < $1.startLine }
        return regions
    }
}

// MARK: - Table Column Aligner (& Alignment)

public struct LatexTableFormatter: Sendable {
    private static let tableEnvs: Set<String> = [
        "tabular", "tabular*", "tabularx", "longtable", "array", "align", "align*", "matrix", "pmatrix", "bmatrix"
    ]

    /// Aligns `&` columns cleanly in the tabular/align environment containing `cursorLine` (1-based).
    public static func alignTabular(in text: String, cursorLine: Int) -> (replacementRange: NSRange, alignedText: String)? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }

        // Split lines keeping UTF-16 ranges
        var lineRanges: [NSRange] = []
        var lineTexts: [String] = []
        var pos = 0
        while pos <= ns.length {
            let lr = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
            lineRanges.append(lr)
            lineTexts.append(ns.substring(with: lr))
            if NSMaxRange(lr) <= pos { break }
            pos = NSMaxRange(lr)
            if pos == ns.length { break }
        }
        let targetIdx = max(0, min(lineTexts.count - 1, cursorLine - 1))

        // Search upward for \begin{tabular...} and downward for matching \end{...}
        var envName: String?
        var startIdx: Int?
        var i = targetIdx
        while i >= 0 {
            let l = lineTexts[i]
            if let r = l.range(of: "\\begin{"), let close = l[r.upperBound...].firstIndex(of: "}") {
                let name = String(l[r.upperBound..<close])
                if tableEnvs.contains(name) {
                    envName = name
                    startIdx = i
                    break
                }
            }
            i -= 1
        }
        guard let matchedEnv = envName, let sIdx = startIdx else { return nil }

        var endIdx: Int?
        for j in (sIdx + 1)..<lineTexts.count {
            if lineTexts[j].contains("\\end{\(matchedEnv)}") {
                endIdx = j
                break
            }
        }
        guard let eIdx = endIdx, eIdx > sIdx + 1 else { return nil }

        let bodyStart = sIdx + 1
        let bodyEnd = eIdx - 1
        let bodyIndices = Array(bodyStart...bodyEnd)

        // Split each row that contains unescaped `&`
        var parsedRows: [Int: (indent: String, cells: [String], suffix: String)] = [:]
        var maxCols = 0

        for idx in bodyIndices {
            let raw = lineTexts[idx]
            let hasNL = raw.hasSuffix("\n")
            let noNL = hasNL ? String(raw.dropLast()) : raw
            let cells = splitUnescapedAmpersands(noNL)
            guard cells.count > 1 else { continue }

            let indent = String(noNL.prefix(while: { $0 == " " || $0 == "\t" }))
            var trimmedCells = cells.map { $0.trimmingCharacters(in: .whitespaces) }

            // Detach trailing `\\` (and optional `[...]` or `% comment`) from last cell so padding stays tidy
            var suffix = ""
            if let last = trimmedCells.last, let bsRange = last.range(of: "\\\\") {
                let before = String(last[..<bsRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                suffix = " " + String(last[bsRange.lowerBound...]).trimmingCharacters(in: .whitespaces)
                trimmedCells[trimmedCells.count - 1] = before
            }

            maxCols = max(maxCols, trimmedCells.count)
            parsedRows[idx] = (indent, trimmedCells, suffix)
        }

        guard !parsedRows.isEmpty, maxCols > 1 else { return nil }

        var colWidths = Array(repeating: 0, count: maxCols)
        for (_, row) in parsedRows {
            for (cIdx, cell) in row.cells.enumerated() {
                colWidths[cIdx] = max(colWidths[cIdx], cell.count)
            }
        }

        var outputLines: [String] = []
        for idx in bodyIndices {
            let raw = lineTexts[idx]
            let hasNL = raw.hasSuffix("\n")
            guard let row = parsedRows[idx] else {
                outputLines.append(raw)
                continue
            }
            let padded = row.cells.enumerated().map { cIdx, cell -> String in
                if cIdx == row.cells.count - 1 && row.suffix.isEmpty {
                    return cell
                }
                let pad = max(0, colWidths[cIdx] - cell.count)
                return cell + String(repeating: " ", count: pad)
            }
            let joined = row.indent + padded.joined(separator: " & ") + row.suffix + (hasNL ? "\n" : "")
            outputLines.append(joined)
        }

        let startLoc = lineRanges[bodyStart].location
        let endLoc = NSMaxRange(lineRanges[bodyEnd])
        return (NSRange(location: startLoc, length: endLoc - startLoc), outputLines.joined())
    }

    /// Inserts a new empty row matching the column count right below `cursorLine` inside a tabular environment.
    public static func addRow(in text: String, cursorLine: Int) -> (insertionOffset: Int, rowText: String)? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        var lineRanges: [NSRange] = []
        var lineTexts: [String] = []
        var pos = 0
        while pos <= ns.length {
            let lr = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
            lineRanges.append(lr)
            lineTexts.append(ns.substring(with: lr))
            if NSMaxRange(lr) <= pos { break }
            pos = NSMaxRange(lr)
            if pos == ns.length { break }
        }
        let targetIdx = max(0, min(lineTexts.count - 1, cursorLine - 1))
        let line = lineTexts[targetIdx]
        let cells = splitUnescapedAmpersands(line)
        let colCount = max(2, cells.count)
        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let placeholders = (1...colCount).map { "<#c\($0)#>" }.joined(separator: " & ")
        let needsLeadingNL = !line.hasSuffix("\n")
        let row = (needsLeadingNL ? "\n" : "") + indent + placeholders + " \\\\\n"
        return (NSMaxRange(lineRanges[targetIdx]), row)
    }

    /// Adds a column to all `&`-separated rows (and appends `c` to column spec) in the enclosing tabular environment.
    public static func addColumn(in text: String, cursorLine: Int) -> (replacementRange: NSRange, updatedText: String)? {
        mutateColumns(in: text, cursorLine: cursorLine, removeLast: false)
    }

    /// Removes the last column from all `&`-separated rows in the enclosing tabular environment.
    public static func removeColumn(in text: String, cursorLine: Int) -> (replacementRange: NSRange, updatedText: String)? {
        mutateColumns(in: text, cursorLine: cursorLine, removeLast: true)
    }

    private static func mutateColumns(in text: String, cursorLine: Int, removeLast: Bool) -> (replacementRange: NSRange, updatedText: String)? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        var lineRanges: [NSRange] = []
        var lineTexts: [String] = []
        var pos = 0
        while pos <= ns.length {
            let lr = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
            lineRanges.append(lr)
            lineTexts.append(ns.substring(with: lr))
            if NSMaxRange(lr) <= pos { break }
            pos = NSMaxRange(lr)
            if pos == ns.length { break }
        }
        let targetIdx = max(0, min(lineTexts.count - 1, cursorLine - 1))

        var envName: String?
        var startIdx: Int?
        var i = targetIdx
        while i >= 0 {
            let l = lineTexts[i]
            if let r = l.range(of: "\\begin{"), let close = l[r.upperBound...].firstIndex(of: "}") {
                let name = String(l[r.upperBound..<close])
                if tableEnvs.contains(name) { envName = name; startIdx = i; break }
            }
            i -= 1
        }
        guard let env = envName, let sIdx = startIdx else { return nil }
        guard let eIdx = ((sIdx + 1)..<lineTexts.count).first(where: { lineTexts[$0].contains("\\end{\(env)}") }) else { return nil }

        var out: [String] = []
        for idx in sIdx...eIdx {
            var line = lineTexts[idx]
            if idx == sIdx {
                // Update column spec in \begin{tabular}{lcc}
                if let tagRange = line.range(of: "\\begin{\(env)}"),
                   let ob = line[tagRange.upperBound...].firstIndex(of: "{"),
                   let cb = line[line.index(after: ob)...].firstIndex(of: "}") {
                    var spec = String(line[line.index(after: ob)..<cb])
                    if removeLast {
                        if spec.count > 1 { spec.removeLast() }
                    } else {
                        spec.append("c")
                    }
                    line.replaceSubrange(line.index(after: ob)..<cb, with: spec)
                }
                out.append(line)
                continue
            }
            if idx == eIdx { out.append(line); continue }

            let hasNL = line.hasSuffix("\n")
            let noNL = hasNL ? String(line.dropLast()) : line
            let cells = splitUnescapedAmpersands(noNL)
            guard cells.count >= 2 else { out.append(line); continue }

            let indent = String(noNL.prefix(while: { $0 == " " || $0 == "\t" }))
            var trimmed = cells.map { $0.trimmingCharacters(in: .whitespaces) }
            var suffix = ""
            if let last = trimmed.last, let bs = last.range(of: "\\\\") {
                trimmed[trimmed.count - 1] = String(last[..<bs.lowerBound]).trimmingCharacters(in: .whitespaces)
                suffix = " " + String(last[bs.lowerBound...]).trimmingCharacters(in: .whitespaces)
            }
            if removeLast {
                if trimmed.count > 1 { trimmed.removeLast() }
            } else {
                trimmed.append("0.0")
            }
            out.append(indent + trimmed.joined(separator: " & ") + suffix + (hasNL ? "\n" : ""))
        }

        let startLoc = lineRanges[sIdx].location
        let endLoc = NSMaxRange(lineRanges[eIdx])
        return (NSRange(location: startLoc, length: endLoc - startLoc), out.joined())
    }

    /// Converts pasted CSV or TSV clipboard data directly into a clean publication-ready `booktabs` LaTeX table.
    public static func csvToBooktabsTable(_ raw: String) -> String {
        let lines = raw.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        let sep: Character = lines[0].contains("\t") ? "\t" : ","
        let rows = lines.map { line in
            line.split(separator: sep, omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
            }
        }
        let cols = max(1, rows.map(\.count).max() ?? 1)
        let colSpec = "l" + String(repeating: "c", count: max(0, cols - 1))
        var out: [String] = [
            "\\begin{table}[htbp]",
            "    \\centering",
            "    \\caption{<#Table caption#>}",
            "    \\label{tab:<#label#>}",
            "    \\begin{tabular}{\(colSpec)}",
            "        \\toprule"
        ]
        for (idx, row) in rows.enumerated() {
            var padded = row
            while padded.count < cols { padded.append("") }
            let escaped = padded.map { $0.replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "&", with: "\\&").replacingOccurrences(of: "_", with: "\\_") }
            out.append("        " + escaped.joined(separator: " & ") + " \\\\")
            if idx == 0 && rows.count > 1 {
                out.append("        \\midrule")
            }
        }
        out.append("        \\bottomrule")
        out.append("    \\end{tabular}")
        out.append("\\end{table}")
        return out.joined(separator: "\n") + "\n"
    }

    private static func splitUnescapedAmpersands(_ line: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var prevBS = false
        for ch in line {
            if ch == "&" && !prevBS {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            prevBS = (ch == "\\") && !prevBS
        }
        parts.append(current)
        return parts
    }
}

// MARK: - Project-Wide Find & Replace in Files

public struct ProjectSearchMatch: Identifiable, Hashable, Sendable {
    public let id: String
    public let fileURL: URL
    public let fileName: String
    public let line: Int
    public let column: Int
    public let linePreview: String
    public let matchLength: Int

    public init(fileURL: URL, line: Int, column: Int, linePreview: String, matchLength: Int) {
        self.id = "\(fileURL.path):\(line):\(column)"
        self.fileURL = fileURL
        self.fileName = fileURL.lastPathComponent
        self.line = line
        self.column = column
        self.linePreview = linePreview
        self.matchLength = matchLength
    }
}

public struct ProjectSearcher: Sendable {
    private static let searchableExts: Set<String> = ["tex", "bib", "sty", "cls", "ltx", "dtx", "md", "txt"]
    private static let ignoredDirs: Set<String> = [".git", ".build", "build", "node_modules", "__pycache__"]

    public static func search(
        query: String,
        in directory: URL?,
        openBuffers: [URL: String] = [:],
        caseSensitive: Bool = false,
        useRegex: Bool = false,
        maxResults: Int = 500
    ) -> [ProjectSearchMatch] {
        guard !query.isEmpty else { return [] }

        let regex: NSRegularExpression?
        if useRegex {
            let opts: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
            guard let compiled = try? NSRegularExpression(pattern: query, options: opts) else { return [] }
            regex = compiled
        } else {
            regex = nil
        }

        let files = collectFiles(directory: directory, openBuffers: openBuffers)
        var matches: [ProjectSearchMatch] = []
        let compareOpts: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]

        for url in files {
            guard matches.count < maxResults else { break }
            guard let text = openBuffers[url] ?? (try? String(contentsOf: url, encoding: .utf8)) else { continue }
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            for (idx, rawSub) in lines.enumerated() {
                if matches.count >= maxResults { break }
                let line = String(rawSub)
                let lineNum = idx + 1

                if let rx = regex {
                    let nsLine = line as NSString
                    let found = rx.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
                    for m in found {
                        if matches.count >= maxResults { break }
                        matches.append(ProjectSearchMatch(
                            fileURL: url,
                            line: lineNum,
                            column: m.range.location,
                            linePreview: line.trimmingCharacters(in: .whitespaces),
                            matchLength: m.range.length
                        ))
                    }
                } else {
                    var start = line.startIndex
                    while start < line.endIndex,
                          let r = line.range(of: query, options: compareOpts, range: start..<line.endIndex) {
                        if matches.count >= maxResults { break }
                        let col = line.distance(from: line.startIndex, to: r.lowerBound)
                        matches.append(ProjectSearchMatch(
                            fileURL: url,
                            line: lineNum,
                            column: col,
                            linePreview: line.trimmingCharacters(in: .whitespaces),
                            matchLength: query.utf16.count
                        ))
                        start = r.upperBound
                    }
                }
            }
        }
        return matches
    }

    public static func replaceAll(
        query: String,
        replacement: String,
        in directory: URL?,
        openBuffers: [URL: String] = [:],
        caseSensitive: Bool = false,
        useRegex: Bool = false
    ) -> (filesModified: Int, totalReplacements: Int, updatedBuffers: [URL: String]) {
        guard !query.isEmpty else { return (0, 0, [:]) }
        let files = collectFiles(directory: directory, openBuffers: openBuffers)
        var modified = 0
        var total = 0
        var updatedBuffers: [URL: String] = [:]

        let regex: NSRegularExpression?
        if useRegex {
            let opts: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
            guard let compiled = try? NSRegularExpression(pattern: query, options: opts) else { return (0, 0, [:]) }
            regex = compiled
        } else {
            regex = nil
        }

        for url in files {
            guard let original = openBuffers[url] ?? (try? String(contentsOf: url, encoding: .utf8)) else { continue }
            let newText: String
            let count: Int
            if let rx = regex {
                let ns = original as NSString
                let found = rx.numberOfMatches(in: original, range: NSRange(location: 0, length: ns.length))
                guard found > 0 else { continue }
                newText = rx.stringByReplacingMatches(in: original, range: NSRange(location: 0, length: ns.length), withTemplate: replacement)
                count = found
            } else {
                let opts: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
                var found = 0
                var pos = original.startIndex
                while pos < original.endIndex, let r = original.range(of: query, options: opts, range: pos..<original.endIndex) {
                    found += 1
                    pos = r.upperBound
                }
                guard found > 0 else { continue }
                newText = original.replacingOccurrences(of: query, with: replacement, options: opts)
                count = found
            }

            if (try? newText.write(to: url, atomically: true, encoding: .utf8)) != nil {
                modified += 1
                total += count
                if openBuffers[url] != nil {
                    updatedBuffers[url] = newText
                }
            }
        }
        return (modified, total, updatedBuffers)
    }

    private static func collectFiles(directory: URL?, openBuffers: [URL: String]) -> [URL] {
        var seen: Set<URL> = []
        var results: [URL] = []

        func appendIfNew(_ url: URL) {
            let std = url.standardizedFileURL
            if !seen.contains(std) {
                seen.insert(std)
                results.append(std)
            }
        }

        if let dir = directory {
            let fm = FileManager.default
            if let en = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let url as URL in en {
                    let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir {
                        if ignoredDirs.contains(url.lastPathComponent) {
                            en.skipDescendants()
                        }
                        continue
                    }
                    if searchableExts.contains(url.pathExtension.lowercased()) {
                        appendIfNew(url)
                    }
                }
            }
        }

        for url in openBuffers.keys {
            appendIfNew(url)
        }
        results.sort { $0.path < $1.path }
        return results
    }
}
