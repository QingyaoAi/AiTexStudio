import AppKit
import AiTexStudioCore

struct LatexMathSymbol {
    let glyph: String
    let command: String
    let category: String
    let keywords: String
}

@MainActor
final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let project: ProjectModel
    var onOpenFolder: (() -> Void)?
    var onRequestOverleafSignIn: (() -> Void)?
    var onRequestOverleafGitClone: (() -> Void)?

    private let segmented = NSSegmentedControl()
    private let sectionTitleLabel = NSTextField(labelWithString: "Outline")

    // 0: Outline
    private let outlineTable = NSTableView()
    private let outlineContainer = NSScrollView()

    // 1: Files
    private let filesOutline = NSOutlineView()
    private let filesContainer = NSView()
    private let folderTitleLabel = NSTextField(labelWithString: "No Folder Open")

    // 2: Project Find & Replace
    private let searchContainer = NSView()
    private let searchField = NSSearchField()
    private let replaceField = NSTextField()
    private let caseCheck = NSButton(checkboxWithTitle: "Aa", target: nil, action: nil)
    private let regexCheck = NSButton(checkboxWithTitle: ".*", target: nil, action: nil)
    private let replaceAllBtn = NSButton(title: "Replace All", target: nil, action: nil)
    private let searchCountLabel = NSTextField(labelWithString: "")
    private let searchTable = NSTableView()

    // 3: Math Symbol Panel
    private let symbolsContainer = NSView()
    private let symbolFilterField = NSSearchField()
    private let symbolCategoryPopup = NSPopUpButton()
    private let symbolsTable = NSTableView()
    private var filteredSymbols: [LatexMathSymbol] = []

    // 4: Git Version Control
    private let gitContainer = NSView()
    private let gitBranchLabel = NSTextField(labelWithString: "Not a Git repo")
    private let gitCommitField = NSTextField()
    private let gitCommitBtn = NSButton(title: "Stage All & Commit", target: nil, action: nil)
    private let gitDiffBtn = NSButton(title: "Diff", target: nil, action: nil)
    private let gitHistoryTitleLabel = NSTextField(labelWithString: "RECENT COMMITS")
    private let gitChangesTable = NSTableView()
    private let gitCommitsTable = NSTableView()
    private var diffWindowController: DiffViewerWindowController?

    // 5: Templates
    private let templatesTable = NSTableView()
    private let templatesContainer = NSScrollView()

    // 6: Overleaf Cloud Projects
    private let overleafContainer = NSView()
    private let overleafSignedOutView = NSStackView()
    private let overleafSignedOutTitle = NSTextField(labelWithString: "Overleaf Cloud")
    private let overleafSignedOutDesc = NSTextField(wrappingLabelWithString: "Sign in to Overleaf (or your institutional server) to open projects, edit locally in AiTexStudio, and compile PDFs directly on Overleaf.")
    private let overleafSignedInView = NSView()
    private let overleafAccountLabel = NSTextField(labelWithString: "")
    private let overleafActiveCard = NSView()
    private let overleafActiveTitle = NSTextField(labelWithString: "")
    private let overleafPullBtn = NSButton(title: "Pull", target: nil, action: nil)
    private let overleafPushBtn = NSButton(title: "Push", target: nil, action: nil)
    private let overleafBuildBtn = NSButton(title: "Build PDF", target: nil, action: nil)
    private let overleafCloudBuildCheck = NSButton(checkboxWithTitle: "Build PDF on Overleaf (F5)", target: nil, action: nil)
    private let overleafAutoPushCheck = NSButton(checkboxWithTitle: "Auto-sync file on Save (⌘S)", target: nil, action: nil)
    private let overleafFilterField = NSSearchField()
    private let overleafProjectsTable = NSTableView()
    private let overleafStatusLabel = NSTextField(labelWithString: "")
    private var filteredOverleafProjects: [OverleafProject] = []

    private let indexFooterLabel = NSTextField(labelWithString: "")

    private static let allSymbols: [LatexMathSymbol] = [
        // Greek lowercase & uppercase
        LatexMathSymbol(glyph: "α", command: "\\alpha", category: "Greek", keywords: "alpha"),
        LatexMathSymbol(glyph: "β", command: "\\beta", category: "Greek", keywords: "beta"),
        LatexMathSymbol(glyph: "γ", command: "\\gamma", category: "Greek", keywords: "gamma"),
        LatexMathSymbol(glyph: "δ", command: "\\delta", category: "Greek", keywords: "delta"),
        LatexMathSymbol(glyph: "ϵ", command: "\\epsilon", category: "Greek", keywords: "epsilon"),
        LatexMathSymbol(glyph: "ε", command: "\\varepsilon", category: "Greek", keywords: "varepsilon"),
        LatexMathSymbol(glyph: "ζ", command: "\\zeta", category: "Greek", keywords: "zeta"),
        LatexMathSymbol(glyph: "η", command: "\\eta", category: "Greek", keywords: "eta"),
        LatexMathSymbol(glyph: "θ", command: "\\theta", category: "Greek", keywords: "theta"),
        LatexMathSymbol(glyph: "λ", command: "\\lambda", category: "Greek", keywords: "lambda"),
        LatexMathSymbol(glyph: "μ", command: "\\mu", category: "Greek", keywords: "mu"),
        LatexMathSymbol(glyph: "ν", command: "\\nu", category: "Greek", keywords: "nu"),
        LatexMathSymbol(glyph: "ξ", command: "\\xi", category: "Greek", keywords: "xi"),
        LatexMathSymbol(glyph: "π", command: "\\pi", category: "Greek", keywords: "pi"),
        LatexMathSymbol(glyph: "ρ", command: "\\rho", category: "Greek", keywords: "rho"),
        LatexMathSymbol(glyph: "σ", command: "\\sigma", category: "Greek", keywords: "sigma"),
        LatexMathSymbol(glyph: "τ", command: "\\tau", category: "Greek", keywords: "tau"),
        LatexMathSymbol(glyph: "φ", command: "\\phi", category: "Greek", keywords: "phi"),
        LatexMathSymbol(glyph: "ϕ", command: "\\varphi", category: "Greek", keywords: "varphi"),
        LatexMathSymbol(glyph: "χ", command: "\\chi", category: "Greek", keywords: "chi"),
        LatexMathSymbol(glyph: "ψ", command: "\\psi", category: "Greek", keywords: "psi"),
        LatexMathSymbol(glyph: "ω", command: "\\omega", category: "Greek", keywords: "omega"),
        LatexMathSymbol(glyph: "Γ", command: "\\Gamma", category: "Greek", keywords: "Gamma"),
        LatexMathSymbol(glyph: "Δ", command: "\\Delta", category: "Greek", keywords: "Delta"),
        LatexMathSymbol(glyph: "Θ", command: "\\Theta", category: "Greek", keywords: "Theta"),
        LatexMathSymbol(glyph: "Λ", command: "\\Lambda", category: "Greek", keywords: "Lambda"),
        LatexMathSymbol(glyph: "Σ", command: "\\Sigma", category: "Greek", keywords: "Sigma"),
        LatexMathSymbol(glyph: "Φ", command: "\\Phi", category: "Greek", keywords: "Phi"),
        LatexMathSymbol(glyph: "Ψ", command: "\\Psi", category: "Greek", keywords: "Psi"),
        LatexMathSymbol(glyph: "Ω", command: "\\Omega", category: "Greek", keywords: "Omega"),
        // Operators & Calculus
        LatexMathSymbol(glyph: "∑", command: "\\sum_{i=1}^{n}", category: "Operators", keywords: "sum summation"),
        LatexMathSymbol(glyph: "∏", command: "\\prod_{i=1}^{n}", category: "Operators", keywords: "prod product"),
        LatexMathSymbol(glyph: "∫", command: "\\int_{a}^{b}", category: "Operators", keywords: "int integral"),
        LatexMathSymbol(glyph: "∬", command: "\\iint", category: "Operators", keywords: "double integral"),
        LatexMathSymbol(glyph: "∮", command: "\\oint", category: "Operators", keywords: "contour integral"),
        LatexMathSymbol(glyph: "∂", command: "\\partial", category: "Operators", keywords: "partial derivative"),
        LatexMathSymbol(glyph: "∇", command: "\\nabla", category: "Operators", keywords: "nabla gradient"),
        LatexMathSymbol(glyph: "∞", command: "\\infty", category: "Operators", keywords: "infinity"),
        LatexMathSymbol(glyph: "±", command: "\\pm", category: "Operators", keywords: "plus minus"),
        LatexMathSymbol(glyph: "×", command: "\\times", category: "Operators", keywords: "times cross"),
        LatexMathSymbol(glyph: "·", command: "\\cdot", category: "Operators", keywords: "cdot dot"),
        LatexMathSymbol(glyph: "⊗", command: "\\otimes", category: "Operators", keywords: "tensor otimes"),
        LatexMathSymbol(glyph: "⊕", command: "\\oplus", category: "Operators", keywords: "oplus direct sum"),
        LatexMathSymbol(glyph: "∘", command: "\\circ", category: "Operators", keywords: "compose circle"),
        LatexMathSymbol(glyph: "√", command: "\\sqrt{}", category: "Operators", keywords: "sqrt root"),
        LatexMathSymbol(glyph: "a/b", command: "\\frac{}{}", category: "Operators", keywords: "fraction frac"),
        LatexMathSymbol(glyph: "arg", command: "\\arg\\max_{}", category: "Operators", keywords: "argmax"),
        // Relations & Logic
        LatexMathSymbol(glyph: "≤", command: "\\leq", category: "Relations", keywords: "less equal leq"),
        LatexMathSymbol(glyph: "≥", command: "\\geq", category: "Relations", keywords: "greater equal geq"),
        LatexMathSymbol(glyph: "≠", command: "\\neq", category: "Relations", keywords: "not equal neq"),
        LatexMathSymbol(glyph: "≈", command: "\\approx", category: "Relations", keywords: "approx approximately"),
        LatexMathSymbol(glyph: "≡", command: "\\equiv", category: "Relations", keywords: "equivalent equiv"),
        LatexMathSymbol(glyph: "∝", command: "\\propto", category: "Relations", keywords: "proportional"),
        LatexMathSymbol(glyph: "∼", command: "\\sim", category: "Relations", keywords: "sim distribution"),
        LatexMathSymbol(glyph: "∈", command: "\\in", category: "Relations", keywords: "in element member"),
        LatexMathSymbol(glyph: "∉", command: "\\notin", category: "Relations", keywords: "not in"),
        LatexMathSymbol(glyph: "⊂", command: "\\subset", category: "Relations", keywords: "subset"),
        LatexMathSymbol(glyph: "⊆", command: "\\subseteq", category: "Relations", keywords: "subseteq"),
        LatexMathSymbol(glyph: "∪", command: "\\cup", category: "Relations", keywords: "union cup"),
        LatexMathSymbol(glyph: "∩", command: "\\cap", category: "Relations", keywords: "intersection cap"),
        LatexMathSymbol(glyph: "∀", command: "\\forall", category: "Relations", keywords: "forall universal"),
        LatexMathSymbol(glyph: "∃", command: "\\exists", category: "Relations", keywords: "exists existential"),
        LatexMathSymbol(glyph: "⊥", command: "\\perp", category: "Relations", keywords: "orthogonal perp"),
        LatexMathSymbol(glyph: "∅", command: "\\emptyset", category: "Relations", keywords: "empty set"),
        // Arrows
        LatexMathSymbol(glyph: "→", command: "\\rightarrow", category: "Arrows", keywords: "right arrow to"),
        LatexMathSymbol(glyph: "←", command: "\\leftarrow", category: "Arrows", keywords: "left arrow"),
        LatexMathSymbol(glyph: "↔", command: "\\leftrightarrow", category: "Arrows", keywords: "leftrightarrow"),
        LatexMathSymbol(glyph: "⇒", command: "\\Rightarrow", category: "Arrows", keywords: "implies Rightarrow"),
        LatexMathSymbol(glyph: "⇔", command: "\\Leftrightarrow", category: "Arrows", keywords: "iff equivalence"),
        LatexMathSymbol(glyph: "↦", command: "\\mapsto", category: "Arrows", keywords: "mapsto function"),
        LatexMathSymbol(glyph: "↪", command: "\\hookrightarrow", category: "Arrows", keywords: "injection hook"),
        LatexMathSymbol(glyph: "↑", command: "\\uparrow", category: "Arrows", keywords: "uparrow"),
        LatexMathSymbol(glyph: "↓", command: "\\downarrow", category: "Arrows", keywords: "downarrow"),
        // Sets, Delimiters & Sets/Fonts
        LatexMathSymbol(glyph: "ℝ", command: "\\mathbb{R}", category: "Sets & Accents", keywords: "real numbers mathbb R"),
        LatexMathSymbol(glyph: "𝔼", command: "\\mathbb{E}", category: "Sets & Accents", keywords: "expectation E"),
        LatexMathSymbol(glyph: "ℕ", command: "\\mathbb{N}", category: "Sets & Accents", keywords: "natural numbers N"),
        LatexMathSymbol(glyph: "ℤ", command: "\\mathbb{Z}", category: "Sets & Accents", keywords: "integers Z"),
        LatexMathSymbol(glyph: "ℒ", command: "\\mathcal{L}", category: "Sets & Accents", keywords: "loss mathcal L"),
        LatexMathSymbol(glyph: "‖x‖", command: "\\left\\| \\right\\|", category: "Sets & Accents", keywords: "norm double bar"),
        LatexMathSymbol(glyph: "⟨x⟩", command: "\\langle , \\rangle", category: "Sets & Accents", keywords: "inner product angle"),
        LatexMathSymbol(glyph: "x̂", command: "\\hat{}", category: "Sets & Accents", keywords: "hat estimator"),
        LatexMathSymbol(glyph: "x̃", command: "\\tilde{}", category: "Sets & Accents", keywords: "tilde"),
        LatexMathSymbol(glyph: "x̄", command: "\\bar{}", category: "Sets & Accents", keywords: "bar mean"),
        LatexMathSymbol(glyph: "𝐱", command: "\\mathbf{}", category: "Sets & Accents", keywords: "bold vector mathbf"),
        LatexMathSymbol(glyph: "⋯", command: "\\cdots", category: "Sets & Accents", keywords: "dots cdots"),
        LatexMathSymbol(glyph: "…", command: "\\ldots", category: "Sets & Accents", keywords: "ldots ellipsis")
    ]

    init(project: ProjectModel) {
        self.project = project
        self.filteredSymbols = Self.allSymbols
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var sidebarFontName: String {
        project.settings.sidebarFontName
    }

    private var sidebarFontSize: CGFloat {
        CGFloat(AppFontResolver.clampedUIFontSize(project.settings.sidebarFontSize))
    }

    private func sidebarFont(
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        monospacedDigits: Bool = false
    ) -> NSFont {
        AppFontResolver.font(
            named: sidebarFontName,
            size: size,
            weight: weight,
            monospacedDigits: monospacedDigits
        )
    }

    private func sidebarCodeFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        AppFontResolver.codeFont(forUIFontName: sidebarFontName, size: size, weight: weight)
    }

    var debugTypographySnapshot: (headerFont: NSFont?, footerFont: NSFont?, outlineRowHeight: CGFloat, filesRowHeight: CGFloat) {
        (sectionTitleLabel.font, indexFooterLabel.font, outlineTable.rowHeight, filesOutline.rowHeight)
    }

    /// Prevents AppKit's default label horizontal hugging (251) / compression resistance (750)
    /// and NSStackView clipping resistance (750) from locking the enclosing NSSplitView sidebar width.
    private func allowHorizontalResize(_ view: NSView) {
        view.setContentHuggingPriority(.init(200), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(249), for: .horizontal)
        if let stack = view as? NSStackView {
            stack.setHuggingPriority(.init(200), for: .horizontal)
            stack.setClippingResistancePriority(.init(200), for: .horizontal)
        }
    }

    func applyTypography() {
        let sz = sidebarFontSize
        let primaryFont = sidebarFont(size: sz, weight: .semibold)
        let primaryLineH = AppFontResolver.lineHeight(of: primaryFont)

        sectionTitleLabel.font = sidebarFont(size: max(8.5, sz - 1.5), weight: .semibold)
        folderTitleLabel.font = sidebarFont(size: max(9.0, sz - 0.5), weight: .semibold)
        indexFooterLabel.font = sidebarFont(size: max(8.5, sz - 2.0), weight: .regular, monospacedDigits: true)

        searchField.font = sidebarFont(size: max(9.0, sz - 0.5))
        replaceField.font = sidebarFont(size: max(9.0, sz - 0.5))
        caseCheck.font = sidebarFont(size: max(8.5, sz - 2.0))
        regexCheck.font = sidebarFont(size: max(8.5, sz - 2.0))
        replaceAllBtn.font = sidebarFont(size: max(8.5, sz - 2.0))
        searchCountLabel.font = sidebarFont(size: max(8.5, sz - 2.0), weight: .regular, monospacedDigits: true)

        symbolFilterField.font = sidebarFont(size: max(9.0, sz - 0.5))
        symbolCategoryPopup.font = sidebarFont(size: max(9.0, sz - 1.0))

        gitBranchLabel.font = sidebarCodeFont(size: max(9.0, sz - 1.0), weight: .semibold)
        gitCommitField.font = sidebarFont(size: max(9.0, sz - 0.5))
        gitCommitBtn.font = sidebarFont(size: max(9.0, sz - 1.5))
        gitDiffBtn.font = sidebarFont(size: max(9.0, sz - 1.5))
        gitHistoryTitleLabel.font = sidebarFont(size: max(8.0, sz - 2.5), weight: .semibold)

        overleafSignedOutTitle.font = sidebarFont(size: sz + 1.5, weight: .semibold)
        overleafSignedOutDesc.font = sidebarFont(size: max(9.0, sz - 1.0))
        overleafAccountLabel.font = sidebarFont(size: max(9.0, sz - 1.0), weight: .semibold)
        overleafActiveTitle.font = sidebarFont(size: max(9.0, sz - 0.5), weight: .semibold)
        overleafPullBtn.font = sidebarFont(size: max(9.0, sz - 1.5))
        overleafPushBtn.font = sidebarFont(size: max(9.0, sz - 1.5))
        overleafBuildBtn.font = sidebarFont(size: max(9.0, sz - 1.5))
        overleafCloudBuildCheck.font = sidebarFont(size: max(8.5, sz - 1.5))
        overleafAutoPushCheck.font = sidebarFont(size: max(8.5, sz - 1.5))
        overleafFilterField.font = sidebarFont(size: max(9.0, sz - 0.5))
        overleafStatusLabel.font = sidebarFont(size: max(8.5, sz - 2.0))

        let singleRowH = max(20, primaryLineH + 9)
        let searchLineH = AppFontResolver.lineHeight(of: sidebarCodeFont(size: max(8.5, sz - 1.5), weight: .semibold))
        let glyphLineH = AppFontResolver.lineHeight(of: sidebarFont(size: sz + 2.5, weight: .medium))
        let commitSubjH = AppFontResolver.lineHeight(of: sidebarFont(size: max(9.0, sz - 1.0), weight: .medium))
        let commitMetaH = AppFontResolver.lineHeight(of: sidebarCodeFont(size: max(8.0, sz - 2.5), weight: .regular))
        let tplSubH = AppFontResolver.lineHeight(of: sidebarFont(size: max(8.5, sz - 1.5)))
        let olMetaH = AppFontResolver.lineHeight(of: sidebarFont(size: max(8.0, sz - 2.5)))

        outlineTable.rowHeight = singleRowH
        filesOutline.rowHeight = singleRowH
        searchTable.rowHeight = max(32, searchLineH * 2 + 12)
        symbolsTable.rowHeight = max(24, glyphLineH + 10)
        gitChangesTable.rowHeight = singleRowH
        gitCommitsTable.rowHeight = max(28, commitSubjH + commitMetaH + 10)
        templatesTable.rowHeight = max(34, primaryLineH + tplSubH + 12)
        overleafProjectsTable.rowHeight = max(28, primaryLineH + olMetaH + 10)

        outlineTable.reloadData()
        filesOutline.reloadData()
        searchTable.reloadData()
        symbolsTable.reloadData()
        gitChangesTable.reloadData()
        gitCommitsTable.reloadData()
        templatesTable.reloadData()
        overleafProjectsTable.reloadData()
        view.needsLayout = true
    }

    override func loadView() {
        let root = NSVisualEffectView()
        root.material = .sidebar
        root.blendingMode = .behindWindow
        root.state = .followsWindowActiveState
        allowHorizontalResize(root)

        // 7-icon compact inspector switcher
        segmented.segmentCount = 7
        segmented.trackingMode = .selectOne
        segmented.segmentStyle = .automatic
        segmented.segmentDistribution = .fillEqually
        let tabsMeta: [(symbol: String, tip: String)] = [
            ("list.bullet.indent", "Document Outline"),
            ("folder", "Project Files"),
            ("magnifyingglass", "Find & Replace in Files (⇧⌘F)"),
            ("sum", "Math & LaTeX Symbols"),
            ("arrow.triangle.branch", "Git Version Control"),
            ("doc.badge.plus", "Document Templates"),
            ("cloud", "Overleaf Cloud Projects")
        ]
        for (i, meta) in tabsMeta.enumerated() {
            segmented.setImage(NSImage(systemSymbolName: meta.symbol, accessibilityDescription: meta.tip), forSegment: i)
            segmented.setToolTip(meta.tip, forSegment: i)
            segmented.setWidth(0, forSegment: i)
        }
        segmented.selectedSegment = 0
        segmented.target = self
        segmented.action = #selector(tabSwitched)
        segmented.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(segmented)

        sectionTitleLabel.font = NSFont.systemFont(ofSize: max(11.5, sidebarFontSize - 1.5), weight: .semibold)
        sectionTitleLabel.textColor = .secondaryLabelColor
        sectionTitleLabel.lineBreakMode = .byTruncatingTail
        sectionTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(sectionTitleLabel)

        let topSep = NSBox()
        topSep.boxType = .separator
        topSep.translatesAutoresizingMaskIntoConstraints = false

        // 0. Outline Table
        outlineTable.headerView = nil
        outlineTable.rowHeight = ceil(sidebarFontSize * 1.95)
        outlineTable.backgroundColor = .clear
        outlineTable.style = .sourceList
        outlineTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outlineTable.dataSource = self
        outlineTable.delegate = self
        outlineTable.action = #selector(outlineClicked)
        outlineTable.target = self
        let outCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("outline"))
        outCol.resizingMask = .autoresizingMask
        outlineTable.addTableColumn(outCol)

        outlineContainer.documentView = outlineTable
        outlineContainer.hasVerticalScroller = true
        outlineContainer.drawsBackground = false
        outlineContainer.translatesAutoresizingMaskIntoConstraints = false

        // 1. Files OutlineView
        buildFilesContainer()

        // 2. Project-Wide Find & Replace
        buildSearchContainer()

        // 3. Math Symbols Panel
        buildSymbolsContainer()

        // 4. Git Panel
        buildGitContainer()

        // 5. Templates Table
        templatesTable.headerView = nil
        templatesTable.rowHeight = ceil(sidebarFontSize * 3.45)
        templatesTable.backgroundColor = .clear
        templatesTable.style = .sourceList
        templatesTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        templatesTable.dataSource = self
        templatesTable.delegate = self
        templatesTable.action = #selector(templateClicked)
        templatesTable.target = self
        let tplCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("template"))
        tplCol.resizingMask = .autoresizingMask
        templatesTable.addTableColumn(tplCol)

        templatesContainer.documentView = templatesTable
        templatesContainer.hasVerticalScroller = true
        templatesContainer.drawsBackground = false
        templatesContainer.translatesAutoresizingMaskIntoConstraints = false

        // 6. Overleaf Cloud Projects Panel
        buildOverleafContainer()

        // Footer index stats
        let botSep = NSBox()
        botSep.boxType = .separator
        botSep.translatesAutoresizingMaskIntoConstraints = false

        indexFooterLabel.font = NSFont.monospacedDigitSystemFont(ofSize: max(11.5, sidebarFontSize - 2.0), weight: .regular)
        indexFooterLabel.textColor = .secondaryLabelColor
        indexFooterLabel.lineBreakMode = .byTruncatingTail
        indexFooterLabel.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(indexFooterLabel)

        root.addSubview(segmented)
        root.addSubview(sectionTitleLabel)
        root.addSubview(topSep)
        root.addSubview(outlineContainer)
        root.addSubview(filesContainer)
        root.addSubview(searchContainer)
        root.addSubview(symbolsContainer)
        root.addSubview(gitContainer)
        root.addSubview(templatesContainer)
        root.addSubview(overleafContainer)
        root.addSubview(botSep)
        root.addSubview(indexFooterLabel)

        NSLayoutConstraint.activate([
            segmented.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            segmented.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            segmented.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),

            sectionTitleLabel.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 5),
            sectionTitleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            sectionTitleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            topSep.topAnchor.constraint(equalTo: sectionTitleLabel.bottomAnchor, constant: 5),
            topSep.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            indexFooterLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            indexFooterLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            indexFooterLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -5),

            botSep.bottomAnchor.constraint(equalTo: indexFooterLabel.topAnchor, constant: -4),
            botSep.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            botSep.trailingAnchor.constraint(equalTo: root.trailingAnchor)
        ])

        for pane in [outlineContainer, filesContainer, searchContainer, symbolsContainer, gitContainer, templatesContainer, overleafContainer] {
            allowHorizontalResize(pane)
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: topSep.bottomAnchor),
                pane.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                pane.bottomAnchor.constraint(equalTo: botSep.topAnchor)
            ])
        }

        self.view = root
        applyTypography()
        tabSwitched()
        syncFromModel()
    }

    private func buildFilesContainer() {
        filesContainer.translatesAutoresizingMaskIntoConstraints = false
        folderTitleLabel.font = NSFont.systemFont(ofSize: max(12.5, sidebarFontSize - 0.5), weight: .semibold)
        folderTitleLabel.textColor = .secondaryLabelColor
        folderTitleLabel.lineBreakMode = .byTruncatingMiddle
        allowHorizontalResize(folderTitleLabel)

        let openFolderBtn = NSButton(image: NSImage(systemSymbolName: "folder.badge.plus", accessibilityDescription: "Open Folder")!, target: self, action: #selector(openFolderClicked))
        openFolderBtn.isBordered = false
        openFolderBtn.toolTip = "Open Project Folder (⇧⌘O)"

        let refreshBtn = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")!, target: self, action: #selector(refreshFilesClicked))
        refreshBtn.isBordered = false
        refreshBtn.toolTip = "Refresh File Tree"

        let filesHeader = NSStackView(views: [folderTitleLabel, NSView(), openFolderBtn, refreshBtn])
        filesHeader.orientation = .horizontal
        filesHeader.alignment = .centerY
        filesHeader.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        filesHeader.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(filesHeader)

        let filesScroll = NSScrollView()
        filesScroll.drawsBackground = false
        filesScroll.hasVerticalScroller = true
        filesScroll.translatesAutoresizingMaskIntoConstraints = false

        filesOutline.headerView = nil
        filesOutline.rowHeight = ceil(sidebarFontSize * 1.95)
        filesOutline.backgroundColor = .clear
        filesOutline.style = .sourceList
        filesOutline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        filesOutline.dataSource = self
        filesOutline.delegate = self
        filesOutline.action = #selector(fileNodeClicked)
        filesOutline.target = self
        let fileCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        fileCol.resizingMask = .autoresizingMask
        filesOutline.addTableColumn(fileCol)
        filesOutline.outlineTableColumn = fileCol
        filesScroll.documentView = filesOutline

        filesContainer.addSubview(filesHeader)
        filesContainer.addSubview(filesScroll)
        NSLayoutConstraint.activate([
            filesHeader.topAnchor.constraint(equalTo: filesContainer.topAnchor),
            filesHeader.leadingAnchor.constraint(equalTo: filesContainer.leadingAnchor),
            filesHeader.trailingAnchor.constraint(equalTo: filesContainer.trailingAnchor),
            filesHeader.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
            filesScroll.topAnchor.constraint(equalTo: filesHeader.bottomAnchor),
            filesScroll.leadingAnchor.constraint(equalTo: filesContainer.leadingAnchor),
            filesScroll.trailingAnchor.constraint(equalTo: filesContainer.trailingAnchor),
            filesScroll.bottomAnchor.constraint(equalTo: filesContainer.bottomAnchor)
        ])
    }

    private func buildSearchContainer() {
        searchContainer.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "Find across project…"
        searchField.controlSize = .small
        searchField.font = NSFont.systemFont(ofSize: 11.5)
        searchField.target = self
        searchField.action = #selector(runProjectSearch)
        searchField.delegate = self

        replaceField.placeholderString = "Replace with…"
        replaceField.controlSize = .small
        replaceField.font = NSFont.systemFont(ofSize: 11.5)

        caseCheck.controlSize = .mini
        caseCheck.toolTip = "Match Case"
        caseCheck.target = self
        caseCheck.action = #selector(runProjectSearch)
        allowHorizontalResize(caseCheck)

        regexCheck.controlSize = .mini
        regexCheck.toolTip = "Regular Expression"
        regexCheck.target = self
        regexCheck.action = #selector(runProjectSearch)
        allowHorizontalResize(regexCheck)

        replaceAllBtn.bezelStyle = .rounded
        replaceAllBtn.controlSize = .mini
        replaceAllBtn.target = self
        replaceAllBtn.action = #selector(replaceAllClicked)
        allowHorizontalResize(replaceAllBtn)

        let optsRow = NSStackView(views: [caseCheck, regexCheck, NSView(), replaceAllBtn])
        optsRow.orientation = .horizontal
        optsRow.spacing = 6
        allowHorizontalResize(optsRow)

        searchCountLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        searchCountLabel.textColor = .secondaryLabelColor
        searchCountLabel.lineBreakMode = .byTruncatingTail
        allowHorizontalResize(searchCountLabel)
        allowHorizontalResize(searchField)
        allowHorizontalResize(replaceField)

        let header = NSStackView(views: [searchField, replaceField, optsRow, searchCountLabel])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 5
        header.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        header.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(header)
        searchField.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true
        replaceField.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true
        optsRow.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        searchTable.headerView = nil
        searchTable.rowHeight = 36
        searchTable.backgroundColor = .clear
        searchTable.style = .sourceList
        searchTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        searchTable.dataSource = self
        searchTable.delegate = self
        searchTable.action = #selector(searchResultClicked)
        searchTable.target = self
        let sCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("search"))
        sCol.resizingMask = .autoresizingMask
        searchTable.addTableColumn(sCol)

        let scroll = NSScrollView()
        scroll.documentView = searchTable
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        searchContainer.addSubview(header)
        searchContainer.addSubview(sep)
        searchContainer.addSubview(scroll)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: searchContainer.topAnchor),
            header.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor),
            sep.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: sep.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: searchContainer.bottomAnchor)
        ])
    }

    private func buildSymbolsContainer() {
        symbolsContainer.translatesAutoresizingMaskIntoConstraints = false

        symbolFilterField.placeholderString = "Filter symbols (alpha, sum…)"
        symbolFilterField.controlSize = .small
        symbolFilterField.font = NSFont.systemFont(ofSize: 11.5)
        symbolFilterField.delegate = self
        symbolFilterField.target = self
        symbolFilterField.action = #selector(filterSymbols)

        symbolCategoryPopup.controlSize = .small
        symbolCategoryPopup.addItems(withTitles: ["All Categories", "Greek", "Operators", "Relations", "Arrows", "Sets & Accents"])
        symbolCategoryPopup.target = self
        symbolCategoryPopup.action = #selector(filterSymbols)

        allowHorizontalResize(symbolFilterField)
        allowHorizontalResize(symbolCategoryPopup)
        let header = NSStackView(views: [symbolFilterField, symbolCategoryPopup])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 5
        header.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        header.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(header)
        symbolFilterField.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true
        symbolCategoryPopup.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        symbolsTable.headerView = nil
        symbolsTable.rowHeight = 26
        symbolsTable.backgroundColor = .clear
        symbolsTable.style = .sourceList
        symbolsTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        symbolsTable.dataSource = self
        symbolsTable.delegate = self
        symbolsTable.action = #selector(symbolClicked)
        symbolsTable.target = self
        let symCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("symbol"))
        symCol.resizingMask = .autoresizingMask
        symbolsTable.addTableColumn(symCol)

        let scroll = NSScrollView()
        scroll.documentView = symbolsTable
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        symbolsContainer.addSubview(header)
        symbolsContainer.addSubview(sep)
        symbolsContainer.addSubview(scroll)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: symbolsContainer.topAnchor),
            header.leadingAnchor.constraint(equalTo: symbolsContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: symbolsContainer.trailingAnchor),
            sep.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: symbolsContainer.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: symbolsContainer.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: sep.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: symbolsContainer.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: symbolsContainer.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: symbolsContainer.bottomAnchor)
        ])
    }

    private func buildGitContainer() {
        gitContainer.translatesAutoresizingMaskIntoConstraints = false

        gitBranchLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        gitBranchLabel.textColor = .controlAccentColor
        gitBranchLabel.lineBreakMode = .byTruncatingTail
        allowHorizontalResize(gitBranchLabel)

        let refreshBtn = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh Git")!, target: self, action: #selector(gitRefreshClicked))
        refreshBtn.isBordered = false; refreshBtn.toolTip = "Refresh Git Status"
        let pullBtn = NSButton(image: NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Git Pull")!, target: self, action: #selector(gitPullClicked))
        pullBtn.isBordered = false; pullBtn.toolTip = "Git Pull"
        let pushBtn = NSButton(image: NSImage(systemSymbolName: "arrow.up.circle", accessibilityDescription: "Git Push")!, target: self, action: #selector(gitPushClicked))
        pushBtn.isBordered = false; pushBtn.toolTip = "Git Push"

        let branchBar = NSStackView(views: [gitBranchLabel, NSView(), refreshBtn, pullBtn, pushBtn])
        branchBar.orientation = .horizontal; branchBar.spacing = 4
        allowHorizontalResize(branchBar)

        gitCommitField.placeholderString = "Commit message…"
        gitCommitField.controlSize = .small
        gitCommitField.font = NSFont.systemFont(ofSize: 11.5)
        allowHorizontalResize(gitCommitField)

        gitCommitBtn.target = self
        gitCommitBtn.action = #selector(gitCommitClicked)
        gitCommitBtn.bezelStyle = .rounded; gitCommitBtn.controlSize = .small
        allowHorizontalResize(gitCommitBtn)

        gitDiffBtn.target = self
        gitDiffBtn.action = #selector(gitDiffClicked)
        gitDiffBtn.bezelStyle = .rounded; gitDiffBtn.controlSize = .small
        allowHorizontalResize(gitDiffBtn)

        let actionRow = NSStackView(views: [gitCommitBtn, gitDiffBtn, NSView()])
        actionRow.orientation = .horizontal; actionRow.spacing = 5
        allowHorizontalResize(actionRow)

        let header = NSStackView(views: [branchBar, gitCommitField, actionRow])
        header.orientation = .vertical; header.alignment = .leading; header.spacing = 5
        header.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        header.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(header)
        branchBar.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true
        gitCommitField.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -16).isActive = true

        let sep = NSBox(); sep.boxType = .separator; sep.translatesAutoresizingMaskIntoConstraints = false

        gitChangesTable.headerView = nil
        gitChangesTable.rowHeight = 22
        gitChangesTable.backgroundColor = .clear
        gitChangesTable.style = .sourceList
        gitChangesTable.dataSource = self
        gitChangesTable.delegate = self
        gitChangesTable.doubleAction = #selector(gitChangeDoubleClicked)
        gitChangesTable.target = self
        let cCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("gitchange"))
        cCol.resizingMask = .autoresizingMask
        gitChangesTable.addTableColumn(cCol)

        let changesScroll = NSScrollView()
        changesScroll.documentView = gitChangesTable
        changesScroll.hasVerticalScroller = true
        changesScroll.drawsBackground = false

        gitHistoryTitleLabel.font = sidebarFont(size: max(8.0, sidebarFontSize - 2.5), weight: .semibold)
        gitHistoryTitleLabel.textColor = .tertiaryLabelColor
        allowHorizontalResize(gitHistoryTitleLabel)

        gitCommitsTable.headerView = nil
        gitCommitsTable.rowHeight = 30
        gitCommitsTable.backgroundColor = .clear
        gitCommitsTable.style = .sourceList
        gitCommitsTable.dataSource = self
        gitCommitsTable.delegate = self
        let hCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("gitcommit"))
        hCol.resizingMask = .autoresizingMask
        gitCommitsTable.addTableColumn(hCol)

        let commitsScroll = NSScrollView()
        commitsScroll.documentView = gitCommitsTable
        commitsScroll.hasVerticalScroller = true
        commitsScroll.drawsBackground = false

        let split = NSSplitView()
        split.isVertical = false
        split.dividerStyle = .thin
        split.translatesAutoresizingMaskIntoConstraints = false
        split.addArrangedSubview(changesScroll)

        let bottomPane = NSStackView(views: [gitHistoryTitleLabel, commitsScroll])
        bottomPane.orientation = .vertical
        bottomPane.alignment = .leading
        bottomPane.spacing = 4
        bottomPane.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 4, right: 6)
        allowHorizontalResize(bottomPane)
        commitsScroll.widthAnchor.constraint(equalTo: bottomPane.widthAnchor, constant: -12).isActive = true
        split.addArrangedSubview(bottomPane)

        gitContainer.addSubview(header)
        gitContainer.addSubview(sep)
        gitContainer.addSubview(split)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: gitContainer.topAnchor),
            header.leadingAnchor.constraint(equalTo: gitContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: gitContainer.trailingAnchor),
            sep.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: gitContainer.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: gitContainer.trailingAnchor),
            split.topAnchor.constraint(equalTo: sep.bottomAnchor),
            split.leadingAnchor.constraint(equalTo: gitContainer.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: gitContainer.trailingAnchor),
            split.bottomAnchor.constraint(equalTo: gitContainer.bottomAnchor)
        ])
    }

    private func buildOverleafContainer() {
        overleafContainer.translatesAutoresizingMaskIntoConstraints = false

        // A. Signed-out onboarding card
        overleafSignedOutView.orientation = .vertical
        overleafSignedOutView.alignment = .centerX
        overleafSignedOutView.spacing = 10
        overleafSignedOutView.edgeInsets = NSEdgeInsets(top: 28, left: 16, bottom: 16, right: 16)
        overleafSignedOutView.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(overleafSignedOutView)

        let cloudIcon = NSImageView(image: NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: "Overleaf")!.withSymbolConfiguration(.init(pointSize: 30, weight: .regular))!)
        cloudIcon.contentTintColor = .systemGreen

        overleafSignedOutTitle.font = sidebarFont(size: sidebarFontSize + 1.5, weight: .semibold)
        allowHorizontalResize(overleafSignedOutTitle)

        overleafSignedOutDesc.font = sidebarFont(size: max(9.0, sidebarFontSize - 1.0))
        overleafSignedOutDesc.textColor = .secondaryLabelColor
        overleafSignedOutDesc.alignment = .center
        overleafSignedOutDesc.preferredMaxLayoutWidth = 180
        overleafSignedOutDesc.setContentHuggingPriority(.init(150), for: .horizontal)
        overleafSignedOutDesc.setContentCompressionResistancePriority(.init(150), for: .horizontal)

        let signInBtn = NSButton(title: "Sign in to Overleaf…", target: self, action: #selector(overleafSignInClicked))
        signInBtn.bezelStyle = .rounded
        signInBtn.keyEquivalent = "\r"
        allowHorizontalResize(signInBtn)

        let gitCloneBtn = NSButton(title: "Clone via Git Token…", target: self, action: #selector(overleafGitCloneClicked))
        gitCloneBtn.bezelStyle = .rounded
        gitCloneBtn.controlSize = .small
        allowHorizontalResize(gitCloneBtn)

        overleafSignedOutView.addArrangedSubview(cloudIcon)
        overleafSignedOutView.addArrangedSubview(overleafSignedOutTitle)
        overleafSignedOutView.addArrangedSubview(overleafSignedOutDesc)
        overleafSignedOutView.addArrangedSubview(signInBtn)
        overleafSignedOutView.addArrangedSubview(gitCloneBtn)
        overleafSignedOutView.addArrangedSubview(NSView())
        overleafSignedOutDesc.widthAnchor.constraint(lessThanOrEqualTo: overleafSignedOutView.widthAnchor, constant: -24).isActive = true

        // B. Signed-in view
        overleafSignedInView.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(overleafSignedInView)

        overleafAccountLabel.lineBreakMode = .byTruncatingMiddle
        overleafAccountLabel.textColor = .systemGreen
        allowHorizontalResize(overleafAccountLabel)

        let refreshBtn = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh Overleaf Projects")!, target: self, action: #selector(overleafRefreshClicked))
        refreshBtn.isBordered = false
        refreshBtn.toolTip = "Refresh Overleaf Projects"

        let gitBtn = NSButton(image: NSImage(systemSymbolName: "arrow.down.doc", accessibilityDescription: "Clone via Git Token")!, target: self, action: #selector(overleafGitCloneClicked))
        gitBtn.isBordered = false
        gitBtn.toolTip = "Clone via Overleaf Git Token…"

        let signOutBtn = NSButton(image: NSImage(systemSymbolName: "rectangle.portrait.and.arrow.right", accessibilityDescription: "Sign Out")!, target: self, action: #selector(overleafSignOutClicked))
        signOutBtn.isBordered = false
        signOutBtn.toolTip = "Sign Out of Overleaf"

        let acctBar = NSStackView(views: [overleafAccountLabel, NSView(), refreshBtn, gitBtn, signOutBtn])
        acctBar.orientation = .horizontal
        acctBar.alignment = .centerY
        acctBar.spacing = 6
        acctBar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 4, right: 8)
        acctBar.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(acctBar)

        // Active Overleaf project sync & build card
        overleafActiveCard.wantsLayer = true
        overleafActiveCard.layer?.cornerRadius = 7
        overleafActiveCard.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor
        overleafActiveCard.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(overleafActiveCard)

        overleafActiveTitle.lineBreakMode = .byTruncatingTail
        allowHorizontalResize(overleafActiveTitle)

        let openWebBtn = NSButton(image: NSImage(systemSymbolName: "safari", accessibilityDescription: "Open in Overleaf Web")!, target: self, action: #selector(overleafOpenWebClicked))
        openWebBtn.isBordered = false
        openWebBtn.toolTip = "Open Project in Browser"

        let activeTitleRow = NSStackView(views: [overleafActiveTitle, NSView(), openWebBtn])
        activeTitleRow.orientation = .horizontal
        activeTitleRow.alignment = .centerY
        allowHorizontalResize(activeTitleRow)

        overleafPullBtn.target = self; overleafPullBtn.action = #selector(overleafPullClicked)
        overleafPullBtn.bezelStyle = .rounded; overleafPullBtn.controlSize = .small; allowHorizontalResize(overleafPullBtn)
        overleafPushBtn.target = self; overleafPushBtn.action = #selector(overleafPushClicked)
        overleafPushBtn.bezelStyle = .rounded; overleafPushBtn.controlSize = .small; allowHorizontalResize(overleafPushBtn)
        overleafBuildBtn.target = self; overleafBuildBtn.action = #selector(overleafBuildClicked)
        overleafBuildBtn.bezelStyle = .rounded; overleafBuildBtn.controlSize = .small; allowHorizontalResize(overleafBuildBtn)

        let btnRow = NSStackView(views: [overleafPullBtn, overleafPushBtn, overleafBuildBtn, NSView()])
        btnRow.orientation = .horizontal
        btnRow.spacing = 4
        allowHorizontalResize(btnRow)

        overleafCloudBuildCheck.controlSize = .small
        overleafCloudBuildCheck.lineBreakMode = .byTruncatingTail
        overleafCloudBuildCheck.target = self
        overleafCloudBuildCheck.action = #selector(overleafCloudBuildToggled)
        allowHorizontalResize(overleafCloudBuildCheck)

        overleafAutoPushCheck.controlSize = .small
        overleafAutoPushCheck.lineBreakMode = .byTruncatingTail
        overleafAutoPushCheck.target = self
        overleafAutoPushCheck.action = #selector(overleafAutoPushToggled)
        allowHorizontalResize(overleafAutoPushCheck)

        let cardStack = NSStackView(views: [activeTitleRow, btnRow, overleafCloudBuildCheck, overleafAutoPushCheck])
        cardStack.orientation = .vertical
        cardStack.alignment = .leading
        cardStack.spacing = 5
        cardStack.edgeInsets = NSEdgeInsets(top: 7, left: 8, bottom: 7, right: 8)
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(cardStack)
        overleafActiveCard.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: overleafActiveCard.topAnchor),
            cardStack.leadingAnchor.constraint(equalTo: overleafActiveCard.leadingAnchor),
            cardStack.trailingAnchor.constraint(equalTo: overleafActiveCard.trailingAnchor),
            cardStack.bottomAnchor.constraint(equalTo: overleafActiveCard.bottomAnchor),
            activeTitleRow.widthAnchor.constraint(equalTo: cardStack.widthAnchor, constant: -16)
        ])

        overleafFilterField.placeholderString = "Filter Overleaf projects…"
        overleafFilterField.controlSize = .small
        overleafFilterField.delegate = self
        overleafFilterField.target = self
        overleafFilterField.action = #selector(filterOverleafProjects)
        overleafFilterField.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(overleafFilterField)

        let topStack = NSStackView(views: [acctBar, overleafActiveCard, overleafFilterField])
        topStack.orientation = .vertical
        topStack.alignment = .leading
        topStack.spacing = 6
        topStack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 6, right: 6)
        topStack.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(topStack)
        acctBar.widthAnchor.constraint(equalTo: topStack.widthAnchor, constant: -12).isActive = true
        overleafActiveCard.widthAnchor.constraint(equalTo: topStack.widthAnchor, constant: -12).isActive = true
        overleafFilterField.widthAnchor.constraint(equalTo: topStack.widthAnchor, constant: -12).isActive = true

        let listSep = NSBox(); listSep.boxType = .separator; listSep.translatesAutoresizingMaskIntoConstraints = false

        overleafProjectsTable.headerView = nil
        overleafProjectsTable.rowHeight = ceil(sidebarFontSize * 2.7)
        overleafProjectsTable.backgroundColor = .clear
        overleafProjectsTable.style = .sourceList
        overleafProjectsTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        overleafProjectsTable.dataSource = self
        overleafProjectsTable.delegate = self
        overleafProjectsTable.doubleAction = #selector(overleafProjectDoubleClicked)
        overleafProjectsTable.target = self
        let olCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("overleaf"))
        olCol.resizingMask = .autoresizingMask
        overleafProjectsTable.addTableColumn(olCol)

        let listScroll = NSScrollView()
        listScroll.documentView = overleafProjectsTable
        listScroll.hasVerticalScroller = true
        listScroll.drawsBackground = false
        listScroll.translatesAutoresizingMaskIntoConstraints = false

        overleafStatusLabel.textColor = .secondaryLabelColor
        overleafStatusLabel.lineBreakMode = .byTruncatingTail
        overleafStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        allowHorizontalResize(overleafStatusLabel)

        overleafSignedInView.addSubview(topStack)
        overleafSignedInView.addSubview(listSep)
        overleafSignedInView.addSubview(listScroll)
        overleafSignedInView.addSubview(overleafStatusLabel)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: overleafSignedInView.topAnchor),
            topStack.leadingAnchor.constraint(equalTo: overleafSignedInView.leadingAnchor),
            topStack.trailingAnchor.constraint(equalTo: overleafSignedInView.trailingAnchor),

            listSep.topAnchor.constraint(equalTo: topStack.bottomAnchor),
            listSep.leadingAnchor.constraint(equalTo: overleafSignedInView.leadingAnchor),
            listSep.trailingAnchor.constraint(equalTo: overleafSignedInView.trailingAnchor),

            listScroll.topAnchor.constraint(equalTo: listSep.bottomAnchor),
            listScroll.leadingAnchor.constraint(equalTo: overleafSignedInView.leadingAnchor),
            listScroll.trailingAnchor.constraint(equalTo: overleafSignedInView.trailingAnchor),
            listScroll.bottomAnchor.constraint(equalTo: overleafStatusLabel.topAnchor, constant: -4),

            overleafStatusLabel.leadingAnchor.constraint(equalTo: overleafSignedInView.leadingAnchor, constant: 8),
            overleafStatusLabel.trailingAnchor.constraint(equalTo: overleafSignedInView.trailingAnchor, constant: -8),
            overleafStatusLabel.bottomAnchor.constraint(equalTo: overleafSignedInView.bottomAnchor, constant: -4)
        ])

        overleafContainer.addSubview(overleafSignedOutView)
        overleafContainer.addSubview(overleafSignedInView)
        NSLayoutConstraint.activate([
            overleafSignedOutView.topAnchor.constraint(equalTo: overleafContainer.topAnchor),
            overleafSignedOutView.leadingAnchor.constraint(equalTo: overleafContainer.leadingAnchor),
            overleafSignedOutView.trailingAnchor.constraint(equalTo: overleafContainer.trailingAnchor),
            overleafSignedOutView.bottomAnchor.constraint(equalTo: overleafContainer.bottomAnchor),

            overleafSignedInView.topAnchor.constraint(equalTo: overleafContainer.topAnchor),
            overleafSignedInView.leadingAnchor.constraint(equalTo: overleafContainer.leadingAnchor),
            overleafSignedInView.trailingAnchor.constraint(equalTo: overleafContainer.trailingAnchor),
            overleafSignedInView.bottomAnchor.constraint(equalTo: overleafContainer.bottomAnchor)
        ])
    }

    func focusOutlineTab() {
        segmented.selectedSegment = 0
        tabSwitched()
    }

    func focusFilesTab() {
        segmented.selectedSegment = 1
        tabSwitched()
    }

    func focusOverleafTab() {
        segmented.selectedSegment = 6
        tabSwitched()
        if project.isSignedInToOverleaf && project.overleafProjects.isEmpty && !project.isOverleafBusy {
            Task { await project.refreshOverleafProjects() }
        }
    }

    @objc private func overleafSignInClicked() { onRequestOverleafSignIn?() }
    @objc private func overleafGitCloneClicked() { onRequestOverleafGitClone?() }
    @objc private func overleafRefreshClicked() { Task { await project.refreshOverleafProjects() } }
    @objc private func overleafSignOutClicked() {
        OverleafSignInWindowController.clearWebStore()
        project.signOutOverleaf()
    }
    @objc private func overleafPullClicked() { Task { await project.pullFromOverleaf() } }
    @objc private func overleafPushClicked() { Task { _ = await project.pushAllModifiedToOverleaf(forceAllSourceFiles: true) } }
    @objc private func overleafBuildClicked() { Task { await project.compileOnOverleafCloud() } }

    @objc private func overleafCloudBuildToggled() {
        project.setOverleafCompileMode(overleafCloudBuildCheck.state == .on)
    }

    @objc private func overleafAutoPushToggled() {
        project.setOverleafAutoPushOnSave(overleafAutoPushCheck.state == .on)
    }

    @objc private func overleafOpenWebClicked() {
        if let url = project.activeOverleafBinding?.webURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func filterOverleafProjects() {
        let q = overleafFilterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty {
            filteredOverleafProjects = project.overleafProjects
        } else {
            filteredOverleafProjects = project.overleafProjects.filter { $0.name.lowercased().contains(q) }
        }
        overleafProjectsTable.reloadData()
    }

    @objc private func overleafProjectDoubleClicked() {
        let row = overleafProjectsTable.selectedRow
        guard row >= 0 && row < filteredOverleafProjects.count else { return }
        let target = filteredOverleafProjects[row]
        Task {
            await project.openOverleafProject(target)
        }
    }

    func focusFindInFiles() {
        segmented.selectedSegment = 2
        tabSwitched()
        view.window?.makeFirstResponder(searchField)
    }

    func focusMathSymbols() {
        segmented.selectedSegment = 3
        tabSwitched()
        view.window?.makeFirstResponder(symbolFilterField)
    }

    func focusGitTab() {
        segmented.selectedSegment = 4
        tabSwitched()
        Task { await project.refreshGitStatus() }
    }

    @objc private func tabSwitched() {
        let sel = segmented.selectedSegment
        outlineContainer.isHidden = sel != 0
        filesContainer.isHidden = sel != 1
        searchContainer.isHidden = sel != 2
        symbolsContainer.isHidden = sel != 3
        gitContainer.isHidden = sel != 4
        templatesContainer.isHidden = sel != 5
        overleafContainer.isHidden = sel != 6

        let titles = ["DOCUMENT OUTLINE", "PROJECT FILES", "FIND IN FILES", "MATH SYMBOLS", "GIT VERSION CONTROL", "TEMPLATES", "OVERLEAF CLOUD"]
        if sel >= 0 && sel < titles.count {
            sectionTitleLabel.stringValue = titles[sel]
        }
        if sel == 4 {
            Task { await project.refreshGitStatus() }
        } else if sel == 6 && project.isSignedInToOverleaf && project.overleafProjects.isEmpty && !project.isOverleafBusy {
            Task { await project.refreshOverleafProjects() }
        }
    }

    @objc private func gitRefreshClicked() {
        Task { await project.refreshGitStatus() }
    }

    @objc private func gitPullClicked() {
        guard let root = project.gitState.repoRoot else { return }
        project.statusMessage = "Git pull..."
        project.notifyChange()
        Task {
            let (ok, out) = await GitManager.pull(in: root)
            project.statusMessage = ok ? "Git pull succeeded" : "Git pull failed: \(out.prefix(80))"
            await project.refreshGitStatus()
        }
    }

    @objc private func gitPushClicked() {
        guard let root = project.gitState.repoRoot else { return }
        project.statusMessage = "Git push..."
        project.notifyChange()
        Task {
            let (ok, out) = await GitManager.push(in: root)
            project.statusMessage = ok ? "Git push succeeded" : "Git push failed: \(out.prefix(80))"
            await project.refreshGitStatus()
        }
    }

    @objc private func gitCommitClicked() {
        guard let root = project.gitState.repoRoot else { return }
        let msg = gitCommitField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else {
            project.statusMessage = "Enter a commit message first"
            project.notifyChange()
            return
        }
        Task {
            _ = await GitManager.stageAll(in: root)
            let (ok, out) = await GitManager.commit(message: msg, in: root)
            if ok {
                gitCommitField.stringValue = ""
                project.statusMessage = "Committed: \(msg)"
            } else {
                project.statusMessage = "Git commit failed: \(out.prefix(80))"
            }
            await project.refreshGitStatus()
        }
    }

    @objc private func gitDiffClicked() {
        guard let root = project.gitState.repoRoot else { return }
        let row = gitChangesTable.selectedRow
        let path = (row >= 0 && row < project.gitState.changes.count) ? project.gitState.changes[row].path : nil
        Task {
            let diffText = await GitManager.diff(for: path, staged: false, in: root)
            let ctrl = DiffViewerWindowController(title: "Git Diff — \(path ?? root.lastPathComponent)", unifiedDiffText: diffText)
            self.diffWindowController = ctrl
            ctrl.showWindow(nil)
            ctrl.window?.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func gitChangeDoubleClicked() { gitDiffClicked() }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === symbolFilterField {
            filterSymbols()
        } else if (obj.object as? NSSearchField) === overleafFilterField {
            filterOverleafProjects()
        }
    }

    @objc private func runProjectSearch() {
        let q = searchField.stringValue
        project.performProjectSearch(
            query: q,
            caseSensitive: caseCheck.state == .on,
            useRegex: regexCheck.state == .on
        )
    }

    @objc private func replaceAllClicked() {
        let q = searchField.stringValue
        guard !q.isEmpty else { return }
        let rep = replaceField.stringValue
        let alert = NSAlert()
        alert.messageText = "Replace across project?"
        alert.informativeText = "Replace all occurrences of \"\(q)\" with \"\(rep)\" across project .tex/.bib files? Modified files on disk will be saved immediately."
        alert.addButton(withTitle: "Replace All")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        project.performProjectReplaceAll(
            query: q,
            replacement: rep,
            caseSensitive: caseCheck.state == .on,
            useRegex: regexCheck.state == .on
        )
    }

    @objc private func searchResultClicked() {
        let row = searchTable.selectedRow
        guard row >= 0 && row < project.searchMatches.count else { return }
        let m = project.searchMatches[row]
        project.jumpTo(fileURL: m.fileURL, line: m.line, column: m.column)
    }

    @objc private func filterSymbols() {
        let q = symbolFilterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cat = symbolCategoryPopup.titleOfSelectedItem ?? "All Categories"
        filteredSymbols = Self.allSymbols.filter { sym in
            let catOK = (cat == "All Categories") || (sym.category == cat)
            if !catOK { return false }
            if q.isEmpty { return true }
            return sym.command.lowercased().contains(q)
                || sym.keywords.lowercased().contains(q)
                || sym.glyph.lowercased().contains(q)
        }
        symbolsTable.reloadData()
    }

    @objc private func symbolClicked() {
        let row = symbolsTable.selectedRow
        guard row >= 0 && row < filteredSymbols.count else { return }
        let sym = filteredSymbols[row]
        project.applyCodeToEditor(sym.command, replaceSelection: true)
    }

    @objc private func openFolderClicked() { onOpenFolder?() }
    @objc private func refreshFilesClicked() { project.refreshFileTree() }

    @objc private func outlineClicked() {
        let row = outlineTable.selectedRow
        guard row >= 0 && row < project.structure.outline.count else { return }
        let item = project.structure.outline[row]
        project.jumpTo(fileURL: item.fileURL, line: item.line)
    }

    @objc private func fileNodeClicked() {
        let row = filesOutline.selectedRow
        guard row >= 0, let node = filesOutline.item(atRow: row) as? ProjectFileNode else { return }
        if node.isDirectory {
            if filesOutline.isItemExpanded(node) { filesOutline.collapseItem(node) }
            else { filesOutline.expandItem(node) }
        } else if node.url.pathExtension.lowercased() == "pdf" {
            project.pdfURL = node.url
            project.pdfReloadToken = UUID()
            project.showPDFPreview = true
            project.notifyChange()
        } else {
            project.openFile(node.url)
        }
    }

    @objc private func templateClicked() {
        let row = templatesTable.selectedRow
        guard row >= 0 && row < project.templates.count else { return }
        project.createNewTab(from: project.templates[row])
    }

    func syncFromModel() {
        outlineTable.reloadData()
        filesOutline.reloadData()
        searchTable.reloadData()
        gitChangesTable.reloadData()
        gitCommitsTable.reloadData()
        templatesTable.reloadData()
        folderTitleLabel.stringValue = project.projectDirectory?.lastPathComponent ?? "No Folder Open"
        let gs = project.gitState
        gitBranchLabel.stringValue = gs.isGitRepo
            ? "⎇ \(gs.branch) (\(gs.changes.count) changed)"
            : "No Git repository"
        searchCountLabel.stringValue = project.searchQuery.isEmpty
            ? "Press Return to search project"
            : "\(project.searchMatches.count) match(es)"
        let s = project.structure
        indexFooterLabel.stringValue = "Labels: \(s.labels.count)  ·  Bib: \(s.bibEntries.count)  ·  Pkgs: \(s.packages.count)"

        // Sync Overleaf panel state
        let signedIn = project.isSignedInToOverleaf
        overleafSignedOutView.isHidden = signedIn
        overleafSignedInView.isHidden = !signedIn
        if let sess = project.overleafSession {
            overleafAccountLabel.stringValue = "● \(sess.email ?? sess.hostDisplayName)"
        }
        if let binding = project.activeOverleafBinding {
            overleafActiveCard.isHidden = false
            overleafActiveTitle.stringValue = "☁ \(binding.projectName)"
            overleafCloudBuildCheck.state = binding.compileOnOverleaf ? .on : .off
            overleafAutoPushCheck.state = binding.autoPushOnSave ? .on : .off
        } else {
            overleafActiveCard.isHidden = true
        }
        overleafStatusLabel.stringValue = project.overleafStatus.isEmpty
            ? "Double-click a project to open & sync"
            : project.overleafStatus
        filterOverleafProjects()
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === outlineTable { return project.structure.outline.count }
        if tableView === searchTable { return project.searchMatches.count }
        if tableView === symbolsTable { return filteredSymbols.count }
        if tableView === gitChangesTable { return project.gitState.changes.count }
        if tableView === gitCommitsTable { return project.gitState.recentCommits.count }
        if tableView === overleafProjectsTable { return filteredOverleafProjects.count }
        return project.templates.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === outlineTable {
            let item = project.structure.outline[row]
            let sz = sidebarFontSize
            let cell = NSTableCellView()
            let indent = CGFloat(max(0, item.level - 2)) * 12
            let label = NSTextField(labelWithString: item.title)
            label.font = sidebarFont(size: item.level <= 2 ? sz : max(8.5, sz - 0.5), weight: item.level <= 2 ? .medium : .regular)
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false

            let lineLbl = NSTextField(labelWithString: "\(item.line)")
            lineLbl.font = sidebarFont(size: max(8.0, sz - 2.0), weight: .regular, monospacedDigits: true)
            lineLbl.textColor = .tertiaryLabelColor
            lineLbl.setContentCompressionResistancePriority(.required, for: .horizontal)
            lineLbl.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(label); cell.addSubview(lineLbl)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8 + indent),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                lineLbl.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 6),
                lineLbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                lineLbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        if tableView === searchTable {
            let m = project.searchMatches[row]
            let sz = sidebarFontSize
            let cell = NSTableCellView()
            let loc = NSTextField(labelWithString: "\(m.fileName):\(m.line)")
            loc.font = sidebarCodeFont(size: max(8.5, sz - 1.5), weight: .semibold)
            loc.textColor = .controlAccentColor
            loc.lineBreakMode = .byTruncatingMiddle
            loc.translatesAutoresizingMaskIntoConstraints = false

            let preview = NSTextField(labelWithString: m.linePreview)
            preview.font = sidebarCodeFont(size: max(8.5, sz - 1.5), weight: .regular)
            preview.textColor = .secondaryLabelColor
            preview.lineBreakMode = .byTruncatingTail
            preview.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(loc); cell.addSubview(preview)
            NSLayoutConstraint.activate([
                loc.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
                loc.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                loc.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                preview.topAnchor.constraint(equalTo: loc.bottomAnchor, constant: 2),
                preview.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                preview.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6)
            ])
            return cell
        }

        if tableView === symbolsTable {
            let sym = filteredSymbols[row]
            let sz = sidebarFontSize
            let cell = NSTableCellView()
            let glyph = NSTextField(labelWithString: sym.glyph)
            glyph.font = sidebarFont(size: sz + 2.5, weight: .medium)
            glyph.alignment = .center
            glyph.translatesAutoresizingMaskIntoConstraints = false

            let cmd = NSTextField(labelWithString: sym.command)
            cmd.font = sidebarCodeFont(size: max(8.5, sz - 0.5), weight: .regular)
            cmd.textColor = .secondaryLabelColor
            cmd.lineBreakMode = .byTruncatingTail
            cmd.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(glyph); cell.addSubview(cmd)
            NSLayoutConstraint.activate([
                glyph.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                glyph.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                glyph.widthAnchor.constraint(equalToConstant: max(28, ceil(sz * 2.3))),
                cmd.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: 6),
                cmd.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                cmd.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        if tableView === gitChangesTable {
            let ch = project.gitState.changes[row]
            let sz = sidebarFontSize
            let cell = NSTableCellView()
            let badge = NSTextField(labelWithString: ch.statusBadge)
            badge.font = sidebarCodeFont(size: max(8.5, sz - 2.0), weight: .bold)
            badge.textColor = ch.isUntracked ? .systemGreen : (ch.isStaged ? .systemBlue : .systemOrange)
            badge.translatesAutoresizingMaskIntoConstraints = false

            let pathLbl = NSTextField(labelWithString: ch.path)
            pathLbl.font = sidebarFont(size: max(9.0, sz - 0.5))
            pathLbl.lineBreakMode = .byTruncatingHead
            pathLbl.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(badge); cell.addSubview(pathLbl)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                badge.widthAnchor.constraint(equalToConstant: max(20, ceil(sz * 1.6))),
                pathLbl.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 4),
                pathLbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                pathLbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        if tableView === gitCommitsTable {
            let c = project.gitState.recentCommits[row]
            let sz = sidebarFontSize
            let cell = NSTableCellView()
            let subj = NSTextField(labelWithString: c.subject)
            subj.font = sidebarFont(size: max(9.0, sz - 1.0), weight: .medium)
            subj.lineBreakMode = .byTruncatingTail
            subj.translatesAutoresizingMaskIntoConstraints = false

            let meta = NSTextField(labelWithString: "\(c.shortHash) · \(c.relativeDate)")
            meta.font = sidebarCodeFont(size: max(8.0, sz - 2.5), weight: .regular)
            meta.textColor = .tertiaryLabelColor
            meta.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(subj); cell.addSubview(meta)
            NSLayoutConstraint.activate([
                subj.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
                subj.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                subj.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                meta.topAnchor.constraint(equalTo: subj.bottomAnchor, constant: 1),
                meta.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                meta.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4)
            ])
            return cell
        }

        if tableView === overleafProjectsTable {
            let p = filteredOverleafProjects[row]
            let sz = sidebarFontSize
            let isActive = (project.activeOverleafBinding?.projectID == p.id)
            let cell = NSTableCellView()

            let nameLbl = NSTextField(labelWithString: (isActive ? "☁ " : "") + p.name)
            nameLbl.font = sidebarFont(size: sz, weight: isActive ? .semibold : .regular)
            nameLbl.textColor = isActive ? .controlAccentColor : .labelColor
            nameLbl.lineBreakMode = .byTruncatingTail
            nameLbl.translatesAutoresizingMaskIntoConstraints = false

            let subText = isActive
                ? "Active · double-click to re-sync"
                : (p.accessLevel?.capitalized ?? "Overleaf project") + " · double-click to open"
            let metaLbl = NSTextField(labelWithString: subText)
            metaLbl.font = sidebarFont(size: max(8.0, sz - 2.5))
            metaLbl.textColor = .tertiaryLabelColor
            metaLbl.lineBreakMode = .byTruncatingTail
            metaLbl.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(nameLbl)
            cell.addSubview(metaLbl)
            NSLayoutConstraint.activate([
                nameLbl.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
                nameLbl.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                nameLbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                metaLbl.topAnchor.constraint(equalTo: nameLbl.bottomAnchor, constant: 1),
                metaLbl.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                metaLbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8)
            ])
            return cell
        }

        let tpl = project.templates[row]
        let sz = sidebarFontSize
        let cell = NSTableCellView()
        let title = NSTextField(labelWithString: tpl.name)
        title.font = sidebarFont(size: sz, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false

        let sub = NSTextField(labelWithString: tpl.subtitle)
        sub.font = sidebarFont(size: max(8.5, sz - 1.5))
        sub.textColor = .secondaryLabelColor
        sub.lineBreakMode = .byTruncatingTail
        sub.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(title); cell.addSubview(sub)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
            title.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            title.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            sub.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            sub.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8)
        ])
        return cell
    }

    // MARK: - NSOutlineViewDataSource / Delegate (Files)

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? ProjectFileNode { return node.children?.count ?? 0 }
        return project.fileTree.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? ProjectFileNode { return node.children![index] }
        return project.fileTree[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? ProjectFileNode)?.isDirectory ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? ProjectFileNode else { return nil }
        let cell = NSTableCellView()
        let iconName: String
        let tint: NSColor
        if node.isDirectory { iconName = "folder.fill"; tint = .systemBlue }
        else {
            switch node.url.pathExtension.lowercased() {
            case "tex": iconName = "doc.text.fill"; tint = .systemIndigo
            case "bib": iconName = "books.vertical.fill"; tint = .systemGreen
            case "pdf": iconName = "doc.richtext.fill"; tint = .systemRed
            default: iconName = "doc"; tint = .secondaryLabelColor
            }
        }
        let sz = sidebarFontSize
        let symCfg = NSImage.SymbolConfiguration(pointSize: sz, weight: .regular)
        let img = NSImageView(image: NSImage(systemSymbolName: iconName, accessibilityDescription: nil)!.withSymbolConfiguration(symCfg)!)
        img.contentTintColor = tint
        img.translatesAutoresizingMaskIntoConstraints = false

        let lbl = NSTextField(labelWithString: node.name)
        lbl.font = sidebarFont(size: sz, weight: node.url == project.activeTab?.fileURL ? .semibold : .regular)
        lbl.lineBreakMode = .byTruncatingTail
        lbl.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(img); cell.addSubview(lbl)
        NSLayoutConstraint.activate([
            img.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            img.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            img.widthAnchor.constraint(equalToConstant: ceil(sz + 4)),
            lbl.leadingAnchor.constraint(equalTo: img.trailingAnchor, constant: 6),
            lbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            lbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}
