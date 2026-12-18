import AppKit
import PDFKit
import UniformTypeIdentifiers
import AiTexStudioCore

// MARK: - Modal Authoring Wizards

@MainActor
enum LatexWizards {
    static func showQuickStart() -> String? {
        let alert = NSAlert()
        alert.messageText = "Quick Start Document Wizard"
        alert.informativeText = "Configure your LaTeX document class, layout, and packages:"
        alert.addButton(withTitle: "Create Document")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 390, height: 295)

        let clsPopup = NSPopUpButton()
        clsPopup.addItems(withTitles: ["article", "report", "book", "IEEEtran", "acmart", "beamer", "revtex4-2"])
        let fontPopup = NSPopUpButton()
        fontPopup.addItems(withTitles: ["10pt", "11pt", "12pt"])
        fontPopup.selectItem(withTitle: "11pt")
        let paperPopup = NSPopUpButton()
        paperPopup.addItems(withTitles: ["letterpaper", "a4paper"])

        let titleField = NSTextField(string: "Title of Research Paper")
        titleField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        let authorField = NSTextField(string: NSFullUserName())
        authorField.widthAnchor.constraint(equalToConstant: 260).isActive = true

        let pkgSpecs: [(String, Bool)] = [
            ("amsmath,amssymb", true), ("graphicx", true), ("booktabs", true), ("hyperref", true),
            ("geometry", true), ("xcolor", false), ("natbib", false), ("algorithm2e", false), ("tikz", false)
        ]
        var pkgChecks: [(String, NSButton)] = []
        let row1 = NSStackView(); row1.orientation = .horizontal; row1.spacing = 10
        let row2 = NSStackView(); row2.orientation = .horizontal; row2.spacing = 10
        let row3 = NSStackView(); row3.orientation = .horizontal; row3.spacing = 10
        for (idx, spec) in pkgSpecs.enumerated() {
            let chk = NSButton(checkboxWithTitle: spec.0, target: nil, action: nil)
            chk.state = spec.1 ? .on : .off
            chk.controlSize = .small
            pkgChecks.append((spec.0, chk))
            if idx < 3 { row1.addArrangedSubview(chk) }
            else if idx < 6 { row2.addArrangedSubview(chk) }
            else { row3.addArrangedSubview(chk) }
        }

