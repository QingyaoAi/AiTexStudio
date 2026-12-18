import Foundation
import Observation

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    public var id: String { rawValue }
}

public extension Notification.Name {
    static let aiTexStudioDidChange = Notification.Name("com.qingyaoai.AiTexStudio.stateDidChange")
    static let aiTexStudioSettingsDidChange = Notification.Name("com.qingyaoai.AiTexStudio.settingsDidChange")
}

@Observable
@MainActor
public final class AppSettings {
    private let defaults: UserDefaults

    private func notify() {
        NotificationCenter.default.post(name: .aiTexStudioSettingsDidChange, object: self)
    }

    public var texEngine: LatexEngine {
        didSet { defaults.set(texEngine.rawValue, forKey: "texEngine"); notify() }
    }
    public var buildChain: BuildChain {
        didSet { defaults.set(buildChain.rawValue, forKey: "buildChain"); notify() }
    }
    public var customUserCommand: String {
        didSet { defaults.set(customUserCommand, forKey: "customUserCommand"); notify() }
    }
    public var customTexBinPath: String {
        didSet { defaults.set(customTexBinPath, forKey: "customTexBinPath"); notify() }
    }
    public var shellEscape: Bool {
        didSet { defaults.set(shellEscape, forKey: "shellEscape"); notify() }
    }
    public var extraTexFlags: String {
        didSet { defaults.set(extraTexFlags, forKey: "extraTexFlags"); notify() }
    }
    public var respectMagicComments: Bool {
        didSet { defaults.set(respectMagicComments, forKey: "respectMagicComments"); notify() }
    }
    public var autoCompileOnSave: Bool {
        didSet { defaults.set(autoCompileOnSave, forKey: "autoCompileOnSave"); notify() }
    }
    public var editorFontName: String {
        didSet { defaults.set(editorFontName, forKey: "editorFontName"); notify() }
    }
    public var editorFontSize: Double {
        didSet { defaults.set(editorFontSize, forKey: "editorFontSize"); notify() }
    }
    public var editorLineSpacing: Double {
        didSet { defaults.set(editorLineSpacing, forKey: "editorLineSpacing"); notify() }
    }
    public var sidebarFontName: String {
        didSet { defaults.set(sidebarFontName, forKey: "sidebarFontName"); notify() }
    }
    public var sidebarFontSize: Double {
        didSet { defaults.set(sidebarFontSize, forKey: "sidebarFontSize"); notify() }
    }
    public var tabTitleFontName: String {
        didSet { defaults.set(tabTitleFontName, forKey: "tabTitleFontName"); notify() }
    }
    public var tabTitleFontSize: Double {
        didSet { defaults.set(tabTitleFontSize, forKey: "tabTitleFontSize"); notify() }
    }
    public var wordWrap: Bool {
        didSet { defaults.set(wordWrap, forKey: "wordWrap"); notify() }
    }
    public var hardWrapColumn: Int {
        didSet { defaults.set(hardWrapColumn, forKey: "hardWrapColumn"); notify() }
    }
    public var showLineNumbers: Bool {
        didSet { defaults.set(showLineNumbers, forKey: "showLineNumbers"); notify() }
    }
    public var enableLiveLinter: Bool {
        didSet { defaults.set(enableLiveLinter, forKey: "enableLiveLinter"); notify() }
    }
    public var enableSpellCheck: Bool {
        didSet { defaults.set(enableSpellCheck, forKey: "enableSpellCheck"); notify() }
    }
    public var languageToolURL: String {
        didSet { defaults.set(languageToolURL, forKey: "languageToolURL"); notify() }
    }
    public var pdfDarkMode: Bool {
        didSet { defaults.set(pdfDarkMode, forKey: "pdfDarkMode"); notify() }
    }
    public var pdfGrayscaleMode: Bool {
        didSet { defaults.set(pdfGrayscaleMode, forKey: "pdfGrayscaleMode"); notify() }
    }
    public var pdfScrollFollowsCursor: Bool {
        didSet { defaults.set(pdfScrollFollowsCursor, forKey: "pdfScrollFollowsCursor"); notify() }
    }
    public var pdfCursorFollowsScroll: Bool {
        didSet { defaults.set(pdfCursorFollowsScroll, forKey: "pdfCursorFollowsScroll"); notify() }
    }
    public var restoreLastSession: Bool {
        didSet { defaults.set(restoreLastSession, forKey: "restoreLastSession"); notify() }
    }
    public var appearanceMode: AppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: "appearanceMode"); notify() }
    }
    public var aiProvider: AIProvider {
        didSet {
            defaults.set(aiProvider.rawValue, forKey: "aiProvider")
            aiBaseURL = defaults.string(forKey: "aiBaseURL_\(aiProvider.rawValue)") ?? aiProvider.defaultBaseURL
            aiModel = defaults.string(forKey: "aiModel_\(aiProvider.rawValue)") ?? aiProvider.defaultModel
            notify()
        }
    }
    public var aiBaseURL: String {
        didSet { defaults.set(aiBaseURL, forKey: "aiBaseURL_\(aiProvider.rawValue)"); notify() }
    }
    public var aiModel: String {
        didSet { defaults.set(aiModel, forKey: "aiModel_\(aiProvider.rawValue)"); notify() }
    }
    public var aiSystemPrompt: String {
        didSet { defaults.set(aiSystemPrompt, forKey: "aiSystemPrompt"); notify() }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let d = defaults
        let savedEngine = d.string(forKey: "texEngine").flatMap(LatexEngine.init(rawValue:)) ?? .latexmkPdf
        let savedChain = d.string(forKey: "buildChain").flatMap(BuildChain.init(rawValue:)) ?? .defaultEngine
        let savedAppearance = d.string(forKey: "appearanceMode").flatMap(AppearanceMode.init(rawValue:)) ?? .system
        let savedProvider = d.string(forKey: "aiProvider").flatMap(AIProvider.init(rawValue:)) ?? .openAI

        self.texEngine = savedEngine
        self.buildChain = savedChain
        self.customUserCommand = d.string(forKey: "customUserCommand") ?? ""
        self.customTexBinPath = d.string(forKey: "customTexBinPath") ?? ""
        self.shellEscape = d.object(forKey: "shellEscape") as? Bool ?? false
        self.extraTexFlags = d.string(forKey: "extraTexFlags") ?? ""
        self.respectMagicComments = d.object(forKey: "respectMagicComments") as? Bool ?? true
        self.autoCompileOnSave = d.object(forKey: "autoCompileOnSave") as? Bool ?? false
        self.editorFontName = d.string(forKey: "editorFontName") ?? AppFontResolver.sfMonoFontName
        let fSize = d.double(forKey: "editorFontSize")
        self.editorFontSize = (fSize >= AppFontResolver.minEditorFontSize && fSize <= AppFontResolver.maxEditorFontSize) ? fSize : AppFontResolver.defaultEditorFontSize
        let lSpace = d.double(forKey: "editorLineSpacing")
        self.editorLineSpacing = (lSpace >= 1.0 && lSpace <= 2.5) ? lSpace : 1.45
        self.sidebarFontName = d.string(forKey: "sidebarFontName") ?? AppFontResolver.systemFontName
        let sbSize = d.double(forKey: "sidebarFontSize")
        self.sidebarFontSize = (sbSize >= AppFontResolver.minUIFontSize && sbSize <= AppFontResolver.maxUIFontSize) ? sbSize : AppFontResolver.defaultSidebarFontSize
        self.tabTitleFontName = d.string(forKey: "tabTitleFontName") ?? AppFontResolver.systemFontName
        let tabSize = d.double(forKey: "tabTitleFontSize")
        self.tabTitleFontSize = (tabSize >= AppFontResolver.minUIFontSize && tabSize <= AppFontResolver.maxUIFontSize) ? tabSize : AppFontResolver.defaultTabTitleFontSize
        self.wordWrap = d.object(forKey: "wordWrap") as? Bool ?? true
        let wrapCol = d.integer(forKey: "hardWrapColumn")
        self.hardWrapColumn = wrapCol >= 40 ? wrapCol : 80
        self.showLineNumbers = d.object(forKey: "showLineNumbers") as? Bool ?? true
        self.enableLiveLinter = d.object(forKey: "enableLiveLinter") as? Bool ?? true
        self.enableSpellCheck = d.object(forKey: "enableSpellCheck") as? Bool ?? false
        self.languageToolURL = d.string(forKey: "languageToolURL") ?? "http://localhost:8081/v2/check"
        self.pdfDarkMode = d.object(forKey: "pdfDarkMode") as? Bool ?? false
        self.pdfGrayscaleMode = d.object(forKey: "pdfGrayscaleMode") as? Bool ?? false
        self.pdfScrollFollowsCursor = d.object(forKey: "pdfScrollFollowsCursor") as? Bool ?? false
        self.pdfCursorFollowsScroll = d.object(forKey: "pdfCursorFollowsScroll") as? Bool ?? false
        self.restoreLastSession = d.object(forKey: "restoreLastSession") as? Bool ?? true
        self.appearanceMode = savedAppearance
        self.aiProvider = savedProvider
        self.aiBaseURL = d.string(forKey: "aiBaseURL_\(savedProvider.rawValue)") ?? savedProvider.defaultBaseURL
        self.aiModel = d.string(forKey: "aiModel_\(savedProvider.rawValue)") ?? savedProvider.defaultModel
        self.aiSystemPrompt = d.string(forKey: "aiSystemPrompt") ?? AIClient.defaultSystemPrompt
    }

    public func currentAPIKey() -> String {
        KeychainStore.load(for: aiProvider)
    }

    public func setAPIKey(_ key: String) {
        KeychainStore.save(apiKey: key, for: aiProvider)
    }

    public func exportProfileJSON() -> Data? {
        let dict: [String: Any] = [
            "texEngine": texEngine.rawValue,
            "buildChain": buildChain.rawValue,
            "customUserCommand": customUserCommand,
            "customTexBinPath": customTexBinPath,
            "shellEscape": shellEscape,
            "extraTexFlags": extraTexFlags,
            "respectMagicComments": respectMagicComments,
            "autoCompileOnSave": autoCompileOnSave,
            "editorFontName": editorFontName,
            "editorFontSize": editorFontSize,
            "editorLineSpacing": editorLineSpacing,
            "sidebarFontName": sidebarFontName,
            "sidebarFontSize": sidebarFontSize,
            "tabTitleFontName": tabTitleFontName,
            "tabTitleFontSize": tabTitleFontSize,
            "wordWrap": wordWrap,
            "hardWrapColumn": hardWrapColumn,
            "showLineNumbers": showLineNumbers,
            "enableLiveLinter": enableLiveLinter,
            "enableSpellCheck": enableSpellCheck,
            "languageToolURL": languageToolURL,
            "pdfDarkMode": pdfDarkMode,
            "pdfGrayscaleMode": pdfGrayscaleMode,
            "pdfScrollFollowsCursor": pdfScrollFollowsCursor,
            "pdfCursorFollowsScroll": pdfCursorFollowsScroll,
            "restoreLastSession": restoreLastSession,
            "appearanceMode": appearanceMode.rawValue,
            "aiProvider": aiProvider.rawValue,
            "aiBaseURL": aiBaseURL,
            "aiModel": aiModel
        ]
        return try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
    }

    @discardableResult
    public func importProfileJSON(_ data: Data) -> Bool {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        if let v = dict["texEngine"] as? String, let e = LatexEngine(rawValue: v) { texEngine = e }
        if let v = dict["buildChain"] as? String, let c = BuildChain(rawValue: v) { buildChain = c }
        if let v = dict["customUserCommand"] as? String { customUserCommand = v }
        if let v = dict["customTexBinPath"] as? String { customTexBinPath = v }
        if let v = dict["shellEscape"] as? Bool { shellEscape = v }
        if let v = dict["extraTexFlags"] as? String { extraTexFlags = v }
        if let v = dict["respectMagicComments"] as? Bool { respectMagicComments = v }
        if let v = dict["autoCompileOnSave"] as? Bool { autoCompileOnSave = v }
        if let v = dict["editorFontName"] as? String { editorFontName = v }
        if let v = dict["editorFontSize"] as? Double { editorFontSize = AppFontResolver.clampedEditorFontSize(v) }
        if let v = dict["editorLineSpacing"] as? Double { editorLineSpacing = v }
        if let v = dict["sidebarFontName"] as? String { sidebarFontName = v }
        if let v = dict["sidebarFontSize"] as? Double { sidebarFontSize = AppFontResolver.clampedUIFontSize(v) }
        if let v = dict["tabTitleFontName"] as? String { tabTitleFontName = v }
        if let v = dict["tabTitleFontSize"] as? Double { tabTitleFontSize = AppFontResolver.clampedUIFontSize(v) }
        if let v = dict["wordWrap"] as? Bool { wordWrap = v }
        if let v = dict["hardWrapColumn"] as? Int { hardWrapColumn = v }
        if let v = dict["showLineNumbers"] as? Bool { showLineNumbers = v }
        if let v = dict["enableLiveLinter"] as? Bool { enableLiveLinter = v }
        if let v = dict["enableSpellCheck"] as? Bool { enableSpellCheck = v }
        if let v = dict["languageToolURL"] as? String { languageToolURL = v }
        if let v = dict["pdfDarkMode"] as? Bool { pdfDarkMode = v }
        if let v = dict["pdfGrayscaleMode"] as? Bool { pdfGrayscaleMode = v }
        if let v = dict["pdfScrollFollowsCursor"] as? Bool { pdfScrollFollowsCursor = v }
        if let v = dict["pdfCursorFollowsScroll"] as? Bool { pdfCursorFollowsScroll = v }
        if let v = dict["restoreLastSession"] as? Bool { restoreLastSession = v }
        if let v = dict["appearanceMode"] as? String, let a = AppearanceMode(rawValue: v) { appearanceMode = a }
        if let v = dict["aiProvider"] as? String, let p = AIProvider(rawValue: v) { aiProvider = p }
        if let v = dict["aiBaseURL"] as? String { aiBaseURL = v }
        if let v = dict["aiModel"] as? String { aiModel = v }
        return true
    }

    public func restoreDefaults() {
        texEngine = .latexmkPdf
        buildChain = .defaultEngine
        customUserCommand = ""
        customTexBinPath = ""
        shellEscape = false
        extraTexFlags = ""
        respectMagicComments = true
        autoCompileOnSave = false
        editorFontName = AppFontResolver.sfMonoFontName
        editorFontSize = AppFontResolver.defaultEditorFontSize
        editorLineSpacing = 1.45
        sidebarFontName = AppFontResolver.systemFontName
        sidebarFontSize = AppFontResolver.defaultSidebarFontSize
        tabTitleFontName = AppFontResolver.systemFontName
        tabTitleFontSize = AppFontResolver.defaultTabTitleFontSize
        wordWrap = true
        hardWrapColumn = 80
        showLineNumbers = true
        enableLiveLinter = true
        enableSpellCheck = false
        languageToolURL = "http://localhost:8081/v2/check"
        pdfDarkMode = false
        pdfGrayscaleMode = false
        pdfScrollFollowsCursor = false
        pdfCursorFollowsScroll = false
        restoreLastSession = true
        appearanceMode = .system
    }
}

