import Foundation

public struct CompletionItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case command
        case environment
        case citation
        case label
        case package
    }

    public let id: String
    public let displayText: String
    public let insertText: String
    public let cursorBackOffset: Int
    public let detail: String
    public let kind: Kind
    public let priority: Int

    public init(
        displayText: String,
        insertText: String,
        cursorBackOffset: Int = 0,
        detail: String = "",
        kind: Kind,
        priority: Int = 0
    ) {
        self.id = "\(kind.rawValue):\(displayText):\(detail)"
        self.displayText = displayText
        self.insertText = insertText
        self.cursorBackOffset = cursorBackOffset
        self.detail = detail
        self.kind = kind
        self.priority = priority
    }
}

public struct CompletionQueryResult: Equatable, Sendable {
    public let replacementRange: NSRange
    public let items: [CompletionItem]
}

/// Memory-mapped O(1) random-access reader for `completion.cwlpack` (all 4,606 TeXstudio CWL packages).
public final class CWLPackArchive: @unchecked Sendable {
    private struct Entry {
        let offset: Int
        let compLen: Int
        let rawLen: Int
    }

    private let data: Data
    private let payloadOffset: Int
    private let index: [String: Entry]

    public var packageCount: Int { index.count }
    public var allPackageNames: [String] { Array(index.keys) }

    public init?(url: URL) {
        guard let mapped = try? Data(contentsOf: url, options: .mappedIfSafe),
              mapped.count >= 16,
              String(data: mapped.subdata(in: 0..<8), encoding: .ascii) == "ATSCWL01" else {
            return nil
        }
        let idxLen = mapped.subdata(in: 12..<16).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian }
        let idxEnd = 16 + Int(idxLen)
        guard idxEnd <= mapped.count else { return nil }
        let idxData = mapped.subdata(in: 16..<idxEnd)
        guard let rawDict = try? JSONSerialization.jsonObject(with: idxData) as? [String: [Int]] else {
            return nil
        }
        var parsed: [String: Entry] = [:]
        parsed.reserveCapacity(rawDict.count)
        for (k, v) in rawDict where v.count == 3 {
            parsed[k] = Entry(offset: v[0], compLen: v[1], rawLen: v[2])
        }
        self.data = mapped
        self.payloadOffset = idxEnd
        self.index = parsed
    }

    public func readCWL(named name: String) -> String? {
        let key = name.hasSuffix(".cwl") ? String(name.dropLast(4)) : name
        guard let entry = index[key] else { return nil }
        let start = payloadOffset + entry.offset
        let end = start + entry.compLen
        guard start >= payloadOffset && end <= data.count else { return nil }
        let compressed = data.subdata(in: start..<end) as NSData
        guard let raw = try? compressed.decompressed(using: .zlib) as Data else { return nil }
        return String(data: raw, encoding: .utf8)
    }

    /// Packs a dictionary of `pkgName -> cwlText` into an `ATSCWL01` archive (used by tools & tests).
    public static func buildPack(from entries: [String: String], to url: URL) throws {
        var indexObj: [String: [Int]] = [:]
        var payload = Data()
        for key in entries.keys.sorted() {
            let raw = Data((entries[key] ?? "").utf8) as NSData
            let comp = try raw.compressed(using: .zlib) as Data
            indexObj[key] = [payload.count, comp.count, raw.length]
            payload.append(comp)
        }
        let idxData = try JSONSerialization.data(withJSONObject: indexObj, options: [])
        var out = Data("ATSCWL01".utf8)
        var countLE = UInt32(entries.count).littleEndian
        var idxLenLE = UInt32(idxData.count).littleEndian
        out.append(Data(bytes: &countLE, count: 4))
        out.append(Data(bytes: &idxLenLE, count: 4))
        out.append(idxData)
        out.append(payload)
        try out.write(to: url, options: .atomic)
    }
}

