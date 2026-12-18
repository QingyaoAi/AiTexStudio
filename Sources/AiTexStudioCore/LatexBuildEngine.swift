import Foundation

public enum LatexEngine: String, CaseIterable, Identifiable, Sendable {
    case latexmkPdf = "latexmk (pdfLaTeX)"
    case latexmkXe = "latexmk (XeLaTeX)"
    case latexmkLua = "latexmk (LuaLaTeX)"
    case pdflatex = "pdfLaTeX"
    case xelatex = "XeLaTeX"
    case lualatex = "LuaLaTeX"

    public var id: String { rawValue }

    public var executableName: String {
        switch self {
        case .latexmkPdf, .latexmkXe, .latexmkLua: return "latexmk"
        case .pdflatex: return "pdflatex"
        case .xelatex: return "xelatex"
        case .lualatex: return "lualatex"
        }
    }

    public func arguments(for texFileName: String, options: LatexBuildOptions = .init()) -> [String] {
        var args: [String]
        switch self {
        case .latexmkPdf:
            args = ["-pdf", "-synctex=1", "-interaction=nonstopmode", "-file-line-error"]
        case .latexmkXe:
            args = ["-xelatex", "-synctex=1", "-interaction=nonstopmode", "-file-line-error"]
        case .latexmkLua:
            args = ["-lualatex", "-synctex=1", "-interaction=nonstopmode", "-file-line-error"]
        case .pdflatex, .xelatex, .lualatex:
            args = ["-synctex=1", "-interaction=nonstopmode", "-file-line-error"]
        }
        if options.shellEscape {
            args.append("-shell-escape")
        }
        let parsedExtra = LatexBuildOptions.parseFlags(options.extraFlags)
        args.append(contentsOf: parsedExtra)
        args.append(texFileName)
        return args
    }
}

public struct LatexBuildOptions: Equatable, Sendable {
    public var shellEscape: Bool
    public var extraFlags: String

    public init(shellEscape: Bool = false, extraFlags: String = "") {
        self.shellEscape = shellEscape
        self.extraFlags = extraFlags
    }

    /// Splits a shell-style flag string respecting simple single/double quotes.
    public static func parseFlags(_ raw: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?
        for ch in raw {
            if let q = quote {
                if ch == q { quote = nil }
                else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

public enum BuildChain: String, CaseIterable, Identifiable, Sendable {
    case defaultEngine = "Single Engine (Default)"
    case pdfBibPdf = "pdfLaTeX → BibTeX → 2×pdfLaTeX"
    case xeBiberXe = "XeLaTeX → Biber → 2×XeLaTeX"
    case luaBiberLua = "LuaLaTeX → Biber → 2×LuaLaTeX"

    public var id: String { rawValue }
}

public struct TeXToolStatus: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let path: String?
    public var isInstalled: Bool { path != nil }
}

public struct TeXInstallationReport: Sendable {
    public let texBinDirectory: String?
    public let pdfLatexVersion: String?
    public let tools: [TeXToolStatus]

    public var formattedSummary: String {
        var lines: [String] = []
        lines.append("TeX Bin Directory: \(texBinDirectory ?? "Not detected")")
        if let ver = pdfLatexVersion { lines.append("Engine Version: \(ver)") }
        lines.append("")
        for t in tools {
            let icon = t.isInstalled ? "✓" : "✗"
            lines.append("  \(icon) \(t.name.padding(toLength: 16, withPad: " ", startingAt: 0)) \(t.path ?? "not installed")")
        }
        return lines.joined(separator: "\n")
    }
}

/// Standalone TeX ecosystem tools (BibTeX, Biber, MakeIndex, MakeGlossaries, ChkTeX).
public enum AuxiliaryTool: String, CaseIterable, Identifiable, Sendable {
    case bibtex = "BibTeX"
    case biber = "Biber"
    case makeindex = "MakeIndex"
    case makeglossaries = "MakeGlossaries"
    case chktex = "ChkTeX"

    public var id: String { rawValue }

    public var executableName: String {
        switch self {
        case .bibtex: return "bibtex"
        case .biber: return "biber"
        case .makeindex: return "makeindex"
        case .makeglossaries: return "makeglossaries"
        case .chktex: return "chktex"
        }
    }

    public func arguments(for texFileURL: URL) -> [String] {
        let stem = texFileURL.deletingPathExtension().lastPathComponent
        switch self {
        case .bibtex, .biber, .makeindex, .makeglossaries:
            return [stem]
        case .chktex:
            return ["-n1", "-n8", "-q", "-f%f:%l:%c:%k:%n:%m\n", texFileURL.lastPathComponent]
        }
    }
}

public struct LatexBuildResult: Sendable {
    public let succeeded: Bool
    public let exitCode: Int32
    public let pdfURL: URL?
    public let log: String
    public let diagnostics: [LatexDiagnostic]
    public let duration: TimeInterval
}

public struct TeXToolchain: Sendable {
    public static let defaultSearchPaths: [String] = [
        "/Library/TeX/texbin",
        "/usr/local/texlive/2026/bin/universal-darwin",
        "/usr/local/texlive/2025/bin/universal-darwin",
        "/usr/local/texlive/2024/bin/universal-darwin",
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin"
    ]

    public static func detectTexBinDirectory(customPath: String? = nil) -> String? {
        if let custom = customPath?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            let candidate = URL(fileURLWithPath: custom).appendingPathComponent("pdflatex").path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return custom
            }
        }
        for path in defaultSearchPaths {
            let candidate = URL(fileURLWithPath: path).appendingPathComponent("pdflatex").path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return path
            }
        }
        return nil
    }

