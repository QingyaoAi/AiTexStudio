import AppKit
import CoreImage
import PDFKit
import AiTexStudioCore

// MARK: - Subclassed PDFView with SyncTeX Inverse Search & Vector 2.2x Magnifier Loupe

final class SyncTeXPDFView: PDFView {
    var onInverseClick: ((Int, CGPoint, CGFloat) -> Void)?
    var isMagnifierToolActive: Bool = false

    private var highlightAnnotations: [(PDFPage, PDFAnnotation)] = []
    private var clearTimer: Timer?
    private var loupeOverlay: NSImageView?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let viewPoint = convert(event.locationInWindow, from: nil)
            if let page = page(for: viewPoint, nearest: true), let doc = document {
                let pageIndex = doc.index(for: page)
                let pagePoint = convert(viewPoint, to: page)
                let bounds = page.bounds(for: .mediaBox)
                onInverseClick?(pageIndex, pagePoint, bounds.height)
                return
            }
        }
        if isMagnifierToolActive || event.modifierFlags.contains(.option) {
            showLoupe(at: convert(event.locationInWindow, from: nil))
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if loupeOverlay != nil {
            showLoupe(at: convert(event.locationInWindow, from: nil))
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if loupeOverlay != nil {
            hideLoupe()
            return
        }
        super.mouseUp(with: event)
    }

    private func showLoupe(at viewPoint: NSPoint) {
        guard let page = page(for: viewPoint, nearest: true) else { return }
        let pagePoint = convert(viewPoint, to: page)
        let loupeSize: CGFloat = 200
        let zoom: CGFloat = max(2.2, scaleFactor * 2.2)

        let img = NSImage(size: NSSize(width: loupeSize, height: loupeSize), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.translateBy(x: loupeSize / 2, y: loupeSize / 2)
            ctx.scaleBy(x: zoom, y: zoom)
            ctx.translateBy(x: -pagePoint.x, y: -pagePoint.y)
            page.draw(with: .mediaBox, to: ctx)
            ctx.restoreGState()
            return true
        }

        let overlay = loupeOverlay ?? {
            let iv = NSImageView(frame: NSRect(x: 0, y: 0, width: loupeSize, height: loupeSize))
            iv.wantsLayer = true
            iv.layer?.cornerRadius = loupeSize / 2
            iv.layer?.masksToBounds = true
            iv.layer?.borderWidth = 2.0
            iv.layer?.borderColor = NSColor.controlAccentColor.cgColor
            iv.shadow = NSShadow()
            iv.shadow?.shadowBlurRadius = 10
            iv.shadow?.shadowColor = NSColor.black.withAlphaComponent(0.35)
            addSubview(iv)
            self.loupeOverlay = iv
            return iv
        }()

        overlay.image = img
        overlay.frame = NSRect(
            x: viewPoint.x - loupeSize / 2,
            y: viewPoint.y - loupeSize / 2,
            width: loupeSize,
            height: loupeSize
        )
    }

    private func hideLoupe() {
        loupeOverlay?.removeFromSuperview()
        loupeOverlay = nil
    }

    func highlightForwardSync(_ result: SyncTeXForwardResult) {
        clearForwardHighlight()
        guard let doc = document,
              result.pageIndex >= 0,
              result.pageIndex < doc.pageCount,
              let page = doc.page(at: result.pageIndex) else { return }

        let pageBounds = page.bounds(for: .mediaBox)
        let rects = result.pdfKitRects(pageHeight: pageBounds.height)
        guard let firstRect = rects.first else { return }

        go(to: firstRect.insetBy(dx: -40, dy: -80), on: page)

        for r in rects {
            let ann = PDFAnnotation(bounds: r.insetBy(dx: -2, dy: -2), forType: .highlight, withProperties: nil)
            ann.color = NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.28, alpha: 0.45)
            page.addAnnotation(ann)
            highlightAnnotations.append((page, ann))
        }

        clearTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clearForwardHighlight()
            }
        }
    }

    func clearForwardHighlight() {
        clearTimer?.invalidate()
        clearTimer = nil
        for (page, ann) in highlightAnnotations {
            page.removeAnnotation(ann)
        }
        highlightAnnotations.removeAll()
    }
}

