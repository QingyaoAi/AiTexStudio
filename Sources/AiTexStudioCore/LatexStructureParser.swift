import Foundation

public struct OutlineItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case section
        case frame
        case includedFile
    }

    public let id: String
    public let title: String
    public let level: Int
    public let fileURL: URL?
    public let line: Int
    public let kind: Kind

    public init(title: String, level: Int, fileURL: URL?, line: Int, kind: Kind = .section) {
        self.id = "\(fileURL?.path ?? "unsaved"):\(line):\(level):\(title)"
        self.title = title
        self.level = level
        self.fileURL = fileURL
        self.line = line
        self.kind = kind
    }
}

public struct LabelItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let fileURL: URL?
    public let line: Int
    public let sectionTitle: String?

    public init(name: String, fileURL: URL?, line: Int, sectionTitle: String?) {
        self.id = "\(name)@\(fileURL?.path ?? "unsaved"):\(line)"
        self.name = name
        self.fileURL = fileURL
        self.line = line
        self.sectionTitle = sectionTitle
    }
}

public struct BibEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let key: String
    public let entryType: String
    public let title: String
    public let author: String
    public let year: String
    public let rawEntry: String
    public let fileURL: URL?
    public let line: Int

    public init(
        key: String,
        entryType: String,
        title: String,
        author: String,
        year: String,
        rawEntry: String = "",
        fileURL: URL?,
        line: Int
    ) {
        self.id = "\(key)@\(fileURL?.path ?? "")"
        self.key = key
        self.entryType = entryType
        self.title = title
        self.author = author
        self.year = year
        self.rawEntry = rawEntry
        self.fileURL = fileURL
        self.line = line
    }

    public var summarySubtitle: String {
        var parts: [String] = []
        if !author.isEmpty {
            let shortAuthor = author.components(separatedBy: " and ").first ?? author
            parts.append(shortAuthor)
        }
        if !year.isEmpty { parts.append("(\(year))") }
        let prefix = parts.joined(separator: " ")
        if !prefix.isEmpty && !title.isEmpty {
            return "\(prefix) — \(title)"
        }
        return !title.isEmpty ? title : (!prefix.isEmpty ? prefix : entryType)
    }
}

public struct MagicComments: Equatable, Sendable {
    public var rootPath: String?
    public var program: String?
    public var bibliographyTool: String?
    public var encoding: String?
    public var spellcheckLanguage: String?

    public init(
        rootPath: String? = nil,
        program: String? = nil,
        bibliographyTool: String? = nil,
        encoding: String? = nil,
        spellcheckLanguage: String? = nil
    ) {
        self.rootPath = rootPath
        self.program = program
        self.bibliographyTool = bibliographyTool
        self.encoding = encoding
        self.spellcheckLanguage = spellcheckLanguage
    }

    /// Maps `%! TeX program = ...` to the corresponding `LatexEngine`.
    public var preferredEngine: LatexEngine? {
        guard let prog = program?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !prog.isEmpty else {
            return nil
        }
        switch prog {
        case "pdflatex", "pdftex": return .pdflatex
        case "xelatex", "xetex": return .xelatex
        case "lualatex", "luatex": return .lualatex
        case "latexmk", "latexmk-pdf": return .latexmkPdf
        case "latexmk-xe", "latexmk-xelatex": return .latexmkXe
        case "latexmk-lua", "latexmk-lualatex": return .latexmkLua
        default:
            if prog.contains("xelatex") { return .xelatex }
            if prog.contains("lualatex") { return .lualatex }
            if prog.contains("pdflatex") { return .pdflatex }
            return nil
        }
    }

    public static let empty = MagicComments()
}

public struct ProjectStructure: Equatable, Sendable {
    public let rootFileURL: URL?
    public let outline: [OutlineItem]
    public let labels: [LabelItem]
    public let packages: [String]
    public let customCommands: [String]
    public let includedFiles: [URL]
    public let bibFiles: [URL]
    public let bibEntries: [BibEntry]
    public let magicComments: MagicComments
    public let wordCount: Int
    public let lineCount: Int

