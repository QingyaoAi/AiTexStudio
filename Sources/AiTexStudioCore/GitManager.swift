import Foundation

public struct GitFileChange: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(indexStatus)\(workTreeStatus):\(path)" }
    public let path: String
    public let indexStatus: Character
    public let workTreeStatus: Character

    public var isUntracked: Bool { indexStatus == "?" && workTreeStatus == "?" }
    public var isStaged: Bool { indexStatus != " " && indexStatus != "?" }
    public var hasUnstagedChanges: Bool { workTreeStatus != " " }

    public var statusBadge: String {
        if isUntracked { return "U" }
        if isStaged && hasUnstagedChanges { return "\(indexStatus)\(workTreeStatus)" }
        if isStaged { return String(indexStatus) }
        return String(workTreeStatus)
    }

    public init(path: String, indexStatus: Character, workTreeStatus: Character) {
        self.path = path
        self.indexStatus = indexStatus
        self.workTreeStatus = workTreeStatus
    }
}

public struct GitCommitEntry: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { hash }
    public let hash: String
    public let shortHash: String
    public let author: String
    public let relativeDate: String
    public let subject: String

    public init(hash: String, shortHash: String, author: String, relativeDate: String, subject: String) {
        self.hash = hash
        self.shortHash = shortHash
        self.author = author
        self.relativeDate = relativeDate
        self.subject = subject
    }
}

public struct GitRepoState: Equatable, Sendable {
    public let isGitRepo: Bool
    public let repoRoot: URL?
    public let branch: String
    public let changes: [GitFileChange]
    public let recentCommits: [GitCommitEntry]

    public static let notARepo = GitRepoState(isGitRepo: false, repoRoot: nil, branch: "", changes: [], recentCommits: [])
}

/// Async native wrapper around `/usr/bin/git` for repository status, staging, commits, push/pull, and diffs.
public enum GitManager {
    private static func gitPath() -> String {
        for p in ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"] {
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return "/usr/bin/git"
    }