        func makeRow(_ label: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 95).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        stack.addArrangedSubview(makeRow("Document Class:", clsPopup))
        stack.addArrangedSubview(makeRow("Font / Paper:", NSStackView(views: [fontPopup, paperPopup])))
        stack.addArrangedSubview(makeRow("Title:", titleField))
        stack.addArrangedSubview(makeRow("Author:", authorField))
        let pkgLbl = NSTextField(labelWithString: "Packages:")
        pkgLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        stack.addArrangedSubview(pkgLbl)
        stack.addArrangedSubview(row1)
        stack.addArrangedSubview(row2)
        stack.addArrangedSubview(row3)
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let cls = clsPopup.titleOfSelectedItem ?? "article"
        let font = fontPopup.titleOfSelectedItem ?? "11pt"
        let paper = paperPopup.titleOfSelectedItem ?? "letterpaper"
        var lines: [String] = []
        if cls == "beamer" {
            lines.append("\\documentclass[aspectratio=169]{beamer}")
        } else {
            lines.append("\\documentclass[\(font),\(paper)]{\(cls)}")
        }
        for (pkg, chk) in pkgChecks where chk.state == .on {
            if pkg == "geometry" && cls != "beamer" {
                lines.append("\\usepackage[margin=1in]{geometry}")
            } else if pkg != "geometry" {
                lines.append("\\usepackage{\(pkg)}")
            }
        }
        lines.append("")
        lines.append("\\title{\(titleField.stringValue)}")
        lines.append("\\author{\(authorField.stringValue)}")
        lines.append("\\date{\\today}")
        lines.append("")
        lines.append("\\begin{document}")
        if cls == "beamer" {
            lines.append("\\begin{frame}\\titlepage\\end{frame}")
            lines.append("\\begin{frame}{<#Slide Title#>}")
            lines.append("    <#Slide content#>")
            lines.append("\\end{frame}")
        } else {
            lines.append("\\maketitle")
            lines.append("")
            lines.append("\\begin{abstract}")
            lines.append("<#Abstract summary#>")
            lines.append("\\end{abstract}")
            lines.append("")
            lines.append("\\section{Introduction}")
            lines.append("\\label{sec:intro}")
            lines.append("<#Start writing here.#>")
        }
        lines.append("")
        lines.append("\\end{document}")
        return lines.joined(separator: "\n") + "\n"
    }

    static func showQuickTabular() -> String? {
        let alert = NSAlert()
        alert.messageText = "Quick Tabular Wizard"
        alert.informativeText = "Generate a publication-ready LaTeX table:"
        alert.addButton(withTitle: "Insert Table")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 340, height: 185)

        let rowsField = NSTextField(string: "4")
        rowsField.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let colsField = NSTextField(string: "3")
        colsField.widthAnchor.constraint(equalToConstant: 70).isActive = true

        let alignPopup = NSPopUpButton()
        alignPopup.addItems(withTitles: ["Left first, center rest (lcc…)", "All centered (ccc…)", "All left (lll…)", "All right (rrr…)"])

        let booktabsCheck = NSButton(checkboxWithTitle: "Use booktabs (\\toprule / \\midrule / \\bottomrule)", target: nil, action: nil)
        booktabsCheck.state = .on
        let captionField = NSTextField(string: "Experimental results")
        captionField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let labelField = NSTextField(string: "tab:results")
        labelField.widthAnchor.constraint(equalToConstant: 230).isActive = true

        func makeRow(_ label: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 85).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        let dimRow = NSStackView(views: [rowsField, NSTextField(labelWithString: "×"), colsField])
        dimRow.orientation = .horizontal; dimRow.spacing = 6
        stack.addArrangedSubview(makeRow("Rows × Cols:", dimRow))
        stack.addArrangedSubview(makeRow("Alignment:", alignPopup))
        stack.addArrangedSubview(booktabsCheck)
        stack.addArrangedSubview(makeRow("Caption:", captionField))
        stack.addArrangedSubview(makeRow("Label:", labelField))
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let rows = max(1, min(30, Int(rowsField.stringValue) ?? 4))
        let cols = max(1, min(15, Int(colsField.stringValue) ?? 3))
        let useBooktabs = (booktabsCheck.state == .on)

        let colSpec: String
        switch alignPopup.indexOfSelectedItem {
        case 1: colSpec = String(repeating: "c", count: cols)
        case 2: colSpec = String(repeating: "l", count: cols)
        case 3: colSpec = String(repeating: "r", count: cols)
        default: colSpec = "l" + String(repeating: "c", count: max(0, cols - 1))
        }
        let finalSpec = useBooktabs ? colSpec : ("|" + colSpec.map(String.init).joined(separator: "|") + "|")

        var out: [String] = [
            "\\begin{table}[htbp]",
            "    \\centering",
            "    \\caption{\(captionField.stringValue)}",
            "    \\label{\(labelField.stringValue)}",
            "    \\begin{tabular}{\(finalSpec)}",
            useBooktabs ? "        \\toprule" : "        \\hline"
        ]
        let headers = (1...cols).map { "<#Header \($0)#>" }.joined(separator: " & ")
        out.append("        \(headers) \\\\")
        out.append(useBooktabs ? "        \\midrule" : "        \\hline")
        if rows > 1 {
            for r in 1..<rows {
                let cells = (1...cols).map { "<#r\(r)c\($0)#>" }.joined(separator: " & ")
                out.append("        \(cells) \\\\")
            }
        }
        out.append(useBooktabs ? "        \\bottomrule" : "        \\hline")
        out.append("    \\end{tabular}")
        out.append("\\end{table}")
        return out.joined(separator: "\n") + "\n"
    }

    static func showQuickMatrix() -> String? {
        let alert = NSAlert()
        alert.messageText = "Quick Array / Matrix Wizard"
        alert.informativeText = "Generate a LaTeX matrix or piecewise cases environment:"
        alert.addButton(withTitle: "Insert Matrix")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 310, height: 110)

        let envPopup = NSPopUpButton()
        envPopup.addItems(withTitles: ["pmatrix", "bmatrix", "vmatrix", "Bmatrix", "Vmatrix", "matrix", "cases", "array"])
        let rowsField = NSTextField(string: "3")
        rowsField.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let colsField = NSTextField(string: "3")
        colsField.widthAnchor.constraint(equalToConstant: 60).isActive = true

        func makeRow(_ label: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 90).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        stack.addArrangedSubview(makeRow("Environment:", envPopup))
        let dimRow = NSStackView(views: [rowsField, NSTextField(labelWithString: "×"), colsField])
        dimRow.orientation = .horizontal; dimRow.spacing = 6
        stack.addArrangedSubview(makeRow("Rows × Cols:", dimRow))
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let env = envPopup.titleOfSelectedItem ?? "pmatrix"
        let rows = max(1, min(12, Int(rowsField.stringValue) ?? 3))
        let cols = env == "cases" ? 2 : max(1, min(12, Int(colsField.stringValue) ?? 3))

        let spec = env == "array" ? "{\(String(repeating: "c", count: cols))}" : ""
        var out: [String] = ["\\begin{\(env)}\(spec)"]
        for r in 1...rows {
            let cells = (1...cols).map { c in
                env == "cases"
                    ? (c == 1 ? "<#expr \(r)#>" : "\\text{if } <#cond \(r)#>")
                    : "<#a_{\(r),\(c)}#>"
            }.joined(separator: " & ")
            out.append("    \(cells)" + (r < rows ? " \\\\" : ""))
        }
        out.append("\\end{\(env)}")
        return out.joined(separator: "\n")
    }

    static func showQuickBeamer() -> String? {
        let alert = NSAlert()
        alert.messageText = "Quick Beamer Presentation Wizard"
        alert.informativeText = "Generate a clean Beamer presentation deck:"
        alert.addButton(withTitle: "Create Presentation")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 350, height: 195)

        let aspectPopup = NSPopUpButton()
        aspectPopup.addItems(withTitles: ["169 (16:9 Widescreen)", "43 (4:3 Classic)"])
        let themePopup = NSPopUpButton()
        themePopup.addItems(withTitles: ["Madrid", "Berlin", "Warsaw", "CambridgeUS", "Frankfurt", "default"])
        let titleField = NSTextField(string: "Research Talk Title")
        titleField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let authorField = NSTextField(string: NSFullUserName())
        authorField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let instField = NSTextField(string: "Department / University")
        instField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let slidesField = NSTextField(string: "4")
        slidesField.widthAnchor.constraint(equalToConstant: 60).isActive = true

        func makeRow(_ label: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 90).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        stack.addArrangedSubview(makeRow("Aspect Ratio:", aspectPopup))
        stack.addArrangedSubview(makeRow("Theme:", themePopup))
        stack.addArrangedSubview(makeRow("Title:", titleField))
        stack.addArrangedSubview(makeRow("Author:", authorField))
        stack.addArrangedSubview(makeRow("Institute:", instField))
        stack.addArrangedSubview(makeRow("Content Slides:", slidesField))
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let ratio = aspectPopup.indexOfSelectedItem == 0 ? "169" : "43"
        let theme = themePopup.titleOfSelectedItem ?? "Madrid"
        let nSlides = max(1, min(20, Int(slidesField.stringValue) ?? 4))

        var out: [String] = [
            "\\documentclass[aspectratio=\(ratio)]{beamer}",
            "\\usetheme{\(theme)}",
            "\\usepackage{amsmath,amssymb,booktabs,graphicx}",
            "",
            "\\title{\(titleField.stringValue)}",
            "\\author{\(authorField.stringValue)}",
            "\\institute{\(instField.stringValue)}",
            "\\date{\\today}",
            "",
            "\\begin{document}",
            "",
            "\\begin{frame}",
            "    \\titlepage",
            "\\end{frame}",
            ""
        ]
        for i in 1...nSlides {
            out.append("\\section{Section \(i)}")
            out.append("\\begin{frame}{<#Slide \(i) Title#>}")
            out.append("    \\begin{itemize}")
            out.append("        \\item <#Key point 1#>")
            out.append("        \\item <#Key point 2#>")
            out.append("    \\end{itemize}")
            out.append("\\end{frame}")
            out.append("")
        }
        out.append("\\end{document}")
        return out.joined(separator: "\n") + "\n"
    }

    static func showBibTeXEntry() -> String? {
        let alert = NSAlert()
        alert.messageText = "Insert BibTeX / BibLaTeX Entry"
        alert.informativeText = "Enter bibliographic fields to insert a formatted .bib entry:"
        alert.addButton(withTitle: "Insert Entry")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 380, height: 235)

        let typePopup = NSPopUpButton()
        typePopup.addItems(withTitles: ["inproceedings", "article", "book", "misc", "phdthesis", "techreport"])
        let keyField = NSTextField(string: "")
        keyField.placeholderString = "Auto-generated if blank (e.g. smith2026neural)"
        keyField.widthAnchor.constraint(equalToConstant: 265).isActive = true
        let authorField = NSTextField(string: "")
        authorField.placeholderString = "Last, First and Second, Author"
        authorField.widthAnchor.constraint(equalToConstant: 265).isActive = true
        let titleField = NSTextField(string: "")
        titleField.placeholderString = "Paper or Book Title"
        titleField.widthAnchor.constraint(equalToConstant: 265).isActive = true
        let venueField = NSTextField(string: "")
        venueField.placeholderString = "Proceedings of SIGIR / Journal Name"
        venueField.widthAnchor.constraint(equalToConstant: 265).isActive = true
        let yearField = NSTextField(string: "2026")
        yearField.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let pagesField = NSTextField(string: "")
        pagesField.placeholderString = "1--12"
        pagesField.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let doiField = NSTextField(string: "")
        doiField.placeholderString = "10.1145/..."
        doiField.widthAnchor.constraint(equalToConstant: 265).isActive = true

        func makeRow(_ label: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 95).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        stack.addArrangedSubview(makeRow("Entry Type:", typePopup))
        stack.addArrangedSubview(makeRow("Cite Key:", keyField))
        stack.addArrangedSubview(makeRow("Author:", authorField))
        stack.addArrangedSubview(makeRow("Title:", titleField))
        stack.addArrangedSubview(makeRow("Venue/Journal:", venueField))
        let yp = NSStackView(views: [yearField, NSTextField(labelWithString: "Pages:"), pagesField])
        yp.orientation = .horizontal; yp.spacing = 6
        stack.addArrangedSubview(makeRow("Year:", yp))
        stack.addArrangedSubview(makeRow("DOI / URL:", doiField))
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let entryType = typePopup.titleOfSelectedItem ?? "inproceedings"
        let author = authorField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let venue = venueField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let year = yearField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pages = pagesField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let doi = doiField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        var key = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            let firstSurname = author.split { $0 == "," || $0 == " " }.first.map(String.init)?.lowercased() ?? "ref"
            let firstWord = title.split(separator: " ").first(where: { $0.count > 3 }).map(String.init)?.lowercased() ?? "paper"
            let clean = { (s: String) in s.filter { $0.isLetter || $0.isNumber } }
            key = "\(clean(firstSurname))\(year)\(clean(firstWord))"
        }

        let venueFieldName = (entryType == "article") ? "journal" : (entryType == "book" ? "publisher" : "booktitle")
        var fields: [String] = []
        if !author.isEmpty { fields.append("  author    = {\(author)}") }
        if !title.isEmpty { fields.append("  title     = {{\(title)}}") }
        if !venue.isEmpty { fields.append("  \(venueFieldName.padding(toLength: 9, withPad: " ", startingAt: 0)) = {\(venue)}") }
        if !year.isEmpty { fields.append("  year      = {\(year)}") }
        if !pages.isEmpty { fields.append("  pages     = {\(pages)}") }
        if !doi.isEmpty { fields.append("  doi       = {\(doi)}") }

        return "@\(entryType){\(key),\n\(fields.joined(separator: ",\n"))\n}\n"
    }

    static func showTexdocPrompt(defaultPackage: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Package Documentation (texdoc)"
        alert.informativeText = "Enter a LaTeX package name (e.g. booktabs, amsmath, tikz, hyperref):"
        alert.addButton(withTitle: "Open Docs")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = defaultPackage
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let pkg = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return pkg.isEmpty ? nil : pkg
    }

    static func showMakeTemplatePrompt() -> String? {
        let alert = NSAlert()
        alert.messageText = "Make Template from Active Document"
        alert.informativeText = "Enter a name for your custom template (saved in Application Support):"
        alert.addButton(withTitle: "Save Template")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "My Conference Paper"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func showInstallationCheck(report: TeXInstallationReport, cwlPackageCount: Int) {
        let alert = NSAlert()
        alert.messageText = "LaTeX Toolchain & AiTexStudio Diagnostics"
        alert.informativeText = "\(report.formattedSummary)\n\nCompletion Database: \(cwlPackageCount) TeXstudio .cwl packages available (lazy-loaded)"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - Text Analysis & Word Repetitions Window

@MainActor
final class TextAnalysisWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private var report: TextAnalysisReport
    private let onJumpToLine: (Int) -> Void

    private let statsLabel = NSTextField(wrappingLabelWithString: "")
    private let segmented = NSSegmentedControl(labels: ["Word Frequencies", "Word Repetitions"], trackingMode: .selectOne, target: nil, action: nil)
    private let tableView = NSTableView()

    init(report: TextAnalysisReport, documentTitle: String, onJumpToLine: @escaping (Int) -> Void) {
        self.report = report
        self.onJumpToLine = onJumpToLine
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 460),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Text Analysis — \(documentTitle)"
        win.center()
        super.init(window: win)
        setupUI()
        refreshDisplay()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statsLabel.translatesAutoresizingMaskIntoConstraints = false

        segmented.selectedSegment = 0
        segmented.target = self
        segmented.action = #selector(tabChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false

        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 22
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)

        let col1 = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col1"))
        col1.title = "Word"
        col1.width = 240
        let col2 = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col2"))
        col2.title = "Details"
        col2.width = 220
        tableView.addTableColumn(col1)
        tableView.addTableColumn(col2)

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(statsLabel)
        content.addSubview(segmented)
        content.addSubview(scroll)

        NSLayoutConstraint.activate([
            statsLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            statsLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            statsLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            segmented.topAnchor.constraint(equalTo: statsLabel.bottomAnchor, constant: 10),
            segmented.centerXAnchor.constraint(equalTo: content.centerXAnchor),

            scroll.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14)
        ])
    }

    func update(report: TextAnalysisReport) {
        self.report = report
        refreshDisplay()
    }

    private func refreshDisplay() {
        let mins = String(format: "%.1f", report.readingTimeMinutes)
        statsLabel.stringValue = "Prose Words: \(report.wordCount)   ·   Unique: \(report.uniqueWordCount)   ·   Sentences: \(report.sentenceCount)\nCharacters: \(report.characterCount)   ·   Paragraphs: \(report.paragraphCount)   ·   Est. Reading Time: \(mins) min"
        segmented.setLabel("Word Frequencies (\(report.topWords.count))", forSegment: 0)
        segmented.setLabel("Repetitions (\(report.repetitions.count))", forSegment: 1)
        tableView.reloadData()
    }

    @objc private func tabChanged() { tableView.reloadData() }

    @objc private func rowDoubleClicked() {
        guard segmented.selectedSegment == 1 else { return }
        let row = tableView.selectedRow
        guard row >= 0 && row < report.repetitions.count else { return }
        onJumpToLine(report.repetitions[row].secondLine)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        segmented.selectedSegment == 0 ? report.topWords.count : report.repetitions.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let isCol1 = tableColumn?.identifier.rawValue == "col1"
        let txt: String
        if segmented.selectedSegment == 0 {
            let item = report.topWords[row]
            txt = isCol1 ? item.word : "\(item.count) occurrence(s)"
        } else {
            let rep = report.repetitions[row]
            txt = isCol1 ? rep.word : "Lines \(rep.firstLine) & \(rep.secondLine) (\(rep.wordDistance) words apart) — double-click to jump"
        }
        let lbl = NSTextField(labelWithString: txt)
        lbl.font = NSFont.systemFont(ofSize: 12)
        lbl.lineBreakMode = .byTruncatingTail
        return lbl
    }
}