    public init(
        rootFileURL: URL?,
        outline: [OutlineItem],
        labels: [LabelItem],
        packages: [String],
        customCommands: [String] = [],
        includedFiles: [URL],
        bibFiles: [URL],
        bibEntries: [BibEntry],
        magicComments: MagicComments = .empty,
        wordCount: Int,
        lineCount: Int
    ) {
        self.rootFileURL = rootFileURL
        self.outline = outline
        self.labels = labels
        self.packages = packages
        self.customCommands = customCommands
        self.includedFiles = includedFiles
        self.bibFiles = bibFiles
        self.bibEntries = bibEntries
        self.magicComments = magicComments
        self.wordCount = wordCount
        self.lineCount = lineCount
    }

    public static let empty = ProjectStructure(
        rootFileURL: nil,
        outline: [],
        labels: [],
        packages: [],
        customCommands: [],
        includedFiles: [],
        bibFiles: [],
        bibEntries: [],
        magicComments: .empty,
        wordCount: 0,
        lineCount: 0
    )
}

/// Fast multi-file LaTeX document structure, root-file, label, package, and BibTeX parser.
public struct LatexStructureParser: Sendable {
    private static let sectionLevels: [String: Int] = [
        "part": 0,
        "chapter": 1,
        "section": 2,
        "subsection": 3,
        "subsubsection": 4,
        "paragraph": 5
    ]