public struct LatexTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let content: String

    public init(id: String, name: String, subtitle: String, content: String) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.content = content
    }

    public static let builtInTemplates: [LatexTemplate] = [
        LatexTemplate(
            id: "academic-paper",
            name: "Academic Research Paper",
            subtitle: "Two-column / conference-ready article with math, figure & bibliography",
            content: #"""
            \documentclass[11pt]{article}
            \usepackage[margin=1in]{geometry}
            \usepackage{amsmath,amssymb,amsthm}
            \usepackage{graphicx}
            \usepackage{booktabs}
            \usepackage{hyperref}

            \title{Title of Your Research Paper}
            \author{Author Name \\ Affiliation \\ \texttt{email@institution.edu}}
            \date{\today}

            \begin{document}
            \maketitle

            \begin{abstract}
            A concise summary of the research problem, methodology, and main findings.
            \end{abstract}

            \section{Introduction}
            \label{sec:intro}
            Introduce the motivation and contributions of this work. For example, Euler's identity states that
            \begin{equation}
                e^{i\pi} + 1 = 0.
                \label{eq:euler}
            \end{equation}

            \section{Methodology}
            \label{sec:method}
            As shown in Equation~\eqref{eq:euler} in Section~\ref{sec:intro}, our approach builds on classic foundations.

            \begin{table}[htbp]
                \centering
                \caption{Sample experimental comparison.}
                \label{tab:results}
                \begin{tabular}{lcc}
                    \toprule
                    Method & Accuracy (\%) & Latency (ms) \\
                    \midrule
                    Baseline & 84.2 & 12.5 \\
                    Ours & \textbf{91.7} & \textbf{4.3} \\
                    \bottomrule
                \end{tabular}
            \end{table}

            \section{Conclusion}
            \label{sec:conclusion}
            Summarize key takeaways and future directions.

            \end{document}
            """#
        ),
        LatexTemplate(
            id: "beamer-slides",
            name: "Beamer Presentation",
            subtitle: "Clean modern academic slide deck",
            content: #"""
            \documentclass[aspectratio=169]{beamer}
            \usetheme{Madrid}
            \usecolortheme{default}
            \usepackage{amsmath,amssymb}
            \usepackage{booktabs}

            \title{Research Presentation Title}
            \author{Presenter Name}
            \institute{Department / University}
            \date{\today}

            \begin{document}

            \begin{frame}
                \titlepage
            \end{frame}

            \begin{frame}{Outline}
                \tableofcontents
            \end{frame}

            \section{Motivation}
            \begin{frame}{Key Motivation}
                \begin{itemize}
                    \item First core point with clear takeaway
                    \item Second point with inline math: $\mathcal{L}(\theta) = \sum_{i=1}^{N} \ell(f_\theta(x_i), y_i)$
                    \item Third point summarizing impact
                \end{itemize}
            \end{frame}

            \section{Conclusion}
            \begin{frame}{Takeaways}
                Thank you! Questions?
            \end{frame}

            \end{document}
            """#
        ),
        LatexTemplate(
            id: "minimal-article",
            name: "Minimal Article",
            subtitle: "Clean lightweight LaTeX article",
            content: #"""
            \documentclass{article}
            \usepackage{amsmath}
            \begin{document}
            \section{Hello AiTexStudio}
            Write your LaTeX here. Press $\mathbf{\Cmd+B}$ (or click Compile) to build and preview.
            \end{document}
            """#
        )
    ]

    public static func loadAllTemplates() -> [LatexTemplate] {
        var list = builtInTemplates
        let searchDirs = [
            UserMacroStore.userTemplatesDir,
            Bundle.main.resourceURL?.appendingPathComponent("templates"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("templates")
        ].compactMap { $0 }

        var seenNames = Set(list.map(\.name))
        for dir in searchDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                where file.pathExtension.lowercased() == "tex" && file.lastPathComponent.hasPrefix("template_") {
                let rawName = file.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "template_", with: "")
                    .replacingOccurrences(of: "_", with: " ")
                guard !seenNames.contains(rawName),
                      let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                seenNames.insert(rawName)
                list.append(LatexTemplate(id: "bundled-\(rawName)", name: rawName, subtitle: "Bundled LaTeX template", content: text))
            }
        }
        return list
    }
}

public struct ProjectFileNode: Identifiable, Hashable, Sendable {
    public let id: URL
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public var children: [ProjectFileNode]?

    public static func scan(directory: URL, depth: Int = 0) -> [ProjectFileNode] {
        guard depth <= 4 else { return [] }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let ignoredExts: Set<String> = [
            "aux", "log", "fls", "fdb_latexmk", "synctex", "gz", "out", "toc",
            "bbl", "blg", "bcf", "nav", "snm", "vrb", "lof", "lot", "o", "d"
        ]
        let ignoredDirs: Set<String> = [".git", ".build", "build", "node_modules", "__pycache__"]

        var nodes: [ProjectFileNode] = []
        for url in urls {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let name = url.lastPathComponent
            if isDir {
                if ignoredDirs.contains(name) { continue }
                let kids = scan(directory: url, depth: depth + 1)
                nodes.append(ProjectFileNode(id: url, url: url, name: name, isDirectory: true, children: kids))
            } else {
                let ext = url.pathExtension.lowercased()
                if ignoredExts.contains(ext) { continue }
                nodes.append(ProjectFileNode(id: url, url: url, name: name, isDirectory: false, children: nil))
            }
        }
        nodes.sort {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory && !$1.isDirectory }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return nodes
    }
}

public struct EditorJumpRequest: Equatable, Sendable {
    public let id = UUID()
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }
}

public enum TextCaseTransform: Equatable, Sendable {
    case upper
    case lower
    case titleSmart
}

public struct EditorEditRequest: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case replaceSelectionOrInsert
        case insertAtCursor
        case replaceEntireDocument
        case wrapSelection(prefix: String, suffix: String)
        case toggleComment
        case uncommentSelection
        case expandSelectionToWord
        case closeOpenEnvironment
        case moveLineUp
        case moveLineDown
        case duplicateLine
        case deleteLine
        case alignTable
        case addTableRow
        case addTableColumn
        case removeTableColumn
        case pasteCSVAsTable
        case pasteAsLatex
        case convertSelectionToLatex
        case hardWrap(width: Int)
        case transformCase(TextCaseTransform)
        case sortSelectedLines
        case renameEnvironment(newName: String)
        case toggleFoldAtCursor
        case foldAll
        case unfoldAll
        case toggleBookmark
        case nextBookmark
        case previousBookmark
        case toggleNumberedBookmark(slot: Int)
        case jumpToNumberedBookmark(slot: Int)
        case jumpNextPlaceholder
        case jumpPreviousPlaceholder
        case removePlaceholders
        case triggerInlinePreview
    }

    public let id = UUID()
    public let mode: Mode
    public let text: String

    public init(mode: Mode, text: String = "") {
        self.mode = mode
        self.text = text
    }
}

public struct NavLocation: Equatable, Sendable {
    public let fileURL: URL?
    public let line: Int
    public let column: Int

    public init(fileURL: URL?, line: Int, column: Int) {
        self.fileURL = fileURL
        self.line = line
        self.column = column
    }
}

@Observable
@MainActor
public final class EditorTab: Identifiable {
    public let id = UUID()
    public var fileURL: URL?
    public var content: String
    public var encoding: DocumentEncoding = .utf8
    public var isDirty: Bool = false
    public var isReadOnly: Bool = false
    /// Editor tab group: `0` = primary view, `1` = secondary split view.
    public var viewGroup: Int = 0
    public var cursorLine: Int = 1
    public var cursorColumn: Int = 1
    public var selectedText: String = ""
    public var selectionRange: NSRange = NSRange(location: 0, length: 0)
    public var bookmarkedLines: Set<Int> = []
    public var numberedBookmarks: [Int: Int] = [:] // slot (1...9) -> 1-based line number
    public var lastDiskModDate: Date?
    /// Incremented whenever `content` is reloaded externally (e.g., disk reload, revert, Replace All).
    public var contentRevision: Int = 0

    public var title: String {
        fileURL?.lastPathComponent ?? "Untitled.tex"
    }

    public var isBibTeX: Bool {
        fileURL?.pathExtension.lowercased() == "bib"
    }

    public init(fileURL: URL? = nil, content: String = "", encoding: DocumentEncoding = .utf8) {
        self.fileURL = fileURL?.standardizedFileURL
        self.content = content
        self.encoding = encoding
        if let u = self.fileURL {
            self.lastDiskModDate = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
    }
}

@Observable
@MainActor
public final class ProjectModel {
    public let settings = AppSettings()
    public let cwlEngine = CWLCompletionEngine()
    public let syncTeX = SyncTeXBridge()
    public let buildEngine = LatexBuildEngine()

    public var tabs: [EditorTab] = []
    public var activeTabID: UUID?
    public var primaryActiveTabID: UUID?
    public var secondaryActiveTabID: UUID?
    public var activeViewGroup: Int = 0
    /// `false` = side-by-side (horizontal layout, context menu offers "Split Vertically");
    /// `true` = top/bottom (vertical layout, context menu offers "Split Horizontally").
    public var editorSplitStackedVertically: Bool = false

    public var projectDirectory: URL?
    public var fileTree: [ProjectFileNode] = []
    public var structure: ProjectStructure = .empty
    public var templates: [LatexTemplate] = []

    // Build & PDF state
    public var isBuilding: Bool = false
    public var buildLog: String = ""
    public var buildDiagnostics: [LatexDiagnostic] = []
    public var liveDiagnostics: [LatexDiagnostic] = []
    public var grammarDiagnostics: [LatexDiagnostic] = []
    public var diagnostics: [LatexDiagnostic] = []
    public var lastBuildSucceeded: Bool?
    public var lastBuildDuration: TimeInterval?
    public var pdfURL: URL?
    public var pdfReloadToken: UUID = UUID()
    public var forwardSyncTarget: SyncTeXForwardResult?
    public var forwardSyncToken: UUID = UUID()

    // Macros & Git version control state
    public var userMacros: [UserMacro] = []
    public var gitState: GitRepoState = .notARepo

    // Recent files, session, file watcher, navigation history & project search
    public var recentFiles: [URL] = []
    public var searchQuery: String = ""
    public var searchMatches: [ProjectSearchMatch] = []
    public var onExternalConflict: ((EditorTab) -> Void)?
    private var fileWatcherTimer: Timer?
    private var pendingConflictTabIDs: Set<UUID> = []
    private var navBackStack: [NavLocation] = []
    private var navForwardStack: [NavLocation] = []
    private var isNavigatingHistory: Bool = false

    // Editor bridge signals
    public var pendingJump: EditorJumpRequest?
    public var pendingEdit: EditorEditRequest?

    // UI Panels
    public var showSidebar: Bool = true
    public var showPDFPreview: Bool = true
    public var showAIPanel: Bool = false
    public var showDiagnostics: Bool = false
    public var statusMessage: String = "Ready"

    // AI Chat state + saved history & favorite prompts
    public var aiMessages: [AIMessage] = []
    public var aiConversations: [AIConversation] = []
    public var activeConversationID: UUID?
    public var aiFavorites: [AIFavoritePrompt] = []
    public var isAIStreaming: Bool = false
    public var aiIncludeSelection: Bool = true
    public var aiIncludeErrors: Bool = true
    private var aiStreamTask: Task<Void, Never>?
    private var parseDebounceTask: Task<Void, Never>?

    // Overleaf cloud sync & remote build state
    public var overleafSession: OverleafSession?
    public var overleafProjects: [OverleafProject] = []
    public var activeOverleafBinding: OverleafProjectBinding?
    public var isOverleafBusy: Bool = false
    public var overleafStatus: String = ""
    public var onOverleafSessionExpired: (() -> Void)?
    private var overleafClient: OverleafClient?
    private var overleafProjectTree: OverleafProjectTree?
    private var overleafPendingUploadPaths: Set<String> = []

    public var isSignedInToOverleaf: Bool { overleafSession != nil }
    public var isUsingOverleafCloudBuild: Bool { activeOverleafBinding?.compileOnOverleaf == true }

    public static var overleafWorkspacesDirectory: URL {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = appSup.appendingPathComponent("AiTexStudio/Overleaf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public var activeTab: EditorTab? {
        tabs.first(where: { $0.id == activeTabID })
    }

    public var primaryTabs: [EditorTab] {
        tabs.filter { $0.viewGroup == 0 }
    }

    public var secondaryTabs: [EditorTab] {
        tabs.filter { $0.viewGroup == 1 }
    }

    public var hasSecondaryView: Bool {
        tabs.contains(where: { $0.viewGroup == 1 })
    }

    public var activePrimaryTab: EditorTab? {
        if let id = primaryActiveTabID, let match = tabs.first(where: { $0.id == id && $0.viewGroup == 0 }) {
            return match
        }
        return primaryTabs.first
    }

    public var activeSecondaryTab: EditorTab? {
        if let id = secondaryActiveTabID, let match = tabs.first(where: { $0.id == id && $0.viewGroup == 1 }) {
            return match
        }
        return secondaryTabs.first
    }

    public var dirtyTabs: [EditorTab] {
        tabs.filter(\.isDirty)
    }

    public var hasUnsavedChanges: Bool {
        tabs.contains(where: \.isDirty)
    }

    public var canNavigateBack: Bool { !navBackStack.isEmpty }
    public var canNavigateForward: Bool { !navForwardStack.isEmpty }

    public var errorCount: Int {
        diagnostics.filter { $0.severity == .error }.count
    }

    public var warningCount: Int {
        diagnostics.filter { $0.severity == .warning }.count
    }

    public var onChange: (() -> Void)?
    private var notifyScheduled = false

    public func notifyChange() {
        guard !notifyScheduled else { return }
        notifyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.notifyScheduled = false
            self.onChange?()
            NotificationCenter.default.post(name: .aiTexStudioDidChange, object: self)
        }
    }

    public init() {
        self.templates = LatexTemplate.loadAllTemplates()
        self.recentFiles = Self.loadRecentFiles()
        self.aiConversations = AIHistoryStore.loadConversations()
        self.aiFavorites = AIHistoryStore.loadFavorites()
        self.userMacros = UserMacroStore.loadMacros()
        if let savedOL = OverleafSessionStore.loadSession() {
            self.overleafSession = savedOL
            self.overleafClient = OverleafClient(session: savedOL)
        }
        // Open a clean ready-to-compile starter document if launched with no file
        let starter = EditorTab(fileURL: nil, content: LatexTemplate.builtInTemplates[0].content)
        self.tabs = [starter]
        self.primaryActiveTabID = starter.id
        self.activeTabID = starter.id
        self.activeViewGroup = 0
        scheduleStructureParse(immediate: true)
    }

    // MARK: - Recent Files, Session Restore & External File Watcher

    private static let recentFilesKey = "recentFilePaths"
    private static let sessionFilesKey = "sessionOpenFilePaths"
    private static let sessionActiveKey = "sessionActiveFilePath"
    private static let sessionDirKey = "sessionProjectDirectory"
    private static let sessionPanelsKey = "sessionPanelVisibility"

    private static func loadRecentFiles() -> [URL] {
        let paths = UserDefaults.standard.stringArray(forKey: recentFilesKey) ?? []
        return paths.compactMap { path -> URL? in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path).standardizedFileURL
        }
    }

    public func recordRecentFile(_ url: URL) {
        let canonical = url.standardizedFileURL
        recentFiles.removeAll { $0 == canonical }
        recentFiles.insert(canonical, at: 0)
        if recentFiles.count > 15 { recentFiles = Array(recentFiles.prefix(15)) }
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: Self.recentFilesKey)
    }

    public func clearRecentFiles() {
        recentFiles.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.recentFilesKey)
        notifyChange()
    }

    public func saveSession() {
        let d = UserDefaults.standard
        let filePaths = tabs.compactMap { $0.fileURL?.path }
        d.set(filePaths, forKey: Self.sessionFilesKey)
        d.set(activeTab?.fileURL?.path, forKey: Self.sessionActiveKey)
        d.set(projectDirectory?.path, forKey: Self.sessionDirKey)
        d.set([
            "sidebar": showSidebar,
            "pdf": showPDFPreview,
            "ai": showAIPanel
        ], forKey: Self.sessionPanelsKey)
    }

    @discardableResult
    public func restoreSession() -> Bool {
        guard settings.restoreLastSession else { return false }
        let d = UserDefaults.standard
        if let panels = d.dictionary(forKey: Self.sessionPanelsKey) as? [String: Bool] {
            if let sb = panels["sidebar"] { showSidebar = sb }
            if let pdf = panels["pdf"] { showPDFPreview = pdf }
            if let ai = panels["ai"] { showAIPanel = ai }
        }
        if let dirPath = d.string(forKey: Self.sessionDirKey), FileManager.default.fileExists(atPath: dirPath) {
            setProjectDirectory(URL(fileURLWithPath: dirPath))
        }
        let savedPaths = d.stringArray(forKey: Self.sessionFilesKey) ?? []
        let validURLs = savedPaths.compactMap { path -> URL? in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path).standardizedFileURL
        }
        guard !validURLs.isEmpty else { return false }
        for url in validURLs {
            openFile(url)
        }
        if let activePath = d.string(forKey: Self.sessionActiveKey) {
            let activeURL = URL(fileURLWithPath: activePath).standardizedFileURL
            if let match = tabs.first(where: { $0.fileURL == activeURL }) {
                selectTab(match.id)
            }
        }
        syncProjectDirectoryToActiveTab()
        statusMessage = "Restored \(validURLs.count) file(s) from last session"
        notifyChange()
        return true
    }

    public func startFileWatcher() {
        stopFileWatcher()
        fileWatcherTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkOpenFilesForExternalChanges()
            }
        }
    }

    public func stopFileWatcher() {
        fileWatcherTimer?.invalidate()
        fileWatcherTimer = nil
    }

    public func checkOpenFilesForExternalChanges() {
        for tab in tabs {
            guard let url = tab.fileURL else { continue }
            guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let diskDate = vals.contentModificationDate else { continue }
            if let lastSeen = tab.lastDiskModDate, diskDate <= lastSeen.addingTimeInterval(0.05) {
                continue
            }
            if !tab.isDirty {
                reloadTabFromDisk(tab, announce: true)
            } else if !pendingConflictTabIDs.contains(tab.id) {
                pendingConflictTabIDs.insert(tab.id)
                onExternalConflict?(tab)
            }
        }
    }

    public func reloadTabFromDisk(_ tab: EditorTab, announce: Bool = true) {
        guard let url = tab.fileURL,
              let (text, enc) = DocumentEncoding.read(url: url) else { return }
        tab.content = text
        tab.encoding = enc
        tab.isDirty = false
        tab.lastDiskModDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        tab.contentRevision += 1
        pendingConflictTabIDs.remove(tab.id)
        if announce {
            statusMessage = "Reloaded \(url.lastPathComponent) (updated on disk)"
        }
        if tab.id == activeTabID {
            scheduleStructureParse(immediate: true)
        }
        notifyChange()
    }

    public func acknowledgeExternalConflict(_ tab: EditorTab) {
        if let url = tab.fileURL {
            tab.lastDiskModDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        pendingConflictTabIDs.remove(tab.id)
    }

    // MARK: - File & Tab Operations

    public func openFile(_ url: URL) {
        let canonical = url.standardizedFileURL
        if let existing = tabs.first(where: { $0.fileURL == canonical }) {
            selectTab(existing.id)
            return
        }
        guard let (text, detectedEnc) = DocumentEncoding.read(url: canonical) else {
            statusMessage = "Unable to open \(canonical.lastPathComponent)"
            notifyChange()
            return
        }
        let tab = EditorTab(fileURL: canonical, content: text, encoding: detectedEnc)
        tab.viewGroup = (activeViewGroup == 1 && hasSecondaryView) ? 1 : 0
        // Replace initial pristine untitled tab automatically
        if tabs.count == 1, let first = tabs.first, first.fileURL == nil, !first.isDirty {
            tab.viewGroup = 0
            tabs = [tab]
        } else {
            tabs.append(tab)
        }
        if tab.viewGroup == 1 {
            secondaryActiveTabID = tab.id
            activeViewGroup = 1
        } else {
            primaryActiveTabID = tab.id
            activeViewGroup = 0
        }
        activeTabID = tab.id
        normalizeViewGroups()
        recordRecentFile(canonical)
        syncProjectDirectoryToActiveTab()
        scheduleStructureParse(immediate: true)
        refreshAssociatedPDF()
        statusMessage = "Opened \(canonical.lastPathComponent)"
        notifyChange()
    }

    private static func isFile(_ fileURL: URL, inside directoryURL: URL) -> Bool {
        let filePath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        var dirPath = directoryURL.standardizedFileURL.resolvingSymlinksInPath().path
        if !dirPath.hasSuffix("/") { dirPath += "/" }
        return filePath.hasPrefix(dirPath)
    }

    private static func directoryContainsRootLatexFile(_ dir: URL) -> Bool {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return false }
        let texFiles = entries
            .filter { $0.pathExtension.lowercased() == "tex" }
            .sorted { a, b in
                let an = a.lastPathComponent.lowercased()
                let bn = b.lastPathComponent.lowercased()
                let aPref = (an == "main.tex" || an == "paper.tex") ? 0 : 1
                let bPref = (bn == "main.tex" || bn == "paper.tex") ? 0 : 1
                if aPref != bPref { return aPref < bPref }
                return an < bn
            }
        for file in texFiles {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let data = (try? handle.read(upToCount: 4096)) ?? Data()
            if let head = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
               head.contains("\\documentclass") {
                return true
            }
        }
        return false
    }

    /// Infers the LaTeX project root directory for `fileURL`:
    /// 1) `%! TEX root = ...` magic comment
    /// 2) Overleaf binding or `\documentclass` in the file's own directory
    /// 3) Ancestor directory (up to 3 levels, stopping before `$HOME` / `/`) containing an Overleaf binding or a root `.tex` file
    /// 4) Fallback to the file's immediate parent directory.
    public static func inferProjectDirectory(for fileURL: URL, content: String) -> URL {
        let fileDir = fileURL.standardizedFileURL.deletingLastPathComponent()
        let fm = FileManager.default
        let homePath = fm.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path

        let magic = LatexStructureParser.parseMagicComments(from: content)
        if let rootRel = magic.rootPath, !rootRel.isEmpty {
            let rootURL = URL(fileURLWithPath: rootRel, relativeTo: fileDir).standardizedFileURL
            if fm.fileExists(atPath: rootURL.path) {
                return rootURL.deletingLastPathComponent()
            }
        }

        if OverleafProjectBinding.load(from: fileDir) != nil {
            return fileDir
        }
        if content.contains("\\documentclass") {
            return fileDir
        }

        var candidate = fileDir.deletingLastPathComponent()
        for _ in 0..<3 {
            let candPath = candidate.standardizedFileURL.resolvingSymlinksInPath().path
            if candPath == "/" || candPath == homePath || candPath == "/Users" || candPath == "/tmp" || candPath == "/private/tmp" {
                break
            }
            if OverleafProjectBinding.load(from: candidate) != nil {
                return candidate
            }
            if directoryContainsRootLatexFile(candidate) {
                return candidate
            }
            let next = candidate.deletingLastPathComponent()
            if next.path == candidate.path { break }
            candidate = next
        }

        return fileDir
    }

    /// Ensures `projectDirectory` (and thus the Project Files tree, Git state, and Overleaf binding)
    /// matches the currently active file whenever the active file lies outside the current project directory.
    public func syncProjectDirectoryToActiveTab() {
        guard let tab = activeTab, let url = tab.fileURL else { return }
        if let currentDir = projectDirectory, Self.isFile(url, inside: currentDir) {
            return
        }
        let inferred = Self.inferProjectDirectory(for: url, content: tab.content)
        if projectDirectory?.standardizedFileURL != inferred.standardizedFileURL {
            setProjectDirectory(inferred)
        }
    }

    public func setProjectDirectory(_ dir: URL) {
        let canonical = dir.standardizedFileURL
        projectDirectory = canonical
        fileTree = ProjectFileNode.scan(directory: canonical)
        activeOverleafBinding = OverleafProjectBinding.load(from: canonical)
        overleafProjectTree = nil
        overleafPendingUploadPaths.removeAll()
        if let binding = activeOverleafBinding {
            overleafStatus = "Linked to Overleaf: \(binding.projectName)"
        } else {
            overleafStatus = ""
        }
        notifyChange()
        Task { await refreshGitStatus() }
    }

    public func refreshGitStatus() async {
        guard let dir = projectDirectory ?? activeTab?.fileURL?.deletingLastPathComponent() else {
            gitState = .notARepo
            notifyChange()
            return
        }
        gitState = await GitManager.inspect(directory: dir)
        notifyChange()
    }

    public func saveUserMacros(_ macros: [UserMacro]) {
        userMacros = macros
        UserMacroStore.saveMacros(macros)
        notifyChange()
    }

    public func runUserMacro(_ macro: UserMacro) {
        guard let tab = activeTab else { return }
        let res = UserMacroEngine.execute(
            macro: macro,
            documentText: tab.content,
            selection: tab.selectedText,
            line: tab.cursorLine,
            fileName: tab.title
        )
        if let err = res.error {
            statusMessage = err
            notifyChange()
            return
        }
        switch res.action {
        case .none: break
        case .insertText(let s):
            pendingEdit = EditorEditRequest(mode: .insertAtCursor, text: s)
        case .replaceSelection(let s):
            pendingEdit = EditorEditRequest(mode: .replaceSelectionOrInsert, text: s)
        case .replaceEntireDocument(let s):
            pendingEdit = EditorEditRequest(mode: .replaceEntireDocument, text: s)
        }
        if let msg = res.statusMessage { statusMessage = msg }
        notifyChange()
    }

    public func saveCurrentAsTemplate(name: String) -> Bool {
        guard let tab = activeTab else { return false }
        guard (try? UserMacroStore.saveUserTemplate(name: name, content: tab.content)) != nil else {
            statusMessage = "Failed to save template '\(name)'"
            notifyChange()
            return false
        }
        templates = LatexTemplate.loadAllTemplates()
        statusMessage = "Saved template '\(name)'"
        notifyChange()
        return true
    }

    public func changeActiveTabEncoding(_ encoding: DocumentEncoding) {
        guard let tab = activeTab else { return }
        tab.encoding = encoding
        tab.isDirty = true
        statusMessage = "Encoding set to \(encoding.rawValue) (save to write)"
        notifyChange()
    }

    public func runLatexSpellCheck() {
        guard let tab = activeTab else { return }
        let issues = LatexProseAnalyzer.spellCheck(text: tab.content, language: structure.magicComments.spellcheckLanguage)
        let fileName = tab.title
        grammarDiagnostics = issues.map { issue in
            let sug = issue.suggestions.isEmpty ? "" : " (Suggestions: \(issue.suggestions.joined(separator: ", ")))"
            return LatexDiagnostic(
                severity: .warning,
                fileURL: tab.fileURL,
                fileName: fileName,
                line: issue.line,
                message: "[Spelling] '\(issue.word)'\(sug)"
            )
        }
        refreshMergedDiagnostics()
        if !grammarDiagnostics.isEmpty { showDiagnostics = true }
        statusMessage = grammarDiagnostics.isEmpty
            ? "LaTeX Spellcheck: No spelling issues found"
            : "LaTeX Spellcheck: Found \(grammarDiagnostics.count) potential spelling issue(s)"
        notifyChange()
    }

    public func runLanguageToolGrammarCheck() async {
        guard let tab = activeTab else { return }
        statusMessage = "Checking grammar via LanguageTool..."
        notifyChange()
        do {
            let lang = structure.magicComments.spellcheckLanguage?.replacingOccurrences(of: "_", with: "-") ?? "en-US"
            let diags = try await LatexProseAnalyzer.checkLanguageTool(
                text: tab.content,
                fileURL: tab.fileURL,
                endpointURL: settings.languageToolURL,
                language: lang
            )
            grammarDiagnostics = diags
            refreshMergedDiagnostics()
            if !diags.isEmpty { showDiagnostics = true }
            statusMessage = diags.isEmpty
                ? "LanguageTool: No grammar issues found"
                : "LanguageTool: Found \(diags.count) suggestion(s)"
        } catch {
            statusMessage = "LanguageTool error: \(error.localizedDescription)"
        }
        notifyChange()
    }

    public func runCustomUserCommand() async {
        let cmd = settings.customUserCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else {
            statusMessage = "Configure a Custom User Command in Settings → LaTeX Build"
            notifyChange()
            return
        }
        guard !isBuilding else { return }
        let texURL = structure.rootFileURL ?? activeTab?.fileURL
        let workDir = texURL?.deletingLastPathComponent() ?? projectDirectory ?? FileManager.default.homeDirectoryForCurrentUser

        isBuilding = true
        showDiagnostics = true
        buildLog = "Running custom command: \(cmd)\n\n"
        statusMessage = "Running custom command..."
        notifyChange()

        let (code, _) = await buildEngine.runShellCommand(
            cmd,
            workingDirectory: workDir,
            texFileURL: texURL,
            customTexBin: settings.customTexBinPath.isEmpty ? nil : settings.customTexBinPath
        ) { [weak self] chunk in
            Task { @MainActor [weak self] in
                self?.buildLog.append(chunk)
                self?.notifyChange()
            }
        }
        isBuilding = false
        statusMessage = code == 0 ? "Custom command succeeded" : "Custom command exited with code \(code)"
        refreshFileTree()
        notifyChange()
    }

    public func refreshFileTree() {
        if let dir = projectDirectory {
            fileTree = ProjectFileNode.scan(directory: dir)
            notifyChange()
        }
    }

    private func normalizeViewGroups() {
        // Mirror TeXstudio Editors::moveAllToGroupZeroifEmpty: never leave primary group empty while secondary has tabs.
        if !tabs.contains(where: { $0.viewGroup == 0 }) && tabs.contains(where: { $0.viewGroup == 1 }) {
            for tab in tabs where tab.viewGroup == 1 {
                tab.viewGroup = 0
            }
            if let sid = secondaryActiveTabID {
                primaryActiveTabID = sid
            }
            secondaryActiveTabID = nil
            activeViewGroup = 0
        }
        let pTabs = primaryTabs
        let sTabs = secondaryTabs
        if let pid = primaryActiveTabID, !pTabs.contains(where: { $0.id == pid }) {
            primaryActiveTabID = pTabs.first?.id
        } else if primaryActiveTabID == nil {
            primaryActiveTabID = pTabs.first?.id
        }
        if let sid = secondaryActiveTabID, !sTabs.contains(where: { $0.id == sid }) {
            secondaryActiveTabID = sTabs.first?.id
        } else if secondaryActiveTabID == nil {
            secondaryActiveTabID = sTabs.first?.id
        }
        if sTabs.isEmpty {
            activeViewGroup = 0
        }
        if activeViewGroup == 1, let sid = secondaryActiveTabID {
            activeTabID = sid
        } else if let pid = primaryActiveTabID {
            activeViewGroup = 0
            activeTabID = pid
        } else {
            activeTabID = tabs.first?.id
        }
    }

    public func createNewTab(from template: LatexTemplate? = nil, inViewGroup group: Int? = nil) {
        let tab = EditorTab(fileURL: nil, content: template?.content ?? "")
        tab.isDirty = (template != nil)
        let targetGroup = group ?? ((activeViewGroup == 1 && hasSecondaryView) ? 1 : 0)
        tab.viewGroup = (targetGroup == 1 && hasSecondaryView) ? 1 : 0
        tabs.append(tab)
        if tab.viewGroup == 1 {
            secondaryActiveTabID = tab.id
            activeViewGroup = 1
        } else {
            primaryActiveTabID = tab.id
            activeViewGroup = 0
        }
        activeTabID = tab.id
        normalizeViewGroups()
        scheduleStructureParse(immediate: true)
        notifyChange()
    }

    public func closeTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: idx)
        let remainingInGroup = tabs.filter { $0.viewGroup == removed.viewGroup }
        if removed.viewGroup == 0 && primaryActiveTabID == id {
            primaryActiveTabID = remainingInGroup.last?.id
        } else if removed.viewGroup == 1 && secondaryActiveTabID == id {
            secondaryActiveTabID = remainingInGroup.last?.id
        }
        if tabs.isEmpty {
            createNewTab(inViewGroup: 0)
            return
        }
        normalizeViewGroups()
        syncProjectDirectoryToActiveTab()
        scheduleStructureParse(immediate: true)
        notifyChange()
    }

    public func closeOtherTabs(keeping id: UUID) {
        guard let kept = tabs.first(where: { $0.id == id }) else { return }
        tabs = [kept]
        kept.viewGroup = 0
        primaryActiveTabID = kept.id
        secondaryActiveTabID = nil
        activeViewGroup = 0
        activeTabID = kept.id
        syncProjectDirectoryToActiveTab()
        scheduleStructureParse(immediate: true)
        refreshAssociatedPDF()
        statusMessage = "Closed other documents"
        notifyChange()
    }

    public func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if tab.viewGroup == 1 {
            secondaryActiveTabID = tab.id
            activeViewGroup = 1
        } else {
            primaryActiveTabID = tab.id
            activeViewGroup = 0
        }
        activeTabID = tab.id
        normalizeViewGroups()
        syncProjectDirectoryToActiveTab()
        scheduleStructureParse(immediate: true)
        refreshAssociatedPDF()
        notifyChange()
    }

    public func focusViewGroup(_ group: Int) {
        if group == 1, let sid = activeSecondaryTab?.id {
            guard activeViewGroup != 1 || activeTabID != sid else { return }
            secondaryActiveTabID = sid
            activeViewGroup = 1
            activeTabID = sid
            syncProjectDirectoryToActiveTab()
            scheduleStructureParse(immediate: true)
            refreshAssociatedPDF()
            notifyChange()
        } else if let pid = activePrimaryTab?.id {
            guard activeViewGroup != 0 || activeTabID != pid else { return }
            primaryActiveTabID = pid
            activeViewGroup = 0
            activeTabID = pid
            syncProjectDirectoryToActiveTab()
            scheduleStructureParse(immediate: true)
            refreshAssociatedPDF()
            notifyChange()
        }
    }

    public func moveTabToOtherView(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if tab.viewGroup == 0 {
            guard primaryTabs.count > 1 || hasSecondaryView else { return }
            tab.viewGroup = 1
            secondaryActiveTabID = tab.id
            activeViewGroup = 1
            activeTabID = tab.id
            if primaryActiveTabID == tab.id {
                primaryActiveTabID = primaryTabs.first?.id
            }
            statusMessage = "Moved \(tab.title) to secondary view"
        } else {
            tab.viewGroup = 0
            primaryActiveTabID = tab.id
            activeViewGroup = 0
            activeTabID = tab.id
            if secondaryActiveTabID == tab.id {
                secondaryActiveTabID = secondaryTabs.first?.id
            }
            statusMessage = "Moved \(tab.title) to primary view"
        }
        normalizeViewGroups()
        syncProjectDirectoryToActiveTab()
        scheduleStructureParse(immediate: true)
        notifyChange()
    }

    public func moveAllOthersToOtherView(keeping id: UUID) {
        guard let kept = tabs.first(where: { $0.id == id }) else { return }
        let sourceGroup = kept.viewGroup
        let targetGroup = (sourceGroup == 0) ? 1 : 0
        let others = tabs.filter { $0.viewGroup == sourceGroup && $0.id != id }
        guard !others.isEmpty else { return }
        for other in others {
            other.viewGroup = targetGroup
        }
        if targetGroup == 1 {
            primaryActiveTabID = kept.id
            secondaryActiveTabID = others.first?.id
            activeViewGroup = 0
            activeTabID = kept.id
        } else {
            secondaryActiveTabID = kept.id
            primaryActiveTabID = others.first?.id
            activeViewGroup = 1
            activeTabID = kept.id
        }
        normalizeViewGroups()
        syncProjectDirectoryToActiveTab()
        statusMessage = "Moved \(others.count) other document(s) to other view"
        notifyChange()
    }

    public func moveAllTabsInViewToOtherView(from group: Int) {
        let targetGroup = (group == 0) ? 1 : 0
        let toMove = tabs.filter { $0.viewGroup == group }
        guard !toMove.isEmpty else { return }
        let preferredID = (group == 1) ? secondaryActiveTabID : primaryActiveTabID
        for tab in toMove {
            tab.viewGroup = targetGroup
        }
        if targetGroup == 0 {
            primaryActiveTabID = preferredID ?? toMove.first?.id
            secondaryActiveTabID = nil
            activeViewGroup = 0
            activeTabID = primaryActiveTabID
        } else {
            secondaryActiveTabID = preferredID ?? toMove.first?.id
        }
        normalizeViewGroups()
        syncProjectDirectoryToActiveTab()
        statusMessage = "Moved all documents to primary view"
        notifyChange()
    }

    public func toggleEditorSplitOrientation() {
        editorSplitStackedVertically.toggle()
        statusMessage = editorSplitStackedVertically
            ? "Editor split orientation: Vertical (top/bottom)"
            : "Editor split orientation: Horizontal (side-by-side)"
        notifyChange()
    }

    public func toggleReadOnly(for id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        tab.isReadOnly.toggle()
        statusMessage = tab.isReadOnly
            ? "Set \(tab.title) to Read-Only"
            : "Unset Read-Only on \(tab.title)"
        notifyChange()
    }

    public func selectNextTab() {
        guard tabs.count > 1, let id = activeTabID,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let nextIdx = (idx + 1) % tabs.count
        selectTab(tabs[nextIdx].id)
    }

    public func selectPreviousTab() {
        guard tabs.count > 1, let id = activeTabID,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let prevIdx = (idx - 1 + tabs.count) % tabs.count
        selectTab(tabs[prevIdx].id)
    }

    public func closeAllTabs() {
        tabs.removeAll()
        primaryActiveTabID = nil
        secondaryActiveTabID = nil
        activeViewGroup = 0
        createNewTab(inViewGroup: 0)
        notifyChange()
    }

    public func saveActiveTab(to targetURL: URL? = nil) -> Bool {
        guard let tab = activeTab else { return false }
        return saveTab(tab, to: targetURL)
    }

    public func saveTab(_ tab: EditorTab, to targetURL: URL? = nil) -> Bool {
        guard let url = (targetURL ?? tab.fileURL)?.standardizedFileURL else { return false }
        do {
            try DocumentEncoding.write(tab.content, to: url, encoding: tab.encoding)
            tab.fileURL = url
            tab.isDirty = false
            tab.lastDiskModDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            pendingConflictTabIDs.remove(tab.id)
            recordRecentFile(url)
            if tab.id == activeTabID {
                let prevDir = projectDirectory?.standardizedFileURL
                syncProjectDirectoryToActiveTab()
                if projectDirectory?.standardizedFileURL == prevDir {
                    refreshFileTree()
                    Task { await refreshGitStatus() }
                }
            } else if projectDirectory == nil {
                setProjectDirectory(url.deletingLastPathComponent())
            } else {
                refreshFileTree()
                Task { await refreshGitStatus() }
            }
            statusMessage = "Saved \(url.lastPathComponent)"
            scheduleStructureParse(immediate: true)
            notifyChange()
            if let rel = relativePathInProject(for: url), activeOverleafBinding != nil {
                overleafPendingUploadPaths.insert(rel)
                if activeOverleafBinding?.autoPushOnSave == true && isSignedInToOverleaf && !(settings.autoCompileOnSave && tab.id == activeTabID && url.pathExtension.lowercased() == "tex") {
                    Task { _ = await pushFileToOverleaf(url) }
                }
            }
            if settings.autoCompileOnSave && tab.id == activeTabID && url.pathExtension.lowercased() == "tex" {
                Task { await compileActiveProject() }
            }
            return true
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
            notifyChange()
            return false
        }
    }

    @discardableResult
    public func saveAllTabs() -> Bool {
        var allSaved = true
        for tab in tabs where tab.isDirty {
            if tab.fileURL != nil {
                if !saveTab(tab, to: nil) { allSaved = false }
            } else {
                allSaved = false
            }
        }
        return allSaved
    }

    public func revertActiveTab() {
        guard let tab = activeTab, tab.fileURL != nil else { return }
        reloadTabFromDisk(tab, announce: false)
        statusMessage = "Reverted \(tab.title) to saved version"
        notifyChange()
    }

    public func updateActiveContent(_ newText: String) {
        guard let id = activeTabID else { return }
        updateContent(of: id, to: newText)
    }

    public func updateContent(of tabID: UUID, to newText: String) {
        guard let tab = tabs.first(where: { $0.id == tabID }), !tab.isReadOnly else { return }
        if tab.content != newText {
            let wasDirty = tab.isDirty
            tab.content = newText
            tab.isDirty = true
            if tab.id == activeTabID {
                scheduleStructureParse(immediate: false)
            }
            if !wasDirty { notifyChange() }
        }
    }

    private func refreshMergedDiagnostics() {
        var merged: [LatexDiagnostic] = []
        var seen: Set<String> = []
        for d in buildDiagnostics {
            if seen.insert(d.id).inserted { merged.append(d) }
        }
        if settings.enableLiveLinter {
            for d in liveDiagnostics {
                if seen.insert(d.id).inserted { merged.append(d) }
            }
        }
        for d in grammarDiagnostics {
            if seen.insert(d.id).inserted { merged.append(d) }
        }
        merged.sort {
            if $0.severity != $1.severity { return $0.severity < $1.severity }
            return ($0.line ?? Int.max) < ($1.line ?? Int.max)
        }
        diagnostics = merged
    }

    public func scheduleStructureParse(immediate: Bool) {
        parseDebounceTask?.cancel()
        guard let tab = activeTab else {
            structure = .empty
            liveDiagnostics = []
            refreshMergedDiagnostics()
            notifyChange()
            return
        }
        let text = tab.content
        let fileURL = tab.fileURL
        let projDir = projectDirectory
        let runLinter = settings.enableLiveLinter
        var buffers: [URL: String] = [:]
        for t in tabs {
            if let u = t.fileURL { buffers[u] = t.content }
        }

        if immediate {
            let parsed = LatexStructureParser.parse(
                activeText: text,
                activeFileURL: fileURL,
                projectDirectory: projDir,
                openBuffers: buffers
            )
            structure = parsed
            liveDiagnostics = runLinter ? LatexLiveLinter.lint(text: text, fileURL: fileURL, structure: parsed) : []
            refreshMergedDiagnostics()
            notifyChange()
            return
        }

        parseDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let (parsed, live) = await Task.detached(priority: .userInitiated) {
                let s = LatexStructureParser.parse(
                    activeText: text,
                    activeFileURL: fileURL,
                    projectDirectory: projDir,
                    openBuffers: buffers
                )
                let l = runLinter ? LatexLiveLinter.lint(text: text, fileURL: fileURL, structure: s) : []
                return (s, l)
            }.value
            guard !Task.isCancelled else { return }
            self?.structure = parsed
            self?.liveDiagnostics = live
            self?.refreshMergedDiagnostics()
            self?.notifyChange()
        }
    }

    // MARK: - Build & SyncTeX

    public func compileActiveProject() async {
        guard !isBuilding else { return }
        if activeOverleafBinding?.compileOnOverleaf == true {
            await compileOnOverleafCloud()
            return
        }
        guard let tab = activeTab else { return }

        // Save any dirty open files first; for unsaved buffer, compile in a temp directory!
        var compileTarget: URL
        if let url = tab.fileURL {
            for openTab in tabs where openTab.isDirty && openTab.fileURL != nil {
                let u = openTab.fileURL!
                try? openTab.content.write(to: u, atomically: true, encoding: .utf8)
                openTab.isDirty = false
                openTab.lastDiskModDate = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                pendingConflictTabIDs.remove(openTab.id)
            }
            compileTarget = structure.rootFileURL ?? url
        } else {
            let scratchDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("AiTexStudio-Scratch", isDirectory: true)
            try? FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
            compileTarget = scratchDir.appendingPathComponent("Untitled.tex")
            try? tab.content.write(to: compileTarget, atomically: true, encoding: .utf8)
        }

        // Respect `%! TeX program = ...` magic comment when enabled
        let effectiveEngine: LatexEngine
        let magicNote: String
        if settings.respectMagicComments, let magicEngine = structure.magicComments.preferredEngine {
            effectiveEngine = magicEngine
            magicNote = " (from %! TeX program)"
        } else {
            effectiveEngine = settings.texEngine
            magicNote = ""
        }
        let buildOpts = LatexBuildOptions(
            shellEscape: settings.shellEscape,
            extraFlags: settings.extraTexFlags
        )

        let chain = settings.buildChain
        isBuilding = true
        let flagSummary = buildOpts.shellEscape ? " [-shell-escape]" : ""
        let chainNote = chain == .defaultEngine ? effectiveEngine.rawValue : chain.rawValue
        buildLog = "Building \(compileTarget.lastPathComponent) with \(chainNote)\(magicNote)\(flagSummary)...\n\n"
        statusMessage = "Compiling \(compileTarget.lastPathComponent)..."
        notifyChange()

        let result = await buildEngine.compileChain(
            chain,
            texFileURL: compileTarget,
            fallbackEngine: effectiveEngine,
            customTexBin: settings.customTexBinPath.isEmpty ? nil : settings.customTexBinPath,
            options: buildOpts
        ) { [weak self] chunk in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.buildLog.count < 200_000 {
                    self.buildLog.append(chunk)
                    self.notifyChange()
                }
            }
        }

        isBuilding = false
        lastBuildSucceeded = result.succeeded
        lastBuildDuration = result.duration
        buildDiagnostics = result.diagnostics
        refreshMergedDiagnostics()
        syncTeX.invalidateCache()

        if let pdf = result.pdfURL {
            pdfURL = pdf
            pdfReloadToken = UUID()
        }

        let secStr = String(format: "%.2fs", result.duration)
        if result.succeeded {
            statusMessage = "Built in \(secStr)" + (warningCount > 0 ? " (\(warningCount) warnings)" : "")
        } else {
            showDiagnostics = true
            statusMessage = "Build failed (\(errorCount) errors) in \(secStr)"
        }
        refreshFileTree()
        notifyChange()
    }

    public func runAuxiliaryTool(_ tool: AuxiliaryTool) async {
        guard !isBuilding else { return }
        guard let target = structure.rootFileURL ?? activeTab?.fileURL else {
            statusMessage = "Save document before running \(tool.rawValue)"
            notifyChange()
            return
        }

        isBuilding = true
        showDiagnostics = true
        buildLog = "Running \(tool.rawValue) on \(target.lastPathComponent)...\n\n"
        statusMessage = "Running \(tool.rawValue)..."
        notifyChange()

        let result = await buildEngine.runTool(
            tool,
            texFileURL: target,
            customTexBin: settings.customTexBinPath.isEmpty ? nil : settings.customTexBinPath
        ) { [weak self] chunk in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.buildLog.count < 200_000 {
                    self.buildLog.append(chunk)
                    self.notifyChange()
                }
            }
        }

        isBuilding = false
        buildDiagnostics = result.diagnostics
        refreshMergedDiagnostics()
        let secStr = String(format: "%.2fs", result.duration)
        statusMessage = result.succeeded
            ? "\(tool.rawValue) finished in \(secStr)"
            : "\(tool.rawValue) exited with code \(result.exitCode) (\(secStr))"
        notifyChange()
    }

    public func stopBuild() {
        buildEngine.cancel()
        statusMessage = "Build cancelled"
        notifyChange()
    }

    public func compileAndSyncActiveProject() async {
        await compileActiveProject()
        if lastBuildSucceeded == true {
            if !showPDFPreview {
                showPDFPreview = true
                notifyChange()
            }
            performForwardSync()
        }
    }

    /// TeXstudio's `F7` (View): reveals the PDF preview pane and syncs to the current cursor line.
    public func viewPDFOrForwardSync() {
        if !showPDFPreview {
            showPDFPreview = true
        }
        refreshAssociatedPDF()
        if pdfURL != nil {
            performForwardSync()
        } else {
            statusMessage = "No PDF yet — press F5 to Build & View"
            notifyChange()
        }
    }

    /// TeXstudio's `F8` (Bibliography): auto-selects Biber when biblatex / \addbibresource is used, else BibTeX.
    public func preferredBibliographyTool() -> AuxiliaryTool {
        if structure.packages.contains("biblatex") ||
           (activeTab?.content.contains("\\addbibresource") ?? false) ||
           settings.buildChain == .xeBiberXe ||
           settings.buildChain == .luaBiberLua {
            return .biber
        }
        return .bibtex
    }

    public func runBibliography() async {
        await runAuxiliaryTool(preferredBibliographyTool())
    }

    public func cleanAuxFiles() {
        guard let target = structure.rootFileURL ?? activeTab?.fileURL else { return }
        let count = LatexBuildEngine.cleanAuxiliaryFiles(for: target)
        syncTeX.invalidateCache()
        refreshFileTree()
        statusMessage = "Cleaned \(count) auxiliary file(s)"
        notifyChange()
    }

    public func refreshAssociatedPDF() {
        guard let root = structure.rootFileURL ?? activeTab?.fileURL else { return }
        let candidate = root.deletingPathExtension().appendingPathExtension("pdf")
        if FileManager.default.fileExists(atPath: candidate.path) {
            if pdfURL != candidate {
                pdfURL = candidate
                pdfReloadToken = UUID()
                notifyChange()
            }
        }
    }

    public func performForwardSync() {
        guard let tab = activeTab, let pdf = pdfURL else {
            statusMessage = "Compile document first to use SyncTeX"
            notifyChange()
            return
        }
        let texURL = tab.fileURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Scratch/Untitled.tex")
        if let result = syncTeX.forwardSearch(texURL: texURL, line: tab.cursorLine, column: tab.cursorColumn, pdfURL: pdf) {
            showPDFPreview = true
            forwardSyncTarget = result
            forwardSyncToken = UUID()
            statusMessage = "Synced to PDF page \(result.pageIndex + 1)"
        } else {
            statusMessage = "No SyncTeX location found for line \(tab.cursorLine)"
        }
        notifyChange()
    }

    public func performInverseSync(pageIndex: Int, pdfKitPoint: CGPoint, pageHeight: CGFloat) {
        guard let pdf = pdfURL else { return }
        guard let result = syncTeX.inverseSearch(
            pdfURL: pdf,
            pageIndex: pageIndex,
            pdfKitPoint: pdfKitPoint,
            pageHeight: pageHeight
        ) else {
            statusMessage = "No SyncTeX source found at clicked PDF location"
            notifyChange()
            return
        }

        // If it matches the scratch untitled file, jump in active untitled tab
        if result.fileURL.path.contains("AiTexStudio-Scratch/Untitled.tex"),
           let untitled = tabs.first(where: { $0.fileURL == nil }) {
            activeTabID = untitled.id
            pendingJump = EditorJumpRequest(line: result.line, column: result.column)
            statusMessage = "Synced to line \(result.line)"
            notifyChange()
            return
        }

        if FileManager.default.fileExists(atPath: result.fileURL.path) {
            openFile(result.fileURL)
            pendingJump = EditorJumpRequest(line: result.line, column: result.column)
            statusMessage = "Synced to \(result.fileURL.lastPathComponent):\(result.line)"
            notifyChange()
        }
    }

    public func recordNavigationPoint() {
        guard !isNavigatingHistory, let tab = activeTab else { return }
        let loc = NavLocation(fileURL: tab.fileURL, line: tab.cursorLine, column: tab.cursorColumn)
        if let last = navBackStack.last, last.fileURL == loc.fileURL && abs(last.line - loc.line) <= 2 {
            return
        }
        navBackStack.append(loc)
        if navBackStack.count > 60 { navBackStack.removeFirst() }
        navForwardStack.removeAll()
    }

    public func navigateBack() {
        guard let target = navBackStack.popLast() else { return }
        if let tab = activeTab {
            navForwardStack.append(NavLocation(fileURL: tab.fileURL, line: tab.cursorLine, column: tab.cursorColumn))
        }
        isNavigatingHistory = true
        jumpTo(fileURL: target.fileURL, line: target.line, column: target.column, recordHistory: false)
        isNavigatingHistory = false
    }

    public func navigateForward() {
        guard let target = navForwardStack.popLast() else { return }
        if let tab = activeTab {
            navBackStack.append(NavLocation(fileURL: tab.fileURL, line: tab.cursorLine, column: tab.cursorColumn))
        }
        isNavigatingHistory = true
        jumpTo(fileURL: target.fileURL, line: target.line, column: target.column, recordHistory: false)
        isNavigatingHistory = false
    }

    public func jumpTo(fileURL: URL?, line: Int, column: Int = 0, recordHistory: Bool = true) {
        if recordHistory { recordNavigationPoint() }
        if let url = fileURL, FileManager.default.fileExists(atPath: url.path) {
            openFile(url)
        }
        pendingJump = EditorJumpRequest(line: line, column: column)
        notifyChange()
    }

    @discardableResult
    public func jumpToDefinition(atUTF16Offset offset: Int) -> Bool {
        guard let tab = activeTab else { return false }
        let ns = tab.content as NSString
        guard let target = LatexBracketMatcher.definitionTarget(in: ns, at: offset) else { return false }

        switch target {
        case .label(let key):
            if let match = structure.labels.first(where: { $0.name == key }) {
                jumpTo(fileURL: match.fileURL, line: match.line)
                statusMessage = "Jumped to \\label{\(key)}"
                notifyChange()
                return true
            }
            statusMessage = "Label '\(key)' not found"
            notifyChange()
            return false

        case .citation(let key):
            let entry = structure.bibEntries.first(where: { $0.key == key })
                ?? structure.bibEntries.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })
            if let entry {
                jumpTo(fileURL: entry.fileURL, line: entry.line)
                statusMessage = "Jumped to @\(entry.entryType){\(entry.key)}"
                notifyChange()
                return true
            }
            statusMessage = "BibTeX key '\(key)' not found"
            notifyChange()
            return false

        case .file(let rawPath):
            let baseDir = structure.rootFileURL?.deletingLastPathComponent()
                ?? tab.fileURL?.deletingLastPathComponent()
                ?? projectDirectory
            guard let dir = baseDir else { return false }
            let candidates = [
                dir.appendingPathComponent(rawPath),
                dir.appendingPathComponent(rawPath + ".tex"),
                dir.appendingPathComponent(rawPath + ".bib")
            ]
            for url in candidates where FileManager.default.fileExists(atPath: url.path) {
                recordNavigationPoint()
                openFile(url)
                return true
            }
            statusMessage = "Included file '\(rawPath)' not found"
            notifyChange()
            return false
        }
    }

    public struct HoverPreviewContent: Equatable, Sendable {
        public let title: String
        public let subtitle: String
        public let body: String
        public let isWarning: Bool

        public init(title: String, subtitle: String, body: String, isWarning: Bool = false) {
            self.title = title
            self.subtitle = subtitle
            self.body = body
            self.isWarning = isWarning
        }
    }

    /// Resolves rich hover preview info for `\cite{...}`, `\ref{...}`, or `\input{...}` under the mouse pointer.
    public func hoverPreview(for target: DefinitionTarget) -> HoverPreviewContent {
        switch target {
        case .citation(let key):
            let entry = structure.bibEntries.first(where: { $0.key == key })
                ?? structure.bibEntries.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })
            if let entry {
                let location = entry.fileURL.map { "\($0.lastPathComponent) · Ln \(entry.line)" } ?? "Bibliography"
                let bodyText: String
                if !entry.rawEntry.isEmpty {
                    bodyText = entry.rawEntry
                } else {
                    var fallback = ["@\(entry.entryType){\(entry.key),"]
                    if !entry.author.isEmpty { fallback.append("  author = {\(entry.author)},") }
                    if !entry.title.isEmpty { fallback.append("  title = {\(entry.title)},") }
                    if !entry.year.isEmpty { fallback.append("  year = {\(entry.year)}") }
                    fallback.append("}")
                    bodyText = fallback.joined(separator: "\n")
                }
                return HoverPreviewContent(
                    title: entry.summarySubtitle,
                    subtitle: "\(location)  ·  ⌘+Click to open",
                    body: bodyText,
                    isWarning: false
                )
            }
            return HoverPreviewContent(
                title: "Undefined citation: \(key)",
                subtitle: "Not found in loaded .bib files (\(structure.bibEntries.count) indexed)",
                body: "Add `@...{\(key), ...}` to your bibliography file to resolve this citation.",
                isWarning: true
            )

        case .label(let key):
            if let match = structure.labels.first(where: { $0.name == key }) {
                let fileName = match.fileURL?.lastPathComponent ?? activeTab?.title ?? "Current file"
                let secPart = match.sectionTitle.map { " in \($0)" } ?? ""
                let snippet = extractLabelContextSnippet(fileURL: match.fileURL, line: match.line)
                return HoverPreviewContent(
                    title: "\\label{\(match.name)}\(secPart)",
                    subtitle: "\(fileName) · Ln \(match.line)  ·  ⌘+Click to jump",
                    body: snippet.isEmpty ? "\\label{\(match.name)}" : snippet,
                    isWarning: false
                )
            }
            return HoverPreviewContent(
                title: "Undefined label: \(key)",
                subtitle: "Not found across project (\(structure.labels.count) labels indexed)",
                body: "No matching `\\label{\(key)}` definition was found.",
                isWarning: true
            )

        case .file(let rawPath):
            let baseDir = structure.rootFileURL?.deletingLastPathComponent()
                ?? activeTab?.fileURL?.deletingLastPathComponent()
                ?? projectDirectory
            if let dir = baseDir {
                let candidates = [
                    dir.appendingPathComponent(rawPath),
                    dir.appendingPathComponent(rawPath + ".tex"),
                    dir.appendingPathComponent(rawPath + ".bib")
                ]
                for url in candidates where FileManager.default.fileExists(atPath: url.path) {
                    let text = sourceText(for: url) ?? ""
                    let allLines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    let previewLines = allLines.prefix(8).map(String.init)
                    return HoverPreviewContent(
                        title: url.lastPathComponent,
                        subtitle: "\(allLines.count) lines  ·  ⌘+Click to open",
                        body: previewLines.joined(separator: "\n"),
                        isWarning: false
                    )
                }
            }
            return HoverPreviewContent(
                title: "File not found: \(rawPath)",
                subtitle: "Checked relative to project root",
                body: "Could not locate `\(rawPath)` on disk.",
                isWarning: true
            )
        }
    }

    private func sourceText(for fileURL: URL?) -> String? {
        if let u = fileURL?.standardizedFileURL {
            if let openTab = tabs.first(where: { $0.fileURL?.standardizedFileURL == u }) {
                return openTab.content
            }
            return DocumentEncoding.read(url: u)?.text
        }
        return activeTab?.content
    }

    private func extractLabelContextSnippet(fileURL: URL?, line: Int) -> String {
        guard let text = sourceText(for: fileURL) else { return "" }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard !lines.isEmpty else { return "" }
        let zeroIdx = max(0, min(lines.count - 1, line - 1))
        let start = max(0, zeroIdx - 2)
        let end = min(lines.count - 1, zeroIdx + 4)
        let numWidth = String(end + 1).count
        return (start...end).map { i in
            let marker = (i == zeroIdx) ? "▸ " : "  "
            let numStr = String(i + 1)
            let pad = String(repeating: " ", count: max(0, numWidth - numStr.count))
            return "\(marker)\(pad)\(numStr) │ \(lines[i])"
        }.joined(separator: "\n")
    }

    // MARK: - Project-Wide Find & Replace in Files

    public func performProjectSearch(query: String, caseSensitive: Bool = false, useRegex: Bool = false) {
        searchQuery = query
        var buffers: [URL: String] = [:]
        for t in tabs {
            if let u = t.fileURL { buffers[u] = t.content }
        }
        let dir = projectDirectory ?? activeTab?.fileURL?.deletingLastPathComponent()
        searchMatches = ProjectSearcher.search(
            query: query,
            in: dir,
            openBuffers: buffers,
            caseSensitive: caseSensitive,
            useRegex: useRegex
        )
        statusMessage = query.isEmpty ? "Ready" : "Found \(searchMatches.count) match(es) for \"\(query)\""
        notifyChange()
    }

    @discardableResult
    public func performProjectReplaceAll(query: String, replacement: String, caseSensitive: Bool = false, useRegex: Bool = false) -> (files: Int, count: Int) {
        var buffers: [URL: String] = [:]
        for t in tabs {
            if let u = t.fileURL { buffers[u] = t.content }
        }
        let dir = projectDirectory ?? activeTab?.fileURL?.deletingLastPathComponent()
        let res = ProjectSearcher.replaceAll(
            query: query,
            replacement: replacement,
            in: dir,
            openBuffers: buffers,
            caseSensitive: caseSensitive,
            useRegex: useRegex
        )
        for (url, newText) in res.updatedBuffers {
            if let tab = tabs.first(where: { $0.fileURL == url }) {
                tab.content = newText
                tab.isDirty = false
                tab.lastDiskModDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                tab.contentRevision += 1
            }
        }
        performProjectSearch(query: query, caseSensitive: caseSensitive, useRegex: useRegex)
        statusMessage = "Replaced \(res.totalReplacements) occurrence(s) across \(res.filesModified) file(s)"
        scheduleStructureParse(immediate: true)
        notifyChange()
        return (res.filesModified, res.totalReplacements)
    }

    public func jumpToNextError() {
        jumpToDiagnostic(forward: true)
    }

    public func jumpToPreviousError() {
        jumpToDiagnostic(forward: false)
    }

    private func jumpToDiagnostic(forward: Bool) {
        let errs = diagnostics.filter { $0.severity == .error }
        let pool = errs.isEmpty ? diagnostics : errs
        guard !pool.isEmpty else {
            statusMessage = "No diagnostics"
            notifyChange()
            return
        }
        let activeURL = activeTab?.fileURL?.standardizedFileURL
        let curLine = activeTab?.cursorLine ?? 1
        let target: LatexDiagnostic
        if forward {
            target = pool.first(where: { d in
                let sameFile = (d.fileURL == nil || activeURL == nil || d.fileURL?.standardizedFileURL == activeURL)
                return sameFile && (d.line ?? 0) > curLine
            }) ?? pool.first!
        } else {
            target = pool.last(where: { d in
                let sameFile = (d.fileURL == nil || activeURL == nil || d.fileURL?.standardizedFileURL == activeURL)
                return sameFile && (d.line ?? Int.max) < curLine
            }) ?? pool.last!
        }
        jumpTo(fileURL: target.fileURL, line: target.line ?? 1)
    }

    // MARK: - AI Assistant

    public func sendAIMessage(_ prompt: String, includeContext: Bool = true) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAIStreaming else { return }

        showAIPanel = true
        var fullUserPrompt = trimmed
        if includeContext, let tab = activeTab {
            var contextParts: [String] = []
            if aiIncludeSelection && !tab.selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                contextParts.append("Selected LaTeX (\(tab.title), line \(tab.cursorLine)):\n```latex\n\(tab.selectedText)\n```")
            } else if !tab.content.isEmpty {
                // Send compact window around cursor (~120 lines) to stay fast and token-efficient
                let snippet = extractContextWindow(from: tab.content, aroundLine: tab.cursorLine, radius: 60)
                contextParts.append("Active file excerpt (\(tab.title), around line \(tab.cursorLine)):\n```latex\n\(snippet)\n```")
            }
            if aiIncludeErrors && !diagnostics.isEmpty {
                let errSummary = diagnostics.prefix(6).map { "[\($0.severity.label)] \($0.fileName):\($0.line.map(String.init) ?? "?") \($0.message)" }.joined(separator: "\n")
                contextParts.append("Compiler diagnostics:\n\(errSummary)")
            }
            if !contextParts.isEmpty {
                fullUserPrompt += "\n\n---\n" + contextParts.joined(separator: "\n\n")
            }
        }

        // Display clean user prompt in chat while sending full context to model
        let displayMsg = AIMessage(role: .user, content: trimmed)
        aiMessages.append(displayMsg)

        var apiHistory = aiMessages.dropLast().map { $0 }
        apiHistory.append(AIMessage(role: .user, content: fullUserPrompt))

        let assistantMsg = AIMessage(role: .assistant, content: "")
        aiMessages.append(assistantMsg)
        let targetID = assistantMsg.id
        isAIStreaming = true
        notifyChange()

        let provider = settings.aiProvider
        let baseURL = settings.aiBaseURL
        let model = settings.aiModel
        let apiKey = settings.currentAPIKey()
        let sysPrompt = settings.aiSystemPrompt

        aiStreamTask?.cancel()
        aiStreamTask = Task { [weak self] in
            do {
                let stream = AIClient.streamChat(
                    provider: provider,
                    baseURL: baseURL,
                    model: model,
                    apiKey: apiKey,
                    systemPrompt: sysPrompt,
                    messages: apiHistory
                )
                for try await chunk in stream {
                    guard let self else { break }
                    if let idx = self.aiMessages.firstIndex(where: { $0.id == targetID }) {
                        self.aiMessages[idx].content.append(chunk)
                        self.notifyChange()
                    }
                }
            } catch {
                if let self, let idx = self.aiMessages.firstIndex(where: { $0.id == targetID }) {
                    let prefix = self.aiMessages[idx].content.isEmpty ? "" : "\n\n"
                    self.aiMessages[idx].content.append("\(prefix)⚠️ \(error.localizedDescription)")
                }
            }
            self?.isAIStreaming = false
            self?.persistActiveAIConversation()
            self?.notifyChange()
        }
    }

    public func persistActiveAIConversation() {
        guard !aiMessages.isEmpty else { return }
        let titleRaw = aiMessages.first(where: { $0.role == .user })?.content ?? "AI Chat"
        let cleanTitle = String(titleRaw.replacingOccurrences(of: "\n", with: " ").prefix(48))
        let id = activeConversationID ?? UUID()
        activeConversationID = id
        let conv = AIConversation(id: id, title: cleanTitle, updatedAt: Date(), messages: aiMessages)
        aiConversations.removeAll { $0.id == id }
        aiConversations.insert(conv, at: 0)
        if aiConversations.count > 40 { aiConversations = Array(aiConversations.prefix(40)) }
        AIHistoryStore.saveConversations(aiConversations)
    }

    public func loadAIConversation(_ id: UUID) {
        guard let conv = aiConversations.first(where: { $0.id == id }) else { return }
        stopAIStreaming()
        activeConversationID = conv.id
        aiMessages = conv.messages
        notifyChange()
    }

    public func deleteAIConversation(_ id: UUID) {
        aiConversations.removeAll { $0.id == id }
        if activeConversationID == id {
            activeConversationID = nil
            aiMessages.removeAll()
        }
        AIHistoryStore.saveConversations(aiConversations)
        notifyChange()
    }

    public func addAIFavorite(title: String, prompt: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty && !p.isEmpty else { return }
        aiFavorites.append(AIFavoritePrompt(title: t, prompt: p))
        AIHistoryStore.saveFavorites(aiFavorites)
        notifyChange()
    }

    public func removeAIFavorite(_ id: UUID) {
        aiFavorites.removeAll { $0.id == id }
        AIHistoryStore.saveFavorites(aiFavorites)
        notifyChange()
    }

    public func runQuickAIAction(_ action: AIQuickAction) {
        let prompt = action.buildPrompt(selection: activeTab?.selectedText, diagnostics: diagnostics)
        sendAIMessage(prompt, includeContext: true)
    }

    public func stopAIStreaming() {
        aiStreamTask?.cancel()
        isAIStreaming = false
        notifyChange()
    }

    public func clearAIChat() {
        stopAIStreaming()
        activeConversationID = nil
        aiMessages.removeAll()
        notifyChange()
    }

    public func applyCodeToEditor(_ code: String, replaceSelection: Bool) {
        pendingEdit = EditorEditRequest(
            mode: replaceSelection ? .replaceSelectionOrInsert : .insertAtCursor,
            text: code
        )
        notifyChange()
    }

    // MARK: - Overleaf Cloud Integration

    public func setOverleafSession(_ session: OverleafSession, initialProjects: [OverleafProject]? = nil) {
        overleafSession = session
        overleafClient = OverleafClient(session: session)
        OverleafSessionStore.saveSession(session)
        if let list = initialProjects {
            overleafProjects = list
            overleafStatus = "Signed in (\(list.count) projects)"
        } else {
            overleafStatus = "Signed in to \(session.hostDisplayName)"
        }
        statusMessage = "Signed in to Overleaf\(session.email.map { " (\($0))" } ?? "")"
        notifyChange()
        if initialProjects == nil {
            Task { await refreshOverleafProjects() }
        }
    }

    public func signOutOverleaf() {
        overleafSession = nil
        overleafClient = nil
        overleafProjects = []
        overleafProjectTree = nil
        OverleafSessionStore.clearSession()
        overleafStatus = "Signed out of Overleaf"
        statusMessage = "Signed out of Overleaf"
        notifyChange()
    }

    public func setOverleafCompileMode(_ useOverleafCloud: Bool) {
        guard var binding = activeOverleafBinding, let dir = projectDirectory else { return }
        binding.compileOnOverleaf = useOverleafCloud
        binding.save(to: dir)
        activeOverleafBinding = binding
        statusMessage = useOverleafCloud ? "Build mode: Overleaf Cloud (F5)" : "Build mode: Local TeX (\(settings.texEngine.rawValue))"
        notifyChange()
    }

    public func setOverleafAutoPushOnSave(_ enabled: Bool) {
        guard var binding = activeOverleafBinding, let dir = projectDirectory else { return }
        binding.autoPushOnSave = enabled
        binding.save(to: dir)
        activeOverleafBinding = binding
        notifyChange()
    }

    private var lastOverleafSessionPromptAt: Date = .distantPast

    private func handleOverleafError(_ error: Error, context: String, allowAutoPrompt: Bool = true) {
        if case OverleafError.sessionExpired = error {
            overleafStatus = "Session expired — click Overleaf → Sign in"
            statusMessage = "Overleaf session expired — please sign in again"
            notifyChange()
            if allowAutoPrompt && Date().timeIntervalSince(lastOverleafSessionPromptAt) > 15 {
                lastOverleafSessionPromptAt = Date()
                onOverleafSessionExpired?()
            }
        } else {
            let msg = error.localizedDescription
            overleafStatus = "\(context): \(msg)"
            statusMessage = "Overleaf: \(msg)"
            notifyChange()
        }
    }

    public func refreshOverleafProjects() async {
        guard let client = overleafClient else {
            overleafStatus = "Sign in to Overleaf first"
            notifyChange()
            return
        }
        isOverleafBusy = true
        overleafStatus = "Loading Overleaf projects…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }
        do {
            let (projects, updatedSession) = try await client.fetchDashboard()
            overleafProjects = projects
            overleafSession = updatedSession
            OverleafSessionStore.saveSession(updatedSession)
            overleafStatus = "\(projects.count) project(s) on \(updatedSession.hostDisplayName)"
            statusMessage = "Loaded \(projects.count) Overleaf project(s)"
        } catch {
            handleOverleafError(error, context: "Refresh failed")
        }
    }

    private static func collectFiles(in directory: URL, extensions: Set<String>) -> [URL] {
        var found: [URL] = []
        guard let en = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return found }
        for case let url as URL in en {
            if extensions.contains(url.pathExtension.lowercased()) {
                found.append(url.standardizedFileURL)
            }
        }
        return found.sorted { $0.path < $1.path }
    }

    private func sanitizedWorkspaceName(_ project: OverleafProject) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let clean = project.name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let trimmed = String(clean).trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "OverleafProject" : String(trimmed.prefix(48))
        let shortID = String(project.id.suffix(6))
        return "\(base)-\(shortID)"
    }

    public func openOverleafProject(_ project: OverleafProject, destinationDirectory: URL? = nil) async {
        guard let client = overleafClient, let session = overleafSession else {
            statusMessage = "Sign in to Overleaf first"
            notifyChange()
            return
        }
        let targetDir = (destinationDirectory ?? Self.overleafWorkspacesDirectory.appendingPathComponent(sanitizedWorkspaceName(project), isDirectory: true)).standardizedFileURL

        isOverleafBusy = true
        overleafStatus = "Downloading \(project.name)…"
        statusMessage = "Downloading Overleaf project \"\(project.name)\"…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }

        do {
            let zipData = try await client.downloadProjectZip(projectID: project.id)
            try OverleafClient.extractZip(zipData, into: targetDir)

            // Fetch remote folder/doc tree for push uploads & rootDoc discovery
            let tree = try? await client.fetchProjectTree(projectID: project.id)
            let rootPath = tree?.rootDocRelativePath()

            let existing = OverleafProjectBinding.load(from: targetDir)
            let binding = OverleafProjectBinding(
                projectID: project.id,
                projectName: project.name,
                baseURL: session.baseURL,
                rootDocPath: rootPath ?? existing?.rootDocPath,
                lastSyncedAt: Date(),
                autoPushOnSave: existing?.autoPushOnSave ?? true,
                compileOnOverleaf: existing?.compileOnOverleaf ?? true
            )
            binding.save(to: targetDir)

            setProjectDirectory(targetDir)
            activeOverleafBinding = binding
            overleafProjectTree = tree

            // Open the project's root .tex document (or main.tex / first .tex)
            let candidateURL: URL? = {
                if let rp = binding.rootDocPath {
                    let u = targetDir.appendingPathComponent(rp)
                    if FileManager.default.fileExists(atPath: u.path) { return u }
                }
                let mainTex = targetDir.appendingPathComponent("main.tex")
                if FileManager.default.fileExists(atPath: mainTex.path) { return mainTex }
                if let firstTex = Self.collectFiles(in: targetDir, extensions: ["tex"]).first { return firstTex }
                return nil
            }()
            if let openURL = candidateURL {
                openFile(openURL)
            }

            let updatedSess = await client.currentSessionSnapshot()
            overleafSession = updatedSess
            OverleafSessionStore.saveSession(updatedSess)

            overleafStatus = "Synced \(project.name)"
            statusMessage = "Opened Overleaf project \"\(project.name)\" — press F5 to build PDF on Overleaf"
        } catch {
            handleOverleafError(error, context: "Open failed")
        }
    }

    private func relativePathInProject(for fileURL: URL) -> String? {
        guard let dir = projectDirectory?.standardizedFileURL else { return nil }
        let filePath = fileURL.standardizedFileURL.path
        let prefix = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
        guard filePath.hasPrefix(prefix) else { return nil }
        let rel = String(filePath.dropFirst(prefix.count))
        return rel.isEmpty ? nil : rel
    }

    private func ensureOverleafTree(client: OverleafClient, projectID: String) async throws -> OverleafProjectTree {
        if let cached = overleafProjectTree { return cached }
        let fetched = try await client.fetchProjectTree(projectID: projectID)
        overleafProjectTree = fetched
        return fetched
    }

    @discardableResult
    public func pushFileToOverleaf(_ fileURL: URL) async -> Bool {
        guard let client = overleafClient,
              let binding = activeOverleafBinding,
              let relPath = relativePathInProject(for: fileURL) else {
            return false
        }
        guard relPath != OverleafProjectBinding.metadataFileName else { return false }
        guard let data = try? Data(contentsOf: fileURL) else { return false }

        isOverleafBusy = true
        overleafStatus = "Pushing \(fileURL.lastPathComponent)…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }

        do {
            let tree = try await ensureOverleafTree(client: client, projectID: binding.projectID)
            let updatedTree = try await client.uploadFile(
                projectID: binding.projectID,
                tree: tree,
                relativePath: relPath,
                fileData: data
            )
            overleafProjectTree = updatedTree
            overleafPendingUploadPaths.remove(relPath)

            var updatedBinding = binding
            updatedBinding.lastSyncedAt = Date()
            if let dir = projectDirectory { updatedBinding.save(to: dir) }
            activeOverleafBinding = updatedBinding

            let snap = await client.currentSessionSnapshot()
            overleafSession = snap
            OverleafSessionStore.saveSession(snap)

            overleafStatus = "Synced \(fileURL.lastPathComponent) → Overleaf"
            statusMessage = "Synced \(fileURL.lastPathComponent) to Overleaf"
            return true
        } catch {
            handleOverleafError(error, context: "Push failed", allowAutoPrompt: false)
            return false
        }
    }

    @discardableResult
    public func pushAllModifiedToOverleaf(forceAllSourceFiles: Bool = false) async -> Int {
        guard let client = overleafClient,
              let binding = activeOverleafBinding,
              let dir = projectDirectory else {
            statusMessage = "Open an Overleaf project first"
            notifyChange()
            return 0
        }

        // Flush any dirty open tabs inside this project first
        for tab in tabs where tab.isDirty {
            if let u = tab.fileURL, let rel = relativePathInProject(for: u) {
                try? DocumentEncoding.write(tab.content, to: u, encoding: tab.encoding)
                tab.isDirty = false
                tab.lastDiskModDate = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                pendingConflictTabIDs.remove(tab.id)
                overleafPendingUploadPaths.insert(rel)
            }
        }

        var pathsToPush = overleafPendingUploadPaths
        if forceAllSourceFiles {
            let pushExts: Set<String> = ["tex", "bib", "sty", "cls", "bst", "tikz", "txt", "md", "png", "jpg", "jpeg", "svg", "eps"]
            for url in Self.collectFiles(in: dir, extensions: pushExts) {
                if let rel = relativePathInProject(for: url) {
                    pathsToPush.insert(rel)
                }
            }
        }
        pathsToPush.remove(OverleafProjectBinding.metadataFileName)
        guard !pathsToPush.isEmpty else { return 0 }

        isOverleafBusy = true
        overleafStatus = "Pushing \(pathsToPush.count) file(s) to Overleaf…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }

        do {
            var tree = try await ensureOverleafTree(client: client, projectID: binding.projectID)
            var pushed = 0
            for rel in pathsToPush.sorted() {
                let fileURL = dir.appendingPathComponent(rel)
                guard let data = try? Data(contentsOf: fileURL) else { continue }
                tree = try await client.uploadFile(
                    projectID: binding.projectID,
                    tree: tree,
                    relativePath: rel,
                    fileData: data
                )
                overleafPendingUploadPaths.remove(rel)
                pushed += 1
            }
            overleafProjectTree = tree
            var updatedBinding = binding
            updatedBinding.lastSyncedAt = Date()
            updatedBinding.save(to: dir)
            activeOverleafBinding = updatedBinding

            let snap = await client.currentSessionSnapshot()
            overleafSession = snap
            OverleafSessionStore.saveSession(snap)

            overleafStatus = "Pushed \(pushed) file(s) to Overleaf"
            statusMessage = "Pushed \(pushed) file(s) to Overleaf"
            return pushed
        } catch {
            handleOverleafError(error, context: "Push failed")
            return 0
        }
    }

    public func pullFromOverleaf() async {
        guard let client = overleafClient,
              let binding = activeOverleafBinding,
              let dir = projectDirectory else {
            statusMessage = "Open an Overleaf project first"
            notifyChange()
            return
        }

        isOverleafBusy = true
        overleafStatus = "Pulling latest from Overleaf…"
        statusMessage = "Pulling latest files from Overleaf \"\(binding.projectName)\"…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }

        do {
            let zipData = try await client.downloadProjectZip(projectID: binding.projectID)
            try OverleafClient.extractZip(zipData, into: dir)
            overleafProjectTree = try? await client.fetchProjectTree(projectID: binding.projectID)
            overleafPendingUploadPaths.removeAll()

            // Reload clean open tabs in this project from disk
            for tab in tabs where !tab.isDirty {
                if let u = tab.fileURL, relativePathInProject(for: u) != nil {
                    reloadTabFromDisk(tab, announce: false)
                }
            }
            var updatedBinding = binding
            updatedBinding.lastSyncedAt = Date()
            if let rootPath = overleafProjectTree?.rootDocRelativePath() {
                updatedBinding.rootDocPath = rootPath
            }
            updatedBinding.save(to: dir)
            activeOverleafBinding = updatedBinding

            refreshFileTree()
            scheduleStructureParse(immediate: true)
            overleafStatus = "Pulled latest from Overleaf"
            statusMessage = "Pulled latest changes from Overleaf (\(binding.projectName))"
        } catch {
            handleOverleafError(error, context: "Pull failed")
        }
    }

    public func compileOnOverleafCloud() async {
        guard !isBuilding else { return }
        guard let client = overleafClient else {
            statusMessage = "Sign in to Overleaf first to build on Overleaf Cloud"
            notifyChange()
            onOverleafSessionExpired?()
            return
        }
        guard let binding = activeOverleafBinding, let dir = projectDirectory else {
            statusMessage = "Open an Overleaf project first"
            notifyChange()
            return
        }

        isBuilding = true
        buildLog = "☁ Syncing changes & compiling \"\(binding.projectName)\" on Overleaf (\(binding.baseURL))…\n\n"
        statusMessage = "Syncing & building on Overleaf…"
        overleafStatus = "Building on Overleaf…"
        notifyChange()

        // 1. Save dirty open tabs and push modified files to Overleaf before compiling
        for tab in tabs where tab.isDirty {
            if let u = tab.fileURL, let rel = relativePathInProject(for: u) {
                try? DocumentEncoding.write(tab.content, to: u, encoding: tab.encoding)
                tab.isDirty = false
                tab.lastDiskModDate = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                pendingConflictTabIDs.remove(tab.id)
                overleafPendingUploadPaths.insert(rel)
            }
        }

        do {
            if !overleafPendingUploadPaths.isEmpty {
                var tree = try await ensureOverleafTree(client: client, projectID: binding.projectID)
                let pending = overleafPendingUploadPaths.sorted()
                for rel in pending {
                    let fileURL = dir.appendingPathComponent(rel)
                    guard let data = try? Data(contentsOf: fileURL) else { continue }
                    buildLog += "↑ Uploading \(rel)…\n"
                    notifyChange()
                    tree = try await client.uploadFile(
                        projectID: binding.projectID,
                        tree: tree,
                        relativePath: rel,
                        fileData: data
                    )
                    overleafPendingUploadPaths.remove(rel)
                }
                overleafProjectTree = tree
                buildLog += "✓ Synced \(pending.count) modified file(s).\n\n"
                notifyChange()
            }

            buildLog += "⚙ Compiling on Overleaf CLSI…\n"
            notifyChange()

            let baseName: String = {
                if let rp = binding.rootDocPath {
                    return ((rp as NSString).lastPathComponent as NSString).deletingPathExtension
                }
                if let root = structure.rootFileURL {
                    return root.deletingPathExtension().lastPathComponent
                }
                return "overleaf_output"
            }()

            let result = try await client.compileProject(
                projectID: binding.projectID,
                outputDirectory: dir,
                pdfOutputBaseName: baseName
            )

            isBuilding = false
            lastBuildSucceeded = result.succeeded
            lastBuildDuration = result.duration
            if !result.logText.isEmpty {
                buildLog += "\n--- Overleaf Compiler Log ---\n" + result.logText
            } else {
                buildLog += "\nOverleaf compile finished with status: \(result.status)\n"
            }
            buildDiagnostics = result.diagnostics
            refreshMergedDiagnostics()
            syncTeX.invalidateCache()

            if let pdf = result.pdfURL {
                pdfURL = pdf
                pdfReloadToken = UUID()
                showPDFPreview = true
            }

            let snap = await client.currentSessionSnapshot()
            overleafSession = snap
            OverleafSessionStore.saveSession(snap)

            var updatedBinding = binding
            updatedBinding.lastSyncedAt = Date()
            updatedBinding.save(to: dir)
            activeOverleafBinding = updatedBinding

            let secStr = String(format: "%.2fs", result.duration)
            if result.succeeded {
                overleafStatus = "Built on Overleaf in \(secStr)"
                statusMessage = "☁ Overleaf built PDF in \(secStr)" + (warningCount > 0 ? " (\(warningCount) warnings)" : "")
            } else {
                showDiagnostics = true
                overleafStatus = "Build failed (\(result.status))"
                statusMessage = "☁ Overleaf build failed (\(errorCount) errors) in \(secStr)"
            }
            refreshFileTree()
            notifyChange()
        } catch {
            isBuilding = false
            lastBuildSucceeded = false
            buildLog += "\nERROR: \(error.localizedDescription)\n"
            showDiagnostics = true
            handleOverleafError(error, context: "Build failed")
        }
    }

    @discardableResult
    public func cloneOverleafViaGitToken(projectIDOrURL: String, gitToken: String, destination: URL) async -> Bool {
        OverleafSessionStore.saveGitToken(gitToken)
        isOverleafBusy = true
        overleafStatus = "Cloning via Overleaf Git Bridge…"
        statusMessage = "Cloning Overleaf Git repository…"
        notifyChange()
        defer {
            isOverleafBusy = false
            notifyChange()
        }

        let (ok, output) = await OverleafClient.cloneWithGitToken(
            projectIDOrURL: projectIDOrURL,
            gitToken: gitToken,
            destinationDirectory: destination
        )
        if ok {
            setProjectDirectory(destination)
            let mainTex = destination.appendingPathComponent("main.tex")
            if FileManager.default.fileExists(atPath: mainTex.path) {
                openFile(mainTex)
            } else if let firstTex = Self.collectFiles(in: destination, extensions: ["tex"]).first {
                openFile(firstTex)
            }
            overleafStatus = "Cloned via Overleaf Git Bridge"
            statusMessage = "Cloned Overleaf repository → \(destination.lastPathComponent)"
            return true
        } else {
            overleafStatus = "Git clone failed"
            statusMessage = "Overleaf Git clone failed: \(output.prefix(120))"
            return false
        }
    }

    private func extractContextWindow(from text: String, aroundLine: Int, radius: Int) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard !lines.isEmpty else { return "" }
        let start = max(0, aroundLine - 1 - radius)
        let end = min(lines.count, aroundLine - 1 + radius)
        return lines[start..<end].joined(separator: "\n")
    }
}

// MARK: - Canonical TeXstudio macOS Keyboard Shortcut Reference

public struct TeXstudioShortcutEntry: Equatable, Sendable {
    public let category: String
    public let action: String
    public let shortcut: String

    public init(category: String, action: String, shortcut: String) {
        self.category = category
        self.action = action
        self.shortcut = shortcut
    }
}

public enum TeXstudioShortcutCatalog {
    public static let all: [TeXstudioShortcutEntry] = [
        // Build & Tools
        .init(category: "Build & Tools", action: "Build & View (Compile + Forward Sync)", shortcut: "F5  /  F1"),
        .init(category: "Build & Tools", action: "Compile", shortcut: "F6"),
        .init(category: "Build & Tools", action: "View PDF / Forward Sync", shortcut: "F7  /  ⌘J"),
        .init(category: "Build & Tools", action: "Bibliography (BibTeX / Biber)", shortcut: "F8"),
        .init(category: "Build & Tools", action: "Glossary (makeglossaries)", shortcut: "F9"),
        .init(category: "Build & Tools", action: "Stop Compilation", shortcut: "⌘."),
        .init(category: "Build & Tools", action: "Check Spelling", shortcut: "⇧⌘F7"),
        .init(category: "Build & Tools", action: "Run Custom User Command", shortcut: "⌥⇧F1"),
        .init(category: "Build & Tools", action: "Run User Macros 1–10", shortcut: "⇧F1 – ⇧F10"),

        // LaTeX Formatting & Environments
        .init(category: "LaTeX", action: "Boldface (\\textbf{})", shortcut: "⌘B"),
        .init(category: "LaTeX", action: "Italics (\\textit{})", shortcut: "⌘I"),
        .init(category: "LaTeX", action: "Emphasis (\\emph{})", shortcut: "⇧⌘E"),
        .init(category: "LaTeX", action: "Typewriter (\\texttt{})", shortcut: "⇧⌘T"),
        .init(category: "LaTeX", action: "Small Caps (\\textsc{})", shortcut: "⇧⌘C"),
        .init(category: "LaTeX", action: "Sans Serif (\\textsf{})", shortcut: "⇧⌘A"),
        .init(category: "LaTeX", action: "Insert \\begin{env}…\\end{env}", shortcut: "⌘E"),
        .init(category: "LaTeX", action: "Insert \\item", shortcut: "⇧⌘I"),
        .init(category: "LaTeX", action: "Insert Newline (\\\\)", shortcut: "⌘↩"),
        .init(category: "LaTeX", action: "Close Latest Open Environment / Delimiter", shortcut: "⌥↩"),
        .init(category: "LaTeX", action: "Inline Preview (Math / TikZ / Image)", shortcut: "⌥P  /  ⌥⌘P"),
        .init(category: "LaTeX", action: "Rename Enclosing Environment", shortcut: "⌥⌘R"),
        .init(category: "LaTeX", action: "Insert Graphic…", shortcut: "⌥⌘G"),

        // Math
        .init(category: "Math", action: "Inline Math ($…$)", shortcut: "⇧⌘M"),
        .init(category: "Math", action: "Display Math (\\[…\\])", shortcut: "⌥⇧M"),
        .init(category: "Math", action: "Fraction (\\frac{}{})", shortcut: "⌥⇧F"),
        .init(category: "Math", action: "Square Root (\\sqrt{})", shortcut: "⌥⇧Q"),
        .init(category: "Math", action: "Subscript (_{})", shortcut: "⇧⌘D"),
        .init(category: "Math", action: "Superscript (^{})", shortcut: "⇧⌘U"),
        .init(category: "Math", action: "Equation Environment", shortcut: "⇧⌘N"),
        .init(category: "Math", action: "Autosize \\left / \\right", shortcut: "⇧⌘L  /  ⇧⌘R"),

        // Editing & Comments
        .init(category: "Editing", action: "Toggle Comment (%)", shortcut: "⌘T  /  ⌘/"),
        .init(category: "Editing", action: "Uncomment Selection", shortcut: "⌘U"),
        .init(category: "Editing", action: "Delete Line", shortcut: "⌘K"),
        .init(category: "Editing", action: "Duplicate Line", shortcut: "⌥⌘D"),
        .init(category: "Editing", action: "Move Line Up / Down", shortcut: "⌥↑  /  ⌥↓"),
        .init(category: "Editing", action: "Expand Selection to Word", shortcut: "⌘D"),
        .init(category: "Editing", action: "Paste as LaTeX (Escaped)", shortcut: "⇧⌘V"),
        .init(category: "Editing", action: "Trigger Autocomplete", shortcut: "⌃Space"),
        .init(category: "Editing", action: "Next / Previous Placeholder", shortcut: "Tab / ⌃Tab  /  ⌃⇧Tab"),
        .init(category: "Editing", action: "Remove All Placeholders", shortcut: "⇧⌘K"),
        .init(category: "Editing", action: "Toggle Code Fold at Cursor", shortcut: "⌥⌘["),

        // Search, Navigation & Bookmarks
        .init(category: "Navigation", action: "Find / Replace", shortcut: "⌘F  /  ⌘R"),
        .init(category: "Navigation", action: "Find Next / Previous", shortcut: "⌘G / F3  /  ⇧⌘G / ⇧F3"),
        .init(category: "Navigation", action: "Find in Files", shortcut: "⇧⌘F"),
        .init(category: "Navigation", action: "Go to Line…", shortcut: "⌘L"),
        .init(category: "Navigation", action: "Jump to Definition", shortcut: "⌥⌘F  /  ⌃⌘D  /  ⌘+Click"),
        .init(category: "Navigation", action: "Next / Previous Compile Error", shortcut: "⌃⇧↓ / ⌘'  /  ⌃⇧↑ / ⇧⌘'"),
        .init(category: "Navigation", action: "Navigate Back / Forward", shortcut: "⌃⌘[  /  ⌃⌘]"),
        .init(category: "Navigation", action: "Toggle Bookmark", shortcut: "⇧⌘B"),
        .init(category: "Navigation", action: "Set / Jump to Bookmark 1–9", shortcut: "⇧⌘1–9  /  ⌘1–9"),
        .init(category: "Navigation", action: "Previous / Next Open Tab", shortcut: "⌘PgUp / ⇧⌘[  /  ⌘PgDn / ⇧⌘]"),
        .init(category: "Navigation", action: "Focus Editor / Focus PDF Viewer", shortcut: "⌥⌘←  /  ⌥⌘→"),

        // View & Panels
        .init(category: "View & Panels", action: "Toggle Sidebar", shortcut: "⌘\\"),
        .init(category: "View & Panels", action: "Toggle PDF Preview", shortcut: "⌥⌘V"),
        .init(category: "View & Panels", action: "Toggle Diagnostics & Terminal", shortcut: "⌥⌘L"),
        .init(category: "View & Panels", action: "Toggle AI Assistant", shortcut: "⌥⌘A"),
        .init(category: "View & Panels", action: "AI: Polish Selection / Fix Error", shortcut: "⇧⌘P  /  ⌥⌘E"),
        .init(category: "View & Panels", action: "Editor Zoom In / Out / Reset", shortcut: "⌘+ (=)  /  ⌘-  /  ⌘0"),
        .init(category: "View & Panels", action: "Left Panel Font Size In / Out / Reset", shortcut: "⌥⌘+ (=)  /  ⌥⌘-  /  ⌥⌘0"),
        .init(category: "View & Panels", action: "Tab Title Font Size In / Out / Reset", shortcut: "⌃⌘+ (=)  /  ⌃⌘-  /  ⌃⌘0"),
        .init(category: "View & Panels", action: "PDF Presentation Mode", shortcut: "⌃⌘P"),
        .init(category: "View & Panels", action: "Close Active Popup / Panel", shortcut: "Esc")
    ]
}