    public static func runGit(_ arguments: [String], in directory: URL) async -> (exitCode: Int32, output: String) {
        let exec = gitPath()
        guard FileManager.default.isExecutableFile(atPath: exec) else {
            return (127, "git executable not found.")
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exec)
                p.arguments = arguments
                p.currentDirectoryURL = directory
                p.standardInput = FileHandle.nullDevice
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do {
                    try p.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    continuation.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
                } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                }
            }
        }
    }

    public static func inspect(directory: URL) async -> GitRepoState {
        let top = await runGit(["rev-parse", "--show-toplevel"], in: directory)
        guard top.exitCode == 0 else { return .notARepo }
        let rootPath = top.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rootPath.isEmpty else { return .notARepo }
        let repoRoot = URL(fileURLWithPath: rootPath).standardizedFileURL

        let branchRes = await runGit(["rev-parse", "--abbrev-ref", "HEAD"], in: repoRoot)
        let branch = branchRes.exitCode == 0
            ? branchRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
            : "HEAD"

        let statusRes = await runGit(["status", "--porcelain=v1"], in: repoRoot)
        var changes: [GitFileChange] = []
        if statusRes.exitCode == 0 {
            for raw in statusRes.output.split(whereSeparator: \.isNewline) {
                let line = String(raw)
                guard line.count >= 4 else { continue }
                let chars = Array(line)
                let idxCh = chars[0]
                let wtCh = chars[1]
                var pathPart = String(chars[3...]).trimmingCharacters(in: .whitespaces)
                if let arrow = pathPart.range(of: " -> ") {
                    pathPart = String(pathPart[arrow.upperBound...])
                }
                if pathPart.hasPrefix("\"") && pathPart.hasSuffix("\"") {
                    pathPart = String(pathPart.dropFirst().dropLast())
                }
                changes.append(GitFileChange(path: pathPart, indexStatus: idxCh, workTreeStatus: wtCh))
            }
        }

        let logRes = await runGit(["log", "-n", "15", "--pretty=format:%H\t%h\t%an\t%ar\t%s"], in: repoRoot)
        var commits: [GitCommitEntry] = []
        if logRes.exitCode == 0 {
            for raw in logRes.output.split(whereSeparator: \.isNewline) {
                let cols = raw.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
                if cols.count == 5 {
                    commits.append(GitCommitEntry(
                        hash: cols[0],
                        shortHash: cols[1],
                        author: cols[2],
                        relativeDate: cols[3],
                        subject: cols[4]
                    ))
                }
            }
        }

        return GitRepoState(isGitRepo: true, repoRoot: repoRoot, branch: branch, changes: changes, recentCommits: commits)
    }

    public static func stage(path: String, in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["add", "--", path], in: repoRoot)
        return (res.exitCode == 0, res.output)
    }

    public static func stageAll(in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["add", "-A"], in: repoRoot)
        return (res.exitCode == 0, res.output)
    }

    public static func unstage(path: String, in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["reset", "HEAD", "--", path], in: repoRoot)
        return (res.exitCode == 0, res.output)
    }

    public static func commit(message: String, in repoRoot: URL) async -> (Bool, String) {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return (false, "Commit message cannot be empty.") }
        let res = await runGit(["commit", "-m", msg], in: repoRoot)
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func pull(in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["pull"], in: repoRoot)
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func push(in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["push"], in: repoRoot)
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func discardChanges(path: String, in repoRoot: URL) async -> (Bool, String) {
        let res = await runGit(["checkout", "--", path], in: repoRoot)
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func diff(for path: String?, staged: Bool = false, in repoRoot: URL) async -> String {
        var args = ["diff"]
        if staged { args.append("--cached") }
        if let p = path, !p.isEmpty {
            args.append("--")
            args.append(p)
        }
        let res = await runGit(args, in: repoRoot)
        if !res.output.isEmpty { return res.output }
        // If untracked file, show its contents as all-added diff
        if let p = path, !staged {
            let full = repoRoot.appendingPathComponent(p)
            if let text = try? String(contentsOf: full, encoding: .utf8) {
                let added = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { "+\($0)" }.joined(separator: "\n")
                return "--- /dev/null\n+++ b/\(p)\n@@ -0,0 +1 @@\n\(added)"
            }
        }
        return "(No differences)"
    }

    public static func initRepo(in dir: URL) async -> (Bool, String) {
        let res = await runGit(["init"], in: dir)
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Pure Swift Line Diff Engine (for comparing any 2 files or revisions)

public struct DiffLine: Equatable, Sendable {
    public enum Kind: Sendable {
        case header
        case unchanged
        case added
        case removed
    }
    public let kind: Kind
    public let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

public enum TextDiffEngine {
    /// Computes clean line-level unified diff between two texts using Swift's standard CollectionDifference.
    public static func diff(old oldText: String, new newText: String, oldLabel: String = "Original", newLabel: String = "Modified") -> [DiffLine] {
        let oldLines = oldText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let newLines = newText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)

        var result: [DiffLine] = [
            DiffLine(kind: .header, text: "--- \(oldLabel)"),
            DiffLine(kind: .header, text: "+++ \(newLabel)")
        ]

        let changes = newLines.difference(from: oldLines)
        var removedOffsets: Set<Int> = []
        var insertedMap: [Int: [String]] = [:]
        for change in changes {
            switch change {
            case .remove(let offset, _, _):
                removedOffsets.insert(offset)
            case .insert(let offset, let elem, _):
                insertedMap[offset, default: []].append(elem)
            }
        }

        // Walk old & new indices in order to emit readable unified diff lines
        var oldIdx = 0
        var newIdx = 0
        while oldIdx < oldLines.count || newIdx < newLines.count {
            if oldIdx < oldLines.count && removedOffsets.contains(oldIdx) {
                result.append(DiffLine(kind: .removed, text: "-\(oldLines[oldIdx])"))
                oldIdx += 1
            } else if let ins = insertedMap[newIdx], !ins.isEmpty {
                for line in ins {
                    result.append(DiffLine(kind: .added, text: "+\(line)"))
                }
                newIdx += ins.count
            } else if oldIdx < oldLines.count && newIdx < newLines.count {
                result.append(DiffLine(kind: .unchanged, text: " \(oldLines[oldIdx])"))
                oldIdx += 1
                newIdx += 1
            } else if oldIdx < oldLines.count {
                result.append(DiffLine(kind: .removed, text: "-\(oldLines[oldIdx])"))
                oldIdx += 1
            } else {
                result.append(DiffLine(kind: .added, text: "+\(newLines[newIdx])"))
                newIdx += 1
            }
        }

        return result
    }
}