    public static func parse(
        activeText: String,
        activeFileURL: URL?,
        projectDirectory: URL? = nil,
        openBuffers: [URL: String] = [:]
    ) -> ProjectStructure {
        let rootURL = detectRootFile(
            activeText: activeText,
            activeFileURL: activeFileURL,
            projectDirectory: projectDirectory
        )

        var outline: [OutlineItem] = []
        var labels: [LabelItem] = []
        var packagesSet: Set<String> = []
        var packagesOrdered: [String] = []
        var customCmdSet: Set<String> = []
        var customCmdsOrdered: [String] = []
        var includedFiles: [URL] = []
        var bibFiles: [URL] = []
        var visitedPaths: Set<String> = []

        let startURL = rootURL ?? activeFileURL
        let rootDir = startURL?.deletingLastPathComponent() ?? projectDirectory

        func recordPackage(_ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !packagesSet.contains(trimmed) else { return }
            packagesSet.insert(trimmed)
            packagesOrdered.append(trimmed)
        }

        func recordCustomCommand(_ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("\\"), trimmed.count >= 2, !customCmdSet.contains(trimmed) else { return }
            customCmdSet.insert(trimmed)
            customCmdsOrdered.append(trimmed)
        }

        var parsedStyleCount = 0
        func parseStyleDefinitions(_ styText: String) {
            guard parsedStyleCount < 16 else { return }
            parsedStyleCount += 1
            for rawLine in styText.split(whereSeparator: \.isNewline) {
                let line = stripComment(String(rawLine))
                if line.isEmpty { continue }
                for macro in matchCommandArgs(command: "\\newcommand", in: line)
                    + matchCommandArgs(command: "\\renewcommand", in: line)
                    + matchCommandArgs(command: "\\providecommand", in: line)
                    + matchCommandArgs(command: "\\DeclareMathOperator", in: line)
                    + matchCommandArgs(command: "\\NewDocumentCommand", in: line) {
                    recordCustomCommand(macro)
                }
            }
        }

        func textFor(url: URL) -> String? {
            let canonical = url.standardizedFileURL
            if let active = activeFileURL?.standardizedFileURL, canonical == active {
                return activeText
            }
            if let buf = openBuffers[canonical] ?? openBuffers[url] {
                return buf
            }
            return try? String(contentsOf: canonical, encoding: .utf8)
        }

        func parseFile(text: String, fileURL: URL?, depth: Int) {
            guard depth <= 8 else { return }
            if let url = fileURL {
                let key = url.resolvingSymlinksInPath().standardizedFileURL.path
                if visitedPaths.contains(key) { return }
                visitedPaths.insert(key)
            }

            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            var currentSection: String?

            for (idx, rawLine) in lines.enumerated() {
                let lineNum = idx + 1
                let line = stripComment(String(rawLine))
                if line.isEmpty { continue }

                // Section headings
                if let sec = matchSection(in: line) {
                    currentSection = sec.title
                    outline.append(OutlineItem(
                        title: sec.title,
                        level: sec.level,
                        fileURL: fileURL,
                        line: lineNum,
                        kind: .section
                    ))
                } else if let frameTitle = matchBeamerFrame(in: line) {
                    outline.append(OutlineItem(
                        title: frameTitle,
                        level: 3,
                        fileURL: fileURL,
                        line: lineNum,
                        kind: .frame
                    ))
                }

                // Labels
                for label in matchCommandArgs(command: "\\label", in: line) {
                    labels.append(LabelItem(
                        name: label,
                        fileURL: fileURL,
                        line: lineNum,
                        sectionTitle: currentSection
                    ))
                }

                // Packages (\usepackage[opts]{a,b}) + parse local custom .sty files in project directory
                for pkgGroup in matchCommandArgs(command: "\\usepackage", in: line)
                    + matchCommandArgs(command: "\\RequirePackage", in: line) {
                    for pkg in pkgGroup.split(separator: ",") {
                        let pkgName = String(pkg).trimmingCharacters(in: .whitespacesAndNewlines)
                        recordPackage(pkgName)
                        if let localSty = resolveRelative(pkgName, defaultExt: "sty", baseDir: rootDir),
                           let styText = textFor(url: localSty) {
                            parseStyleDefinitions(styText)
                        }
                    }
                }

                // Document class (\documentclass[...]{beamer}) -> load class-<name>.cwl & local .cls
                for clsName in matchCommandArgs(command: "\\documentclass", in: line) {
                    let cleanCls = clsName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanCls.isEmpty {
                        recordPackage("class-\(cleanCls)")
                    }
                    if let localCls = resolveRelative(cleanCls, defaultExt: "cls", baseDir: rootDir),
                       let clsText = textFor(url: localCls) {
                        parseStyleDefinitions(clsText)
                    }
                }

                // User-defined commands (\newcommand{\foo}, \renewcommand{\bar}, \DeclareMathOperator{\op}{...})
                for macro in matchCommandArgs(command: "\\newcommand", in: line)
                    + matchCommandArgs(command: "\\renewcommand", in: line)
                    + matchCommandArgs(command: "\\providecommand", in: line)
                    + matchCommandArgs(command: "\\DeclareMathOperator", in: line) {
                    recordCustomCommand(macro)
                }

                // Bibliography files
                for bibArg in matchCommandArgs(command: "\\bibliography", in: line) {
                    for item in bibArg.split(separator: ",") {
                        if let resolved = resolveRelative(String(item), defaultExt: "bib", baseDir: rootDir) {
                            if !bibFiles.contains(resolved) { bibFiles.append(resolved) }
                        }
                    }
                }
                for bibArg in matchCommandArgs(command: "\\addbibresource", in: line) {
                    if let resolved = resolveRelative(bibArg, defaultExt: "bib", baseDir: rootDir) {
                        if !bibFiles.contains(resolved) { bibFiles.append(resolved) }
                    }
                }

                // Included .tex files
                for inc in matchCommandArgs(command: "\\input", in: line)
                    + matchCommandArgs(command: "\\include", in: line)
                    + matchCommandArgs(command: "\\subfile", in: line) {
                    if let resolved = resolveRelative(inc, defaultExt: "tex", baseDir: rootDir) {
                        if !includedFiles.contains(resolved) { includedFiles.append(resolved) }
                        if let subText = textFor(url: resolved) {
                            parseFile(text: subText, fileURL: resolved, depth: depth + 1)
                        }
                    }
                }
            }
        }

        if let root = rootURL, let rootText = textFor(url: root) {
            parseFile(text: rootText, fileURL: root, depth: 0)
            // Ensure active file is also parsed if it wasn't reached from root
            if let active = activeFileURL {
                let activeKey = active.resolvingSymlinksInPath().standardizedFileURL.path
                if !visitedPaths.contains(activeKey) {
                    parseFile(text: activeText, fileURL: active, depth: 0)
                }
            }
        } else {
            parseFile(text: activeText, fileURL: activeFileURL, depth: 0)
        }

        // Also scan any .bib files directly in rootDir if none were explicitly referenced yet
        if bibFiles.isEmpty, let dir = rootDir,
           let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension.lowercased() == "bib" {
                bibFiles.append(item.standardizedFileURL)
            }
        }