// MARK: - User Macro & JavaScriptCore Editor Window

@MainActor
final class MacroManagerWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    let project: ProjectModel
    private var draftMacros: [UserMacro]
    private var selectedIndex: Int = 0

    private let listTable = NSTableView()
    private let nameField = NSTextField()
    private let kindPopup = NSPopUpButton()
    private let triggerField = NSTextField()
    private let descField = NSTextField()
    private let bodyTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 220))

    init(project: ProjectModel) {
        self.project = project
        self.draftMacros = project.userMacros
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 480),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "User Macros & JavaScript Editor"
        win.center()
        super.init(window: win)
        setupUI()
        loadSelectedIntoFields()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        // Left list
        listTable.headerView = nil
        listTable.rowHeight = 26
        listTable.dataSource = self
        listTable.delegate = self
        listTable.target = self
        listTable.action = #selector(selectionChanged)
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("macro"))
        col.width = 195
        listTable.addTableColumn(col)

        let listScroll = NSScrollView()
        listScroll.documentView = listTable
        listScroll.hasVerticalScroller = true
        listScroll.borderType = .bezelBorder
        listScroll.translatesAutoresizingMaskIntoConstraints = false

        let addBtn = NSButton(title: "+ Add", target: self, action: #selector(addMacro))
        addBtn.bezelStyle = .rounded; addBtn.controlSize = .small
        let delBtn = NSButton(title: "Delete", target: self, action: #selector(deleteMacro))
        delBtn.bezelStyle = .rounded; delBtn.controlSize = .small
        let listBar = NSStackView(views: [addBtn, delBtn, NSView()])
        listBar.orientation = .horizontal; listBar.spacing = 6
        listBar.translatesAutoresizingMaskIntoConstraints = false

        // Right editor
        kindPopup.addItems(withTitles: UserMacro.Kind.allCases.map(\.rawValue))
        nameField.placeholderString = "Macro name"
        triggerField.placeholderString = "Optional trigger (e.g. !thm)"
        descField.placeholderString = "Description"

        bodyTextView.minSize = NSSize(width: 0, height: 0)
        bodyTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        bodyTextView.textContainer?.widthTracksTextView = true
        bodyTextView.textContainer?.containerSize = NSSize(width: 480, height: CGFloat.greatestFiniteMagnitude)
        bodyTextView.isRichText = false
        bodyTextView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        bodyTextView.isAutomaticQuoteSubstitutionEnabled = false
        bodyTextView.isAutomaticDashSubstitutionEnabled = false
        bodyTextView.isVerticallyResizable = true
        bodyTextView.isHorizontallyResizable = false
        bodyTextView.autoresizingMask = [.width]

        let bodyScroll = NSScrollView()
        bodyScroll.documentView = bodyTextView
        bodyScroll.hasVerticalScroller = true
        bodyScroll.borderType = .bezelBorder
        bodyScroll.translatesAutoresizingMaskIntoConstraints = false

        let hintLbl = NSTextField(wrappingLabelWithString: "Snippet variables: %SEL%, %DATE%, %FILE%, <#placeholder#>.   JS API: editor.text, editor.selection, editor.line, editor.insertText(s), editor.replaceSelection(s), editor.setText(s), editor.status(msg).")
        hintLbl.font = NSFont.systemFont(ofSize: 10.5)
        hintLbl.textColor = .secondaryLabelColor

        let runBtn = NSButton(title: "Run Now", target: self, action: #selector(runCurrentMacro))
        runBtn.bezelStyle = .rounded
        let saveBtn = NSButton(title: "Save All Macros", target: self, action: #selector(saveAll))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"

        let actionRow = NSStackView(views: [NSView(), runBtn, saveBtn])
        actionRow.orientation = .horizontal; actionRow.spacing = 8

        func row(_ title: String, _ v: NSView) -> NSStackView {
            let l = NSTextField(labelWithString: title)
            l.alignment = .right
            l.widthAnchor.constraint(equalToConstant: 78).isActive = true
            let r = NSStackView(views: [l, v])
            r.orientation = .horizontal; r.spacing = 8
            return r
        }

        let rightStack = NSStackView(views: [
            row("Name:", nameField),
            row("Type:", kindPopup),
            row("Trigger:", triggerField),
            row("Notes:", descField),
            bodyScroll,
            hintLbl,
            actionRow
        ])
        rightStack.orientation = .vertical
        rightStack.alignment = .leading
        rightStack.spacing = 8
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        for r in rightStack.arrangedSubviews {
            r.widthAnchor.constraint(equalTo: rightStack.widthAnchor).isActive = true
        }
        bodyScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        content.addSubview(listScroll)
        content.addSubview(listBar)
        content.addSubview(rightStack)

        NSLayoutConstraint.activate([
            listScroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            listScroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            listScroll.widthAnchor.constraint(equalToConstant: 210),
            listScroll.bottomAnchor.constraint(equalTo: listBar.topAnchor, constant: -8),

            listBar.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            listBar.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor),
            listBar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),

            rightStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            rightStack.leadingAnchor.constraint(equalTo: listScroll.trailingAnchor, constant: 14),
            rightStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            rightStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14)
        ])

        listTable.reloadData()
        if !draftMacros.isEmpty {
            listTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    private func commitCurrentFields() {
        guard selectedIndex >= 0 && selectedIndex < draftMacros.count else { return }
        draftMacros[selectedIndex].name = nameField.stringValue.isEmpty ? "Untitled Macro" : nameField.stringValue
        draftMacros[selectedIndex].kind = UserMacro.Kind(rawValue: kindPopup.titleOfSelectedItem ?? "") ?? .snippet
        draftMacros[selectedIndex].trigger = triggerField.stringValue
        draftMacros[selectedIndex].description = descField.stringValue
        draftMacros[selectedIndex].body = bodyTextView.string
    }

    private func loadSelectedIntoFields() {
        guard selectedIndex >= 0 && selectedIndex < draftMacros.count else {
            nameField.stringValue = ""; triggerField.stringValue = ""; descField.stringValue = ""; bodyTextView.string = ""
            return
        }
        let m = draftMacros[selectedIndex]
        nameField.stringValue = m.name
        kindPopup.selectItem(withTitle: m.kind.rawValue)
        triggerField.stringValue = m.trigger
        descField.stringValue = m.description
        bodyTextView.string = m.body
    }

    @objc private func selectionChanged() {
        commitCurrentFields()
        let row = listTable.selectedRow
        if row >= 0 && row < draftMacros.count {
            selectedIndex = row
            loadSelectedIntoFields()
        }
    }

    @objc private func addMacro() {
        commitCurrentFields()
        draftMacros.append(UserMacro(name: "New Macro", kind: .snippet, body: "\\textbf{<#text#>}"))
        selectedIndex = draftMacros.count - 1
        listTable.reloadData()
        listTable.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
        loadSelectedIntoFields()
    }

    @objc private func deleteMacro() {
        guard selectedIndex >= 0 && selectedIndex < draftMacros.count else { return }
        draftMacros.remove(at: selectedIndex)
        selectedIndex = min(selectedIndex, max(0, draftMacros.count - 1))
        listTable.reloadData()
        if !draftMacros.isEmpty {
            listTable.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
        }
        loadSelectedIntoFields()
    }

    @objc private func runCurrentMacro() {
        commitCurrentFields()
        guard selectedIndex >= 0 && selectedIndex < draftMacros.count else { return }
        project.saveUserMacros(draftMacros)
        project.runUserMacro(draftMacros[selectedIndex])
    }

    @objc private func saveAll() {
        commitCurrentFields()
        project.saveUserMacros(draftMacros)
        listTable.reloadData()
        project.statusMessage = "Saved \(draftMacros.count) user macro(s)"
        project.notifyChange()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { draftMacros.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let m = draftMacros[row]
        let prefix = m.kind == .javascript ? "JS · " : ""
        let lbl = NSTextField(labelWithString: "\(prefix)\(m.name)")
        lbl.font = NSFont.systemFont(ofSize: 12)
        lbl.lineBreakMode = .byTruncatingTail
        return lbl
    }
}

// MARK: - Native PDFKit Split & Merge Utility Window

@MainActor
final class PDFSplitMergeWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let splitSourceField = NSTextField()
    private let splitPagesField = NSTextField(string: "1-2")
    private let splitStatus = NSTextField(labelWithString: "")

    private var mergeURLs: [URL] = []
    private let mergeTable = NSTableView()
    private let mergeStatus = NSTextField(labelWithString: "")

    init(initialPDF: URL?) {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "PDF Split & Merge (Apple PDFKit)"
        win.center()
        super.init(window: win)
        if let pdf = initialPDF {
            splitSourceField.stringValue = pdf.path
            mergeURLs = [pdf]
        }
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        guard let content = window?.contentView else { return }
        let tabs = NSTabView()
        tabs.translatesAutoresizingMaskIntoConstraints = false

        let splitTab = NSTabViewItem(identifier: "split")
        splitTab.label = "Split / Extract Pages"
        splitTab.view = buildSplitTab()
        tabs.addTabViewItem(splitTab)

        let mergeTab = NSTabViewItem(identifier: "merge")
        mergeTab.label = "Merge PDFs"
        mergeTab.view = buildMergeTab()
        tabs.addTabViewItem(mergeTab)

        content.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            tabs.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            tabs.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14)
        ])
    }

    private func buildSplitTab() -> NSView {
        splitSourceField.placeholderString = "Select input PDF…"
        splitSourceField.widthAnchor.constraint(equalToConstant: 310).isActive = true
        let chooseBtn = NSButton(title: "Choose…", target: self, action: #selector(chooseSplitSource))
        chooseBtn.bezelStyle = .rounded

        splitPagesField.placeholderString = "e.g. 1-3, 5, 8-10"
        splitPagesField.widthAnchor.constraint(equalToConstant: 240).isActive = true

        let exportBtn = NSButton(title: "Extract & Save PDF…", target: self, action: #selector(runSplit))
        exportBtn.bezelStyle = .rounded

        splitStatus.font = NSFont.systemFont(ofSize: 11.5)
        splitStatus.textColor = .secondaryLabelColor

        let srcRow = NSStackView(views: [NSTextField(labelWithString: "Source PDF:"), splitSourceField, chooseBtn])
        srcRow.orientation = .horizontal; srcRow.spacing = 8
        let pageRow = NSStackView(views: [NSTextField(labelWithString: "Page Range:"), splitPagesField])
        pageRow.orientation = .horizontal; pageRow.spacing = 8

        let stack = NSStackView(views: [srcRow, pageRow, exportBtn, splitStatus, NSView()])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 16, bottom: 16, right: 16)
        return stack
    }

    private func buildMergeTab() -> NSView {
        mergeTable.headerView = nil
        mergeTable.rowHeight = 22
        mergeTable.dataSource = self
        mergeTable.delegate = self
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pdf"))
        col.width = 430
        mergeTable.addTableColumn(col)

        let scroll = NSScrollView()
        scroll.documentView = mergeTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 145).isActive = true

        let addBtn = NSButton(title: "+ Add PDFs…", target: self, action: #selector(addMergePDFs))
        addBtn.bezelStyle = .rounded
        let rmBtn = NSButton(title: "Remove", target: self, action: #selector(removeMergePDF))
        rmBtn.bezelStyle = .rounded
        let mergeBtn = NSButton(title: "Merge & Save…", target: self, action: #selector(runMerge))
        mergeBtn.bezelStyle = .rounded

        let btnRow = NSStackView(views: [addBtn, rmBtn, NSView(), mergeBtn])
        btnRow.orientation = .horizontal; btnRow.spacing = 8

        mergeStatus.font = NSFont.systemFont(ofSize: 11.5)
        mergeStatus.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [scroll, btnRow, mergeStatus])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 14, right: 16)
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        return stack
    }

    @objc private func chooseSplitSource() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        if p.runModal() == .OK, let url = p.url {
            splitSourceField.stringValue = url.path
        }
    }

    @objc private func runSplit() {
        let srcURL = URL(fileURLWithPath: splitSourceField.stringValue)
        guard let srcDoc = PDFDocument(url: srcURL) else {
            splitStatus.stringValue = "⚠ Could not open source PDF."
            return
        }
        let indices = Self.parsePageRanges(splitPagesField.stringValue, maxPage: srcDoc.pageCount)
        guard !indices.isEmpty else {
            splitStatus.stringValue = "⚠ No valid pages in range (document has \(srcDoc.pageCount) pages)."
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.pdf]
        save.nameFieldStringValue = srcURL.deletingPathExtension().lastPathComponent + "_extracted.pdf"
        guard save.runModal() == .OK, let outURL = save.url else { return }

        let outDoc = PDFDocument()
        for (i, pageIdx) in indices.enumerated() {
            if let page = srcDoc.page(at: pageIdx) {
                outDoc.insert(page, at: i)
            }
        }
        if outDoc.write(to: outURL) {
            splitStatus.stringValue = "✓ Extracted \(indices.count) page(s) to \(outURL.lastPathComponent)"
        } else {
            splitStatus.stringValue = "⚠ Failed to write PDF."
        }
    }

    @objc private func addMergePDFs() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        p.allowsMultipleSelection = true
        if p.runModal() == .OK {
            mergeURLs.append(contentsOf: p.urls)
            mergeTable.reloadData()
        }
    }

    @objc private func removeMergePDF() {
        let r = mergeTable.selectedRow
        if r >= 0 && r < mergeURLs.count {
            mergeURLs.remove(at: r)
            mergeTable.reloadData()
        }
    }

    @objc private func runMerge() {
        guard mergeURLs.count >= 2 else {
            mergeStatus.stringValue = "⚠ Add at least 2 PDF files to merge."
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.pdf]
        save.nameFieldStringValue = "merged.pdf"
        guard save.runModal() == .OK, let outURL = save.url else { return }

        let outDoc = PDFDocument()
        var outIdx = 0
        for url in mergeURLs {
            guard let doc = PDFDocument(url: url) else { continue }
            for p in 0..<doc.pageCount {
                if let page = doc.page(at: p) {
                    outDoc.insert(page, at: outIdx)
                    outIdx += 1
                }
            }
        }
        if outDoc.write(to: outURL) {
            mergeStatus.stringValue = "✓ Merged \(mergeURLs.count) PDFs (\(outIdx) total pages) → \(outURL.lastPathComponent)"
        } else {
            mergeStatus.stringValue = "⚠ Failed to save merged PDF."
        }
    }

    /// Parses 1-based page ranges like `"1-3, 5, 7-9"` into 0-based page indices.
    static func parsePageRanges(_ spec: String, maxPage: Int) -> [Int] {
        var result: [Int] = []
        for token in spec.split(separator: ",") {
            let trimmed = token.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("-") {
                let parts = trimmed.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), a >= 1, b >= a {
                    for p in a...min(b, maxPage) { result.append(p - 1) }
                }
            } else if let single = Int(trimmed), single >= 1 && single <= maxPage {
                result.append(single - 1)
            }
        }
        return result
    }

    func numberOfRows(in tableView: NSTableView) -> Int { mergeURLs.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        NSTextField(labelWithString: "\(row + 1). \(mergeURLs[row].lastPathComponent)")
    }
}

// MARK: - Colorized Visual Diff Window (Git Diff & Two-File Diff)

@MainActor
final class DiffViewerWindowController: NSWindowController {
    private let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))

    init(title: String, unifiedDiffText: String) {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = title
        win.center()
        super.init(window: win)
        setupUI(diffText: unifiedDiffText)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI(diffText: String) {
        guard let content = window?.contentView else { return }

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 10, height: 10)

        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let attr = NSMutableAttributedString()
        for raw in diffText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(raw) + "\n"
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff ") {
                attrs[.foregroundColor] = NSColor.secondaryLabelColor
                attrs[.font] = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
            } else if line.hasPrefix("@@") {
                attrs[.foregroundColor] = NSColor.systemBlue
                attrs[.backgroundColor] = NSColor.systemBlue.withAlphaComponent(0.08)
            } else if line.hasPrefix("+") {
                attrs[.foregroundColor] = NSColor.systemGreen
                attrs[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.10)
            } else if line.hasPrefix("-") {
                attrs[.foregroundColor] = NSColor.systemRed
                attrs[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.10)
            }
            attr.append(NSAttributedString(string: line, attributes: attrs))
        }
        textView.textStorage?.setAttributedString(attr)

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
    }
}