/// Memory-efficient, lazy-loading CWL + BibTeX + Label completion engine.
/// Reads TeXstudio's `.cwl` files on demand (from `completion.cwlpack` or loose files) with a bounded LRU cache.
public final class CWLCompletionEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var cwlDirectories: [URL]
    private var packArchive: CWLPackArchive?
    private var loadedPackages: [String: [CompletionItem]] = [:]
    private var packageLRU: [String] = []
    private let maxCachedPackages = 48
    private var baseLoaded = false
    private var baseItems: [CompletionItem] = []

    private static let basePackages = ["tex", "latex-document", "amsmath"]

    private static let commonPackages: [String] = [
        "amsmath", "amssymb", "amsfonts", "amsthm", "mathtools", "graphicx", "xcolor",
        "hyperref", "cleveref", "booktabs", "tabularx", "multirow", "array", "longtable",
        "float", "subcaption", "caption", "geometry", "fancyhdr", "enumitem", "algorithm",
        "algorithmic", "algorithm2e", "algpseudocode", "listings", "minted", "tikz",
        "pgfplots", "natbib", "biblatex", "cite", "siunitx", "bm", "url", "microtype",
        "babel", "fontenc", "inputenc", "fontspec", "xeCJK", "ctex", "tcolorbox",
        "todonotes", "setspace", "titlesec", "wrapfig", "pdfpages", "lipsum", "ulem"
    ]

    public init(cwlDirectories: [URL] = [], packURL: URL? = nil) {
        var dirs = cwlDirectories
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("completion") {
            if !dirs.contains(resURL) { dirs.append(resURL) }
        }
        let cwdComp = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("completion")
        if FileManager.default.fileExists(atPath: cwdComp.path), !dirs.contains(cwdComp) {
            dirs.append(cwdComp)
        }
        self.cwlDirectories = dirs
        if let customPack = packURL {
            self.packArchive = CWLPackArchive(url: customPack)
        } else if let bundledPack = Bundle.main.url(forResource: "completion", withExtension: "cwlpack") {
            self.packArchive = CWLPackArchive(url: bundledPack)
        } else {
            self.packArchive = nil
        }
    }

    public func setPackArchive(url: URL) {
        lock.lock()
        defer { lock.unlock() }
        self.packArchive = CWLPackArchive(url: url)
    }

    public func availablePackageCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let pack = packArchive { return pack.packageCount }
        var count = 0
        for dir in cwlDirectories {
            if let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
                count = max(count, files.filter { $0.hasSuffix(".cwl") }.count)
            }
        }
        return count
    }

    public func addCWLDirectory(_ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        if !cwlDirectories.contains(url) {
            cwlDirectories.insert(url, at: 0)
        }
    }

    public func complete(
        text: NSString,
        cursorUTF16Offset: Int,
        structure: ProjectStructure,
        limit: Int = 30
    ) -> CompletionQueryResult? {
        guard cursorUTF16Offset >= 0 && cursorUTF16Offset <= text.length else { return nil }

        // Inspect only the current line up to cursor for O(1) trigger detection
        let lineRange = text.lineRange(for: NSRange(location: cursorUTF16Offset, length: 0))
        let prefixLen = cursorUTF16Offset - lineRange.location
        guard prefixLen > 0 else { return nil }
        let linePrefix = text.substring(with: NSRange(location: lineRange.location, length: prefixLen))

        // 1. Citation completion: \cite...{...,prefix
        if let ctx = Self.matchBraceContext(
            in: linePrefix,
            lineStart: lineRange.location,
            commands: ["\\cite", "\\citep", "\\citet", "\\citealt", "\\citealp", "\\citeauthor", "\\citeyear", "\\parencite", "\\textcite", "\\autocite", "\\footcite", "\\nocite"],
            allowCommaList: true
        ) {
            let q = ctx.query.lowercased()
            let matches = structure.bibEntries.compactMap { entry -> CompletionItem? in
                let keyLower = entry.key.lowercased()
                let titleLower = entry.title.lowercased()
                let authorLower = entry.author.lowercased()
                let prio: Int
                if q.isEmpty { prio = 50 }
                else if keyLower.hasPrefix(q) { prio = 100 }
                else if keyLower.contains(q) { prio = 80 }
                else if authorLower.contains(q) || titleLower.contains(q) { prio = 60 }
                else { return nil }
                return CompletionItem(
                    displayText: entry.key,
                    insertText: entry.key,
                    detail: entry.summarySubtitle,
                    kind: .citation,
                    priority: prio
                )
            }
            .sorted { ($0.priority, $1.displayText) > ($1.priority, $0.displayText) }
            return CompletionQueryResult(replacementRange: ctx.range, items: Array(matches.prefix(limit)))
        }

        // 2. Label / Ref completion: \ref{prefix, \eqref{prefix, ...
        if let ctx = Self.matchBraceContext(
            in: linePrefix,
            lineStart: lineRange.location,
            commands: ["\\ref", "\\eqref", "\\autoref", "\\cref", "\\Cref", "\\pageref", "\\nameref", "\\vref"],
            allowCommaList: true
        ) {
            let q = ctx.query.lowercased()
            let matches = structure.labels.compactMap { label -> CompletionItem? in
                let lower = label.name.lowercased()
                let prio: Int
                if q.isEmpty { prio = 50 }
                else if lower.hasPrefix(q) { prio = 100 }
                else if lower.contains(q) { prio = 70 }
                else { return nil }
                let file = label.fileURL?.lastPathComponent ?? ""
                let detail = label.sectionTitle.map { "\(file):\(label.line) — \($0)" } ?? "\(file):\(label.line)"
                return CompletionItem(
                    displayText: label.name,
                    insertText: label.name,
                    detail: detail,
                    kind: .label,
                    priority: prio
                )
            }
            .sorted { ($0.priority, $1.displayText) > ($1.priority, $0.displayText) }
            return CompletionQueryResult(replacementRange: ctx.range, items: Array(matches.prefix(limit)))
        }

        // 3. Package completion: \usepackage{prefix (searches curated common packages + all 4,606 packed CWL packages)
        if let ctx = Self.matchBraceContext(
            in: linePrefix,
            lineStart: lineRange.location,
            commands: ["\\usepackage", "\\RequirePackage"],
            allowCommaList: true
        ) {
            let q = ctx.query.lowercased()
            let commonSet = Set(Self.commonPackages)
            var seen: Set<String> = []
            var matches: [CompletionItem] = []

            for pkg in Self.commonPackages {
                let lower = pkg.lowercased()
                guard q.isEmpty || lower.hasPrefix(q) || lower.contains(q) else { continue }
                seen.insert(pkg)
                matches.append(CompletionItem(
                    displayText: pkg,
                    insertText: pkg,
                    detail: "LaTeX package",
                    kind: .package,
                    priority: lower.hasPrefix(q) ? 120 : 80
                ))
            }

            let packNames = lock.withLock { packArchive?.allPackageNames ?? [] }
            if !q.isEmpty {
                for pkg in packNames where !pkg.hasPrefix("class-") && !pkg.hasPrefix("latex-") && !commonSet.contains(pkg) {
                    let lower = pkg.lowercased()
                    guard lower.hasPrefix(q) || (q.count >= 3 && lower.contains(q)) else { continue }
                    guard seen.insert(pkg).inserted else { continue }
                    matches.append(CompletionItem(
                        displayText: pkg,
                        insertText: pkg,
                        detail: "CTAN package",
                        kind: .package,
                        priority: lower.hasPrefix(q) ? 95 : 50
                    ))
                }
            }
            matches.sort { ($0.priority, $1.displayText) > ($1.priority, $0.displayText) }
            return CompletionQueryResult(replacementRange: ctx.range, items: Array(matches.prefix(limit)))
        }

        // 3b. Document class completion: \documentclass{prefix
        if let ctx = Self.matchBraceContext(
            in: linePrefix,
            lineStart: lineRange.location,
            commands: ["\\documentclass"],
            allowCommaList: false
        ) {
            let q = ctx.query.lowercased()
            let commonClasses = ["article", "report", "book", "beamer", "IEEEtran", "acmart", "revtex4-2", "scrartcl", "scrbook", "memoir", "standalone", "letter"]
            var seen: Set<String> = []
            var matches: [CompletionItem] = []
            for cls in commonClasses {
                let lower = cls.lowercased()
                guard q.isEmpty || lower.hasPrefix(q) || lower.contains(q) else { continue }
                seen.insert(cls)
                matches.append(CompletionItem(displayText: cls, insertText: cls, detail: "Document class", kind: .package, priority: lower.hasPrefix(q) ? 120 : 80))
            }
            let packNames = lock.withLock { packArchive?.allPackageNames ?? [] }
            for pkg in packNames where pkg.hasPrefix("class-") {
                let cls = String(pkg.dropFirst(6))
                let lower = cls.lowercased()
                guard q.isEmpty || lower.hasPrefix(q) || (q.count >= 2 && lower.contains(q)) else { continue }
                guard seen.insert(cls).inserted else { continue }
                matches.append(CompletionItem(displayText: cls, insertText: cls, detail: "Document class", kind: .package, priority: lower.hasPrefix(q) ? 90 : 50))
            }
            matches.sort { ($0.priority, $1.displayText) > ($1.priority, $0.displayText) }
            return CompletionQueryResult(replacementRange: ctx.range, items: Array(matches.prefix(limit)))
        }

        // 4. Environment name completion: \begin{prefix
        if let ctx = Self.matchBraceContext(
            in: linePrefix,
            lineStart: lineRange.location,
            commands: ["\\begin", "\\end"],
            allowCommaList: false
        ) {
            let q = ctx.query.lowercased()
            let allItems = collectItems(forPackages: structure.packages)
            var seenEnvs: Set<String> = []
            var matches: [CompletionItem] = []
            for item in allItems where item.kind == .environment {
                let envName = item.displayText
                guard !seenEnvs.contains(envName) else { continue }
                let lower = envName.lowercased()
                guard q.isEmpty || lower.hasPrefix(q) || lower.contains(q) else { continue }
                seenEnvs.insert(envName)
                matches.append(CompletionItem(
                    displayText: envName,
                    insertText: envName,
                    detail: item.detail,
                    kind: .environment,
                    priority: lower.hasPrefix(q) ? 100 + item.priority : 50 + item.priority
                ))
            }
            matches.sort { ($0.priority, $1.displayText) > ($1.priority, $0.displayText) }
            return CompletionQueryResult(replacementRange: ctx.range, items: Array(matches.prefix(limit)))
        }

        // 5. General LaTeX command completion: \prefix
        if let bsIdx = linePrefix.lastIndex(of: "\\") {
            let cmdSlice = String(linePrefix[bsIdx...])
            // Only complete if valid command token (no spaces or braces yet)
            if cmdSlice.count >= 2 && cmdSlice.dropFirst().allSatisfy({ $0.isLetter || $0 == "*" }) {
                let utf16Start = lineRange.location + (linePrefix[..<bsIdx] as NSString).length
                let repRange = NSRange(location: utf16Start, length: cursorUTF16Offset - utf16Start)
                let q = cmdSlice.lowercased()
                let allItems = collectItems(forPackages: structure.packages)
                var seen: Set<String> = []
                var matches: [CompletionItem] = []

                // Include user-defined macros from \newcommand / \DeclareMathOperator
                for custom in structure.customCommands {
                    let lower = custom.lowercased()
                    guard lower.hasPrefix(q) || (q.count >= 3 && lower.contains(q.dropFirst())) else { continue }
                    guard !seen.contains(custom) else { continue }
                    seen.insert(custom)
                    matches.append(CompletionItem(
                        displayText: custom,
                        insertText: custom,
                        detail: "User macro",
                        kind: .command,
                        priority: (lower.hasPrefix(q) ? 120 : 40)
                    ))
                }

                for item in allItems {
                    let key = item.kind == .environment ? "\\begin{\(item.displayText)}" : item.displayText
                    let lower = key.lowercased()
                    guard lower.hasPrefix(q) || (q.count >= 3 && lower.contains(q.dropFirst())) else { continue }
                    guard !seen.contains(key) else { continue }
                    seen.insert(key)
                    let bonus = lower.hasPrefix(q) ? 100 : 20
                    if item.kind == .environment {
                        let env = item.displayText
                        let snippet = "\\begin{\(env)}\n\t\n\\end{\(env)}"
                        let back = ("\n\\end{\(env)}" as NSString).length
                        matches.append(CompletionItem(
                            displayText: key,
                            insertText: snippet,
                            cursorBackOffset: back,
                            detail: item.detail.isEmpty ? "Environment" : item.detail,
                            kind: .environment,
                            priority: bonus + item.priority
                        ))
                    } else {
                        matches.append(CompletionItem(
                            displayText: item.displayText,
                            insertText: item.insertText,
                            cursorBackOffset: item.cursorBackOffset,
                            detail: item.detail,
                            kind: .command,
                            priority: bonus + item.priority
                        ))
                    }
                }
                matches.sort {
                    if $0.priority != $1.priority { return $0.priority > $1.priority }
                    if $0.displayText.count != $1.displayText.count { return $0.displayText.count < $1.displayText.count }
                    return $0.displayText < $1.displayText
                }
                return CompletionQueryResult(replacementRange: repRange, items: Array(matches.prefix(limit)))
            }
        }

        return nil
    }

    public func cachedPackageCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return loadedPackages.count
    }

    // MARK: - CWL Loading & Parsing

    private func collectItems(forPackages packages: [String]) -> [CompletionItem] {
        lock.lock()
        defer { lock.unlock() }

        if !baseLoaded {
            var items = Self.builtinFallbackItems()
            for pkg in Self.basePackages {
                items.append(contentsOf: loadPackageLocked(pkg, depth: 0))
            }
            baseItems = items
            baseLoaded = true
        }

        var result = baseItems
        for pkg in packages {
            if Self.basePackages.contains(pkg) { continue }
            result.append(contentsOf: loadPackageLocked(pkg, depth: 0))
        }
        return result
    }

    private func loadPackageLocked(_ name: String, depth: Int) -> [CompletionItem] {
        guard depth <= 3 else { return [] }
        if let cached = loadedPackages[name] {
            if let idx = packageLRU.firstIndex(of: name) {
                packageLRU.remove(at: idx)
            }
            packageLRU.append(name)
            return cached
        }

        let content: String
        if let fileURL = findCWLFileLocked(name),
           let fileText = try? String(contentsOf: fileURL, encoding: .utf8) {
            content = fileText
        } else if let packedText = packArchive?.readCWL(named: name) {
            content = packedText
        } else {
            return []
        }

        let (parsed, includes) = Self.parseCWL(content, packageName: name)
        var combined = parsed
        for inc in includes {
            combined.append(contentsOf: loadPackageLocked(inc, depth: depth + 1))
        }

        loadedPackages[name] = combined
        packageLRU.append(name)
        while packageLRU.count > maxCachedPackages {
            let evicted = packageLRU.removeFirst()
            loadedPackages.removeValue(forKey: evicted)
        }
        return combined
    }

    private func findCWLFileLocked(_ name: String) -> URL? {
        let filename = name.hasSuffix(".cwl") ? name : "\(name).cwl"
        for dir in cwlDirectories {
            let candidate = dir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static func parseCWL(_ content: String, packageName: String) -> (items: [CompletionItem], includes: [String]) {
        var items: [CompletionItem] = []
        var includes: [String] = []
        var inKeyvals = false

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#keyvals:") { inKeyvals = true; continue }
            if line.hasPrefix("#endkeyvals") { inKeyvals = false; continue }
            if inKeyvals { continue }
            if line.hasPrefix("#include:") {
                let inc = String(line.dropFirst("#include:".count)).trimmingCharacters(in: .whitespaces)
                if !inc.isEmpty { includes.append(inc) }
                continue
            }
            if line.hasPrefix("#") || !line.hasPrefix("\\") { continue }

            // Split off classification suffix (#...)
            let parts = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let cmdSpec = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let flags = parts.count > 1 ? String(parts[1]) : ""
            if cmdSpec.isEmpty || cmdSpec.contains("%<%:") { continue }

            let isUnusual = flags.contains("*")
            let priority = isUnusual ? 0 : 15

            if cmdSpec.hasPrefix("\\begin{") {
                if let closeBrace = cmdSpec.firstIndex(of: "}") {
                    let envName = String(cmdSpec[cmdSpec.index(cmdSpec.startIndex, offsetBy: 7)..<closeBrace])
                    if !envName.isEmpty && !envName.contains("%") {
                        items.append(CompletionItem(
                            displayText: envName,
                            insertText: envName,
                            detail: packageName,
                            kind: .environment,
                            priority: priority + 5
                        ))
                    }
                }
                continue
            }

            if cmdSpec.hasPrefix("\\end{") { continue }

            // Clean placeholder arguments like \section{title%text} -> \section{}
            let (insertStr, backOffset) = makeInsertSnippet(from: cmdSpec)
            let cleanDisplay = cleanDisplaySpec(cmdSpec)
            items.append(CompletionItem(
                displayText: cleanDisplay,
                insertText: insertStr,
                cursorBackOffset: backOffset,
                detail: packageName,
                kind: .command,
                priority: priority
            ))
        }
        return (items, includes)
    }

    private static func cleanDisplaySpec(_ spec: String) -> String {
        // Strip %type annotations inside {arg%type} -> {arg}
        var out = ""
        var inPercentType = false
        for ch in spec {
            if ch == "%" {
                inPercentType = true
                continue
            }
            if inPercentType {
                if ch == "}" || ch == "]" || ch == ")" {
                    inPercentType = false
                    out.append(ch)
                }
                continue
            }
            out.append(ch)
        }
        return out
    }

    private static func makeInsertSnippet(from spec: String) -> (String, Int) {
        // Count mandatory `{...}` arguments: for 2+ args emit Tab-jumpable `<#arg#>` placeholders;
        // for 1 arg keep clean `{}` with cursor placed directly inside.
        var braceArgs: [String] = []
        var scanIdx = spec.startIndex
        while scanIdx < spec.endIndex {
            if spec[scanIdx] == "{" {
                if let close = spec[spec.index(after: scanIdx)...].firstIndex(of: "}") {
                    let rawArg = String(spec[spec.index(after: scanIdx)..<close])
                    let cleanName = rawArg.split(separator: "%", maxSplits: 1).first.map(String.init) ?? "arg"
                    braceArgs.append(cleanName.trimmingCharacters(in: .whitespaces))
                    scanIdx = spec.index(after: close)
                    continue
                }
            }
            scanIdx = spec.index(after: scanIdx)
        }
        let usePlaceholders = braceArgs.count >= 2

        var out = ""
        var firstEmptyPos: Int?
        var argIdx = 0
        var i = spec.startIndex
        while i < spec.endIndex {
            let ch = spec[i]
            if ch == "{" {
                if let close = spec[spec.index(after: i)...].firstIndex(of: "}") {
                    out.append("{")
                    if usePlaceholders && argIdx < braceArgs.count && !braceArgs[argIdx].isEmpty {
                        out.append("<#\(braceArgs[argIdx])#>")
                    } else if firstEmptyPos == nil {
                        firstEmptyPos = (out as NSString).length
                    }
                    out.append("}")
                    argIdx += 1
                    i = spec.index(after: close)
                    continue
                }
            } else if ch == "[" {
                if let close = spec[spec.index(after: i)...].firstIndex(of: "]") {
                    out.append("[]")
                    i = spec.index(after: close)
                    continue
                }
            }
            out.append(ch)
            i = spec.index(after: i)
        }
        let totalUTF16 = (out as NSString).length
        let back = firstEmptyPos.map { totalUTF16 - $0 } ?? 0
        return (out, back)
    }

    private static func matchBraceContext(
        in linePrefix: String,
        lineStart: Int,
        commands: [String],
        allowCommaList: Bool
    ) -> (query: String, range: NSRange)? {
        guard let openBrace = linePrefix.lastIndex(of: "{") else { return nil }
        // Make sure brace isn't already closed before cursor
        let afterBrace = linePrefix[linePrefix.index(after: openBrace)...]
        if afterBrace.contains("}") { return nil }

        // Look before openBrace (allowing optional [...] between command and {)
        var before = linePrefix[..<openBrace]
        while before.hasSuffix(" ") { before = before.dropLast() }
        while before.hasSuffix("]") {
            if let openBracket = before.lastIndex(of: "[") {
                before = before[..<openBracket]
                while before.hasSuffix(" ") { before = before.dropLast() }
            } else {
                break
            }
        }
        if before.hasSuffix("*") { before = before.dropLast() }

        let matched = commands.contains { cmd in
            before.hasSuffix(cmd) && (
                before.count == cmd.count ||
                !before[before.index(before.endIndex, offsetBy: -(cmd.count + 1))].isLetter
            )
        }
        guard matched else { return nil }

        let queryStart: String.Index
        if allowCommaList, let commaIdx = afterBrace.lastIndex(of: ",") {
            var afterComma = linePrefix.index(after: commaIdx)
            while afterComma < linePrefix.endIndex && linePrefix[afterComma] == " " {
                afterComma = linePrefix.index(after: afterComma)
            }
            queryStart = afterComma
        } else {
            queryStart = linePrefix.index(after: openBrace)
        }

        let query = String(linePrefix[queryStart...])
        let utf16Start = lineStart + (String(linePrefix[..<queryStart]) as NSString).length
        let utf16Len = (query as NSString).length
        return (query, NSRange(location: utf16Start, length: utf16Len))
    }

    private static func builtinFallbackItems() -> [CompletionItem] {
        let cmds: [(String, String, Int, String)] = [
            ("\\section{title}", "\\section{}", 1, "Section heading"),
            ("\\subsection{title}", "\\subsection{}", 1, "Subsection heading"),
            ("\\subsubsection{title}", "\\subsubsection{}", 1, "Subsubsection heading"),
            ("\\textbf{text}", "\\textbf{}", 1, "Bold text"),
            ("\\textit{text}", "\\textit{}", 1, "Italic text"),
            ("\\emph{text}", "\\emph{}", 1, "Emphasized text"),
            ("\\texttt{text}", "\\texttt{}", 1, "Monospace text"),
            ("\\cite{key}", "\\cite{}", 1, "Citation"),
            ("\\ref{label}", "\\ref{}", 1, "Cross-reference"),
            ("\\eqref{label}", "\\eqref{}", 1, "Equation reference"),
            ("\\label{name}", "\\label{}", 1, "Label definition"),
            ("\\usepackage{pkg}", "\\usepackage{}", 1, "Load package"),
            ("\\includegraphics[width=\\linewidth]{file}", "\\includegraphics[width=\\linewidth]{}", 1, "Insert graphic"),
            ("\\frac{num}{den}", "\\frac{}{}", 3, "Fraction"),
            ("\\sum_{i=1}^{n}", "\\sum_{}^{}", 4, "Summation"),
            ("\\int_{a}^{b}", "\\int_{}^{}", 4, "Integral"),
            ("\\caption{text}", "\\caption{}", 1, "Figure/table caption"),
            ("\\centering", "\\centering", 0, "Center content"),
            ("\\footnote{text}", "\\footnote{}", 1, "Footnote"),
            ("\\item ", "\\item ", 0, "List item")
        ]
        let envs = [
            "document", "abstract", "figure", "figure*", "table", "table*", "tabular",
            "equation", "equation*", "align", "align*", "itemize", "enumerate",
            "description", "frame", "theorem", "lemma", "proof", "algorithm", "tikzpicture"
        ]
        var items = cmds.map {
            CompletionItem(displayText: $0.0, insertText: $0.1, cursorBackOffset: $0.2, detail: $0.3, kind: .command, priority: 25)
        }
        items.append(contentsOf: envs.map {
            CompletionItem(displayText: $0, insertText: $0, detail: "Environment", kind: .environment, priority: 25)
        })
        return items
    }
}