        var bibEntries: [BibEntry] = []
        for bibURL in bibFiles {
            if let bibText = openBuffers[bibURL] ?? (try? String(contentsOf: bibURL, encoding: .utf8)) {
                bibEntries.append(contentsOf: parseBibTeX(bibText, fileURL: bibURL))
            }
        }
        // If active file itself is a .bib file
        if activeFileURL?.pathExtension.lowercased() == "bib" {
            let activeBib = parseBibTeX(activeText, fileURL: activeFileURL)
            if bibEntries.isEmpty { bibEntries = activeBib }
        }

        let stats = computeTextStats(activeText)

        // Parse magic comments from root file first, overridden by active file if specified
        var magic = MagicComments.empty
        if let root = rootURL, let rootText = textFor(url: root) {
            magic = parseMagicComments(from: rootText)
        }
        let activeMagic = parseMagicComments(from: activeText)
        if activeMagic.rootPath != nil { magic.rootPath = activeMagic.rootPath }
        if activeMagic.program != nil { magic.program = activeMagic.program }
        if activeMagic.bibliographyTool != nil { magic.bibliographyTool = activeMagic.bibliographyTool }
        if activeMagic.encoding != nil { magic.encoding = activeMagic.encoding }
        if activeMagic.spellcheckLanguage != nil { magic.spellcheckLanguage = activeMagic.spellcheckLanguage }