// MARK: - Fullscreen Presentation Mode Window (for Beamer / Talks)

@MainActor
final class PDFPresentationWindowController: NSWindowController {
    private let pdfView = PDFView()
    private let pageBadge = NSTextField(labelWithString: "")

    init(document: PDFDocument, startPageIndex: Int) {
        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        final class PresentationWindow: NSWindow {
            var onKeyDown: ((NSEvent) -> Bool)?
            override var canBecomeKey: Bool { true }
            override func keyDown(with event: NSEvent) {
                if onKeyDown?(event) == true { return }
                super.keyDown(with: event)
            }
        }
        let win = PresentationWindow(
            contentRect: screenFrame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "AiTexStudio Presentation — Press Esc to Exit"
        win.backgroundColor = .black
        win.titlebarAppearsTransparent = true
        super.init(window: win)

        pdfView.document = document
        pdfView.displayMode = .singlePage
        pdfView.autoScales = true
        pdfView.backgroundColor = .black
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        if startPageIndex >= 0 && startPageIndex < document.pageCount, let p = document.page(at: startPageIndex) {
            pdfView.go(to: p)
        }

        pageBadge.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        pageBadge.textColor = NSColor.white.withAlphaComponent(0.75)
        pageBadge.backgroundColor = NSColor.black.withAlphaComponent(0.55)
        pageBadge.drawsBackground = true
        pageBadge.translatesAutoresizingMaskIntoConstraints = false

        if let cv = win.contentView {
            cv.addSubview(pdfView)
            cv.addSubview(pageBadge)
            NSLayoutConstraint.activate([
                pdfView.topAnchor.constraint(equalTo: cv.topAnchor),
                pdfView.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                pdfView.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                pdfView.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
                pageBadge.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
                pageBadge.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -14)
            ])
        }

        win.onKeyDown = { [weak self] ev in
            guard let self else { return false }
            switch ev.keyCode {
            case 53: // Esc
                self.window?.close()
                return true
            case 49, 124, 125: // Space, Right, Down
                self.pdfView.goToNextPage(nil)
                self.updateBadge()
                return true
            case 123, 126: // Left, Up
                self.pdfView.goToPreviousPage(nil)
                self.updateBadge()
                return true
            default:
                return false
            }
        }
        updateBadge()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateBadge() {
        guard let doc = pdfView.document, let page = pdfView.currentPage else { return }
        pageBadge.stringValue = "  \(doc.index(for: page) + 1) / \(doc.pageCount)  "
    }
}

// MARK: - PDF Preview ViewController (TOC Drawer + Search + Loupe + Dark/Grayscale + Presentation + Detach)

@MainActor
final class PDFPreviewViewController: NSViewController, NSSearchFieldDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let project: ProjectModel
    var onToggleDetach: (() -> Void)?
    var isDetached: Bool = false {
        didSet { updateDetachButton() }
    }

    private let mainSplit = NSSplitView()
    private let tocScroll = NSScrollView()
    private let tocOutline = NSOutlineView()
    private var pdfOutlineRoot: PDFOutline?
    private var isTOCOpen = false

    private let contentHost = NSView()
    private var pdfView: SyncTeXPDFView?
    private let emptyStateView = NSStackView()
    private let pageButton = NSButton(title: "PDF Preview", target: nil, action: nil)
    private let tocButton = NSButton()
    private let searchToggleButton = NSButton()
    private let magnifierButton = NSButton()
    private let darkModeButton = NSButton()
    private let twoUpButton = NSButton()
    private let presentButton = NSButton()
    private let printButton = NSButton()
    private let detachButton = NSButton()
    private let openExternalButton = NSButton()

    private var presentationController: PDFPresentationWindowController?
    private var isSuppressingScrollFollow = false

