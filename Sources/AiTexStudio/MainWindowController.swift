import AppKit
import AiTexStudioCore

@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSSplitViewDelegate, NSWindowDelegate {
    let project: ProjectModel
    var onOpenFolder: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onRequestCloseTab: ((UUID) -> Void)?
    var onRequestCloseOtherTabs: ((UUID) -> Void)?
    var onRequestOverleafSignIn: (() -> Void)?
    var onRequestOverleafGitClone: (() -> Void)?

    private static let overleafEngineMenuTitle = "☁ Overleaf Cloud"
    private static let sidebarWidthDefaultsKey = "AiTexStudio.sidebarWidth"

    let sidebarVC: SidebarViewController
    let editorVC: LatexEditorViewController
    let pdfVC: PDFPreviewViewController
    let aiVC: AIAssistantViewController
    let diagnosticsVC: DiagnosticsViewController

    private let outerSplit = NSSplitView()
    private let centerVerticalSplit = NSSplitView()
    private let pdfHostPane = NSView()
    private var detachedPDFWindow: NSWindow?
    private var preferredSidebarWidth: CGFloat = 250
    private var isApplyingInitialSplitLayout = true
    private var isAdjustingSplitProgrammatically = false

    private let statusLeftLabel = NSTextField(labelWithString: "Ready")
    private let statusRightLabel = NSTextField(labelWithString: "Ln 1, Col 1 · 0 words · UTF-8")
    private let compileToolbarButton = NSButton()
    private let engineToolbarPopup = NSPopUpButton()

    private enum ToolbarID {
        static let sidebar = NSToolbarItem.Identifier("toggleSidebar")
        static let compile = NSToolbarItem.Identifier("compile")
        static let engine = NSToolbarItem.Identifier("engine")
        static let sync = NSToolbarItem.Identifier("forwardSync")
        static let formatGroup = NSToolbarItem.Identifier("formatTools")
        static let diagnostics = NSToolbarItem.Identifier("toggleDiagnostics")
        static let pdf = NSToolbarItem.Identifier("togglePDF")
        static let ai = NSToolbarItem.Identifier("toggleAI")
    }

    init(project: ProjectModel) {
        self.project = project
        self.sidebarVC = SidebarViewController(project: project)
        self.editorVC = LatexEditorViewController(project: project)
        self.pdfVC = PDFPreviewViewController(project: project)
        self.aiVC = AIAssistantViewController(project: project)
        self.diagnosticsVC = DiagnosticsViewController(project: project)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1340, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "AiTexStudio"
        window.minSize = NSSize(width: 900, height: 560)
        window.toolbarStyle = .unified
        window.center()

        super.init(window: window)

        let savedSidebarW = UserDefaults.standard.double(forKey: Self.sidebarWidthDefaultsKey)
        if savedSidebarW >= 140 && savedSidebarW <= 800 {
            preferredSidebarWidth = CGFloat(savedSidebarW)
        }

        sidebarVC.onOpenFolder = { [weak self] in self?.onOpenFolder?() }
        sidebarVC.onRequestOverleafSignIn = { [weak self] in self?.onRequestOverleafSignIn?() }
        sidebarVC.onRequestOverleafGitClone = { [weak self] in self?.onRequestOverleafGitClone?() }
        aiVC.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        pdfVC.onToggleDetach = { [weak self] in self?.toggleDetachPDF() }
        diagnosticsVC.onClose = { [weak self] in
            self?.project.showDiagnostics = false
            self?.project.notifyChange()
        }
        editorVC.onCursorMoved = { [weak self] in self?.updateStatusBar() }
        editorVC.onRequestCloseTab = { [weak self] id in self?.onRequestCloseTab?(id) }
        editorVC.onRequestCloseOtherTabs = { [weak self] id in self?.onRequestCloseOtherTabs?(id) }

        setupToolbar(window)
        setupLayout(window)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateChanged),
            name: .aiTexStudioDidChange,
            object: project
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: .aiTexStudioSettingsDidChange,
            object: project.settings
        )

        applyAppearance()
        syncAll()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupToolbar(_ window: NSWindow) {
        let toolbar = NSToolbar(identifier: "AiTexStudioMainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
    }

    private func setupLayout(_ window: NSWindow) {
        guard let contentView = window.contentView else { return }

        // Vertical split in center: Editor on top, collapsible Diagnostics on bottom
        centerVerticalSplit.isVertical = false
        centerVerticalSplit.dividerStyle = .thin
        centerVerticalSplit.delegate = self
        centerVerticalSplit.addArrangedSubview(editorVC.view)
        centerVerticalSplit.addArrangedSubview(diagnosticsVC.view)
        centerVerticalSplit.setHoldingPriority(.init(250), forSubviewAt: 0)
        centerVerticalSplit.setHoldingPriority(.init(260), forSubviewAt: 1)

        // Dedicated host pane for PDF preview so PDF view can detach/dock seamlessly with zero duplicate PDFView RAM
        embedPDFViewInHost()

        // Outer horizontal split: Sidebar | Center | PDF Host | AI
        outerSplit.isVertical = true
        outerSplit.dividerStyle = .thin
        outerSplit.delegate = self
        outerSplit.translatesAutoresizingMaskIntoConstraints = false
        outerSplit.addArrangedSubview(sidebarVC.view)
        outerSplit.addArrangedSubview(centerVerticalSplit)
        outerSplit.addArrangedSubview(pdfHostPane)
        outerSplit.addArrangedSubview(aiVC.view)
        outerSplit.setHoldingPriority(.init(260), forSubviewAt: 0)
        outerSplit.setHoldingPriority(.init(250), forSubviewAt: 1)
        outerSplit.setHoldingPriority(.init(255), forSubviewAt: 2)
        outerSplit.setHoldingPriority(.init(260), forSubviewAt: 3)

        // Slim native status bar
        let statusSep = NSBox()
        statusSep.boxType = .separator
        statusSep.translatesAutoresizingMaskIntoConstraints = false

        let statusBar = NSView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false

        statusLeftLabel.font = NSFont.systemFont(ofSize: 11)
        statusLeftLabel.textColor = .secondaryLabelColor
        statusLeftLabel.lineBreakMode = .byTruncatingTail

        statusRightLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        statusRightLabel.textColor = .secondaryLabelColor

        let statusRow = NSStackView(views: [statusLeftLabel, NSView(), statusRightLabel])
        statusRow.orientation = .horizontal
        statusRow.edgeInsets = NSEdgeInsets(top: 3, left: 12, bottom: 3, right: 12)
        statusRow.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusRow)

        contentView.addSubview(outerSplit)
        contentView.addSubview(statusSep)
        contentView.addSubview(statusBar)

        NSLayoutConstraint.activate([
            outerSplit.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor),
            outerSplit.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            outerSplit.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            outerSplit.bottomAnchor.constraint(equalTo: statusSep.topAnchor),

            statusSep.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            statusSep.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            statusSep.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 24),

            statusRow.topAnchor.constraint(equalTo: statusBar.topAnchor),
            statusRow.bottomAnchor.constraint(equalTo: statusBar.bottomAnchor),
            statusRow.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            statusRow.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor)
        ])

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let sbW = self.preferredSidebarWidth
            let pdfDiv = max(sbW + 320, self.outerSplit.bounds.width * 0.62)
            self.outerSplit.setPosition(pdfDiv, ofDividerAt: 1)
            self.outerSplit.setPosition(sbW, ofDividerAt: 0)
            self.centerVerticalSplit.setPosition(max(300, self.centerVerticalSplit.bounds.height - 190), ofDividerAt: 0)
            self.isApplyingInitialSplitLayout = false
        }
    }

    private func embedPDFViewInHost() {
        let pv = pdfVC.view
        pv.removeFromSuperview()
        pv.translatesAutoresizingMaskIntoConstraints = false
        pdfHostPane.addSubview(pv)
        NSLayoutConstraint.activate([
            pv.topAnchor.constraint(equalTo: pdfHostPane.topAnchor),
            pv.leadingAnchor.constraint(equalTo: pdfHostPane.leadingAnchor),
            pv.trailingAnchor.constraint(equalTo: pdfHostPane.trailingAnchor),
            pv.bottomAnchor.constraint(equalTo: pdfHostPane.bottomAnchor)
        ])
    }

    // MARK: - Detachable PDF Window

    func toggleDetachPDF() {
        if let win = detachedPDFWindow {
            dockPDFWindow(win)
        } else {
            detachPDFWindow()
        }
    }

    private func detachPDFWindow() {
        guard detachedPDFWindow == nil else { return }
        let pdfWin = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        pdfWin.title = project.pdfURL.map { "\($0.lastPathComponent) — PDF Preview" } ?? "PDF Preview — AiTexStudio"
        pdfWin.minSize = NSSize(width: 400, height: 420)
        pdfWin.isReleasedWhenClosed = false
        pdfWin.delegate = self

        let pv = pdfVC.view
        pv.removeFromSuperview()
        pv.translatesAutoresizingMaskIntoConstraints = false
        if let cv = pdfWin.contentView {
            cv.addSubview(pv)
            NSLayoutConstraint.activate([
                pv.topAnchor.constraint(equalTo: cv.topAnchor),
                pv.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                pv.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                pv.bottomAnchor.constraint(equalTo: cv.bottomAnchor)
            ])
        }

        detachedPDFWindow = pdfWin
        pdfVC.isDetached = true
        pdfHostPane.isHidden = true
        outerSplit.adjustSubviews()

        if let mainFrame = window?.frame {
            pdfWin.setFrameOrigin(NSPoint(x: mainFrame.maxX + 16, y: mainFrame.minY))
        } else {
            pdfWin.center()
        }
        pdfWin.makeKeyAndOrderFront(nil)
    }

    private func dockPDFWindow(_ win: NSWindow) {
        detachedPDFWindow = nil
        win.delegate = nil
        win.orderOut(nil)
        pdfVC.isDetached = false
        embedPDFViewInHost()
        project.showPDFPreview = true
        pdfHostPane.isHidden = false
        outerSplit.adjustSubviews()
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === detachedPDFWindow {
            dockPDFWindow(win)
        }
    }

    func focusFindInFiles() {
        project.showSidebar = true
        syncAll()
        sidebarVC.focusFindInFiles()
    }

    func focusMathSymbols() {
        project.showSidebar = true
        syncAll()
        sidebarVC.focusMathSymbols()
    }

    func focusGitTab() {
        project.showSidebar = true
        syncAll()
        sidebarVC.focusGitTab()
    }

    func focusOverleafTab() {
        project.showSidebar = true
        syncAll()
        sidebarVC.focusOverleafTab()
    }

    func focusTerminal() {
        project.showDiagnostics = true
        syncAll()
        diagnosticsVC.focusTerminal()
    }

    func toggleSplitEditor() {
        editorVC.toggleSplitEditor()
    }

    func focusEditor() {
        window?.makeFirstResponder(editorVC.activeTextView)
    }

    func focusViewer() {
        if let pdfWin = detachedPDFWindow {
            pdfWin.makeKeyAndOrderFront(nil)
        } else {
            if !project.showPDFPreview {
                project.showPDFPreview = true
                syncAll()
            }
        }
        pdfVC.focusPDFView()
    }

    /// TeXstudio `Esc` ("Close Element"): closes open search bar or diagnostics panel cleanly.
    func closeActiveElement() -> Bool {
        if pdfVC.closeSearchBarIfOpen() { return true }
        if project.showDiagnostics {
            project.showDiagnostics = false
            syncAll()
            focusEditor()
            return true
        }
        return false
    }

    func openPDFSearch() {
        if detachedPDFWindow == nil {
            project.showPDFPreview = true
            syncAll()
        } else {
            detachedPDFWindow?.makeKeyAndOrderFront(nil)
        }
        pdfVC.openSearchBar()
    }

    @objc private func handleStateChanged() { syncAll() }

    @objc private func handleSettingsChanged() {
        applyAppearance()
        refreshEnginePopup()
        sidebarVC.applyTypography()
        editorVC.applyAppearanceAndFont(force: false)
        pdfVC.syncFromModel()
        aiVC.syncFromModel()
        project.scheduleStructureParse(immediate: true)
    }

    private func refreshEnginePopup() {
        let hasOverleaf = (project.activeOverleafBinding != nil)
        var titles = LatexEngine.allCases.map(\.rawValue)
        if hasOverleaf {
            titles.insert(Self.overleafEngineMenuTitle, at: 0)
        }
        let existing = engineToolbarPopup.itemTitles
        if existing != titles {
            engineToolbarPopup.removeAllItems()
            engineToolbarPopup.addItems(withTitles: titles)
        }
        if hasOverleaf && project.isUsingOverleafCloudBuild {
            engineToolbarPopup.selectItem(withTitle: Self.overleafEngineMenuTitle)
        } else {
            engineToolbarPopup.selectItem(withTitle: project.settings.texEngine.rawValue)
        }
    }

    func applyAppearance() {
        switch project.settings.appearanceMode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func syncAll() {
        let sidebarWasHidden = sidebarVC.view.isHidden
        let pdfWasHidden = pdfHostPane.isHidden
        let diagWasHidden = diagnosticsVC.view.isHidden
        let aiWasHidden = aiVC.view.isHidden

        // Panel visibility
        let hideSidebar = !project.showSidebar
        let hidePDF = (detachedPDFWindow != nil) || !project.showPDFPreview
        let hideAI = !project.showAIPanel
        let hideDiag = !project.showDiagnostics

        let outerVisibilityChanged =
            (sidebarWasHidden != hideSidebar) ||
            (pdfWasHidden != hidePDF) ||
            (aiWasHidden != hideAI)
        let centerVisibilityChanged = (diagWasHidden != hideDiag)

        sidebarVC.view.isHidden = hideSidebar
        pdfHostPane.isHidden = hidePDF
        aiVC.view.isHidden = hideAI
        diagnosticsVC.view.isHidden = hideDiag

        if outerVisibilityChanged {
            isAdjustingSplitProgrammatically = true
            defer { isAdjustingSplitProgrammatically = false }
            outerSplit.adjustSubviews()
            if !hideSidebar && outerSplit.bounds.width > 500 {
                let targetW = min(preferredSidebarWidth, max(140, outerSplit.bounds.width * 0.45))
                outerSplit.setPosition(targetW, ofDividerAt: 0)
            }
            if aiWasHidden && !hideAI && outerSplit.bounds.width > 700 {
                outerSplit.setPosition(outerSplit.bounds.width - 330, ofDividerAt: 2)
            }
        }
        if centerVisibilityChanged {
            centerVerticalSplit.adjustSubviews()
            if diagWasHidden && !hideDiag && centerVerticalSplit.bounds.height > 260 {
                centerVerticalSplit.setPosition(centerVerticalSplit.bounds.height - 190, ofDividerAt: 0)
            }
        }

        // Update window titles
        if let tab = project.activeTab {
            window?.title = "\(tab.title)\(tab.isDirty ? " — Edited" : "") — AiTexStudio"
        } else {
            window?.title = "AiTexStudio"
        }
        if let pdfWin = detachedPDFWindow {
            pdfWin.title = project.pdfURL.map { "\($0.lastPathComponent) — PDF Preview" } ?? "PDF Preview — AiTexStudio"
        }

        // Compile button state
        compileToolbarButton.image = NSImage(
            systemSymbolName: project.isBuilding ? "stop.fill" : "play.fill",
            accessibilityDescription: project.isBuilding ? "Stop Build" : "Compile"
        )
        compileToolbarButton.contentTintColor = project.isBuilding ? .systemRed : .controlAccentColor
        compileToolbarButton.toolTip = project.isBuilding
            ? "Stop Compilation (⌘.)"
            : (project.isUsingOverleafCloudBuild ? "Sync & Build PDF on Overleaf Cloud (F5)" : "Build & View (F5 / F1) · Compile (F6)")
        refreshEnginePopup()

        sidebarVC.syncFromModel()
        editorVC.syncFromModel()
        pdfVC.syncFromModel()
        aiVC.syncFromModel()
        diagnosticsVC.syncFromModel()
        updateStatusBar()
    }

    private func updateStatusBar() {
        var left = project.statusMessage
        if let binding = project.activeOverleafBinding {
            let modeTag = binding.compileOnOverleaf ? "Cloud" : "Local"
            left += "  ·  ☁ Overleaf: \(binding.projectName) (\(modeTag))"
        }
        if let root = project.structure.rootFileURL, root != project.activeTab?.fileURL {
            left += "  ·  Root: \(root.lastPathComponent)"
        }
        if project.settings.respectMagicComments, let magicProg = project.structure.magicComments.program {
            left += "  ·  %! \(magicProg)"
        }
        statusLeftLabel.stringValue = left

        let tab = project.activeTab
        let line = tab?.cursorLine ?? 1
        let col = tab?.cursorColumn ?? 1
        let words = project.structure.wordCount
        let errs = project.errorCount
        let warns = project.warningCount
        let diagPart = (errs > 0 || warns > 0) ? "⚠ \(errs)E \(warns)W  ·  " : ""
        let enc = tab?.encoding.rawValue ?? "UTF-8"
        let roPart = (tab?.isReadOnly == true) ? "  ·  Read-Only" : ""
        statusRightLabel.stringValue = "\(diagPart)\(words) words  ·  Ln \(line), Col \(col)  ·  \(enc)\(roPart)"
    }

    // MARK: - NSSplitViewDelegate

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
        if splitView === outerSplit {
            if view === sidebarVC.view || view === aiVC.view {
                return false
            }
        }
        return true
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        if splitView === outerSplit {
            guard splitView.bounds.width > 520 else { return proposedMinimumPosition }
            switch dividerIndex {
            case 0:
                return max(proposedMinimumPosition, 140)
            case 1:
                let leftEdge = sidebarVC.view.isHidden ? 0 : (sidebarVC.view.frame.width + splitView.dividerThickness)
                return max(proposedMinimumPosition, leftEdge + 220)
            default:
                return proposedMinimumPosition
            }
        }
        if splitView === centerVerticalSplit {
            guard splitView.bounds.height > 320 else { return proposedMinimumPosition }
            return max(proposedMinimumPosition, 200)
        }
        return proposedMinimumPosition
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        if splitView === outerSplit {
            guard splitView.bounds.width > 520 else { return proposedMaximumPosition }
            switch dividerIndex {
            case 0:
                let maxByWindow = max(360, splitView.bounds.width * 0.50)
                let maxKeepingEditor = max(140, proposedMaximumPosition - 220)
                return min(proposedMaximumPosition, min(maxByWindow, maxKeepingEditor))
            case 1:
                let aiReserve = aiVC.view.isHidden ? 0 : (aiVC.view.frame.width + splitView.dividerThickness)
                return min(proposedMaximumPosition, max(proposedMaximumPosition * 0.5, splitView.bounds.width - aiReserve - 220))
            case 2:
                return min(proposedMaximumPosition, splitView.bounds.width - 220)
            default:
                return proposedMaximumPosition
            }
        }
        if splitView === centerVerticalSplit {
            guard splitView.bounds.height > 320 else { return proposedMaximumPosition }
            return min(proposedMaximumPosition, splitView.bounds.height - 120)
        }
        return proposedMaximumPosition
    }

    func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        // Widen invisible mouse hit target around thin 1px dividers so dragging feels effortless
        if splitView.isVertical {
            return drawnRect.insetBy(dx: -4, dy: 0)
        } else {
            return drawnRect.insetBy(dx: 0, dy: -4)
        }
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !isApplyingInitialSplitLayout,
              !isAdjustingSplitProgrammatically,
              !CommandLine.arguments.contains("--smoke-test"),
              let sv = notification.object as? NSSplitView,
              sv === outerSplit,
              !sidebarVC.view.isHidden else { return }
        let w = sidebarVC.view.frame.width
        if w >= 140 && w <= 800 && abs(w - preferredSidebarWidth) > 0.5 {
            preferredSidebarWidth = w
            UserDefaults.standard.set(Double(w), forKey: Self.sidebarWidthDefaultsKey)
        }
    }

    /// Smoke-test verification that the left sidebar divider actually resizes wider and narrower
    /// via both programmatic positioning and real mouse dragging across sidebar tabs, and stays put across `syncAll()`.
    func verifySidebarResizable() -> Bool {
        guard let window else { return false }
        window.layoutIfNeeded()

        func performDividerMouseDrag(deltaX: CGFloat, startDx: CGFloat = 0.5) -> CGFloat {
            window.layoutIfNeeded()
            let startInSplit = NSPoint(x: sidebarVC.view.frame.maxX + startDx, y: outerSplit.bounds.midY)
            let endInSplit = NSPoint(x: startInSplit.x + deltaX, y: outerSplit.bounds.midY)
            let startWin = outerSplit.convert(startInSplit, to: nil)
            let endWin = outerSplit.convert(endInSplit, to: nil)
            let now = ProcessInfo.processInfo.systemUptime
            guard let downEv = NSEvent.mouseEvent(
                    with: .leftMouseDown, location: startWin, modifierFlags: [],
                    timestamp: now, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 100, clickCount: 1, pressure: 1
                  ),
                  let dragEv = NSEvent.mouseEvent(
                    with: .leftMouseDragged, location: endWin, modifierFlags: [],
                    timestamp: now + 0.01, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 101, clickCount: 1, pressure: 1
                  ),
                  let upEv = NSEvent.mouseEvent(
                    with: .leftMouseUp, location: endWin, modifierFlags: [],
                    timestamp: now + 0.02, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 102, clickCount: 1, pressure: 1
                  ) else {
                return sidebarVC.view.frame.width
            }
            // LIFO front-of-queue posting so NSSplitView's tracking loop receives dragEv immediately, then upEv
            NSApp.postEvent(upEv, atStart: true)
            NSApp.postEvent(dragEv, atStart: true)
            outerSplit.mouseDown(with: downEv)
            window.layoutIfNeeded()
            return sidebarVC.view.frame.width
        }

        // 1. Verify hit-testing around the 1px divider hits outerSplit (effectiveRect widened)
        let divX = sidebarVC.view.frame.maxX
        for dx: CGFloat in [-3.0, 0.0, 0.5, 3.0] {
            let hit = window.contentView?.hitTest(outerSplit.convert(NSPoint(x: divX + dx, y: outerSplit.bounds.midY), to: nil))
            if hit !== outerSplit {
                fputs("Smoke-test sidebar hitTest check failed at dx=\(dx): got \(String(describing: hit))\n", stderr)
                return false
            }
        }

        // 2. Verify real mouse dragging wider & narrower works on multiple sidebar tabs (Outline, Files, Overleaf)
        //    including grabbing within the widened effectiveRect (-3px and +3px around the 1px divider)
        outerSplit.setPosition(250, ofDividerAt: 0)
        window.layoutIfNeeded()
        sidebarVC.focusOutlineTab()
        let draggedWide = performDividerMouseDrag(deltaX: 140, startDx: 0.5) // 250 -> ~390

        sidebarVC.focusFilesTab()
        let draggedNarrow = performDividerMouseDrag(deltaX: -220, startDx: -3.0) // ~390 -> ~170

        sidebarVC.focusOverleafTab()
        let draggedOverleaf = performDividerMouseDrag(deltaX: 160, startDx: 3.0) // ~170 -> ~330
        sidebarVC.focusOutlineTab()

        // 3. Verify setPosition & stability across syncAll()
        outerSplit.setPosition(380, ofDividerAt: 0)
        window.layoutIfNeeded()
        let wideW = sidebarVC.view.frame.width

        outerSplit.setPosition(160, ofDividerAt: 0)
        window.layoutIfNeeded()
        let narrowW = sidebarVC.view.frame.width

        syncAll()
        window.layoutIfNeeded()
        let afterSyncW = sidebarVC.view.frame.width

        let ok = abs(draggedWide - 390) < 6
            && abs(draggedNarrow - 170) < 6
            && abs(draggedOverleaf - 330) < 6
            && abs(wideW - 380) < 4
            && abs(narrowW - 160) < 4
            && abs(afterSyncW - 160) < 4
        if !ok {
            fputs(
                "Smoke-test sidebar resize check failed: draggedWide=\(draggedWide), draggedNarrow=\(draggedNarrow), draggedOverleaf=\(draggedOverleaf), wide=\(wideW), narrow=\(narrowW), afterSync=\(afterSyncW)\n",
                stderr
            )
        }
        return ok
    }

    /// Smoke-test verification that Left Panel (sidebar) and Tab Title fonts & sizes update live
    /// and independently without breaking layout or sidebar resizing.
    func verifyPanelAndTabFontsAdjustable() -> Bool {
        guard let window else { return false }
        let defaults = UserDefaults.standard
        let keys = ["sidebarFontName", "sidebarFontSize", "tabTitleFontName", "tabTitleFontSize"]
        var savedObjects: [String: Any?] = [:]
        for k in keys { savedObjects[k] = defaults.object(forKey: k) }
        let origSbName = project.settings.sidebarFontName
        let origSbSize = project.settings.sidebarFontSize
        let origTabName = project.settings.tabTitleFontName
        let origTabSize = project.settings.tabTitleFontSize

        defer {
            project.settings.sidebarFontName = origSbName
            project.settings.sidebarFontSize = origSbSize
            project.settings.tabTitleFontName = origTabName
            project.settings.tabTitleFontSize = origTabSize
            for k in keys {
                if let existing = savedObjects[k] ?? nil {
                    defaults.set(existing, forKey: k)
                } else {
                    defaults.removeObject(forKey: k)
                }
            }
        }

        // 1. Small sidebar font + large Georgia tab title font
        project.settings.sidebarFontName = "Menlo"
        project.settings.sidebarFontSize = 10.0
        project.settings.tabTitleFontName = "Georgia"
        project.settings.tabTitleFontSize = 20.0
        window.layoutIfNeeded()

        let sbSmall = sidebarVC.debugTypographySnapshot
        let tabLarge = editorVC.debugTabBarSnapshot

        // 2. Large Georgia sidebar font + small Helvetica Neue tab title font
        project.settings.sidebarFontName = "Georgia"
        project.settings.sidebarFontSize = 22.0
        project.settings.tabTitleFontName = "Helvetica Neue"
        project.settings.tabTitleFontSize = 10.0
        window.layoutIfNeeded()

        let sbLarge = sidebarVC.debugTypographySnapshot
        let tabSmall = editorVC.debugTabBarSnapshot
        let stillResizableAtLargeFont = verifySidebarResizable()

        let sbHeaderScaled = (sbLarge.headerFont?.pointSize ?? 0) > (sbSmall.headerFont?.pointSize ?? 99) + 8
        let sbRowsScaled = sbLarge.outlineRowHeight > sbSmall.outlineRowHeight + 10
            && sbLarge.filesRowHeight > sbSmall.filesRowHeight + 10
        let sbFamiliesApplied = (sbSmall.headerFont?.familyName == "Menlo")
            && (sbLarge.headerFont?.familyName == "Georgia")

        let tabSizeScaled = abs((tabLarge.firstTitleFont?.pointSize ?? 0) - 20.0) < 0.1
            && abs((tabSmall.firstTitleFont?.pointSize ?? 0) - 10.0) < 0.1
            && tabLarge.barHeight > tabSmall.barHeight + 6
        let tabFamiliesApplied = (tabLarge.firstTitleFont?.familyName == "Georgia")
            && (tabSmall.firstTitleFont?.familyName == "Helvetica Neue")

        let ok = sbHeaderScaled && sbRowsScaled && sbFamiliesApplied && tabSizeScaled && tabFamiliesApplied && stillResizableAtLargeFont
        if !ok {
            fputs(
                "Smoke-test panel/tab font check failed: sbSmall=\(String(describing: sbSmall)), sbLarge=\(String(describing: sbLarge)), tabLarge=\(String(describing: tabLarge)), tabSmall=\(String(describing: tabSmall)), resizable=\(stillResizableAtLargeFont)\n",
                stderr
            )
        }
        return ok
    }

    /// Smoke-test verification of the tab right-click context menu:
    /// open-doc switcher, Move to other view, Move all others / Move all to other view,
    /// Split Vertically/Horizontally, Copy file path, Show in Finder, Set/Unset Read-Only, Close, Close All Other Documents.
    func verifyTabContextMenuActions() -> Bool {
        guard let window else { return false }
        let savedRecent = UserDefaults.standard.object(forKey: "recentFilePaths")
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-TabMenu-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tmpDir)
            if let savedRecent {
                UserDefaults.standard.set(savedRecent, forKey: "recentFilePaths")
            } else {
                UserDefaults.standard.removeObject(forKey: "recentFilePaths")
            }
        }

        let u1 = tmpDir.appendingPathComponent("main.tex")
        let u2 = tmpDir.appendingPathComponent("05_amm_vs_ir.tex")
        let u3 = tmpDir.appendingPathComponent("references.bib")
        try? "\\section{Main}\n".write(to: u1, atomically: true, encoding: .utf8)
        try? "\\section{Section 5}\n".write(to: u2, atomically: true, encoding: .utf8)
        try? "@article{k2026, title={Test}}\n".write(to: u3, atomically: true, encoding: .utf8)

        project.closeAllTabs()
        project.openFile(u1)
        project.openFile(u2)
        project.openFile(u3)
        syncAll()
        window.layoutIfNeeded()

        guard project.tabs.count == 3,
              let t1 = project.tabs.first(where: { $0.fileURL == u1.standardizedFileURL }),
              let t2 = project.tabs.first(where: { $0.fileURL == u2.standardizedFileURL }),
              let t3 = project.tabs.first(where: { $0.fileURL == u3.standardizedFileURL }) else {
            fputs("Smoke-test tab menu: failed to open 3 test tabs\n", stderr)
            return false
        }

        // 1. Inspect menu items for a tab in View 0
        let menu0 = editorVC.buildTabContextMenu(for: t2.id, viewGroup: 0)
        let titles0 = menu0.items.filter { !$0.isSeparatorItem }.map(\.title)
        let expected0 = [
            "main.tex", "05_amm_vs_ir.tex", "references.bib",
            "Move to other view", "Move all others to other view", "Split Vertically",
            "Copy file path", "Show in Finder", "Set Read-Only",
            "Close", "Close All Other Documents"
        ]
        guard titles0 == expected0 else {
            fputs("Smoke-test tab menu titles mismatch: got \(titles0)\n", stderr)
            return false
        }

        // 2. Test Copy file path (save & restore pasteboard)
        let savedClip = NSPasteboard.general.string(forType: .string)
        if let copyItem = menu0.item(withTitle: "Copy file path"), let action = copyItem.action {
            _ = copyItem.target?.perform(action, with: copyItem)
        }
        let copied = NSPasteboard.general.string(forType: .string)
        if let savedClip {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(savedClip, forType: .string)
        }
        guard copied == u2.standardizedFileURL.path else {
            fputs("Smoke-test Copy file path failed: got \(String(describing: copied))\n", stderr)
            return false
        }

        // 3. Test Show in Finder item is enabled for saved file
        guard menu0.item(withTitle: "Show in Finder")?.isEnabled == true else {
            fputs("Smoke-test Show in Finder should be enabled for existing file\n", stderr)
            return false
        }

        // 4. Test Move to other view -> opens dual view with t2 in secondary view
        if let moveItem = menu0.item(withTitle: "Move to other view"), let action = moveItem.action {
            _ = moveItem.target?.perform(action, with: moveItem)
        }
        syncAll()
        window.layoutIfNeeded()
        let snapDual = editorVC.debugDualViewSnapshot
        guard snapDual.isDualViewOpen && snapDual.isVerticalDivider && snapDual.primaryTabCount == 2 && snapDual.secondaryTabCount == 1 else {
            fputs("Smoke-test Move to other view failed: \(snapDual)\n", stderr)
            return false
        }

        // 5. Test Split Vertically -> flips to stacked top/bottom (isVertical == false) & menu offers "Split Horizontally"
        if let splitItem = menu0.item(withTitle: "Split Vertically"), let action = splitItem.action {
            _ = splitItem.target?.perform(action, with: splitItem)
        }
        syncAll()
        window.layoutIfNeeded()
        let menu1 = editorVC.buildTabContextMenu(for: t2.id, viewGroup: 1)
        let snapVert = editorVC.debugDualViewSnapshot
        guard !snapVert.isVerticalDivider
            && menu1.item(withTitle: "Split Horizontally") != nil
            && menu1.item(withTitle: "Move all to other view") != nil else {
            fputs("Smoke-test Split Vertically / secondary menu failed: \(snapVert)\n", stderr)
            return false
        }

        // 6. Test Set Read-Only -> disables editing in secondary pane, menu flips to "Unset Read-Only"
        if let roItem = menu1.item(withTitle: "Set Read-Only"), let action = roItem.action {
            _ = roItem.target?.perform(action, with: roItem)
        }
        syncAll()
        let snapRO = editorVC.debugDualViewSnapshot
        let menuRO = editorVC.buildTabContextMenu(for: t2.id, viewGroup: 1)
        guard !snapRO.secondaryEditable && menuRO.item(withTitle: "Unset Read-Only") != nil else {
            fputs("Smoke-test Set Read-Only failed: \(snapRO)\n", stderr)
            return false
        }

        // 7. Test Move all to other view -> collapses dual view cleanly
        if let moveAllItem = menuRO.item(withTitle: "Move all to other view"), let action = moveAllItem.action {
            _ = moveAllItem.target?.perform(action, with: moveAllItem)
        }
        syncAll()
        guard !editorVC.debugDualViewSnapshot.isDualViewOpen && project.primaryTabs.count == 3 else {
            fputs("Smoke-test Move all to other view failed\n", stderr)
            return false
        }

        // 8. Test Move all others to other view (keeping t1 in primary -> t2 & t3 move to secondary)
        let menuMoveOthers = editorVC.buildTabContextMenu(for: t1.id, viewGroup: 0)
        if let moItem = menuMoveOthers.item(withTitle: "Move all others to other view"), let action = moItem.action {
            _ = moItem.target?.perform(action, with: moItem)
        }
        syncAll()
        guard editorVC.debugDualViewSnapshot.isDualViewOpen
            && project.primaryTabs.map(\.id) == [t1.id]
            && project.secondaryTabs.count == 2 else {
            fputs("Smoke-test Move all others to other view failed\n", stderr)
            return false
        }

        // 9. Test Close All Other Documents (keeping t3) -> leaves only t3 in primary view
        let menuCloseOthers = editorVC.buildTabContextMenu(for: t3.id, viewGroup: 1)
        if let coItem = menuCloseOthers.item(withTitle: "Close All Other Documents"), let action = coItem.action {
            _ = coItem.target?.perform(action, with: coItem)
        }
        syncAll()
        guard project.tabs.count == 1 && project.tabs[0].id == t3.id && !editorVC.debugDualViewSnapshot.isDualViewOpen else {
            fputs("Smoke-test Close All Other Documents failed\n", stderr)
            return false
        }

        return true
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            ToolbarID.sidebar,
            .space,
            ToolbarID.compile,
            ToolbarID.engine,
            ToolbarID.sync,
            .space,
            ToolbarID.formatGroup,
            .flexibleSpace,
            ToolbarID.diagnostics,
            ToolbarID.pdf,
            ToolbarID.ai
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        switch itemIdentifier {
        case ToolbarID.sidebar:
            item.label = "Sidebar"
            item.toolTip = "Toggle Sidebar (⌘\\)"
            item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Sidebar")
            item.target = self
            item.action = #selector(toggleSidebar)

        case ToolbarID.compile:
            compileToolbarButton.bezelStyle = .texturedRounded
            compileToolbarButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Build & View")
            compileToolbarButton.contentTintColor = .controlAccentColor
            compileToolbarButton.target = self
            compileToolbarButton.action = #selector(compileOrStop)
            compileToolbarButton.toolTip = "Build & View (F5 / F1) · Compile (F6)"
            item.label = "Build & View"
            item.view = compileToolbarButton

        case ToolbarID.engine:
            engineToolbarPopup.removeAllItems()
            engineToolbarPopup.addItems(withTitles: LatexEngine.allCases.map(\.rawValue))
            engineToolbarPopup.selectItem(withTitle: project.settings.texEngine.rawValue)
            engineToolbarPopup.bezelStyle = .texturedRounded
            engineToolbarPopup.controlSize = .regular
            engineToolbarPopup.target = self
            engineToolbarPopup.action = #selector(engineSelected)
            engineToolbarPopup.toolTip = "LaTeX Compiler Engine"
            item.label = "Engine"
            item.view = engineToolbarPopup

        case ToolbarID.sync:
            item.label = "View / Sync"
            item.toolTip = "View PDF / Forward Sync (F7 / ⌘J)"
            item.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Forward Sync")
            item.target = self
            item.action = #selector(forwardSync)

        case ToolbarID.formatGroup:
            let seg = NSSegmentedControl(images: [
                NSImage(systemSymbolName: "bold", accessibilityDescription: "Bold")!,
                NSImage(systemSymbolName: "italic", accessibilityDescription: "Italic")!,
                NSImage(systemSymbolName: "function", accessibilityDescription: "Math")!,
                NSImage(systemSymbolName: "percent", accessibilityDescription: "Comment")!
            ], trackingMode: .momentary, target: self, action: #selector(formatSegmentClicked(_:)))
            seg.segmentStyle = .texturedRounded
            item.label = "Format"
            item.toolTip = "Bold (⌘B) · Italic (⌘I) · Math (⇧⌘M) · Comment (⌘T)"
            item.view = seg

        case ToolbarID.diagnostics:
            item.label = "Diagnostics"
            item.toolTip = "Toggle Diagnostics & Build Log (⌥⌘L)"
            item.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: "Diagnostics")
            item.target = self
            item.action = #selector(toggleDiagnostics)

        case ToolbarID.pdf:
            item.label = "PDF"
            item.toolTip = "Toggle PDF Preview (⌥⌘V · F7)"
            item.image = NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: "PDF Preview")
            item.target = self
            item.action = #selector(togglePDF)

        case ToolbarID.ai:
            item.label = "AI Assistant"
            item.toolTip = "Toggle AI Assistant (⌥⌘A)"
            item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "AI Assistant")
            item.target = self
            item.action = #selector(toggleAI)

        default:
            return nil
        }
        return item
    }

    // MARK: - Actions

    @objc func toggleSidebar() { project.showSidebar.toggle(); project.notifyChange() }
    @objc func togglePDF() {
        if let win = detachedPDFWindow {
            dockPDFWindow(win)
        } else {
            project.showPDFPreview.toggle()
            project.notifyChange()
        }
    }
    @objc func toggleAI() { project.showAIPanel.toggle(); project.notifyChange() }
    @objc func toggleDiagnostics() { project.showDiagnostics.toggle(); project.notifyChange() }

    @objc func compileOrStop() {
        if project.isBuilding { project.stopBuild() }
        else { Task { await project.compileAndSyncActiveProject() } }
    }

    @objc func engineSelected() {
        guard let title = engineToolbarPopup.titleOfSelectedItem else { return }
        if title == Self.overleafEngineMenuTitle {
            project.setOverleafCompileMode(true)
        } else if let eng = LatexEngine(rawValue: title) {
            if project.activeOverleafBinding != nil {
                project.setOverleafCompileMode(false)
            }
            project.settings.texEngine = eng
        }
    }

    @objc func forwardSync() { project.viewPDFOrForwardSync() }

    @objc private func formatSegmentClicked(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0: project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "\\textbf{", suffix: "}"), text: "")
        case 1: project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "\\textit{", suffix: "}"), text: "")
        case 2: project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "$", suffix: "$"), text: "")
        case 3: project.pendingEdit = EditorEditRequest(mode: .toggleComment, text: "")
        default: return
        }
        project.notifyChange()
    }
}