        return ProjectStructure(
            rootFileURL: rootURL ?? activeFileURL,
            outline: outline,
            labels: labels,
            packages: packagesOrdered,
            customCommands: customCmdsOrdered,
            includedFiles: includedFiles,
            bibFiles: bibFiles,
            bibEntries: bibEntries,
            magicComments: magic,
            wordCount: stats.words,
            lineCount: stats.lines
        )
    }

    /// Parses standard TeX magic comments (`%! TeX root`, `%! TeX program`, `%! TeX bibliography`,
    /// `%! TeX encoding`, `%! TeX spellcheck`, `%! TeX TS-program`, `%! TeX TXS-program`) from the top of a document.
    public static func parseMagicComments(from text: String) -> MagicComments {
        var result = MagicComments.empty
        let headerLines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(30)
        for rawLine in headerLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("%") else { continue }
            // Strip leading % and optional !
            var body = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("!") {
                body = body.dropFirst().trimmingCharacters(in: .whitespaces)
            }
            let lower = body.lowercased()
            guard lower.hasPrefix("tex ") || lower.hasPrefix("tex\t") else { continue }
            let afterTex = body.dropFirst(3).trimmingCharacters(in: .whitespaces)
            guard let eqIdx = afterTex.firstIndex(of: "=") else { continue }
            let key = afterTex[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
            let val = afterTex[afterTex.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !val.isEmpty else { continue }

            switch key {
            case "root":
                result.rootPath = val
            case "program", "ts-program", "txs-program:compile":
                result.program = val
            case "bibliography", "txs-program:bibliography":
                result.bibliographyTool = val
            case "encoding":
                result.encoding = val
            case "spellcheck":
                result.spellcheckLanguage = val
            default:
                break
            }
        }
        return result
    }

    public static func detectRootFile(
        activeText: String,
        activeFileURL: URL?,
        projectDirectory: URL?
    ) -> URL? {
        // 1. Check magic comment "%! TEX root = ..." in first 25 lines
        let headerLines = activeText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(25)
        for rawLine in headerLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("%") else { continue }
            let lower = trimmed.lowercased()
            if let range = lower.range(of: "tex root") {
                let after = trimmed[range.upperBound...]
                if let eqIdx = after.firstIndex(of: "=") {
                    let relPath = after[after.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !relPath.isEmpty, let base = activeFileURL?.deletingLastPathComponent() ?? projectDirectory {
                        let candidate = base.appendingPathComponent(relPath).standardizedFileURL
                        if FileManager.default.fileExists(atPath: candidate.path) {
                            return candidate
                        }
                    }
                }
            }
        }

        // 2. If active file has \documentclass, it is itself a root
        if activeText.contains("\\documentclass") {
            return activeFileURL?.standardizedFileURL
        }

        // 3. Look in same directory or projectDirectory for a root .tex file that references this file
        guard let activeURL = activeFileURL else { return nil }
        let searchDirs = [activeURL.deletingLastPathComponent(), projectDirectory].compactMap { $0 }
        let activeStem = activeURL.deletingPathExtension().lastPathComponent

        var fallbackMain: URL?
        for dir in searchDirs {
            guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for item in items where item.pathExtension.lowercased() == "tex" && item.standardizedFileURL != activeURL.standardizedFileURL {
                guard let content = try? String(contentsOf: item, encoding: .utf8),
                      content.contains("\\documentclass") else { continue }
                if content.contains("{\(activeStem)}") || content.contains("/\(activeStem)}") || content.contains("{\(activeURL.lastPathComponent)}") {
                    return item.standardizedFileURL
                }
                let lowerName = item.lastPathComponent.lowercased()
                if lowerName == "main.tex" || lowerName == "paper.tex" || fallbackMain == nil {
                    fallbackMain = item.standardizedFileURL
                }
            }
        }
        return fallbackMain ?? activeURL.standardizedFileURL
    }

    public static func parseBibTeX(_ text: String, fileURL: URL? = nil) -> [BibEntry] {
        var entries: [BibEntry] = []
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)

        var currentType: String?
        var currentKey: String?
        var currentLine = 1
        var title = ""
        var author = ""
        var year = ""
        var rawLines: [String] = []
        var braceDepth = 0
        var openDelim: Character = "{"
        var closeDelim: Character = "}"

        func flush() {
            if let type = currentType, let key = currentKey, !key.isEmpty {
                let formattedRaw: String
                if rawLines.count > 22 {
                    formattedRaw = (rawLines.prefix(20) + ["  ...", String(closeDelim)]).joined(separator: "\n")
                } else {
                    formattedRaw = rawLines.joined(separator: "\n")
                }
                entries.append(BibEntry(
                    key: key,
                    entryType: type,
                    title: cleanBibValue(title),
                    author: cleanBibValue(author),
                    year: cleanBibValue(year),
                    rawEntry: formattedRaw,
                    fileURL: fileURL,
                    line: currentLine
                ))
            }
            currentType = nil
            currentKey = nil
            title = ""
            author = ""
            year = ""
            rawLines = []
            braceDepth = 0
            openDelim = "{"
            closeDelim = "}"
        }

        for (idx, raw) in lines.enumerated() {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%") { continue }

            if line.hasPrefix("@") {
                flush()
                // Parse @type{key, or @type(key,
                if let braceIdx = line.firstIndex(where: { $0 == "{" || $0 == "(" }) {
                    let type = String(line[line.index(after: line.startIndex)..<braceIdx])
                        .trimmingCharacters(in: .whitespaces)
                        .lowercased()
                    if type == "comment" || type == "preamble" || type == "string" {
                        continue
                    }
                    openDelim = line[braceIdx]
                    closeDelim = (openDelim == "(") ? ")" : "}"
                    let rest = line[line.index(after: braceIdx)...]
                    let keyPart = rest.split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
                    currentType = type
                    currentKey = keyPart.trimmingCharacters(in: .whitespacesAndNewlines)
                    currentLine = idx + 1
                    rawLines = [line]
                    braceDepth = line.filter { $0 == openDelim }.count - line.filter { $0 == closeDelim }.count
                    if braceDepth <= 0 { flush() }
                }
                continue
            }

            guard currentKey != nil else { continue }

            if line == String(closeDelim) || line == "})" {
                rawLines.append(String(closeDelim))
            } else {
                rawLines.append("  " + line)
            }

            if let eqIdx = line.firstIndex(of: "=") {
                let field = line[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let value = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
                switch field {
                case "title": title = value
                case "author": author = value
                case "year", "date": if year.isEmpty { year = value }
                default: break
                }
            }

            braceDepth += line.filter { $0 == openDelim }.count - line.filter { $0 == closeDelim }.count
            if braceDepth <= 0 {
                flush()
            }
        }
        flush()
        return entries
    }

    // MARK: - Helpers

    private static func cleanBibValue(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(",") { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if (s.hasPrefix("{") && s.hasSuffix("}")) || (s.hasPrefix("\"") && s.hasSuffix("\"")) {
            s = String(s.dropFirst().dropLast())
        }
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripComment(_ line: String) -> String {
        var prevBackslash = false
        for idx in line.indices {
            let ch = line[idx]
            if ch == "%" && !prevBackslash {
                return String(line[..<idx])
            }
            prevBackslash = (ch == "\\") && !prevBackslash
        }
        return line
    }

    private static func matchSection(in line: String) -> (title: String, level: Int)? {
        for (cmd, level) in sectionLevels {
            let needle = "\\\(cmd)"
            guard let startRange = line.range(of: needle) else { continue }
            var idx = startRange.upperBound
            if idx < line.endIndex && line[idx] == "*" {
                idx = line.index(after: idx)
            }
            // Verify command boundary (not \sectionfoo)
            if idx < line.endIndex && line[idx].isLetter { continue }
            // Skip optional [...]
            while idx < line.endIndex && line[idx] == " " { idx = line.index(after: idx) }
            if idx < line.endIndex && line[idx] == "[" {
                if let closeBracket = line[idx...].firstIndex(of: "]") {
                    idx = line.index(after: closeBracket)
                }
            }
            while idx < line.endIndex && line[idx] == " " { idx = line.index(after: idx) }
            if let title = extractBalancedBraces(in: line, from: idx) {
                return (title.trimmingCharacters(in: .whitespacesAndNewlines), level)
            }
        }
        return nil
    }

    private static func matchBeamerFrame(in line: String) -> String? {
        if let title = matchCommandArgs(command: "\\frametitle", in: line).first, !title.isEmpty {
            return title
        }
        if let range = line.range(of: "\\begin{frame}") {
            var idx = range.upperBound
            while idx < line.endIndex && line[idx] == " " { idx = line.index(after: idx) }
            if idx < line.endIndex && line[idx] == "[" {
                if let close = line[idx...].firstIndex(of: "]") {
                    idx = line.index(after: close)
                }
            }
            while idx < line.endIndex && line[idx] == " " { idx = line.index(after: idx) }
            if let title = extractBalancedBraces(in: line, from: idx), !title.isEmpty {
                return title
            }
        }
        return nil
    }

    private static func matchCommandArgs(command: String, in line: String) -> [String] {
        var results: [String] = []
        var searchStart = line.startIndex
        while let range = line.range(of: command, range: searchStart..<line.endIndex) {
            var idx = range.upperBound
            if idx < line.endIndex && line[idx].isLetter {
                searchStart = idx
                continue
            }
            if idx < line.endIndex && line[idx] == "*" {
                idx = line.index(after: idx)
            }
            // Skip optional [...]
            while idx < line.endIndex && (line[idx] == " " || line[idx] == "[") {
                if line[idx] == "[" {
                    if let close = line[idx...].firstIndex(of: "]") {
                        idx = line.index(after: close)
                    } else {
                        break
                    }
                } else {
                    idx = line.index(after: idx)
                }
            }
            if let arg = extractBalancedBraces(in: line, from: idx) {
                results.append(arg.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            searchStart = idx
        }
        return results
    }

    private static func extractBalancedBraces(in s: String, from start: String.Index) -> String? {
        guard start < s.endIndex && s[start] == "{" else { return nil }
        var depth = 0
        var idx = start
        let contentStart = s.index(after: start)
        while idx < s.endIndex {
            let ch = s[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return String(s[contentStart..<idx])
                }
            }
            idx = s.index(after: idx)
        }
        return nil
    }

    private static func resolveRelative(_ raw: String, defaultExt: String, baseDir: URL?) -> URL? {
        guard let baseDir = baseDir else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        var candidate = baseDir.appendingPathComponent(cleaned).standardizedFileURL
        if FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        if candidate.pathExtension.isEmpty {
            candidate = candidate.appendingPathExtension(defaultExt)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private static func computeTextStats(_ text: String) -> (words: Int, lines: Int) {
        if text.isEmpty { return (0, 1) }
        var lines = 1
        var words = 0
        var inWord = false
        var inComment = false
        var inCommand = false
        var prevBackslash = false

        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                lines += 1
                inComment = false
                inWord = false
                inCommand = false
                prevBackslash = false
                continue
            }
            if inComment { continue }
            if scalar == "%" && !prevBackslash {
                inComment = true
                inWord = false
                continue
            }
            if scalar == "\\" {
                inCommand = true
                inWord = false
                prevBackslash = !prevBackslash
                continue
            }
            prevBackslash = false
            let isLetterOrDigit = CharacterSet.alphanumerics.contains(scalar)
            if inCommand {
                if !isLetterOrDigit { inCommand = false }
                continue
            }
            if isLetterOrDigit {
                if !inWord {
                    words += 1
                    inWord = true
                }
            } else {
                inWord = false
            }
        }
        return (words, lines)
    }
}
