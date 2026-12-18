import Foundation

public struct LatexDiagnostic: Identifiable, Hashable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case error = 0
        case warning = 1
        case badBox = 2

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var label: String {
            switch self {
            case .error: return "Error"
            case .warning: return "Warning"
            case .badBox: return "Bad Box"
            }
        }
    }

    public let id: String
    public let severity: Severity
    public let fileURL: URL?
    public let fileName: String
    public let line: Int?
    public let message: String

    public init(severity: Severity, fileURL: URL?, fileName: String, line: Int?, message: String) {
        self.id = "\(severity.rawValue):\(fileName):\(line ?? 0):\(message)"
        self.severity = severity
        self.fileURL = fileURL
        self.fileName = fileName
        self.line = line
        self.message = message
    }
}

/// Parses pdflatex/xelatex/lualatex/latexmk compiler logs into structured clickable diagnostics.
public struct LatexLogParser: Sendable {
    public static func parse(log: String, rootFileURL: URL?) -> [LatexDiagnostic] {
        let baseDir = rootFileURL?.deletingLastPathComponent()
        let defaultName = rootFileURL?.lastPathComponent ?? "main.tex"
        let lines = log.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)

        var diagnostics: [LatexDiagnostic] = []
        var seen: Set<String> = []

        func add(_ severity: LatexDiagnostic.Severity, file: String?, line: Int?, message: String) {
            let trimmedMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedMsg.isEmpty else { return }
            let resolvedURL = resolveFile(file, baseDir: baseDir) ?? rootFileURL
            let displayName = resolvedURL?.lastPathComponent ?? (file ?? defaultName)
            let diag = LatexDiagnostic(
                severity: severity,
                fileURL: resolvedURL,
                fileName: displayName,
                line: line,
                message: trimmedMsg
            )
            if !seen.contains(diag.id) {
                seen.insert(diag.id)
                diagnostics.append(diag)
            }
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]

            // 1. -file-line-error style: "./main.tex:42: Undefined control sequence."
            if let fle = parseFileLineError(line) {
                var fullMsg = fle.message
                // Check next line for extra context (like offending macro `\badcmd`)
                if i + 1 < lines.count {
                    let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                    if next.hasPrefix("l.\(fle.line)") {
                        let snippet = next.dropFirst("l.\(fle.line)".count).trimmingCharacters(in: .whitespaces)
                        if !snippet.isEmpty && !fullMsg.contains(snippet) {
                            fullMsg += " — \(snippet)"
                        }
                    }
                }
                add(.error, file: fle.file, line: fle.line, message: fullMsg)
                i += 1
                continue
            }

            // 2. Classic TeX "! Error message" followed later by "l.42 ..."
            if line.hasPrefix("! ") {
                let msg = String(line.dropFirst(2))
                var lineNum: Int?
                var detail = ""
                let lookEnd = min(lines.count, i + 8)
                for j in (i + 1)..<lookEnd {
                    let candidate = lines[j]
                    if candidate.hasPrefix("l.") {
                        let rest = candidate.dropFirst(2)
                        let digits = rest.prefix(while: \.isNumber)
                        if let parsed = Int(digits) {
                            lineNum = parsed
                            let tail = rest.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
                            if !tail.isEmpty { detail = " — \(tail)" }
                            break
                        }
                    }
                }
                add(.error, file: nil, line: lineNum, message: msg + detail)
                i += 1
                continue
            }

            // 3. LaTeX Warning / Package ... Warning / Class ... Warning
            if line.contains("LaTeX Warning:") || (line.hasPrefix("Package ") && line.contains("Warning:"))
                || (line.hasPrefix("Class ") && line.contains("Warning:")) {
                var combined = line.trimmingCharacters(in: .whitespaces)
                // Warnings sometimes wrap onto 1–2 continuation lines
                var j = i + 1
                while j < min(lines.count, i + 3) {
                    let next = lines[j]
                    if next.hasPrefix("(") && next.contains(")") && next.contains("   ") {
                        combined += " " + next.trimmingCharacters(in: .whitespaces)
                        j += 1
                    } else if next.hasPrefix("               ") {
                        combined += " " + next.trimmingCharacters(in: .whitespaces)
                        j += 1
                    } else {
                        break
                    }
                }
                let lineNum = extractInputLine(from: combined)
                add(.warning, file: nil, line: lineNum, message: combined)
                i = j
                continue
            }

            // 4. Overfull / Underfull hbox or vbox
            if line.hasPrefix("Overfull \\") || line.hasPrefix("Underfull \\") {
                let lineNum = extractBadBoxLine(from: line)
                add(.badBox, file: nil, line: lineNum, message: line)
                i += 1
                continue
            }

            // 5. BibTeX / Biber errors & warnings
            if line.hasPrefix("ERROR - ") {
                add(.error, file: nil, line: nil, message: String(line.dropFirst(8)))
                i += 1
                continue
            }
            if line.hasPrefix("WARN - ") || line.hasPrefix("Warning--") {
                add(.warning, file: nil, line: nil, message: line)
                i += 1
                continue
            }

            i += 1
        }

        diagnostics.sort {
            if $0.severity != $1.severity { return $0.severity < $1.severity }
            return ($0.line ?? Int.max) < ($1.line ?? Int.max)
        }
        return diagnostics
    }

    private static func parseFileLineError(_ line: String) -> (file: String, line: Int, message: String)? {
        // Match "<path>:<digits>: <message>" where path ends in .tex/.sty/.cls/.bib/.bbl
        guard let firstColon = line.firstIndex(of: ":") else { return nil }
        let filePart = String(line[..<firstColon]).trimmingCharacters(in: .whitespaces)
        guard !filePart.isEmpty,
              filePart.hasSuffix(".tex") || filePart.hasSuffix(".sty") || filePart.hasSuffix(".cls")
              || filePart.hasSuffix(".bib") || filePart.hasSuffix(".bbl") else {
            return nil
        }
        let afterFirst = line[line.index(after: firstColon)...]
        guard let secondColon = afterFirst.firstIndex(of: ":") else { return nil }
        let numStr = String(afterFirst[..<secondColon])
        guard let lineNum = Int(numStr), lineNum > 0 else { return nil }
        let msg = String(afterFirst[afterFirst.index(after: secondColon)...]).trimmingCharacters(in: .whitespaces)
        guard !msg.isEmpty else { return nil }
        return (filePart, lineNum, msg)
    }

    private static func extractInputLine(from text: String) -> Int? {
        guard let range = text.range(of: "on input line ") else { return nil }
        let digits = text[range.upperBound...].prefix(while: \.isNumber)
        return Int(digits)
    }

    private static func extractBadBoxLine(from text: String) -> Int? {
        if let range = text.range(of: "at lines ") {
            let digits = text[range.upperBound...].prefix(while: \.isNumber)
            return Int(digits)
        }
        if let range = text.range(of: "at line ") {
            let digits = text[range.upperBound...].prefix(while: \.isNumber)
            return Int(digits)
        }
        return nil
    }

    private static func resolveFile(_ raw: String?, baseDir: URL?) -> URL? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        let clean = raw.replacingOccurrences(of: "/./", with: "/")
        if clean.hasPrefix("/") {
            return URL(fileURLWithPath: clean).standardizedFileURL
        }
        if let baseDir = baseDir {
            return baseDir.appendingPathComponent(clean).standardizedFileURL
        }
        return nil
    }
}