    public static func resolveExecutable(_ name: String, customTexBin: String? = nil) -> String? {
        var dirs: [String] = []
        if let custom = customTexBin?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            dirs.append(custom)
        }
        dirs.append(contentsOf: defaultSearchPaths)
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            dirs.append(contentsOf: envPath.split(separator: ":").map(String.init))
        }
        for dir in dirs {
            let full = URL(fileURLWithPath: dir).appendingPathComponent(name).path
            if FileManager.default.isExecutableFile(atPath: full) {
                return full
            }
        }
        return nil
    }

    public static func checkInstallation(customTexBin: String? = nil) -> TeXInstallationReport {
        let names = [
            "pdflatex", "xelatex", "lualatex", "latexmk",
            "bibtex", "biber", "makeindex", "makeglossaries",
            "chktex", "texdoc", "latexdiff", "pandoc", "git"
        ]
        let tools = names.map { TeXToolStatus(name: $0, path: resolveExecutable($0, customTexBin: customTexBin)) }
        var version: String?
        if let pdfExec = resolveExecutable("pdflatex", customTexBin: customTexBin) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: pdfExec)
            p.arguments = ["--version"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            if (try? p.run()) != nil {
                p.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                version = String(decoding: data, as: UTF8.self)
                    .split(whereSeparator: \.isNewline)
                    .first
                    .map(String.init)
            }
        }
        return TeXInstallationReport(
            texBinDirectory: detectTexBinDirectory(customPath: customTexBin),
            pdfLatexVersion: version,
            tools: tools
        )
    }
}

