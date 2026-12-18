import AppKit
import AiTexStudioCore

@MainActor
final class DiagnosticsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let project: ProjectModel
    var onClose: (() -> Void)?

    private let segmented = NSSegmentedControl(labels: ["Issues (0)", "Build Log", "Terminal"], trackingMode: .selectOne, target: nil, action: nil)
    private let summaryLabel = NSTextField(labelWithString: "")
    private let copyLogBtn = NSButton(title: "Copy Log", target: nil, action: nil)
    private let clearTermBtn = NSButton(title: "Clear", target: nil, action: nil)

    private let issuesScroll = NSScrollView()
    private let issuesTable = NSTableView()
    private let logScroll = NSScrollView()
    private let logView = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))

    // Embedded Terminal tab
    private let terminalContainer = NSView()
    private let terminalOutputView = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    private let terminalInputField = NSTextField()
    private let terminalEngine = LatexBuildEngine()
    private var terminalHistory: [String] = []
    private var terminalHistoryIdx: Int = 0

    private var lastLogLength = -1

    init(project: ProjectModel) {
        self.project = project
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false

        segmented.selectedSegment = 0
        segmented.target = self
        segmented.action = #selector(tabSwitched)

        summaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        summaryLabel.textColor = .secondaryLabelColor

        copyLogBtn.bezelStyle = .rounded
        copyLogBtn.controlSize = .mini
        copyLogBtn.target = self
        copyLogBtn.action = #selector(copyLogClicked)
        copyLogBtn.isHidden = true

        clearTermBtn.bezelStyle = .rounded
        clearTermBtn.controlSize = .mini
        clearTermBtn.target = self
        clearTermBtn.action = #selector(clearTerminalClicked)
        clearTermBtn.isHidden = true

        let closeBtn = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Hide")!, target: self, action: #selector(closeClicked))
        closeBtn.isBordered = false
        closeBtn.toolTip = "Hide Diagnostics & Terminal Panel"

        let headerRow = NSStackView(views: [segmented, summaryLabel, NSView(), copyLogBtn, clearTermBtn, closeBtn])
        headerRow.orientation = .horizontal
        headerRow.spacing = 8
        headerRow.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerRow)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        // 0. Issues table
        issuesTable.headerView = nil
        issuesTable.rowHeight = 24
        issuesTable.usesAlternatingRowBackgroundColors = true
        issuesTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        issuesTable.dataSource = self
        issuesTable.delegate = self
        issuesTable.action = #selector(issueRowClicked)
        issuesTable.target = self
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("diag"))
        col.resizingMask = .autoresizingMask
        issuesTable.addTableColumn(col)

        issuesScroll.documentView = issuesTable
        issuesScroll.hasVerticalScroller = true
        issuesScroll.borderType = .noBorder
        issuesScroll.translatesAutoresizingMaskIntoConstraints = false

        // 1. Build log view
        logView.minSize = NSSize(width: 0, height: 0)
        logView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logView.textContainer?.widthTracksTextView = true
        logView.textContainer?.containerSize = NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude)
        logView.isEditable = false
        logView.isSelectable = true
        logView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        logView.textContainerInset = NSSize(width: 8, height: 6)
        logView.autoresizingMask = [.width]
        logView.isVerticallyResizable = true
        logView.isHorizontallyResizable = false

        logScroll.documentView = logView
        logScroll.hasVerticalScroller = true
        logScroll.borderType = .noBorder
        logScroll.translatesAutoresizingMaskIntoConstraints = false
        logScroll.isHidden = true

        // 2. Embedded Terminal view
        buildTerminalContainer()

        root.addSubview(header)
        root.addSubview(sep)
        root.addSubview(issuesScroll)
        root.addSubview(logScroll)
        root.addSubview(terminalContainer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 30),

            headerRow.topAnchor.constraint(equalTo: header.topAnchor),
            headerRow.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerRow.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerRow.trailingAnchor.constraint(equalTo: header.trailingAnchor),

            sep.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: root.trailingAnchor)
        ])

        for pane in [issuesScroll, logScroll, terminalContainer] {
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: sep.bottomAnchor),
                pane.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                pane.bottomAnchor.constraint(equalTo: root.bottomAnchor)
            ])
        }

        self.view = root
        syncFromModel()
    }

    private func buildTerminalContainer() {
        terminalContainer.translatesAutoresizingMaskIntoConstraints = false
        terminalContainer.isHidden = true

        terminalOutputView.minSize = NSSize(width: 0, height: 0)
        terminalOutputView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        terminalOutputView.textContainer?.widthTracksTextView = true
        terminalOutputView.textContainer?.containerSize = NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude)
        terminalOutputView.isEditable = false
        terminalOutputView.isSelectable = true
        terminalOutputView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        terminalOutputView.textContainerInset = NSSize(width: 8, height: 6)
        terminalOutputView.autoresizingMask = [.width]
        terminalOutputView.isVerticallyResizable = true
        terminalOutputView.isHorizontallyResizable = false
        terminalOutputView.string = "AiTexStudio Embedded Terminal (zsh · runs in project directory)\n"

        let outScroll = NSScrollView()
        outScroll.documentView = terminalOutputView
        outScroll.hasVerticalScroller = true
        outScroll.borderType = .noBorder
        outScroll.translatesAutoresizingMaskIntoConstraints = false

        let promptLbl = NSTextField(labelWithString: "$")
        promptLbl.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
        promptLbl.textColor = .controlAccentColor

        terminalInputField.placeholderString = "Run shell / TeX command (e.g. texcount main.tex, git status, latexmk -C)…"
        terminalInputField.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        terminalInputField.delegate = self

        let stopBtn = NSButton(title: "Stop", target: self, action: #selector(stopTerminalCommand))
        stopBtn.bezelStyle = .rounded
        stopBtn.controlSize = .mini

        let inputRow = NSStackView(views: [promptLbl, terminalInputField, stopBtn])
        inputRow.orientation = .horizontal
        inputRow.spacing = 6
        inputRow.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        inputRow.translatesAutoresizingMaskIntoConstraints = false

        let sep = NSBox(); sep.boxType = .separator; sep.translatesAutoresizingMaskIntoConstraints = false

        terminalContainer.addSubview(outScroll)
        terminalContainer.addSubview(sep)
        terminalContainer.addSubview(inputRow)

        NSLayoutConstraint.activate([
            outScroll.topAnchor.constraint(equalTo: terminalContainer.topAnchor),
            outScroll.leadingAnchor.constraint(equalTo: terminalContainer.leadingAnchor),
            outScroll.trailingAnchor.constraint(equalTo: terminalContainer.trailingAnchor),
            outScroll.bottomAnchor.constraint(equalTo: sep.topAnchor),

            sep.leadingAnchor.constraint(equalTo: terminalContainer.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: terminalContainer.trailingAnchor),
            sep.bottomAnchor.constraint(equalTo: inputRow.topAnchor),

            inputRow.leadingAnchor.constraint(equalTo: terminalContainer.leadingAnchor),
            inputRow.trailingAnchor.constraint(equalTo: terminalContainer.trailingAnchor),
            inputRow.bottomAnchor.constraint(equalTo: terminalContainer.bottomAnchor),
            inputRow.heightAnchor.constraint(equalToConstant: 28)
        ])
    }

    func focusTerminal() {
        segmented.selectedSegment = 2
        tabSwitched()
        view.window?.makeFirstResponder(terminalInputField)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let lw = logScroll.contentSize.width
        if lw > 20 {
            logView.setFrameSize(NSSize(width: lw, height: max(logView.frame.size.height, logScroll.contentSize.height)))
            logView.textContainer?.containerSize = NSSize(width: lw, height: CGFloat.greatestFiniteMagnitude)
        }
        if let termScroll = terminalOutputView.enclosingScrollView {
            let tw = termScroll.contentSize.width
            if tw > 20 {
                terminalOutputView.setFrameSize(NSSize(width: tw, height: max(terminalOutputView.frame.size.height, termScroll.contentSize.height)))
                terminalOutputView.textContainer?.containerSize = NSSize(width: tw, height: CGFloat.greatestFiniteMagnitude)
            }
        }
    }

    func syncFromModel() {
        segmented.setLabel("Issues (\(project.diagnostics.count))", forSegment: 0)
        summaryLabel.stringValue = "\(project.errorCount) errors · \(project.warningCount) warnings"
        issuesTable.reloadData()

        if project.buildLog.count != lastLogLength {
            lastLogLength = project.buildLog.count
            logView.string = project.buildLog.isEmpty ? "No build output yet." : project.buildLog
            logView.scrollToEndOfDocument(nil)
        }
    }

    @objc private func tabSwitched() {
        let sel = segmented.selectedSegment
        issuesScroll.isHidden = (sel != 0)
        logScroll.isHidden = (sel != 1)
        terminalContainer.isHidden = (sel != 2)
        copyLogBtn.isHidden = (sel != 1)
        clearTermBtn.isHidden = (sel != 2)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            runTerminalInput()
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) && !terminalHistory.isEmpty {
            terminalHistoryIdx = max(0, terminalHistoryIdx - 1)
            terminalInputField.stringValue = terminalHistory[terminalHistoryIdx]
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) && !terminalHistory.isEmpty {
            terminalHistoryIdx = min(terminalHistory.count, terminalHistoryIdx + 1)
            terminalInputField.stringValue = terminalHistoryIdx < terminalHistory.count ? terminalHistory[terminalHistoryIdx] : ""
            return true
        }
        return false
    }

    private func runTerminalInput() {
        let cmd = terminalInputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        terminalInputField.stringValue = ""
        terminalHistory.append(cmd)
        terminalHistoryIdx = terminalHistory.count

        let workDir = project.projectDirectory
            ?? project.activeTab?.fileURL?.deletingLastPathComponent()
            ?? FileManager.default.homeDirectoryForCurrentUser

        appendTerminal("\n$ \(cmd)\n")
        let texURL = project.structure.rootFileURL ?? project.activeTab?.fileURL
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath

        Task { [weak self] in
            guard let self else { return }
            let (code, _) = await self.terminalEngine.runShellCommand(
                cmd,
                workingDirectory: workDir,
                texFileURL: texURL,
                customTexBin: customBin
            ) { [weak self] chunk in
                Task { @MainActor [weak self] in
                    self?.appendTerminal(chunk)
                }
            }
            if code != 0 {
                self.appendTerminal("[exit \(code)]\n")
            }
            self.project.refreshFileTree()
        }
    }

    private func appendTerminal(_ s: String) {
        if terminalOutputView.string.count > 120_000 {
            terminalOutputView.string = String(terminalOutputView.string.suffix(60_000))
        }
        terminalOutputView.textStorage?.append(NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ]))
        terminalOutputView.scrollToEndOfDocument(nil)
    }

    @objc private func stopTerminalCommand() {
        terminalEngine.cancel()
        appendTerminal("^C\n")
    }

    @objc private func clearTerminalClicked() {
        terminalOutputView.string = ""
    }

    @objc private func copyLogClicked() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(project.buildLog, forType: .string)
    }

    @objc private func closeClicked() { onClose?() }

    @objc private func issueRowClicked() {
        let row = issuesTable.selectedRow
        guard row >= 0 && row < project.diagnostics.count else { return }
        let diag = project.diagnostics[row]
        project.jumpTo(fileURL: diag.fileURL, line: diag.line ?? 1)
    }

    @objc private func fixWithAIClicked(_ sender: NSButton) {
        let row = sender.tag
        guard row >= 0 && row < project.diagnostics.count else { return }
        let diag = project.diagnostics[row]
        project.jumpTo(fileURL: diag.fileURL, line: diag.line ?? 1)
        project.runQuickAIAction(.fixError)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { project.diagnostics.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let diag = project.diagnostics[row]
        let cell = NSTableCellView()

        let iconName: String
        let tint: NSColor
        switch diag.severity {
        case .error: iconName = "xmark.circle.fill"; tint = .systemRed
        case .warning: iconName = "exclamationmark.triangle.fill"; tint = .systemOrange
        case .badBox: iconName = "info.circle"; tint = .systemBlue
        }
        let icon = NSImageView(image: NSImage(systemSymbolName: iconName, accessibilityDescription: nil)!)
        icon.contentTintColor = tint
        icon.translatesAutoresizingMaskIntoConstraints = false

        let locText = diag.line.map { "\(diag.fileName):\($0)" } ?? diag.fileName
        let locLbl = NSTextField(labelWithString: locText)
        locLbl.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        locLbl.textColor = .secondaryLabelColor
        locLbl.translatesAutoresizingMaskIntoConstraints = false

        let msgLbl = NSTextField(labelWithString: diag.message)
        msgLbl.font = NSFont.systemFont(ofSize: 12)
        msgLbl.lineBreakMode = .byTruncatingTail
        msgLbl.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(icon); cell.addSubview(locLbl); cell.addSubview(msgLbl)

        var trailingAnchor = cell.trailingAnchor
        var trailingConst: CGFloat = -8

        if diag.severity == .error {
            let fixBtn = NSButton(title: "Fix with AI", target: self, action: #selector(fixWithAIClicked(_:)))
            fixBtn.bezelStyle = .rounded
            fixBtn.controlSize = .mini
            fixBtn.tag = row
            fixBtn.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(fixBtn)
            NSLayoutConstraint.activate([
                fixBtn.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                fixBtn.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            trailingAnchor = fixBtn.leadingAnchor
            trailingConst = -8
        }

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 14),
            locLbl.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            locLbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            locLbl.widthAnchor.constraint(greaterThanOrEqualToConstant: 95),
            msgLbl.leadingAnchor.constraint(equalTo: locLbl.trailingAnchor, constant: 10),
            msgLbl.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: trailingConst),
            msgLbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}