    // Collapsible in-PDF search bar
    private let searchBar = NSView()
    private var searchBarHeightConstraint: NSLayoutConstraint!
    private let pdfSearchField = NSSearchField()
    private let searchMatchLabel = NSTextField(labelWithString: "")
    private var searchMatches: [PDFSelection] = []
    private var currentMatchIndex: Int = -1
    private var isSearchBarOpen: Bool = false

    private var loadedURL: URL?
    private var lastReloadToken: UUID?
    private var lastSyncToken: UUID?
    private var isTwoUp = false

    init(project: ProjectModel) {
        self.project = project
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func ensurePDFView() -> SyncTeXPDFView {
        if let existing = pdfView { return existing }
        let view = SyncTeXPDFView()
        view.wantsLayer = true
        view.autoScales = true
        view.displayMode = isTwoUp ? .twoUpContinuous : .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.backgroundColor = .windowBackgroundColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.onInverseClick = { [weak self] pageIndex, point, height in
            self?.project.performInverseSync(pageIndex: pageIndex, pdfKitPoint: point, pageHeight: height)
        }
        contentHost.addSubview(view, positioned: .below, relativeTo: emptyStateView)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: contentHost.topAnchor),
            view.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor)
        ])
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pageDidChange(_:)),
            name: .PDFViewPageChanged,
            object: view
        )
        self.pdfView = view
        applyPDFFilters()
        return view
    }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true

        // Slim flat header bar
        let header = NSView()
        header.wantsLayer = true
        header.translatesAutoresizingMaskIntoConstraints = false

        tocButton.image = NSImage(systemSymbolName: "list.bullet.rectangle", accessibilityDescription: "PDF Contents")
        tocButton.isBordered = false
        tocButton.target = self
        tocButton.action = #selector(toggleTOC)
        tocButton.toolTip = "Toggle PDF Table of Contents"

        pageButton.isBordered = false
        pageButton.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        pageButton.contentTintColor = .secondaryLabelColor
        pageButton.target = self
        pageButton.action = #selector(goToPageClicked)
        pageButton.toolTip = "Click to Go to Page…"

        searchToggleButton.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search PDF")
        searchToggleButton.isBordered = false
        searchToggleButton.target = self
        searchToggleButton.action = #selector(toggleSearchBar)
        searchToggleButton.toolTip = "Search inside PDF"

        let zoomOut = makeIconBtn("minus.magnifyingglass", tip: "Zoom Out", action: #selector(zoomOutClicked))
        let fitBtn = NSButton(title: "Fit", target: self, action: #selector(fitClicked))
        fitBtn.isBordered = false
        fitBtn.font = NSFont.systemFont(ofSize: 11.5)
        fitBtn.toolTip = "Fit Width"
        let zoomIn = makeIconBtn("plus.magnifyingglass", tip: "Zoom In", action: #selector(zoomInClicked))

        magnifierButton.image = NSImage(systemSymbolName: "sparkle.magnifyingglass", accessibilityDescription: "Magnifier Loupe")
        magnifierButton.isBordered = false
        magnifierButton.target = self
        magnifierButton.action = #selector(toggleMagnifier)
        magnifierButton.toolTip = "Toggle 2.2× Vector Magnifier Loupe (or hold ⌥ + Drag)"

        twoUpButton.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Page Mode")
        twoUpButton.isBordered = false
        twoUpButton.target = self
        twoUpButton.action = #selector(toggleTwoUp)
        twoUpButton.toolTip = "Toggle Single / Two-Up Scroll"

        darkModeButton.image = NSImage(systemSymbolName: "moon", accessibilityDescription: "Dark PDF Mode")
        darkModeButton.isBordered = false
        darkModeButton.target = self
        darkModeButton.action = #selector(toggleDarkPDF)
        darkModeButton.toolTip = "Toggle Dark / Inverted PDF Mode (hue-preserving)"

        let syncBtn = makeIconBtn("scope", tip: "Forward Sync from Cursor (⌘J)", action: #selector(forwardSyncClicked))

        presentButton.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: "Presentation Mode")
        presentButton.isBordered = false
        presentButton.target = self
        presentButton.action = #selector(startPresentationMode)
        presentButton.toolTip = "Fullscreen Presentation Mode (⌃⌘P)"
        presentButton.isHidden = true

        printButton.image = NSImage(systemSymbolName: "printer", accessibilityDescription: "Print PDF")
        printButton.isBordered = false
        printButton.target = self
        printButton.action = #selector(printPDFClicked)
        printButton.toolTip = "Print PDF (⌘P)"
        printButton.isHidden = true

        detachButton.image = NSImage(systemSymbolName: "macwindow.badge.plus", accessibilityDescription: "Detach PDF Window")
        detachButton.isBordered = false
        detachButton.target = self
        detachButton.action = #selector(detachClicked)
        detachButton.toolTip = "Detach PDF into Separate Window"

        openExternalButton.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: "Open in Preview")
        openExternalButton.isBordered = false
        openExternalButton.target = self
        openExternalButton.action = #selector(openExternalClicked)
        openExternalButton.toolTip = "Open PDF in Preview"
        openExternalButton.isHidden = true

        let controls = NSStackView(views: [
            tocButton, pageButton, NSView(),
            searchToggleButton, zoomOut, fitBtn, zoomIn, magnifierButton, twoUpButton,
            darkModeButton, syncBtn, presentButton, printButton, detachButton, openExternalButton
        ])
        controls.orientation = .horizontal
        controls.spacing = 6
        controls.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        controls.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(controls)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        // Collapsible PDF Search Bar
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.isHidden = true

        pdfSearchField.placeholderString = "Find in PDF…"
        pdfSearchField.controlSize = .small
        pdfSearchField.font = NSFont.systemFont(ofSize: 11.5)
        pdfSearchField.delegate = self
        pdfSearchField.target = self
        pdfSearchField.action = #selector(performPDFSearch)

        searchMatchLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        searchMatchLabel.textColor = .secondaryLabelColor
        searchMatchLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let prevMatchBtn = makeIconBtn("chevron.up", tip: "Previous Match", action: #selector(prevMatchClicked))
        let nextMatchBtn = makeIconBtn("chevron.down", tip: "Next Match", action: #selector(nextMatchClicked))
        let closeSearchBtn = makeIconBtn("xmark", tip: "Close PDF Search", action: #selector(closeSearchBar))

        let searchRow = NSStackView(views: [pdfSearchField, searchMatchLabel, prevMatchBtn, nextMatchBtn, closeSearchBtn])
        searchRow.orientation = .horizontal
        searchRow.spacing = 6
        searchRow.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        searchRow.translatesAutoresizingMaskIntoConstraints = false
        searchBar.addSubview(searchRow)

        NSLayoutConstraint.activate([
            searchRow.topAnchor.constraint(equalTo: searchBar.topAnchor),
            searchRow.bottomAnchor.constraint(equalTo: searchBar.bottomAnchor),
            searchRow.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor),
            searchRow.trailingAnchor.constraint(equalTo: searchBar.trailingAnchor)
        ])

        // Collapsible PDF Outline / TOC drawer
        tocOutline.headerView = nil
        tocOutline.rowHeight = 22
        tocOutline.backgroundColor = .clear
        tocOutline.style = .sourceList
        tocOutline.dataSource = self
        tocOutline.delegate = self
        tocOutline.target = self
        tocOutline.action = #selector(tocItemClicked)
        let tocCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("toc"))
        tocCol.resizingMask = .autoresizingMask
        tocOutline.addTableColumn(tocCol)
        tocOutline.outlineTableColumn = tocCol

        tocScroll.documentView = tocOutline
        tocScroll.hasVerticalScroller = true
        tocScroll.drawsBackground = false
        tocScroll.isHidden = true

        // Content host (PDFView is created lazily when first PDF is loaded)
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        // Empty state
        emptyStateView.orientation = .vertical
        emptyStateView.alignment = .centerX
        emptyStateView.spacing = 10
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false

        let emptyIcon = NSImageView(image: NSImage(systemSymbolName: "doc.text.magnifyingglass", accessibilityDescription: nil)!)
        emptyIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 34, weight: .light)
        emptyIcon.contentTintColor = .tertiaryLabelColor

        let emptyTitle = NSTextField(labelWithString: "No PDF Built Yet")
        emptyTitle.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        emptyTitle.textColor = .secondaryLabelColor

        let emptyHint = NSTextField(wrappingLabelWithString: "Press ⌘B to compile.\n⌘+Click for inverse SyncTeX · ⌥+Drag for 2.2× Magnifier.")
        emptyHint.alignment = .center
        emptyHint.font = NSFont.systemFont(ofSize: 11.5)
        emptyHint.textColor = .tertiaryLabelColor

        let compileBtn = NSButton(title: "Compile Now (⌘B)", target: self, action: #selector(compileClicked))
        compileBtn.bezelStyle = .rounded
        compileBtn.keyEquivalent = ""

        emptyStateView.addArrangedSubview(emptyIcon)
        emptyStateView.addArrangedSubview(emptyTitle)
        emptyStateView.addArrangedSubview(emptyHint)
        emptyStateView.addArrangedSubview(compileBtn)
        contentHost.addSubview(emptyStateView)

        mainSplit.isVertical = true
        mainSplit.dividerStyle = .thin
        mainSplit.translatesAutoresizingMaskIntoConstraints = false
        mainSplit.addArrangedSubview(tocScroll)
        mainSplit.addArrangedSubview(contentHost)

        let tocMin = tocScroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 150)
        tocMin.priority = .defaultHigh
        tocMin.isActive = true

        root.addSubview(header)
        root.addSubview(sep)
        root.addSubview(searchBar)
        root.addSubview(mainSplit)

        searchBarHeightConstraint = searchBar.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 36),

            controls.topAnchor.constraint(equalTo: header.topAnchor),
            controls.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            controls.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: header.trailingAnchor),

            sep.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            searchBar.topAnchor.constraint(equalTo: sep.bottomAnchor),
            searchBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            searchBarHeightConstraint,

            mainSplit.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            mainSplit.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            mainSplit.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            mainSplit.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            emptyStateView.centerXAnchor.constraint(equalTo: contentHost.centerXAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: contentHost.centerYAnchor),
            emptyStateView.widthAnchor.constraint(lessThanOrEqualToConstant: 260)
        ])

        self.view = root
        updateDarkButtonUI()
        updateDetachButton()
        syncFromModel()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func makeIconBtn(_ symbol: String, tip: String, action: Selector) -> NSButton {
        let btn = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        btn.isBordered = false
        btn.toolTip = tip
        return btn
    }

    func syncFromModel() {
        applyPDFFilters()
        updateDarkButtonUI()
        if lastReloadToken != project.pdfReloadToken || loadedURL != project.pdfURL {
            reloadPDF(url: project.pdfURL, token: project.pdfReloadToken)
        }
        if let target = project.forwardSyncTarget, lastSyncToken != project.forwardSyncToken {
            lastSyncToken = project.forwardSyncToken
            isSuppressingScrollFollow = true
            pdfView?.highlightForwardSync(target)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.isSuppressingScrollFollow = false
            }
        }
    }

    func applyPDFFilters() {
        guard let pdfView = pdfView else { return }
        var filters: [CIFilter] = []
        if project.settings.pdfGrayscaleMode, let mono = CIFilter(name: "CIPhotoEffectMono") {
            filters.append(mono)
        }
        if project.settings.pdfDarkMode {
            if let inv = CIFilter(name: "CIColorInvert") { filters.append(inv) }
            if !project.settings.pdfGrayscaleMode, let hue = CIFilter(name: "CIHueAdjust") {
                hue.setValue(Double.pi, forKey: kCIInputAngleKey)
                filters.append(hue)
            }
            if let ctrl = CIFilter(name: "CIColorControls") {
                ctrl.setValue(0.92, forKey: kCIInputContrastKey)
                ctrl.setValue(0.06, forKey: kCIInputBrightnessKey)
                filters.append(ctrl)
            }
            pdfView.backgroundColor = NSColor(white: 0.90, alpha: 1.0)
        } else {
            pdfView.backgroundColor = .windowBackgroundColor
        }
        pdfView.contentFilters = filters
    }

    private func updateDarkButtonUI() {
        let dark = project.settings.pdfDarkMode
        darkModeButton.image = NSImage(systemSymbolName: dark ? "moon.fill" : "moon", accessibilityDescription: "Dark PDF Mode")
        darkModeButton.contentTintColor = dark ? .controlAccentColor : .secondaryLabelColor
    }

    func focusPDFView() {
        if let pv = pdfView {
            pv.window?.makeFirstResponder(pv)
        }
    }

    func closeSearchBarIfOpen() -> Bool {
        guard isSearchBarOpen else { return false }
        toggleSearchBar()
        return true
    }

    private func updateDetachButton() {
        detachButton.image = NSImage(
            systemSymbolName: isDetached ? "rectangle.inset.filled.and.person.filled" : "macwindow.badge.plus",
            accessibilityDescription: isDetached ? "Dock PDF" : "Detach PDF Window"
        )
        detachButton.toolTip = isDetached ? "Dock PDF back into Main Window" : "Detach PDF into Separate Window"
    }

    private func reloadPDF(url: URL?, token: UUID) {
        loadedURL = url
        lastReloadToken = token

        guard let url = url, FileManager.default.fileExists(atPath: url.path) else {
            pdfView?.document = nil
            pdfView?.isHidden = true
            pdfOutlineRoot = nil
            tocOutline.reloadData()
            emptyStateView.isHidden = false
            openExternalButton.isHidden = true
            printButton.isHidden = true
            presentButton.isHidden = true
            pageButton.title = "PDF Preview"
            clearSearchHighlights()
            return
        }

        guard let data = try? Data(contentsOf: url), let newDoc = PDFDocument(data: data) else { return }

        let activePDFView = ensurePDFView()
        let prevScale = activePDFView.scaleFactor
        let prevAutoScale = activePDFView.autoScales
        let prevPageIdx: Int?
        let prevRect: CGRect?
        if let oldDoc = activePDFView.document, let oldPage = activePDFView.currentPage {
            prevPageIdx = oldDoc.index(for: oldPage)
            prevRect = activePDFView.convert(activePDFView.bounds, to: oldPage)
        } else {
            prevPageIdx = nil
            prevRect = nil
        }

        activePDFView.isHidden = false
        emptyStateView.isHidden = true
        openExternalButton.isHidden = false
        printButton.isHidden = false
        presentButton.isHidden = false
        isSuppressingScrollFollow = true
        activePDFView.document = newDoc
        pdfOutlineRoot = newDoc.outlineRoot
        tocOutline.reloadData()
        activePDFView.autoScales = prevAutoScale
        if !prevAutoScale && prevScale > 0.1 {
            activePDFView.scaleFactor = prevScale
        }
        if let idx = prevPageIdx, idx < newDoc.pageCount, let page = newDoc.page(at: idx) {
            if let rect = prevRect { activePDFView.go(to: rect, on: page) } else { activePDFView.go(to: page) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.isSuppressingScrollFollow = false
        }
        updatePageCounter()
        if isSearchBarOpen && !pdfSearchField.stringValue.isEmpty {
            performPDFSearch()
        }
    }

    // MARK: - PDF Table of Contents Drawer

    @objc func toggleTOC() {
        isTOCOpen.toggle()
        tocScroll.isHidden = !isTOCOpen
        tocButton.contentTintColor = isTOCOpen ? .controlAccentColor : .secondaryLabelColor
        mainSplit.adjustSubviews()
        if isTOCOpen && mainSplit.bounds.width > 360 {
            mainSplit.setPosition(185, ofDividerAt: 0)
        }
    }

    @objc private func tocItemClicked() {
        let row = tocOutline.selectedRow
        guard row >= 0, let item = tocOutline.item(atRow: row) as? PDFOutline else { return }
        if let dest = item.destination {
            pdfView?.go(to: dest)
        } else if let action = item.action as? PDFActionGoTo {
            pdfView?.go(to: action.destination)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        let node = (item as? PDFOutline) ?? pdfOutlineRoot
        return node?.numberOfChildren ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let node = (item as? PDFOutline) ?? pdfOutlineRoot
        return node!.child(at: index)!
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        ((item as? PDFOutline)?.numberOfChildren ?? 0) > 0
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? PDFOutline else { return nil }
        let lbl = NSTextField(labelWithString: node.label ?? "Section")
        lbl.font = NSFont.systemFont(ofSize: 11.5)
        lbl.lineBreakMode = .byTruncatingTail
        return lbl
    }

    // MARK: - In-PDF Search

    func openSearchBar() {
        isSearchBarOpen = true
        searchBar.isHidden = false
        searchBarHeightConstraint.constant = 30
        view.window?.makeFirstResponder(pdfSearchField)
    }

    @objc func toggleSearchBar() {
        if isSearchBarOpen { closeSearchBar() } else { openSearchBar() }
    }

    @objc private func closeSearchBar() {
        isSearchBarOpen = false
        searchBar.isHidden = true
        searchBarHeightConstraint.constant = 0
        clearSearchHighlights()
    }

    private func clearSearchHighlights() {
        searchMatches.removeAll()
        currentMatchIndex = -1
        searchMatchLabel.stringValue = ""
        pdfView?.highlightedSelections = nil
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === pdfSearchField {
            performPDFSearch()
        }
    }

    @objc private func performPDFSearch() {
        let query = pdfSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let doc = pdfView?.document else {
            clearSearchHighlights()
            return
        }
        let found = doc.findString(query, withOptions: .caseInsensitive)
        searchMatches = found
        for sel in found { sel.color = NSColor.systemYellow.withAlphaComponent(0.45) }
        pdfView?.highlightedSelections = found

        if found.isEmpty {
            currentMatchIndex = -1
            searchMatchLabel.stringValue = "0 / 0"
        } else {
            currentMatchIndex = 0
            focusSearchMatch(at: 0)
        }
    }

    @objc private func nextMatchClicked() {
        guard !searchMatches.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex + 1) % searchMatches.count
        focusSearchMatch(at: currentMatchIndex)
    }

    @objc private func prevMatchClicked() {
        guard !searchMatches.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex - 1 + searchMatches.count) % searchMatches.count
        focusSearchMatch(at: currentMatchIndex)
    }

    private func focusSearchMatch(at index: Int) {
        guard index >= 0 && index < searchMatches.count, let pdfView = pdfView else { return }
        let sel = searchMatches[index]
        pdfView.setCurrentSelection(sel, animate: true)
        pdfView.scrollSelectionToVisible(nil)
        searchMatchLabel.stringValue = "\(index + 1) / \(searchMatches.count)"
    }

    // MARK: - Presentation Mode, Magnifier, History, Print & Navigation

    @objc func startPresentationMode() {
        guard let pdfView = pdfView, let doc = pdfView.document else { return }
        let idx = pdfView.currentPage.map { doc.index(for: $0) } ?? 0
        let ctrl = PDFPresentationWindowController(document: doc, startPageIndex: idx)
        presentationController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
        ctrl.window?.toggleFullScreen(nil)
    }

    @objc func toggleMagnifier() {
        guard let pv = pdfView else { return }
        pv.isMagnifierToolActive.toggle()
        magnifierButton.contentTintColor = pv.isMagnifierToolActive ? .controlAccentColor : .secondaryLabelColor
        project.statusMessage = pv.isMagnifierToolActive ? "PDF Magnifier active (click/drag on PDF)" : "PDF Magnifier off"
        project.notifyChange()
    }

    @objc func toggleGrayscalePDF() {
        project.settings.pdfGrayscaleMode.toggle()
        applyPDFFilters()
    }

    @objc func pdfGoBack() { pdfView?.goBack(nil) }
    @objc func pdfGoForward() { pdfView?.goForward(nil) }
    @objc func pdfFirstPage() { pdfView?.goToFirstPage(nil) }
    @objc func pdfLastPage() { pdfView?.goToLastPage(nil) }
    @objc func pdfActualSize() { pdfView?.autoScales = false; pdfView?.scaleFactor = 1.0 }

    @objc func printPDFClicked() {
        guard let pdfView = pdfView, pdfView.document != nil else { return }
        pdfView.print(with: .shared, autoRotate: true)
    }

    @objc func goToPageClicked() {
        guard let doc = pdfView?.document, doc.pageCount > 0 else { return }
        let curPage = (pdfView?.currentPage.map { doc.index(for: $0) + 1 }) ?? 1
        let alert = NSAlert()
        alert.messageText = "Go to PDF Page"
        alert.informativeText = "Enter page number (1–\(doc.pageCount)):"
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        field.stringValue = "\(curPage)"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let num = Int(field.stringValue.trimmingCharacters(in: .whitespaces)),
              num >= 1 && num <= doc.pageCount,
              let page = doc.page(at: num - 1) else { return }
        pdfView?.go(to: page)
        updatePageCounter()
    }

    @objc private func pageDidChange(_ note: Notification) {
        updatePageCounter()
        // Optional Cursor-Follows-Scrolling SyncTeX inverse sync
        if project.settings.pdfCursorFollowsScroll && !isSuppressingScrollFollow,
           let pv = pdfView, let doc = pv.document, let page = pv.currentPage {
            let idx = doc.index(for: page)
            let bounds = page.bounds(for: .mediaBox)
            let topPoint = CGPoint(x: bounds.midX, y: bounds.height * 0.85)
            project.performInverseSync(pageIndex: idx, pdfKitPoint: topPoint, pageHeight: bounds.height)
        }
    }

    private func updatePageCounter() {
        guard let pdfView = pdfView, let doc = pdfView.document, let page = pdfView.currentPage else {
            pageButton.title = "PDF Preview"
            return
        }
        pageButton.title = "Page \(doc.index(for: page) + 1) / \(doc.pageCount)"
    }

    @objc private func zoomOutClicked() {
        guard let pdfView = pdfView else { return }
        pdfView.autoScales = false
        pdfView.scaleFactor = max(pdfView.scaleFactor / 1.15, 0.25)
    }

    @objc private func fitClicked() {
        pdfView?.autoScales = true
    }

    @objc private func zoomInClicked() {
        guard let pdfView = pdfView else { return }
        pdfView.autoScales = false
        pdfView.scaleFactor = min(pdfView.scaleFactor * 1.15, 6.0)
    }

    @objc private func toggleTwoUp() {
        isTwoUp.toggle()
        pdfView?.displayMode = isTwoUp ? .twoUpContinuous : .singlePageContinuous
        twoUpButton.image = NSImage(systemSymbolName: isTwoUp ? "book.pages" : "doc.text", accessibilityDescription: nil)
    }

    @objc func toggleDarkPDF() {
        project.settings.pdfDarkMode.toggle()
        applyPDFFilters()
        updateDarkButtonUI()
    }

    @objc private func detachClicked() {
        onToggleDetach?()
    }

    @objc private func forwardSyncClicked() { project.performForwardSync() }

    @objc private func openExternalClicked() {
        if let url = project.pdfURL { NSWorkspace.shared.open(url) }
    }

    @objc private func compileClicked() {
        Task { await project.compileActiveProject() }
    }
}