/// Asynchronous, cancellable TeX compiler runner with live log streaming.
public final class LatexBuildEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var currentProcess: Process?

    public init() {}

    public func cancel() {
        let proc = lock.withLock { currentProcess }
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
    }

    public func compile(
        texFileURL: URL,
        engine: LatexEngine,
        customTexBin: String? = nil,
        options: LatexBuildOptions = .init(),
        onOutputChunk: (@Sendable (String) -> Void)? = nil
    ) async -> LatexBuildResult {
        let startTime = Date()
        let canonicalTex = texFileURL.standardizedFileURL
        let workDir = canonicalTex.deletingLastPathComponent()
        let fileName = canonicalTex.lastPathComponent
        let expectedPDF = canonicalTex.deletingPathExtension().appendingPathExtension("pdf")

        guard let execPath = TeXToolchain.resolveExecutable(engine.executableName, customTexBin: customTexBin) else {
            let msg = "Could not find '\(engine.executableName)'. Install MacTeX / BasicTeX or configure the TeX bin path in Settings."
            let diag = LatexDiagnostic(severity: .error, fileURL: canonicalTex, fileName: fileName, line: nil, message: msg)
            return LatexBuildResult(
                succeeded: false,
                exitCode: 127,
                pdfURL: FileManager.default.fileExists(atPath: expectedPDF.path) ? expectedPDF : nil,
                log: msg,
                diagnostics: [diag],
                duration: Date().timeIntervalSince(startTime)
            )
        }

        let args = engine.arguments(for: fileName, options: options)
        let (exitCode, fullLog) = await runProcess(
            executablePath: execPath,
            arguments: args,
            workingDirectory: workDir,
            customTexBin: customTexBin,
            onOutputChunk: onOutputChunk
        )

        let duration = Date().timeIntervalSince(startTime)
        let pdfExists = FileManager.default.fileExists(atPath: expectedPDF.path)
        let diagnostics = LatexLogParser.parse(log: fullLog, rootFileURL: canonicalTex)
        let succeeded = (exitCode == 0) && pdfExists

        return LatexBuildResult(
            succeeded: succeeded,
            exitCode: exitCode,
            pdfURL: pdfExists ? expectedPDF : nil,
            log: fullLog,
            diagnostics: diagnostics,
            duration: duration
        )
    }

    public func runTool(
        _ tool: AuxiliaryTool,
        texFileURL: URL,
        customTexBin: String? = nil,
        onOutputChunk: (@Sendable (String) -> Void)? = nil
    ) async -> LatexBuildResult {
        let startTime = Date()
        let canonicalTex = texFileURL.standardizedFileURL
        let workDir = canonicalTex.deletingLastPathComponent()
        let fileName = canonicalTex.lastPathComponent
        let existingPDF = canonicalTex.deletingPathExtension().appendingPathExtension("pdf")
        let pdfURL = FileManager.default.fileExists(atPath: existingPDF.path) ? existingPDF : nil

        guard let execPath = TeXToolchain.resolveExecutable(tool.executableName, customTexBin: customTexBin) else {
            let msg = "Could not find '\(tool.executableName)'. Ensure MacTeX / TeX Live is installed."
            let diag = LatexDiagnostic(severity: .error, fileURL: canonicalTex, fileName: fileName, line: nil, message: msg)
            return LatexBuildResult(
                succeeded: false,
                exitCode: 127,
                pdfURL: pdfURL,
                log: msg,
                diagnostics: [diag],
                duration: Date().timeIntervalSince(startTime)
            )
        }

        let args = tool.arguments(for: canonicalTex)
        let (exitCode, fullLog) = await runProcess(
            executablePath: execPath,
            arguments: args,
            workingDirectory: workDir,
            customTexBin: customTexBin,
            onOutputChunk: onOutputChunk
        )

        let duration = Date().timeIntervalSince(startTime)
        let diagnostics: [LatexDiagnostic]
        if tool == .chktex {
            diagnostics = Self.parseChkTeXOutput(fullLog, rootFileURL: canonicalTex)
        } else {
            diagnostics = LatexLogParser.parse(log: fullLog, rootFileURL: canonicalTex)
        }

        return LatexBuildResult(
            succeeded: exitCode == 0,
            exitCode: exitCode,
            pdfURL: pdfURL,
            log: fullLog,
            diagnostics: diagnostics,
            duration: duration
        )
    }

    /// Runs a multi-step TeX build chain (e.g. pdfLaTeX -> BibTeX -> pdfLaTeX -> pdfLaTeX).
    public func compileChain(
        _ chain: BuildChain,
        texFileURL: URL,
        fallbackEngine: LatexEngine,
        customTexBin: String? = nil,
        options: LatexBuildOptions = .init(),
        onOutputChunk: (@Sendable (String) -> Void)? = nil
    ) async -> LatexBuildResult {
        if chain == .defaultEngine {
            return await compile(
                texFileURL: texFileURL,
                engine: fallbackEngine,
                customTexBin: customTexBin,
                options: options,
                onOutputChunk: onOutputChunk
            )
        }

        let startTime = Date()
        let texEngine: LatexEngine
        let bibTool: AuxiliaryTool
        switch chain {
        case .pdfBibPdf: texEngine = .pdflatex; bibTool = .bibtex
        case .xeBiberXe: texEngine = .xelatex; bibTool = .biber
        case .luaBiberLua: texEngine = .lualatex; bibTool = .biber
        case .defaultEngine: texEngine = fallbackEngine; bibTool = .bibtex
        }

        var combinedLog = ""
        func appendHeader(_ title: String) {
            let h = "\n===== \(title) =====\n"
            combinedLog += h
            onOutputChunk?(h)
        }

        appendHeader("Pass 1/4: \(texEngine.rawValue)")
        let p1 = await compile(texFileURL: texFileURL, engine: texEngine, customTexBin: customTexBin, options: options, onOutputChunk: onOutputChunk)
        combinedLog += p1.log
        if !p1.succeeded {
            return LatexBuildResult(succeeded: false, exitCode: p1.exitCode, pdfURL: p1.pdfURL, log: combinedLog, diagnostics: p1.diagnostics, duration: Date().timeIntervalSince(startTime))
        }

        appendHeader("Pass 2/4: \(bibTool.rawValue)")
        let p2 = await runTool(bibTool, texFileURL: texFileURL, customTexBin: customTexBin, onOutputChunk: onOutputChunk)
        combinedLog += p2.log

        appendHeader("Pass 3/4: \(texEngine.rawValue)")
        let p3 = await compile(texFileURL: texFileURL, engine: texEngine, customTexBin: customTexBin, options: options, onOutputChunk: onOutputChunk)
        combinedLog += p3.log
        if !p3.succeeded {
            return LatexBuildResult(succeeded: false, exitCode: p3.exitCode, pdfURL: p3.pdfURL, log: combinedLog, diagnostics: p3.diagnostics, duration: Date().timeIntervalSince(startTime))
        }

        appendHeader("Pass 4/4: \(texEngine.rawValue)")
        let p4 = await compile(texFileURL: texFileURL, engine: texEngine, customTexBin: customTexBin, options: options, onOutputChunk: onOutputChunk)
        combinedLog += p4.log

        return LatexBuildResult(
            succeeded: p4.succeeded,
            exitCode: p4.exitCode,
            pdfURL: p4.pdfURL,
            log: combinedLog,
            diagnostics: p4.diagnostics,
            duration: Date().timeIntervalSince(startTime)
        )
    }

    /// Executes a user shell command (substituting `%f` file name, `%m` stem, `%d` directory) or embedded terminal command.
    public func runShellCommand(
        _ command: String,
        workingDirectory: URL,
        texFileURL: URL? = nil,
        customTexBin: String? = nil,
        onOutputChunk: (@Sendable (String) -> Void)? = nil
    ) async -> (exitCode: Int32, output: String) {
        var expanded = command
        if let tex = texFileURL {
            expanded = expanded
                .replacingOccurrences(of: "%f", with: tex.lastPathComponent)
                .replacingOccurrences(of: "%m", with: tex.deletingPathExtension().lastPathComponent)
                .replacingOccurrences(of: "%d", with: tex.deletingLastPathComponent().path)
        } else {
            expanded = expanded.replacingOccurrences(of: "%d", with: workingDirectory.path)
        }
        return await runProcess(
            executablePath: "/bin/zsh",
            arguments: ["-c", expanded],
            workingDirectory: workingDirectory,
            customTexBin: customTexBin,
            onOutputChunk: onOutputChunk
        )
    }

    /// Compiles a selected LaTeX equation, formula, or TikZ snippet into a tight standalone 1-page PDF for Inline Preview.
    public static func compileInlinePreview(
        snippet: String,
        documentText: String,
        baseDirectory: URL? = nil,
        customTexBin: String? = nil
    ) async -> Result<URL, Error> {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "AiTexStudio.Preview", code: 1, userInfo: [NSLocalizedDescriptionKey: "Select a LaTeX equation or snippet to preview."]))
        }
        guard let pdfLatexPath = TeXToolchain.resolveExecutable("pdflatex", customTexBin: customTexBin) else {
            return .failure(NSError(domain: "AiTexStudio.Preview", code: 2, userInfo: [NSLocalizedDescriptionKey: "pdflatex not found."]))
        }

        // Extract safe preamble lines (\usepackage, \newcommand, \renewcommand, \DeclareMathOperator, \usetikzlibrary, \definecolor)
        var preambleLines: [String] = []
        let preambleAllowed = ["\\usepackage", "\\newcommand", "\\renewcommand", "\\providecommand", "\\DeclareMathOperator", "\\usetikzlibrary", "\\definecolor"]
        let docLines = documentText.split(whereSeparator: \.isNewline).map(String.init)
        for line in docLines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.contains("\\begin{document}") { break }
            if t.hasPrefix("%") || t.contains("geometry") || t.contains("hyperref") || t.contains("fontspec") || t.contains("xeCJK") { continue }
            if preambleAllowed.contains(where: { t.hasPrefix($0) }) {
                preambleLines.append(t)
            }
        }
        if !preambleLines.contains(where: { $0.contains("amsmath") }) {
            preambleLines.insert("\\usepackage{amsmath,amssymb}", at: 0)
        }
        if trimmed.contains("tikzpicture") && !preambleLines.contains(where: { $0.contains("tikz") }) {
            preambleLines.append("\\usepackage{tikz}")
        }

        // Auto-wrap bare math expression if user selected e.g. `e^{i\pi} + 1 = 0` without `$` or `\begin{...}`
        let body: String
        let hasEnvOrMath = trimmed.hasPrefix("$") || trimmed.hasPrefix("\\[") || trimmed.hasPrefix("\\(") || trimmed.hasPrefix("\\begin{")
        let looksLikeMath = trimmed.contains("\\frac") || trimmed.contains("\\sum") || trimmed.contains("\\int") || trimmed.contains("^") || trimmed.contains("_") || trimmed.contains("\\alpha") || trimmed.contains("\\mathcal") || trimmed.contains("\\mathbb")
        if !hasEnvOrMath && looksLikeMath {
            body = "\\[ \(trimmed) \\]"
        } else {
            body = trimmed
        }

        let standaloneSrc = """
        \\documentclass[preview,border=8pt]{standalone}
        \(preambleLines.joined(separator: "\n"))
        \\begin{document}
        \(body)
        \\end{document}
        """

        let previewDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-InlinePreview", isDirectory: true)
        try? FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
        let texURL = previewDir.appendingPathComponent("preview.tex")
        let pdfURL = previewDir.appendingPathComponent("preview.pdf")
        try? FileManager.default.removeItem(at: pdfURL)

        do {
            try standaloneSrc.write(to: texURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(error)
        }

        let runner = LatexBuildEngine()
        let (code, log) = await runner.runProcess(
            executablePath: pdfLatexPath,
            arguments: ["-interaction=nonstopmode", "-halt-on-error", "preview.tex"],
            workingDirectory: previewDir,
            customTexBin: customTexBin,
            onOutputChunk: nil
        )
        if code == 0 && FileManager.default.fileExists(atPath: pdfURL.path) {
            return .success(pdfURL)
        }
        let errLine = log.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("!") }).map(String.init) ?? "Preview compilation failed."
        return .failure(NSError(domain: "AiTexStudio.Preview", code: Int(code), userInfo: [NSLocalizedDescriptionKey: errLine]))
    }

    /// Launches `texdoc` to open official documentation for a LaTeX package.
    public static func runTexdoc(package: String, customTexBin: String? = nil) async -> (Bool, String) {
        let pkg = package.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else { return (false, "Package name is empty.") }
        guard let exec = TeXToolchain.resolveExecutable("texdoc", customTexBin: customTexBin) else {
            return (false, "texdoc not found in TeX Live.")
        }
        let runner = LatexBuildEngine()
        let (code, out) = await runner.runProcess(
            executablePath: exec,
            arguments: [pkg],
            workingDirectory: FileManager.default.temporaryDirectory,
            customTexBin: customTexBin,
            onOutputChunk: nil
        )
        return (code == 0, out.isEmpty ? "Opened documentation for '\(pkg)'." : out)
    }

    /// Runs `latexdiff old.tex new.tex > diff.tex` for track-changes LaTeX PDFs.
    public static func runLatexDiff(oldURL: URL, newURL: URL, outputURL: URL, customTexBin: String? = nil) async -> Result<URL, Error> {
        guard let exec = TeXToolchain.resolveExecutable("latexdiff", customTexBin: customTexBin) else {
            return .failure(NSError(domain: "AiTexStudio.LatexDiff", code: 127, userInfo: [NSLocalizedDescriptionKey: "latexdiff not found in TeX Live."]))
        }
        let runner = LatexBuildEngine()
        let (code, out) = await runner.runProcess(
            executablePath: exec,
            arguments: [oldURL.path, newURL.path],
            workingDirectory: newURL.deletingLastPathComponent(),
            customTexBin: customTexBin,
            onOutputChunk: nil
        )
        guard code == 0 && !out.isEmpty else {
            return .failure(NSError(domain: "AiTexStudio.LatexDiff", code: Int(code), userInfo: [NSLocalizedDescriptionKey: out.isEmpty ? "latexdiff failed (code \(code))" : out]))
        }
        do {
            try out.write(to: outputURL, atomically: true, encoding: .utf8)
            return .success(outputURL)
        } catch {
            return .failure(error)
        }
    }

    /// Exports `.tex` to `.docx` or `.html` via `pandoc` if installed.
    public static func runPandocExport(texURL: URL, outputURL: URL, customTexBin: String? = nil) async -> Result<URL, Error> {
        guard let exec = TeXToolchain.resolveExecutable("pandoc", customTexBin: customTexBin) else {
            return .failure(NSError(domain: "AiTexStudio.Export", code: 127, userInfo: [NSLocalizedDescriptionKey: "pandoc not found. Install pandoc (e.g. brew install pandoc) or use Built-in HTML/Plaintext Export."]))
        }
        let runner = LatexBuildEngine()
        let (code, out) = await runner.runProcess(
            executablePath: exec,
            arguments: [texURL.path, "-o", outputURL.path],
            workingDirectory: texURL.deletingLastPathComponent(),
            customTexBin: customTexBin,
            onOutputChunk: nil
        )
        if code == 0 && FileManager.default.fileExists(atPath: outputURL.path) {
            return .success(outputURL)
        }
        return .failure(NSError(domain: "AiTexStudio.Export", code: Int(code), userInfo: [NSLocalizedDescriptionKey: out.isEmpty ? "pandoc exited with code \(code)" : out]))
    }

    private func runProcess(
        executablePath: String,
        arguments: [String],
        workingDirectory: URL,
        customTexBin: String?,
        onOutputChunk: (@Sendable (String) -> Void)?
    ) async -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        var env = ProcessInfo.processInfo.environment
        var pathParts = TeXToolchain.defaultSearchPaths
        if let custom = customTexBin?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            pathParts.insert(custom, at: 0)
        }
        if let existingPath = env["PATH"], !existingPath.isEmpty {
            pathParts.append(existingPath)
        }
        env["PATH"] = pathParts.joined(separator: ":")
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        final class LogAccumulator: @unchecked Sendable {
            private let q = NSLock()
            private var chunks: [String] = []
            func append(_ s: String) {
                q.lock()
                chunks.append(s)
                q.unlock()
            }
            func combined() -> String {
                q.lock()
                defer { q.unlock() }
                return chunks.joined()
            }
        }

        let accumulator = LogAccumulator()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            accumulator.append(text)
            onOutputChunk?(text)
        }

        lock.withLock { currentProcess = process }

        let exitCode: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
                if !remaining.isEmpty {
                    let tail = String(decoding: remaining, as: UTF8.self)
                    accumulator.append(tail)
                    onOutputChunk?(tail)
                }
                continuation.resume(returning: proc.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                accumulator.append("Failed to launch \(executablePath): \(error.localizedDescription)\n")
                continuation.resume(returning: -1)
            }
        }

        lock.withLock {
            if currentProcess === process {
                currentProcess = nil
            }
        }

        return (exitCode, accumulator.combined())
    }

    private static func parseChkTeXOutput(_ output: String, rootFileURL: URL) -> [LatexDiagnostic] {
        let baseDir = rootFileURL.deletingLastPathComponent()
        var diags: [LatexDiagnostic] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            // Format: file:line:col:kind:num:message
            let parts = rawLine.split(separator: ":", maxSplits: 5, omittingEmptySubsequences: false)
            guard parts.count == 6 else { continue }
            let file = String(parts[0])
            let line = Int(parts[1])
            let kind = String(parts[3]).lowercased()
            let num = String(parts[4])
            let msg = String(parts[5]).trimmingCharacters(in: .whitespaces)
            let url = file.hasPrefix("/") ? URL(fileURLWithPath: file) : baseDir.appendingPathComponent(file).standardizedFileURL
            let sev: LatexDiagnostic.Severity = kind.contains("error") ? .error : .warning
            diags.append(LatexDiagnostic(severity: sev, fileURL: url, fileName: url.lastPathComponent, line: line, message: "ChkTeX #\(num): \(msg)"))
        }
        return diags
    }

    public static func cleanAuxiliaryFiles(for texFileURL: URL) -> Int {
        let dir = texFileURL.deletingLastPathComponent()
        let stem = texFileURL.deletingPathExtension().lastPathComponent
        let auxExts = [
            "aux", "log", "out", "toc", "lof", "lot", "bbl", "blg", "bcf",
            "run.xml", "fls", "fdb_latexmk", "nav", "snm", "vrb", "synctex.gz",
            "synctex", "idx", "ilg", "ind", "xdv"
        ]
        var removed = 0
        for ext in auxExts {
            let target = dir.appendingPathComponent("\(stem).\(ext)")
            if FileManager.default.fileExists(atPath: target.path) {
                if (try? FileManager.default.removeItem(at: target)) != nil {
                    removed += 1
                }
            }
        }
        return removed
    }
}
