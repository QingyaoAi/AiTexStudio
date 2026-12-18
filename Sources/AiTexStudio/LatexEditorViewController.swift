import AppKit
import PDFKit
import AiTexStudioCore

// MARK: - Line Number, Bookmark, Fold Chevron & Diagnostic Gutter

final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var theme: LatexSyntaxTheme = LatexSyntaxTheme(isDark: false)
    var diagnosticLines: [Int: LatexDiagnostic.Severity] = [:]
    var bookmarkedLines: Set<Int> = []
    var foldableLines: [Int: FoldRegion] = [:]
    var foldedStartLines: Set<Int> = []
    var currentLine: Int = 1
    var onToggleFoldLine: ((Int) -> Void)?
    var onClickDiagnosticLine: ((Int) -> Void)?
    var onToggleBookmarkLine: ((Int) -> Void)?
    var onThicknessChanged: (() -> Void)?

    private var drawnLineRects: [(line: Int, y: CGFloat, h: CGFloat)] = []

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 58
        self.clipsToBounds = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let hit = drawnLineRects.first(where: { pt.y >= $0.y && pt.y <= $0.y + $0.h }) else {
            super.mouseDown(with: event)
            return
        }
        // Double-click anywhere in gutter toggles bookmark
        if event.clickCount == 2 {
            onToggleBookmarkLine?(hit.line)
            return
        }
        // Rightmost 15px = fold chevron
        if pt.x >= bounds.width - 16, foldableLines[hit.line] != nil {
            onToggleFoldLine?(hit.line)
            return
        }
        // Leftmost 14px = diagnostic dot or bookmark
        if pt.x <= 15 {
            if diagnosticLines[hit.line] != nil {
                onClickDiagnosticLine?(hit.line)
            } else {
                onToggleBookmarkLine?(hit.line)
            }
            return
        }
        if foldableLines[hit.line] != nil {
            onToggleFoldLine?(hit.line)
        }
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        drawnLineRects.removeAll(keepingCapacity: true)

        let gutterRect = NSRect(x: bounds.minX, y: rect.minY, width: bounds.width, height: rect.height)
        NSGraphicsContext.saveGraphicsState()
        gutterRect.clip()
        defer { NSGraphicsContext.restoreGraphicsState() }

        theme.gutterBackgroundColor.setFill()
        gutterRect.fill()

        let sepColor = theme.isDark ? NSColor(white: 1.0, alpha: 0.08) : NSColor(white: 0.0, alpha: 0.08)
        sepColor.setFill()
        NSRect(x: bounds.maxX - 1, y: gutterRect.minY, width: 1, height: gutterRect.height).fill()

        let visibleRect = scrollView?.contentView.bounds ?? textView.visibleRect
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let nsString = textView.string as NSString
        var lineNumber = 1
        var scanPos = 0
        while scanPos < charRange.location {
            let nl = nsString.range(of: "\n", options: [], range: NSRange(location: scanPos, length: charRange.location - scanPos))
            if nl.location == NSNotFound { break }
            lineNumber += 1
            scanPos = nl.location + 1
        }

        let fontSize = max(10, (textView.font?.pointSize ?? 13) - 2)
        let normalFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        let boldFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
        let chevronFont = NSFont.systemFont(ofSize: max(9, fontSize - 1.5), weight: .semibold)
        let activeColor = theme.isDark ? NSColor(white: 0.85, alpha: 1.0) : NSColor(white: 0.2, alpha: 1.0)

        var charIndex = charRange.location
        let endChar = NSMaxRange(charRange)
        let yOffset = textView.textContainerInset.height - visibleRect.origin.y
        var lastDrawnY: CGFloat = -.greatestFiniteMagnitude

        while charIndex <= endChar {
            let lineRange = nsString.lineRange(for: NSRange(location: min(charIndex, nsString.length), length: 0))
            let lineGlyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)

            let isCollapsedLine: Bool
            if lineGlyphRange.length > 0 {
                isCollapsedLine = (layoutManager.propertyForGlyph(at: lineGlyphRange.location) == .null)
            } else {
                isCollapsedLine = false
            }

            if !isCollapsedLine {
                let lineRect: NSRect
                if lineGlyphRange.length > 0 {
                    lineRect = layoutManager.lineFragmentRect(forGlyphAt: lineGlyphRange.location, effectiveRange: nil)
                } else {
                    lineRect = layoutManager.extraLineFragmentRect
                }

                let y = lineRect.origin.y + yOffset
                let h = max(lineRect.height, fontSize + 4)

                if abs(y - lastDrawnY) > 1.5 && y + h >= rect.minY && y <= rect.maxY {
                    lastDrawnY = y
                    drawnLineRects.append((lineNumber, y, h))

                    let isCurrent = (lineNumber == currentLine)
                    if isCurrent {
                        theme.currentLineColor.setFill()
                        NSRect(x: 0, y: y, width: bounds.width - 1, height: h).fill()
                    }

                    // Bookmark ribbon marker
                    if bookmarkedLines.contains(lineNumber) {
                        NSColor.systemIndigo.setFill()
                        let pin = NSBezierPath()
                        let px: CGFloat = 3
                        let py = y + (h - 9) / 2
                        pin.move(to: NSPoint(x: px, y: py))
                        pin.line(to: NSPoint(x: px + 7, y: py))
                        pin.line(to: NSPoint(x: px + 7, y: py + 9))
                        pin.line(to: NSPoint(x: px + 3.5, y: py + 6.5))
                        pin.line(to: NSPoint(x: px, y: py + 9))
                        pin.close()
                        pin.fill()
                    }

                    // Diagnostic dot
                    if let sev = diagnosticLines[lineNumber] {
                        let dotColor: NSColor
                        switch sev {
                        case .error: dotColor = .systemRed
                        case .warning: dotColor = .systemOrange
                        case .badBox: dotColor = .systemBlue
                        }
                        dotColor.setFill()
                        let dotSize: CGFloat = 6
                        let dotX: CGFloat = bookmarkedLines.contains(lineNumber) ? 11 : 4
                        NSBezierPath(ovalIn: NSRect(x: dotX, y: y + (h - dotSize) / 2, width: dotSize, height: dotSize)).fill()
                    }

                    let label = "\(lineNumber)" as NSString
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: isCurrent ? boldFont : normalFont,
                        .foregroundColor: isCurrent ? activeColor : theme.gutterTextColor
                    ]
                    let size = label.size(withAttributes: attrs)
                    label.draw(at: NSPoint(x: bounds.width - size.width - 16, y: y + (h - size.height) / 2), withAttributes: attrs)

                    // Fold disclosure chevron
                    if foldableLines[lineNumber] != nil {
                        let isFolded = foldedStartLines.contains(lineNumber)
                        let glyphStr: NSString = isFolded ? "▸" : "▾"
                        let chevColor: NSColor = isFolded
                            ? .controlAccentColor
                            : theme.gutterTextColor.withAlphaComponent(0.65)
                        let chevAttrs: [NSAttributedString.Key: Any] = [
                            .font: chevronFont,
                            .foregroundColor: chevColor
                        ]
                        let cs = glyphStr.size(withAttributes: chevAttrs)
                        glyphStr.draw(at: NSPoint(x: bounds.width - 13, y: y + (h - cs.height) / 2), withAttributes: chevAttrs)
                    }
                }
            }

            if NSMaxRange(lineRange) <= charIndex { break }
            charIndex = NSMaxRange(lineRange)
            lineNumber += 1
            if charIndex == nsString.length && (nsString.length == 0 || nsString.character(at: nsString.length - 1) != 10) {
                break
            }
        }

        let digits = max(3, String(lineNumber).count)
        let neededWidth = CGFloat(digits) * 8.5 + 32
        if abs(ruleThickness - neededWidth) > 4 {
            DispatchQueue.main.async { [weak self] in
                self?.ruleThickness = neededWidth
                self?.onThicknessChanged?()
            }
        }
    }
}

// MARK: - Floating Native Autocomplete Popup

@MainActor
final class CompletionPopupController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var panel: NSPanel?
    private var tableView: NSTableView?
    private(set) var items: [CompletionItem] = []
    private(set) var replacementRange: NSRange = NSRange(location: 0, length: 0)
    var onAccept: ((CompletionItem, NSRange) -> Void)?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(items: [CompletionItem], replacementRange: NSRange, at screenPoint: NSPoint, parentWindow: NSWindow) {
        guard !items.isEmpty else { dismiss(); return }
        self.items = items
        self.replacementRange = replacementRange
        if panel == nil { createPanel() }
        guard let panel = panel, let tableView = tableView else { return }

        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)

        let height = min(CGFloat(items.count) * 24 + 8, 220)
        let width: CGFloat = 350
        var origin = NSPoint(x: screenPoint.x, y: screenPoint.y - height - 4)
        if let screenFrame = parentWindow.screen?.visibleFrame {
            if origin.y < screenFrame.minY { origin.y = screenPoint.y + 20 }
            if origin.x + width > screenFrame.maxX { origin.x = screenFrame.maxX - width - 8 }
        }
        panel.setFrame(NSRect(x: origin.x, y: origin.y, width: width, height: height), display: true)
        if panel.parent !== parentWindow {
            panel.parent?.removeChildWindow(panel)
            parentWindow.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    func dismiss() {
        if let panel = panel, panel.isVisible {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        items = []
    }

    func moveSelection(delta: Int) {
        guard let tableView = tableView, !items.isEmpty else { return }
        let next = max(0, min(items.count - 1, tableView.selectedRow + delta))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    func acceptSelected() -> Bool {
        guard isVisible, let tableView = tableView, !items.isEmpty else { return false }
        let row = max(0, min(items.count - 1, tableView.selectedRow))
        let item = items[row]
        let range = replacementRange
        dismiss()
        onAccept?(item, range)
        return true
    }

    private func createPanel() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 350, height: 180),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .popUpMenu
        p.hasShadow = true
        p.backgroundColor = .clear
        p.isOpaque = false

        let effect = NSVisualEffectView(frame: p.contentView!.bounds)
        effect.autoresizingMask = [.width, .height]
        effect.material = .popover
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 8
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        effect.layer?.borderColor = NSColor.separatorColor.cgColor

        let scroll = NSScrollView(frame: effect.bounds.insetBy(dx: 0, dy: 4))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        let tv = NSTableView(frame: scroll.bounds)
        tv.headerView = nil
        tv.rowHeight = 24
        tv.backgroundColor = .clear
        tv.selectionHighlightStyle = .regular
        tv.dataSource = self
        tv.delegate = self
        tv.doubleAction = #selector(handleDoubleClick)
        tv.target = self

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("completion"))
        col.width = 340
        tv.addTableColumn(col)

        scroll.documentView = tv
        effect.addSubview(scroll)
        p.contentView = effect

        self.panel = p
        self.tableView = tv
    }

    @objc private func handleDoubleClick() { _ = acceptSelected() }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]
        let id = NSUserInterfaceItemIdentifier("CompRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? {
            let v = NSTableCellView()
            v.identifier = id
            let badge = NSTextField(labelWithString: "")
            badge.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
            badge.alignment = .center
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.tag = 1

            let title = NSTextField(labelWithString: "")
            title.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
            title.lineBreakMode = .byTruncatingTail
            title.translatesAutoresizingMaskIntoConstraints = false
            title.tag = 2

            let detail = NSTextField(labelWithString: "")
            detail.font = NSFont.systemFont(ofSize: 11)
            detail.textColor = .secondaryLabelColor
            detail.lineBreakMode = .byTruncatingTail
            detail.alignment = .right
            detail.translatesAutoresizingMaskIntoConstraints = false
            detail.tag = 3

            v.addSubview(badge); v.addSubview(title); v.addSubview(detail)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                badge.widthAnchor.constraint(equalToConstant: 18),
                title.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 4),
                title.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                detail.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
                detail.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -8),
                detail.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                detail.widthAnchor.constraint(lessThanOrEqualToConstant: 150)
            ])
            return v
        }()

        if let badge = cell.viewWithTag(1) as? NSTextField {
            switch item.kind {
            case .command: badge.stringValue = "\\"; badge.textColor = .systemBlue
            case .environment: badge.stringValue = "{}"; badge.textColor = .systemPurple
            case .citation: badge.stringValue = "@"; badge.textColor = .systemGreen
            case .label: badge.stringValue = "#"; badge.textColor = .systemTeal
            case .package: badge.stringValue = "P"; badge.textColor = .systemOrange
            }
        }
        (cell.viewWithTag(2) as? NSTextField)?.stringValue = item.displayText
        (cell.viewWithTag(3) as? NSTextField)?.stringValue = item.detail
        return cell
    }
}

// MARK: - Floating Hover Reference Preview Tooltip

@MainActor
final class HoverPreviewPanelController {
    private final class FlippedHoverContainerView: NSView {
        override var isFlipped: Bool { true }
    }

    private var panel: NSPanel?
    private var containerView: FlippedHoverContainerView?
    private var titleLabel: NSTextField?
    private var subtitleLabel: NSTextField?
    private var dividerView: NSView?
    private var bodyLabel: NSTextField?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(
        content: ProjectModel.HoverPreviewContent,
        isDark: Bool,
        monospaceFont: NSFont,
        at screenRect: NSRect,
        parentWindow: NSWindow
    ) {
        if panel == nil { createPanel() }
        guard let panel, let container = containerView,
              let titleLabel, let subtitleLabel, let dividerView, let bodyLabel else { return }

        let bgColor: NSColor = isDark
            ? NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.21, alpha: 0.96)
            : NSColor(calibratedRed: 0.985, green: 0.985, blue: 0.99, alpha: 0.97)
        let borderColor: NSColor = content.isWarning
            ? NSColor.systemOrange.withAlphaComponent(isDark ? 0.65 : 0.55)
            : (isDark ? NSColor(white: 1.0, alpha: 0.18) : NSColor(white: 0.0, alpha: 0.14))
        let dividerColor: NSColor = isDark
            ? NSColor(white: 1.0, alpha: 0.12)
            : NSColor(white: 0.0, alpha: 0.09)
        let titleColor: NSColor = content.isWarning
            ? .systemOrange
            : (isDark ? NSColor(white: 0.97, alpha: 1.0) : NSColor(white: 0.10, alpha: 1.0))
        let subtitleColor: NSColor = isDark
            ? NSColor(white: 0.66, alpha: 1.0)
            : NSColor(white: 0.42, alpha: 1.0)
        let bodyColor: NSColor = isDark
            ? NSColor(white: 0.92, alpha: 1.0)
            : NSColor(white: 0.14, alpha: 1.0)

        container.layer?.backgroundColor = bgColor.cgColor
        container.layer?.borderColor = borderColor.cgColor
        dividerView.layer?.backgroundColor = dividerColor.cgColor

        let titleFont = NSFont.systemFont(ofSize: 12.0, weight: .semibold)
        let subtitleFont = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        let monoSize = max(11.0, min(12.5, monospaceFont.pointSize - 1.5))
        let bodyFont = NSFont(name: monospaceFont.fontName, size: monoSize)
            ?? NSFont.monospacedSystemFont(ofSize: monoSize, weight: .regular)

        let titlePara = NSMutableParagraphStyle()
        titlePara.lineBreakMode = .byWordWrapping
        titlePara.lineHeightMultiple = 1.15

        let subtitlePara = NSMutableParagraphStyle()
        subtitlePara.lineBreakMode = .byTruncatingTail

        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineBreakMode = .byWordWrapping
        bodyPara.lineHeightMultiple = 1.24

        let titleAttr = NSAttributedString(string: content.title, attributes: [
            .font: titleFont,
            .foregroundColor: titleColor,
            .paragraphStyle: titlePara
        ])
        let subtitleAttr = NSAttributedString(string: content.subtitle, attributes: [
            .font: subtitleFont,
            .foregroundColor: subtitleColor,
            .paragraphStyle: subtitlePara
        ])
        let bodyAttr = NSAttributedString(string: content.body, attributes: [
            .font: bodyFont,
            .foregroundColor: bodyColor,
            .paragraphStyle: bodyPara
        ])

        let screenFrame = parentWindow.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let padX: CGFloat = 12
        let padTop: CGFloat = 9
        let padBottom: CGFloat = 10
        let maxPanelW: CGFloat = min(640, screenFrame.width - 32)
        let minPanelW: CGFloat = 240
        let maxMeasureW = max(120, maxPanelW - padX * 2 - 8)
        let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

        let titleNatural = titleAttr.boundingRect(with: NSSize(width: maxMeasureW, height: 42), options: opts)
        let subtitleNatural = subtitleAttr.boundingRect(with: NSSize(width: maxMeasureW, height: 20), options: opts)
        let bodyNatural = bodyAttr.boundingRect(with: NSSize(width: maxMeasureW, height: 340), options: opts)

        let widest = max(titleNatural.width, subtitleNatural.width, bodyNatural.width)
        let innerW = min(maxPanelW - padX * 2, max(minPanelW - padX * 2, ceil(widest) + 10))
        let panelW = innerW + padX * 2

        let measureInnerW = max(80, innerW - 6)
        let titleRect = titleAttr.boundingRect(with: NSSize(width: measureInnerW, height: 42), options: opts)
        let subtitleRect = subtitleAttr.boundingRect(with: NSSize(width: measureInnerW, height: 20), options: opts)
        let bodyRect = bodyAttr.boundingRect(with: NSSize(width: measureInnerW, height: 340), options: opts)

        let titleH = ceil(min(max(16, titleRect.height), 36))
        let subtitleH = ceil(min(max(14, subtitleRect.height), 18))
        let bodyH = ceil(min(max(18, bodyRect.height + 2), 340))
        let panelH = padTop + titleH + 2 + subtitleH + 7 + 1 + 7 + bodyH + padBottom

        container.frame = NSRect(x: 0, y: 0, width: panelW, height: panelH)
        var y = padTop
        titleLabel.attributedStringValue = titleAttr
        titleLabel.frame = NSRect(x: padX, y: y, width: innerW, height: titleH)
        y += titleH + 2

        subtitleLabel.attributedStringValue = subtitleAttr
        subtitleLabel.frame = NSRect(x: padX, y: y, width: innerW, height: subtitleH)
        y += subtitleH + 7

        dividerView.frame = NSRect(x: padX, y: y, width: innerW, height: 1)
        y += 1 + 7

        bodyLabel.attributedStringValue = bodyAttr
        bodyLabel.frame = NSRect(x: padX, y: y, width: innerW, height: bodyH)

        var origin = NSPoint(x: screenRect.minX, y: screenRect.minY - panelH - 6)
        if origin.y < screenFrame.minY + 10 {
            origin.y = screenRect.maxY + 6
        }
        if origin.x + panelW > screenFrame.maxX - 10 {
            origin.x = screenFrame.maxX - panelW - 10
        }
        if origin.x < screenFrame.minX + 10 {
            origin.x = screenFrame.minX + 10
        }
        if origin.y + panelH > screenFrame.maxY - 10 {
            origin.y = screenFrame.maxY - panelH - 10
        }
        if origin.y < screenFrame.minY + 10 {
            origin.y = screenFrame.minY + 10
        }

        panel.setFrame(NSRect(origin: origin, size: NSSize(width: panelW, height: panelH)), display: true)
        if panel.parent !== parentWindow {
            panel.parent?.removeChildWindow(panel)
            parentWindow.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    func dismiss() {
        if let panel, panel.isVisible {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    private func createPanel() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 140),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .popUpMenu
        p.hasShadow = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = true

        let container = FlippedHoverContainerView(frame: p.contentView!.bounds)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1.0

        let title = NSTextField(wrappingLabelWithString: "")
        title.maximumNumberOfLines = 2
        title.cell?.truncatesLastVisibleLine = true
        title.drawsBackground = false
        title.isBezeled = false
        title.isEditable = false
        title.isSelectable = false

        let subtitle = NSTextField(labelWithString: "")
        subtitle.maximumNumberOfLines = 1
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.drawsBackground = false
        subtitle.isBezeled = false
        subtitle.isEditable = false
        subtitle.isSelectable = false

        let divider = NSView()
        divider.wantsLayer = true

        let body = NSTextField(wrappingLabelWithString: "")
        body.maximumNumberOfLines = 0
        body.cell?.truncatesLastVisibleLine = true
        body.drawsBackground = false
        body.isBezeled = false
        body.isEditable = false
        body.isSelectable = false

        container.addSubview(title)
        container.addSubview(subtitle)
        container.addSubview(divider)
        container.addSubview(body)
        p.contentView = container

        self.panel = p
        self.containerView = container
        self.titleLabel = title
        self.subtitleLabel = subtitle
        self.dividerView = divider
        self.bodyLabel = body
    }
}

// MARK: - Fast AppKit LaTeX TextView

final class LatexTextView: NSTextView {
    var completionController: CompletionPopupController?
    var onTriggerCompletion: (() -> Void)?
    var onCommandClick: ((Int) -> Bool)?
    var onJumpPlaceholder: (() -> Bool)?
    var onHoverCharIndex: ((Int?) -> Void)?
    var onDismissHover: (() -> Void)?
    var onDidFocus: (() -> Void)?
    var theme: LatexSyntaxTheme = LatexSyntaxTheme(isDark: false)

    var matchedBracketRanges: (NSRange, NSRange)?
    var matchedEnvRanges: (NSRange, NSRange)?
    var hoveredTokenRange: NSRange?
    var foldedBadges: [(charIndex: Int, hiddenLines: Int)] = []
    private var hoverTrackingArea: NSTrackingArea?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager = layoutManager, let textContainer = textContainer else { return }
        let selected = selectedRange()
        let nsString = string as NSString
        guard selected.location <= nsString.length else { return }

        // 1. Current line highlight
        let lineRange = nsString.lineRange(for: NSRange(location: selected.location, length: 0))
        let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
        let lineRect = glyphRange.length > 0
            ? layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            : layoutManager.extraLineFragmentRect
        var highlightRect = lineRect
        highlightRect.origin.x = bounds.origin.x
        highlightRect.origin.y += textContainerInset.height
        highlightRect.size.width = bounds.width
        if highlightRect.intersects(rect) {
            theme.currentLineColor.setFill()
            highlightRect.fill()
        }

        // 2. Matching bracket highlight
        if let (r1, r2) = matchedBracketRanges {
            let fill = theme.isDark
                ? NSColor.systemIndigo.withAlphaComponent(0.38)
                : NSColor.systemIndigo.withAlphaComponent(0.18)
            let stroke = NSColor.systemIndigo.withAlphaComponent(theme.isDark ? 0.8 : 0.55)
            drawMatchBox(for: r1, fill: fill, stroke: stroke, in: rect, lm: layoutManager, tc: textContainer, len: nsString.length)
            drawMatchBox(for: r2, fill: fill, stroke: stroke, in: rect, lm: layoutManager, tc: textContainer, len: nsString.length)
        }

        // 3. Matching \begin{...} / \end{...} highlight
        if let (e1, e2) = matchedEnvRanges {
            let fill = theme.isDark
                ? NSColor.systemTeal.withAlphaComponent(0.24)
                : NSColor.systemTeal.withAlphaComponent(0.14)
            let stroke = NSColor.systemTeal.withAlphaComponent(0.45)
            drawMatchBox(for: e1, fill: fill, stroke: stroke, in: rect, lm: layoutManager, tc: textContainer, len: nsString.length)
            drawMatchBox(for: e2, fill: fill, stroke: stroke, in: rect, lm: layoutManager, tc: textContainer, len: nsString.length)
        }

        // 4. Hovered reference / citation token highlight
        if let hr = hoveredTokenRange {
            let fill = theme.isDark
                ? NSColor.controlAccentColor.withAlphaComponent(0.24)
                : NSColor.controlAccentColor.withAlphaComponent(0.13)
            let stroke = NSColor.controlAccentColor.withAlphaComponent(theme.isDark ? 0.60 : 0.42)
            drawMatchBox(for: hr, fill: fill, stroke: stroke, in: rect, lm: layoutManager, tc: textContainer, len: nsString.length)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !foldedBadges.isEmpty, let lm = layoutManager, let tc = textContainer else { return }
        let len = (string as NSString).length
        let badgeFont = NSFont.systemFont(ofSize: max(10, (font?.pointSize ?? 13) - 2.5), weight: .medium)
        let bgColor = theme.isDark ? NSColor.controlAccentColor.withAlphaComponent(0.28) : NSColor.controlAccentColor.withAlphaComponent(0.14)
        let textColor = theme.isDark ? NSColor.white.withAlphaComponent(0.88) : NSColor.controlAccentColor

        for badge in foldedBadges where badge.charIndex <= len {
            let gIdx = lm.glyphIndexForCharacter(at: max(0, badge.charIndex - 1))
            guard gIdx < lm.numberOfGlyphs else { continue }
            var r = lm.boundingRect(forGlyphRange: NSRange(location: gIdx, length: 1), in: tc)
            r.origin.x += textContainerOrigin.x + r.width + 6
            r.origin.y += textContainerOrigin.y
            let label = " ⋯ \(badge.hiddenLines) folded lines " as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: textColor]
            let sz = label.size(withAttributes: attrs)
            let pill = NSRect(x: r.origin.x, y: r.origin.y + max(0, (r.height - sz.height) / 2) - 1, width: sz.width + 6, height: sz.height + 2)
            if pill.intersects(dirtyRect) {
                bgColor.setFill()
                NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
                label.draw(at: NSPoint(x: pill.origin.x + 3, y: pill.origin.y + 1), withAttributes: attrs)
            }
        }
    }

    private func drawMatchBox(
        for charRange: NSRange,
        fill: NSColor,
        stroke: NSColor,
        in dirtyRect: NSRect,
        lm: NSLayoutManager,
        tc: NSTextContainer,
        len: Int
    ) {
        guard charRange.location >= 0 && NSMaxRange(charRange) <= len && charRange.length > 0 else { return }
        let gr = lm.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        guard gr.length > 0 else { return }
        var r = lm.boundingRect(forGlyphRange: gr, in: tc)
        r.origin.x += textContainerOrigin.x
        r.origin.y += textContainerOrigin.y
        if r.intersects(dirtyRect) {
            let path = NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: 0), xRadius: 2.5, yRadius: 2.5)
            fill.setFill()
            path.fill()
            stroke.setStroke()
            path.lineWidth = 0.8
            path.stroke()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let lm = layoutManager, let tc = textContainer else {
            onHoverCharIndex?(nil)
            return
        }
        let len = (string as NSString).length
        guard len > 0 else {
            onHoverCharIndex?(nil)
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt) else {
            onHoverCharIndex?(nil)
            return
        }
        let ptInContainer = NSPoint(x: pt.x - textContainerOrigin.x, y: pt.y - textContainerOrigin.y)
        guard ptInContainer.x >= 0 && ptInContainer.y >= 0 else {
            onHoverCharIndex?(nil)
            return
        }
        var fraction: CGFloat = 0
        let glyphIdx = lm.glyphIndex(for: ptInContainer, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        guard glyphIdx < lm.numberOfGlyphs, lm.propertyForGlyph(at: glyphIdx) != .null else {
            onHoverCharIndex?(nil)
            return
        }
        let glyphRect = lm.boundingRect(forGlyphRange: NSRange(location: glyphIdx, length: 1), in: tc)
        guard glyphRect.insetBy(dx: -2, dy: -3).contains(ptInContainer) else {
            onHoverCharIndex?(nil)
            return
        }
        let charIdx = lm.characterIndexForGlyph(at: glyphIdx)
        guard charIdx >= 0 && charIdx < len else {
            onHoverCharIndex?(nil)
            return
        }
        onHoverCharIndex?(charIdx)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onDismissHover?()
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onDidFocus?() }
        return ok
    }

    override func mouseDown(with event: NSEvent) {
        onDidFocus?()
        onDismissHover?()
        if event.modifierFlags.contains(.command) {
            let pt = convert(event.locationInWindow, from: nil)
            let charIdx = characterIndexForInsertion(at: pt)
            if onCommandClick?(charIdx) == true {
                return
            }
        }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        onDismissHover?()
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags == .control && event.keyCode == 49 {
            if isEditable { onTriggerCompletion?() }
            return
        }

        // Option+Up / Option+Down -> Move Line Up / Down
        if flags == .option && event.keyCode == 126 {
            if isEditable { moveCurrentLine(up: true) } else { NSSound.beep() }
            return
        }
        if flags == .option && event.keyCode == 125 {
            if isEditable { moveCurrentLine(up: false) } else { NSSound.beep() }
            return
        }

        if let popup = completionController, popup.isVisible {
            switch event.keyCode {
            case 125: popup.moveSelection(delta: 1); return
            case 126: popup.moveSelection(delta: -1); return
            case 36, 48: if popup.acceptSelected() { return }
            case 53: popup.dismiss(); return
            default: break
            }
        }

        // Tab jumps to next <#placeholder#> when no multi-line selection is active
        if event.keyCode == 48 && flags.isEmpty {
            let sel = selectedRange()
            let selIsPlaceholder = sel.length >= 4 && (string as NSString).substring(with: sel).hasPrefix("<#")
            if sel.length == 0 || selIsPlaceholder {
                if onJumpPlaceholder?() == true { return }
            }
        }

        if isEditable {
            if event.keyCode == 36 && flags.isEmpty, handleSmartReturn() { return }
            if event.keyCode == 48 && selectedRange().length > 0 {
                indentSelectedLines(unindent: flags.contains(.shift))
                return
            }
            if (flags.isEmpty || flags == .shift), let chars = event.characters, chars.count == 1, handleAutoPair(chars) {
                return
            }
        }
        super.keyDown(with: event)
    }

    private func handleSmartReturn() -> Bool {
        let sel = selectedRange()
        guard sel.length == 0 else { return false }
        let nsStr = string as NSString
        let lineRange = nsStr.lineRange(for: NSRange(location: sel.location, length: 0))
        let currentLine = nsStr.substring(with: lineRange)
        let leadingWS = String(currentLine.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmed = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("\\begin{"), trimmed.hasSuffix("}") {
            let envName = String(trimmed.dropFirst(7).dropLast())
            if !envName.isEmpty && !envName.contains("{") && !envName.contains("}") {
                let closingTag = "\\end{\(envName)}"
                let lookAhead = min(nsStr.length - sel.location, 400)
                let after = lookAhead > 0 ? nsStr.substring(with: NSRange(location: sel.location, length: lookAhead)) : ""
                if !after.contains(closingTag) {
                    let insertion = "\n\(leadingWS)    \n\(leadingWS)\(closingTag)"
                    if shouldChangeText(in: sel, replacementString: insertion) {
                        replaceCharacters(in: sel, with: insertion)
                        didChangeText()
                        setSelectedRange(NSRange(location: sel.location + ("\n\(leadingWS)    " as NSString).length, length: 0))
                        return true
                    }
                }
            }
        }
        if !leadingWS.isEmpty {
            let insertion = "\n\(leadingWS)"
            if shouldChangeText(in: sel, replacementString: insertion) {
                replaceCharacters(in: sel, with: insertion)
                didChangeText()
                return true
            }
        }
        return false
    }

    private func handleAutoPair(_ ch: String) -> Bool {
        let pairs: [String: String] = ["{": "}", "[": "]", "$": "$"]
        let closers: Set<String> = ["}", "]", "$"]
        let sel = selectedRange()
        let nsStr = string as NSString

        if sel.length == 0 && closers.contains(ch) && sel.location < nsStr.length {
            if nsStr.substring(with: NSRange(location: sel.location, length: 1)) == ch {
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                return true
            }
        }
        if sel.location > 0 && nsStr.character(at: sel.location - 1) == 92 { return false }
        guard let closer = pairs[ch] else { return false }

        if sel.length > 0 {
            let wrapped = ch + nsStr.substring(with: sel) + closer
            if shouldChangeText(in: sel, replacementString: wrapped) {
                replaceCharacters(in: sel, with: wrapped)
                didChangeText()
                setSelectedRange(NSRange(location: sel.location + 1, length: sel.length))
                return true
            }
        } else {
            let pair = ch + closer
            if shouldChangeText(in: sel, replacementString: pair) {
                replaceCharacters(in: sel, with: pair)
                didChangeText()
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                return true
            }
        }
        return false
    }

    func indentSelectedLines(unindent: Bool) {
        let sel = selectedRange()
        let nsStr = string as NSString
        let lineRange = nsStr.lineRange(for: sel)
        let lines = nsStr.substring(with: lineRange).components(separatedBy: "\n")
        let updated = lines.enumerated().map { idx, line -> String in
            if idx == lines.count - 1 && line.isEmpty { return line }
            if unindent {
                if line.hasPrefix("    ") { return String(line.dropFirst(4)) }
                if line.hasPrefix("\t") { return String(line.dropFirst(1)) }
                return line
            }
            return "    " + line
        }.joined(separator: "\n")
        if shouldChangeText(in: lineRange, replacementString: updated) {
            replaceCharacters(in: lineRange, with: updated)
            didChangeText()
            setSelectedRange(NSRange(location: lineRange.location, length: (updated as NSString).length))
        }
    }

    func toggleCommentOnSelection() {
        let sel = selectedRange()
        let nsStr = string as NSString
        let lineRange = nsStr.lineRange(for: sel)
        let lines = nsStr.substring(with: lineRange).components(separatedBy: "\n")
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("%") }
        let updated = lines.enumerated().map { idx, line -> String in
            if idx == lines.count - 1 && line.isEmpty { return line }
            if allCommented {
                if let r = line.range(of: "% ") { return line.replacingCharacters(in: r, with: "") }
                if let r = line.range(of: "%") { return line.replacingCharacters(in: r, with: "") }
                return line
            }
            return "% " + line
        }.joined(separator: "\n")
        if shouldChangeText(in: lineRange, replacementString: updated) {
            replaceCharacters(in: lineRange, with: updated)
            didChangeText()
            setSelectedRange(NSRange(location: lineRange.location, length: (updated as NSString).length))
        }
    }

    func uncommentSelection() {
        let sel = selectedRange()
        let nsStr = string as NSString
        let lineRange = nsStr.lineRange(for: sel)
        let lines = nsStr.substring(with: lineRange).components(separatedBy: "\n")
        let updated = lines.enumerated().map { idx, line -> String in
            if idx == lines.count - 1 && line.isEmpty { return line }
            if let r = line.range(of: "% ") { return line.replacingCharacters(in: r, with: "") }
            if let r = line.range(of: "%") { return line.replacingCharacters(in: r, with: "") }
            return line
        }.joined(separator: "\n")
        guard updated != nsStr.substring(with: lineRange) else { return }
        if shouldChangeText(in: lineRange, replacementString: updated) {
            replaceCharacters(in: lineRange, with: updated)
            didChangeText()
            setSelectedRange(NSRange(location: lineRange.location, length: (updated as NSString).length))
        }
    }

    func expandSelectionToWord() {
        let nsStr = string as NSString
        guard nsStr.length > 0 else { return }
        let sel = selectedRange()
        func isWordChar(_ c: unichar) -> Bool {
            (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95 || c == 58 || c == 45
        }
        if sel.length == 0 {
            var start = min(sel.location, nsStr.length)
            var end = start
            while start > 0 && isWordChar(nsStr.character(at: start - 1)) { start -= 1 }
            if start > 0 && nsStr.character(at: start - 1) == 0x5C { start -= 1 } // include leading '\' for LaTeX commands
            while end < nsStr.length && isWordChar(nsStr.character(at: end)) { end += 1 }
            if end > start {
                setSelectedRange(NSRange(location: start, length: end - start))
            }
        } else {
            // Already selected: expand to enclosing line
            let lineRange = nsStr.lineRange(for: sel)
            setSelectedRange(lineRange)
        }
    }

    func moveCurrentLine(up: Bool) {
        let nsStr = string as NSString
        guard nsStr.length > 0 else { return }
        let sel = selectedRange()
        let curRange = nsStr.lineRange(for: sel)
        if up {
            guard curRange.location > 0 else { return }
            let prevRange = nsStr.lineRange(for: NSRange(location: curRange.location - 1, length: 0))
            let combined = NSRange(location: prevRange.location, length: prevRange.length + curRange.length)
            var curText = nsStr.substring(with: curRange)
            var prevText = nsStr.substring(with: prevRange)
            if !curText.hasSuffix("\n") {
                curText += "\n"
                if prevText.hasSuffix("\n") { prevText.removeLast() }
            }
            let swapped = curText + prevText
            if shouldChangeText(in: combined, replacementString: swapped) {
                replaceCharacters(in: combined, with: swapped)
                didChangeText()
                let offsetInLine = sel.location - curRange.location
                setSelectedRange(NSRange(location: prevRange.location + offsetInLine, length: sel.length))
            }
        } else {
            let nextLoc = NSMaxRange(curRange)
            guard nextLoc < nsStr.length else { return }
            let nextRange = nsStr.lineRange(for: NSRange(location: nextLoc, length: 0))
            let combined = NSRange(location: curRange.location, length: curRange.length + nextRange.length)
            var curText = nsStr.substring(with: curRange)
            var nextText = nsStr.substring(with: nextRange)
            if !nextText.hasSuffix("\n") {
                nextText += "\n"
                if curText.hasSuffix("\n") { curText.removeLast() }
            }
            let swapped = nextText + curText
            if shouldChangeText(in: combined, replacementString: swapped) {
                replaceCharacters(in: combined, with: swapped)
                didChangeText()
                let offsetInLine = sel.location - curRange.location
                setSelectedRange(NSRange(location: curRange.location + (nextText as NSString).length + offsetInLine, length: sel.length))
            }
        }
    }

    func duplicateCurrentLine() {
        let nsStr = string as NSString
        let sel = selectedRange()
        let lineRange = nsStr.lineRange(for: sel)
        var lineText = nsStr.substring(with: lineRange)
        let needsLeadingNL = !lineText.hasSuffix("\n")
        if needsLeadingNL { lineText = "\n" + lineText }
        let insertRange = NSRange(location: NSMaxRange(lineRange), length: 0)
        if shouldChangeText(in: insertRange, replacementString: lineText) {
            replaceCharacters(in: insertRange, with: lineText)
            didChangeText()
            setSelectedRange(NSRange(location: sel.location + (lineText as NSString).length, length: sel.length))
        }
    }

    func deleteCurrentLine() {
        let nsStr = string as NSString
        guard nsStr.length > 0 else { return }
        let lineRange = nsStr.lineRange(for: selectedRange())
        if shouldChangeText(in: lineRange, replacementString: "") {
            replaceCharacters(in: lineRange, with: "")
            didChangeText()
            setSelectedRange(NSRange(location: min(lineRange.location, (string as NSString).length), length: 0))
        }
    }
}

// MARK: - Context-Menu-Enabled Tab Strip Controls

private final class TabContextButton: NSButton {
    var onBuildContextMenu: (() -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? {
        onBuildContextMenu?()
    }
}

private final class TabContextStackView: NSStackView {
    var onBuildContextMenu: (() -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? {
        onBuildContextMenu?()
    }
}

private final class TabContextContainerView: NSView {
    var onBuildContextMenu: (() -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? {
        onBuildContextMenu?()
    }
}

// MARK: - Pure AppKit Editor ViewController (Dual-View Tab Bars + Split Editor + Folding + Bookmarks + Inline Preview)

@MainActor
final class LatexEditorViewController: NSViewController, NSTextViewDelegate, NSLayoutManagerDelegate, NSSplitViewDelegate {
    let project: ProjectModel

    // Primary editor pane (View Group 0)
    private let primaryPaneView = NSView()
    private let tabBarStack = TabContextStackView()
    private var tabBarHeightConstraint: NSLayoutConstraint?
    private var tabStackHeightConstraint: NSLayoutConstraint?
    private var lastTabBarFontName: String = ""
    private var lastTabBarFontSize: CGFloat = 0
    private var lastTabBarIsDark: Bool?
    private let editorSplit = NSSplitView()
    private let scrollView = NSScrollView()
    let textView: LatexTextView = {
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: NSSize(width: 700, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        let tv = LatexTextView(frame: NSRect(x: 0, y: 0, width: 700, height: 600), textContainer: tc)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        return tv
    }()
    private var rulerView: LineNumberRulerView!

    // Secondary independent tab-group pane (View Group 1, created lazily on "Move to other view")
    private var secondaryPaneView: NSView?
    private let secondaryTabBarStack = TabContextStackView()
    private var secondaryTabBarHeightConstraint: NSLayoutConstraint?
    private var secondaryTabStackHeightConstraint: NSLayoutConstraint?
    private var secondaryPaneScrollView: NSScrollView?
    private var secondaryPaneTextView: LatexTextView?
    private var secondaryRulerView: LineNumberRulerView?
    private var isDualViewOpen = false
    private var loadedSecondaryTabID: UUID?
    private var loadedSecondaryContentRevision: Int = -1
    private var editedSecondaryHighlightRange: NSRange?

    // Secondary synchronized same-file split pane (shares NSTextStorage — zero duplicate buffer RAM)
    private var secondaryScrollView: NSScrollView?
    private var secondaryTextView: NSTextView?
    private var isSplitEditorOpen = false

    private let completionPopup = CompletionPopupController()
    private let hoverPreview = HoverPreviewPanelController()
    private var hoverTimer: Timer?
    private var activeHoverKey: String?
    private var pendingHoverKey: String?
    private weak var hoveredTextView: LatexTextView?
    private var inlinePreviewPopover: NSPopover?
    private var followSyncTask: Task<Void, Never>?

    private var loadedTabID: UUID?
    private var loadedContentRevision: Int = -1
    private var lastHandledJumpID: UUID?
    private var lastHandledEditID: UUID?
    private var currentTheme = LatexSyntaxTheme(isDark: false)
    private var currentFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
    private var currentLineSpacing: CGFloat = 1.45
    private var isUpdatingProgrammatically = false
    private var editedHighlightRange: NSRange?

    // Code folding state (primary view)
    private var availableFoldRegions: [FoldRegion] = []
    private var foldedRegionsByStartLine: [Int: FoldRegion] = [:]
    private var foldedRanges: [NSRange] = []

    var onCursorMoved: (() -> Void)?
    var onRequestCloseTab: ((UUID) -> Void)?
    var onRequestCloseOtherTabs: ((UUID) -> Void)?

    /// The currently focused editor text view (Primary View 0 or Secondary View 1).
    var activeTextView: LatexTextView {
        if project.activeViewGroup == 1, isDualViewOpen, let secTV = secondaryPaneTextView {
            return secTV
        }
        return textView
    }

    private var activeRulerView: LineNumberRulerView {
        if project.activeViewGroup == 1, isDualViewOpen, let secRuler = secondaryRulerView {
            return secRuler
        }
        return rulerView
    }

    init(project: ProjectModel) {
        self.project = project
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        final class AppearanceObservingView: NSView {
            var onAppearanceChange: (() -> Void)?
            override func viewDidChangeEffectiveAppearance() {
                super.viewDidChangeEffectiveAppearance()
                onAppearanceChange?()
            }
        }
        let root = AppearanceObservingView()
        root.wantsLayer = true
        root.onAppearanceChange = { [weak self] in
            self?.applyAppearanceAndFont(force: false)
        }

        // Primary pane: [Tab Bar + Separator + Editor ScrollView]
        let tabBarContainer = TabContextContainerView()
        tabBarContainer.translatesAutoresizingMaskIntoConstraints = false
        tabBarContainer.onBuildContextMenu = { [weak self] in
            self?.buildTabContextMenu(for: nil, viewGroup: 0) ?? NSMenu()
        }

        let tabScroll = NSScrollView()
        tabScroll.drawsBackground = false
        tabScroll.hasHorizontalScroller = false
        tabScroll.hasVerticalScroller = false
        tabScroll.translatesAutoresizingMaskIntoConstraints = false
        tabScroll.setContentHuggingPriority(.init(200), for: .horizontal)
        tabScroll.setContentCompressionResistancePriority(.init(200), for: .horizontal)

        tabBarStack.orientation = .horizontal
        tabBarStack.alignment = .centerY
        tabBarStack.spacing = 6
        tabBarStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        tabBarStack.translatesAutoresizingMaskIntoConstraints = false
        tabBarStack.onBuildContextMenu = { [weak self] in
            self?.buildTabContextMenu(for: nil, viewGroup: 0) ?? NSMenu()
        }
        tabScroll.documentView = tabBarStack

        let iconCfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        let splitBtn = NSButton(image: NSImage(systemSymbolName: "rectangle.split.1x2", accessibilityDescription: "Split Editor")!.withSymbolConfiguration(iconCfg)!, target: self, action: #selector(toggleSplitEditor))
        splitBtn.isBordered = false
        splitBtn.toolTip = "Toggle Split Editor View"
        splitBtn.translatesAutoresizingMaskIntoConstraints = false

        let previewBtn = NSButton(image: NSImage(systemSymbolName: "eye", accessibilityDescription: "Inline Preview")!.withSymbolConfiguration(iconCfg)!, target: self, action: #selector(inlinePreviewClicked))
        previewBtn.isBordered = false
        previewBtn.toolTip = "Inline Math / TikZ / Image Preview (⌥⌘P)"
        previewBtn.translatesAutoresizingMaskIntoConstraints = false

        tabBarContainer.addSubview(tabScroll)
        tabBarContainer.addSubview(previewBtn)
        tabBarContainer.addSubview(splitBtn)

        let stackH = tabBarStack.heightAnchor.constraint(equalToConstant: currentTabBarHeight)
        tabStackHeightConstraint = stackH
        NSLayoutConstraint.activate([
            tabBarStack.leadingAnchor.constraint(equalTo: tabScroll.contentView.leadingAnchor),
            tabBarStack.topAnchor.constraint(equalTo: tabScroll.contentView.topAnchor),
            tabBarStack.bottomAnchor.constraint(equalTo: tabScroll.contentView.bottomAnchor),
            stackH
        ])

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        // Primary text editor scroll view
        configureEditorTextView(textView, scrollView: scrollView, viewGroup: 0)

        rulerView = LineNumberRulerView(scrollView: scrollView, textView: textView)
        rulerView.onToggleFoldLine = { [weak self] line in
            self?.toggleFold(atStartLine: line)
        }
        rulerView.onToggleBookmarkLine = { [weak self] line in
            self?.project.focusViewGroup(0)
            self?.toggleBookmark(at: line)
        }
        rulerView.onClickDiagnosticLine = { [weak self] line in
            self?.handleDiagnosticLineClick(line, tab: self?.project.activePrimaryTab)
        }
        rulerView.onThicknessChanged = { [weak self] in
            self?.syncTextViewWidthToScrollView()
        }
        scrollView.verticalRulerView = rulerView
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = project.settings.showLineNumbers

        completionPopup.onAccept = { [weak self] item, range in
            self?.insertCompletion(item, range: range)
        }

        primaryPaneView.addSubview(tabBarContainer)
        primaryPaneView.addSubview(sep)
        primaryPaneView.addSubview(scrollView)

        let barH = tabBarContainer.heightAnchor.constraint(equalToConstant: currentTabBarHeight)
        tabBarHeightConstraint = barH
        NSLayoutConstraint.activate([
            tabBarContainer.topAnchor.constraint(equalTo: primaryPaneView.topAnchor),
            tabBarContainer.leadingAnchor.constraint(equalTo: primaryPaneView.leadingAnchor),
            tabBarContainer.trailingAnchor.constraint(equalTo: primaryPaneView.trailingAnchor),
            barH,

            splitBtn.trailingAnchor.constraint(equalTo: tabBarContainer.trailingAnchor, constant: -8),
            splitBtn.centerYAnchor.constraint(equalTo: tabBarContainer.centerYAnchor),
            previewBtn.trailingAnchor.constraint(equalTo: splitBtn.leadingAnchor, constant: -8),
            previewBtn.centerYAnchor.constraint(equalTo: tabBarContainer.centerYAnchor),

            tabScroll.topAnchor.constraint(equalTo: tabBarContainer.topAnchor),
            tabScroll.bottomAnchor.constraint(equalTo: tabBarContainer.bottomAnchor),
            tabScroll.leadingAnchor.constraint(equalTo: tabBarContainer.leadingAnchor),
            tabScroll.trailingAnchor.constraint(equalTo: previewBtn.leadingAnchor, constant: -6),

            sep.topAnchor.constraint(equalTo: tabBarContainer.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: primaryPaneView.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: primaryPaneView.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: sep.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: primaryPaneView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: primaryPaneView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: primaryPaneView.bottomAnchor)
        ])

        // Editor split container: hosts primaryPaneView + optional secondaryPaneView (or same-file split)
        editorSplit.isVertical = !project.editorSplitStackedVertically
        editorSplit.dividerStyle = .thin
        editorSplit.delegate = self
        editorSplit.translatesAutoresizingMaskIntoConstraints = false
        editorSplit.addArrangedSubview(primaryPaneView)

        root.addSubview(editorSplit)
        NSLayoutConstraint.activate([
            editorSplit.topAnchor.constraint(equalTo: root.topAnchor),
            editorSplit.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            editorSplit.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            editorSplit.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        self.view = root
        applyAppearanceAndFont(force: true)
        syncFromModel()
    }

    private func configureEditorTextView(_ tv: LatexTextView, scrollView sv: NSScrollView, viewGroup: Int) {
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = !project.settings.wordWrap
        sv.autohidesScrollers = true
        sv.borderType = .noBorder
        sv.translatesAutoresizingMaskIntoConstraints = false
        sv.drawsBackground = true

        tv.delegate = self
        if viewGroup == 0 {
            tv.layoutManager?.delegate = self
        }
        tv.isRichText = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = project.settings.enableSpellCheck
        tv.textContainerInset = NSSize(width: 8, height: 10)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = !project.settings.wordWrap
        tv.autoresizingMask = project.settings.wordWrap ? [.width] : []
        sv.documentView = tv

        tv.completionController = completionPopup
        tv.onDidFocus = { [weak self] in
            self?.project.focusViewGroup(viewGroup)
        }
        tv.onTriggerCompletion = { [weak self] in
            self?.project.focusViewGroup(viewGroup)
            self?.updateCompletionPopup(force: true)
        }
        tv.onCommandClick = { [weak self] charIdx in
            self?.project.focusViewGroup(viewGroup)
            return self?.project.jumpToDefinition(atUTF16Offset: charIdx) ?? false
        }
        tv.onJumpPlaceholder = { [weak self] in
            self?.project.focusViewGroup(viewGroup)
            return self?.selectNextPlaceholder(wrap: false) ?? false
        }
        tv.onHoverCharIndex = { [weak self, weak tv] charIdx in
            guard let tv else { return }
            self?.handleMouseHover(atCharIndex: charIdx, in: tv)
        }
        tv.onDismissHover = { [weak self] in
            self?.dismissHoverPreview()
        }

        sv.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: sv.contentView
        )
    }

    private func handleDiagnosticLineClick(_ line: Int, tab: EditorTab?) {
        let activeURL = tab?.fileURL?.standardizedFileURL
        if let diag = project.diagnostics.first(where: {
            $0.line == line && ($0.fileURL == nil || activeURL == nil || $0.fileURL?.standardizedFileURL == activeURL)
        }) {
            project.statusMessage = "Line \(line): \(diag.message)"
            project.showDiagnostics = true
            project.notifyChange()
        }
    }

    private func ensureSecondaryPaneCreated() -> NSView {
        if let existing = secondaryPaneView { return existing }

        let pane = NSView()
        let tabBarContainer = TabContextContainerView()
        tabBarContainer.translatesAutoresizingMaskIntoConstraints = false
        tabBarContainer.onBuildContextMenu = { [weak self] in
            self?.buildTabContextMenu(for: nil, viewGroup: 1) ?? NSMenu()
        }

        let tabScroll = NSScrollView()
        tabScroll.drawsBackground = false
        tabScroll.hasHorizontalScroller = false
        tabScroll.hasVerticalScroller = false
        tabScroll.translatesAutoresizingMaskIntoConstraints = false
        tabScroll.setContentHuggingPriority(.init(200), for: .horizontal)
        tabScroll.setContentCompressionResistancePriority(.init(200), for: .horizontal)

        secondaryTabBarStack.orientation = .horizontal
        secondaryTabBarStack.alignment = .centerY
        secondaryTabBarStack.spacing = 6
        secondaryTabBarStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        secondaryTabBarStack.translatesAutoresizingMaskIntoConstraints = false
        secondaryTabBarStack.onBuildContextMenu = { [weak self] in
            self?.buildTabContextMenu(for: nil, viewGroup: 1) ?? NSMenu()
        }
        tabScroll.documentView = secondaryTabBarStack
        tabBarContainer.addSubview(tabScroll)

        let stackH = secondaryTabBarStack.heightAnchor.constraint(equalToConstant: currentTabBarHeight)
        secondaryTabStackHeightConstraint = stackH
        NSLayoutConstraint.activate([
            secondaryTabBarStack.leadingAnchor.constraint(equalTo: tabScroll.contentView.leadingAnchor),
            secondaryTabBarStack.topAnchor.constraint(equalTo: tabScroll.contentView.topAnchor),
            secondaryTabBarStack.bottomAnchor.constraint(equalTo: tabScroll.contentView.bottomAnchor),
            stackH
        ])

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = project.settings.wordWrap
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        let secTV = LatexTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 500), textContainer: tc)
        let secSV = NSScrollView()
        configureEditorTextView(secTV, scrollView: secSV, viewGroup: 1)

        let secRuler = LineNumberRulerView(scrollView: secSV, textView: secTV)
        secRuler.onToggleBookmarkLine = { [weak self] line in
            self?.project.focusViewGroup(1)
            self?.toggleBookmark(at: line)
        }
        secRuler.onClickDiagnosticLine = { [weak self] line in
            self?.handleDiagnosticLineClick(line, tab: self?.project.activeSecondaryTab)
        }
        secRuler.onThicknessChanged = { [weak self] in
            self?.syncTextViewWidthToScrollView()
        }
        secSV.verticalRulerView = secRuler
        secSV.hasVerticalRuler = true
        secSV.rulersVisible = project.settings.showLineNumbers

        pane.addSubview(tabBarContainer)
        pane.addSubview(sep)
        pane.addSubview(secSV)

        let barH = tabBarContainer.heightAnchor.constraint(equalToConstant: currentTabBarHeight)
        secondaryTabBarHeightConstraint = barH
        NSLayoutConstraint.activate([
            tabBarContainer.topAnchor.constraint(equalTo: pane.topAnchor),
            tabBarContainer.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            tabBarContainer.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            barH,

            tabScroll.topAnchor.constraint(equalTo: tabBarContainer.topAnchor),
            tabScroll.bottomAnchor.constraint(equalTo: tabBarContainer.bottomAnchor),
            tabScroll.leadingAnchor.constraint(equalTo: tabBarContainer.leadingAnchor),
            tabScroll.trailingAnchor.constraint(equalTo: tabBarContainer.trailingAnchor),

            sep.topAnchor.constraint(equalTo: tabBarContainer.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: pane.trailingAnchor),

            secSV.topAnchor.constraint(equalTo: sep.bottomAnchor),
            secSV.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            secSV.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            secSV.bottomAnchor.constraint(equalTo: pane.bottomAnchor)
        ])

        secondaryPaneView = pane
        secondaryPaneScrollView = secSV
        secondaryPaneTextView = secTV
        secondaryRulerView = secRuler
        applyThemeAndFontToSecondaryPane()
        return pane
    }

    private func applyThemeAndFontToSecondaryPane() {
        guard let secTV = secondaryPaneTextView, let secSV = secondaryPaneScrollView else { return }
        let spacingAttrs = LatexSyntaxTheme.lineSpacingAttributes(font: currentFont, lineHeightMultiple: currentLineSpacing)
        secTV.theme = currentTheme
        secTV.backgroundColor = currentTheme.backgroundColor
        secSV.backgroundColor = currentTheme.backgroundColor
        secTV.insertionPointColor = currentTheme.isDark ? .white : .black
        secTV.font = currentFont
        secTV.defaultParagraphStyle = spacingAttrs.paragraphStyle
        secTV.isContinuousSpellCheckingEnabled = project.settings.enableSpellCheck
        let wrap = project.settings.wordWrap
        secSV.hasHorizontalScroller = !wrap
        secTV.isHorizontallyResizable = !wrap
        secTV.autoresizingMask = wrap ? [.width] : []
        if secSV.rulersVisible != project.settings.showLineNumbers {
            secSV.rulersVisible = project.settings.showLineNumbers
            secSV.tile()
        }
        secondaryRulerView?.theme = currentTheme
        secondaryRulerView?.needsDisplay = true
    }

    private func syncDualViewAndSplitOrientation() {
        let wantDualView = project.hasSecondaryView
        let wantVerticalDivider = !project.editorSplitStackedVertically
        var orientationOrPresenceChanged = false

        if editorSplit.isVertical != wantVerticalDivider {
            editorSplit.isVertical = wantVerticalDivider
            orientationOrPresenceChanged = true
        }

        if wantDualView && !isDualViewOpen {
            // Close same-file synchronized split first if open
            if isSplitEditorOpen { closeSameFileSplit() }
            let secPane = ensureSecondaryPaneCreated()
            editorSplit.addArrangedSubview(secPane)
            isDualViewOpen = true
            orientationOrPresenceChanged = true
        } else if !wantDualView && isDualViewOpen {
            if let secPane = secondaryPaneView {
                editorSplit.removeArrangedSubview(secPane)
                secPane.removeFromSuperview()
            }
            isDualViewOpen = false
            loadedSecondaryTabID = nil
            loadedSecondaryContentRevision = -1
            orientationOrPresenceChanged = true
        }

        if orientationOrPresenceChanged {
            editorSplit.adjustSubviews()
            rebalanceEditorSplitIfNeeded()
        }
    }

    private func rebalanceEditorSplitIfNeeded() {
        guard editorSplit.arrangedSubviews.count >= 2 else { return }
        let total = editorSplit.isVertical ? editorSplit.bounds.width : editorSplit.bounds.height
        if total > 240 {
            editorSplit.setPosition(floor(total * 0.5), ofDividerAt: 0)
        }
    }

    // MARK: - NSSplitViewDelegate (Editor Split)

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        let total = splitView.isVertical ? splitView.bounds.width : splitView.bounds.height
        guard total > 320 else { return proposedMinimumPosition }
        return max(proposedMinimumPosition, 140)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        let total = splitView.isVertical ? splitView.bounds.width : splitView.bounds.height
        guard total > 320 else { return proposedMaximumPosition }
        return min(proposedMaximumPosition, total - 140)
    }

    func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        splitView.isVertical ? drawnRect.insetBy(dx: -4, dy: 0) : drawnRect.insetBy(dx: 0, dy: -4)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        dismissHoverPreview()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Reference Hover Preview (\cite, \ref, \input)

    private func handleMouseHover(atCharIndex charIdx: Int?, in tv: LatexTextView) {
        guard let charIdx, !completionPopup.isVisible, !(inlinePreviewPopover?.isShown ?? false) else {
            dismissHoverPreview()
            return
        }
        let nsStr = tv.string as NSString
        guard let match = LatexBracketMatcher.hoverTarget(in: nsStr, at: charIdx) else {
            dismissHoverPreview()
            return
        }
        let tvTag = ObjectIdentifier(tv).hashValue
        let key = "\(tvTag):\(match.tokenRange.location):\(match.tokenRange.length):\(match.target)"
        if key == activeHoverKey || key == pendingHoverKey {
            return
        }

        hoverTimer?.invalidate()
        pendingHoverKey = key
        let delay: TimeInterval = hoverPreview.isVisible ? 0.06 : 0.18
        hoverTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self, weak tv] _ in
            Task { @MainActor [weak self, weak tv] in
                guard let self, let tv, self.pendingHoverKey == key else { return }
                self.presentHoverPreview(for: match, key: key, in: tv)
            }
        }
    }

    private func presentHoverPreview(for match: LatexBracketMatcher.HoverTargetMatch, key: String, in tv: LatexTextView) {
        guard let window = tv.window,
              !completionPopup.isVisible,
              !(inlinePreviewPopover?.isShown ?? false) else {
            dismissHoverPreview()
            return
        }
        let len = (tv.string as NSString).length
        guard match.tokenRange.location >= 0 && NSMaxRange(match.tokenRange) <= len else {
            dismissHoverPreview()
            return
        }
        let screenRect = tv.firstRect(forCharacterRange: match.tokenRange, actualRange: nil)
        guard screenRect.width > 0 || screenRect.height > 0 else {
            dismissHoverPreview()
            return
        }
        let content = project.hoverPreview(for: match.target)
        activeHoverKey = key
        pendingHoverKey = nil
        if let prevTV = hoveredTextView, prevTV !== tv, prevTV.hoveredTokenRange != nil {
            prevTV.hoveredTokenRange = nil
            prevTV.needsDisplay = true
        }
        hoveredTextView = tv
        if tv.hoveredTokenRange != match.tokenRange {
            tv.hoveredTokenRange = match.tokenRange
            tv.needsDisplay = true
        }
        hoverPreview.show(
            content: content,
            isDark: currentTheme.isDark,
            monospaceFont: currentFont,
            at: screenRect,
            parentWindow: window
        )
    }

    private func dismissHoverPreview() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        pendingHoverKey = nil
        activeHoverKey = nil
        if let prevTV = hoveredTextView, prevTV.hoveredTokenRange != nil {
            prevTV.hoveredTokenRange = nil
            prevTV.needsDisplay = true
        }
        hoveredTextView = nil
        if textView.hoveredTokenRange != nil {
            textView.hoveredTokenRange = nil
            textView.needsDisplay = true
        }
        if secondaryPaneTextView?.hoveredTokenRange != nil {
            secondaryPaneTextView?.hoveredTokenRange = nil
            secondaryPaneTextView?.needsDisplay = true
        }
        hoverPreview.dismiss()
    }

    // MARK: - Synchronized Split Editor View

    private func closeSameFileSplit() {
        if let sv = secondaryScrollView {
            if let lm = secondaryTextView?.layoutManager {
                textView.textStorage?.removeLayoutManager(lm)
            }
            editorSplit.removeArrangedSubview(sv)
            sv.removeFromSuperview()
            secondaryScrollView = nil
            secondaryTextView = nil
        }
        isSplitEditorOpen = false
    }

    @objc func toggleSplitEditor() {
        // If two-view tab group split is open, collapse it back to single primary view
        if isDualViewOpen {
            project.moveAllTabsInViewToOtherView(from: 1)
            return
        }
        if isSplitEditorOpen {
            closeSameFileSplit()
            editorSplit.adjustSubviews()
            return
        }

        guard let storage = textView.textStorage else { return }
        let secLM = NSLayoutManager()
        let secTC = NSTextContainer(size: NSSize(width: max(300, scrollView.contentSize.width), height: CGFloat.greatestFiniteMagnitude))
        secTC.widthTracksTextView = project.settings.wordWrap
        secLM.addTextContainer(secTC)
        storage.addLayoutManager(secLM)

        let secTV = NSTextView(frame: NSRect(x: 0, y: 0, width: max(400, scrollView.contentSize.width), height: 240), textContainer: secTC)
        secTV.minSize = NSSize(width: 0, height: 0)
        secTV.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        secTV.isEditable = !(project.activePrimaryTab?.isReadOnly ?? false)
        secTV.isSelectable = true
        secTV.isRichText = false
        secTV.allowsUndo = true
        secTV.usesFindBar = true
        secTV.isAutomaticQuoteSubstitutionEnabled = false
        secTV.isAutomaticDashSubstitutionEnabled = false
        secTV.isAutomaticTextReplacementEnabled = false
        secTV.textContainerInset = NSSize(width: 8, height: 10)
        secTV.isVerticallyResizable = true
        secTV.isHorizontallyResizable = !project.settings.wordWrap
        secTV.autoresizingMask = [.width]
        secTV.backgroundColor = currentTheme.backgroundColor
        secTV.insertionPointColor = currentTheme.isDark ? .white : .black
        secTV.font = currentFont

        let secScroll = NSScrollView()
        secScroll.hasVerticalScroller = true
        secScroll.hasHorizontalScroller = !project.settings.wordWrap
        secScroll.autohidesScrollers = true
        secScroll.borderType = .noBorder
        secScroll.documentView = secTV

        secondaryScrollView = secScroll
        secondaryTextView = secTV
        isSplitEditorOpen = true
        editorSplit.isVertical = !project.editorSplitStackedVertically
        editorSplit.addArrangedSubview(secScroll)
        editorSplit.adjustSubviews()
        rebalanceEditorSplitIfNeeded()
    }

    // MARK: - Inline LaTeX / TikZ / Image Preview Popover (⌥⌘P)

    @objc private func inlinePreviewClicked() {
        showInlinePreviewAtCursor()
    }

    func showInlinePreviewAtCursor() {
        dismissHoverPreview()
        inlinePreviewPopover?.close()
        let nsStr = textView.string as NSString
        let sel = textView.selectedRange()
        let snippet: String
        let anchorRange: NSRange
        if sel.length > 0 && NSMaxRange(sel) <= nsStr.length {
            snippet = nsStr.substring(with: sel)
            anchorRange = sel
        } else {
            let extracted = extractPreviewableSnippet(in: nsStr, around: sel.location)
            snippet = extracted.snippet
            anchorRange = extracted.range
        }

        guard !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            project.statusMessage = "Select an equation/TikZ block or place cursor inside math / \\includegraphics"
            project.notifyChange()
            return
        }

        // Compute anchor rect in textView coordinates
        var anchorRect = NSRect(x: 40, y: 40, width: 10, height: 18)
        if let lm = textView.layoutManager, let tc = textView.textContainer, anchorRange.location < nsStr.length {
            let gr = lm.glyphRange(forCharacterRange: NSRange(location: anchorRange.location, length: min(max(1, anchorRange.length), nsStr.length - anchorRange.location)), actualCharacterRange: nil)
            var r = lm.boundingRect(forGlyphRange: gr, in: tc)
            r.origin.x += textView.textContainerOrigin.x
            r.origin.y += textView.textContainerOrigin.y
            anchorRect = r
        }

        // 1. Instant direct image preview if `\includegraphics{...}`
        if let imgURL = resolveIncludedGraphicURL(from: snippet) {
            if let img = renderPreviewImage(from: imgURL) {
                presentPreviewPopover(image: img, caption: imgURL.lastPathComponent, at: anchorRect)
                return
            }
        }

        // 2. Async standalone pdflatex compile preview
        let loadingVC = NSViewController()
        let box = NSStackView()
        box.orientation = .horizontal
        box.spacing = 8
        box.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let lbl = NSTextField(labelWithString: "Rendering inline LaTeX preview…")
        lbl.font = NSFont.systemFont(ofSize: 12)
        box.addArrangedSubview(spinner)
        box.addArrangedSubview(lbl)
        loadingVC.view = box

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = loadingVC
        pop.show(relativeTo: anchorRect, of: textView, preferredEdge: .maxY)
        inlinePreviewPopover = pop

        let fullDoc = textView.string
        let baseDir = project.activeTab?.fileURL?.deletingLastPathComponent() ?? project.projectDirectory
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath

        Task { [weak self] in
            let result = await LatexBuildEngine.compileInlinePreview(
                snippet: snippet,
                documentText: fullDoc,
                baseDirectory: baseDir,
                customTexBin: customBin
            )
            await MainActor.run {
                guard let self else { return }
                switch result {
                case .success(let pdfURL):
                    if let img = self.renderPreviewImage(from: pdfURL) {
                        self.presentPreviewPopover(image: img, caption: "Inline LaTeX Preview", at: anchorRect)
                    }
                case .failure(let err):
                    pop.close()
                    self.project.statusMessage = "Inline preview error: \(err.localizedDescription)"
                    self.project.notifyChange()
                }
            }
        }
    }

    private func presentPreviewPopover(image: NSImage, caption: String, at rect: NSRect) {
        inlinePreviewPopover?.close()
        let vc = NSViewController()
        let maxW: CGFloat = 520
        let maxH: CGFloat = 320
        let sz = image.size
        let scale = min(1.0, min(maxW / max(1, sz.width), maxH / max(1, sz.height)))
        let displayW = max(140, sz.width * scale)
        let displayH = max(50, sz.height * scale)

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .centerX
        container.spacing = 6
        container.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)

        let imgView = NSImageView(image: image)
        imgView.imageScaling = .scaleProportionallyUpOrDown
        imgView.wantsLayer = true
        imgView.layer?.backgroundColor = NSColor.white.cgColor
        imgView.layer?.cornerRadius = 6
        imgView.widthAnchor.constraint(equalToConstant: displayW).isActive = true
        imgView.heightAnchor.constraint(equalToConstant: displayH).isActive = true

        let cap = NSTextField(labelWithString: caption)
        cap.font = NSFont.systemFont(ofSize: 10.5)
        cap.textColor = .secondaryLabelColor

        container.addArrangedSubview(imgView)
        container.addArrangedSubview(cap)
        vc.view = container

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = vc
        pop.show(relativeTo: rect, of: textView, preferredEdge: .maxY)
        inlinePreviewPopover = pop
    }

    private func renderPreviewImage(from url: URL) -> NSImage? {
        if url.pathExtension.lowercased() == "pdf",
           let doc = PDFDocument(url: url),
           let page = doc.page(at: 0) {
            let bounds = page.bounds(for: .mediaBox)
            let targetSize = NSSize(width: min(bounds.width * 2.0, 900), height: min(bounds.height * 2.0, 600))
            return page.thumbnail(of: targetSize, for: .mediaBox)
        }
        return NSImage(contentsOf: url)
    }

    private func resolveIncludedGraphicURL(from snippet: String) -> URL? {
        guard let range = snippet.range(of: "\\includegraphics") else { return nil }
        var idx = range.upperBound
        while idx < snippet.endIndex && snippet[idx] == " " { idx = snippet.index(after: idx) }
        if idx < snippet.endIndex && snippet[idx] == "[" {
            if let close = snippet[idx...].firstIndex(of: "]") { idx = snippet.index(after: close) }
        }
        guard idx < snippet.endIndex && snippet[idx] == "{",
              let close = snippet[idx...].firstIndex(of: "}") else { return nil }
        let rawPath = String(snippet[snippet.index(after: idx)..<close]).trimmingCharacters(in: .whitespaces)
        guard !rawPath.isEmpty else { return nil }
        let baseDir = project.activeTab?.fileURL?.deletingLastPathComponent() ?? project.projectDirectory
        guard let base = baseDir else { return nil }
        let exts = ["", ".pdf", ".png", ".jpg", ".jpeg"]
        for ext in exts {
            let url = base.appendingPathComponent(rawPath + ext).standardizedFileURL
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private func extractPreviewableSnippet(in nsStr: NSString, around pos: Int) -> (snippet: String, range: NSRange) {
        let len = nsStr.length
        guard len > 0 else { return ("", NSRange(location: 0, length: 0)) }
        let clamped = min(max(0, pos), len)

        // 1. Check enclosing math/tikz environment
        if let envPair = LatexBracketMatcher.findEnvironmentPair(in: nsStr, at: clamped) {
            let previewEnvs: Set<String> = ["equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*", "tikzpicture", "tabular"]
            if previewEnvs.contains(envPair.name) {
                let r = NSRange(location: envPair.beginTagRange.location, length: NSMaxRange(envPair.endTagRange) - envPair.beginTagRange.location)
                return (nsStr.substring(with: r), r)
            }
        }

        // 2. Check current line for \includegraphics or $...$
        let lineRange = nsStr.lineRange(for: NSRange(location: clamped, length: 0))
        let line = nsStr.substring(with: lineRange)
        if line.contains("\\includegraphics") {
            return (line, lineRange)
        }
        // Extract inline $...$ surrounding cursor on current line
        let rel = clamped - lineRange.location
        let nsLine = line as NSString
        var leftDollar = rel
        while leftDollar > 0 && nsLine.character(at: leftDollar - 1) != 0x24 { leftDollar -= 1 }
        if leftDollar > 0 && nsLine.character(at: leftDollar - 1) == 0x24 {
            var rightDollar = rel
            while rightDollar < nsLine.length && nsLine.character(at: rightDollar) != 0x24 { rightDollar += 1 }
            if rightDollar < nsLine.length {
                let r = NSRange(location: lineRange.location + leftDollar - 1, length: rightDollar - leftDollar + 2)
                return (nsStr.substring(with: r), r)
            }
        }
        return (line.trimmingCharacters(in: .whitespacesAndNewlines), lineRange)
    }

    // MARK: - Placeholder Tab Jumping (<#placeholder#>)

    @discardableResult
    func selectNextPlaceholder(wrap: Bool) -> Bool {
        let ns = textView.string as NSString
        guard ns.length >= 4 else { return false }
        let sel = textView.selectedRange()
        let startFrom = min(NSMaxRange(sel), ns.length)

        func findPlaceholder(in searchRange: NSRange) -> NSRange? {
            guard searchRange.length >= 4 else { return nil }
            let open = ns.range(of: "<#", options: [], range: searchRange)
            guard open.location != NSNotFound else { return nil }
            let afterOpen = NSMaxRange(open)
            let close = ns.range(of: "#>", options: [], range: NSRange(location: afterOpen, length: NSMaxRange(searchRange) - afterOpen))
            guard close.location != NSNotFound, close.location - open.location < 64 else { return nil }
            return NSRange(location: open.location, length: NSMaxRange(close) - open.location)
        }

        if let found = findPlaceholder(in: NSRange(location: startFrom, length: ns.length - startFrom)) {
            textView.setSelectedRange(found)
            textView.scrollRangeToVisible(found)
            return true
        }
        if wrap, let wrapped = findPlaceholder(in: NSRange(location: 0, length: min(sel.location, ns.length))) {
            textView.setSelectedRange(wrapped)
            textView.scrollRangeToVisible(wrapped)
            return true
        }
        return false
    }

    @discardableResult
    func selectPreviousPlaceholder(wrap: Bool) -> Bool {
        let ns = textView.string as NSString
        guard ns.length >= 4 else { return false }
        let sel = textView.selectedRange()

        func findLastPlaceholder(in searchRange: NSRange) -> NSRange? {
            guard searchRange.length >= 4 else { return nil }
            var cursor = NSMaxRange(searchRange)
            while cursor > searchRange.location {
                let open = ns.range(of: "<#", options: .backwards, range: NSRange(location: searchRange.location, length: cursor - searchRange.location))
                guard open.location != NSNotFound else { return nil }
                let afterOpen = NSMaxRange(open)
                let maxSearchEnd = min(NSMaxRange(searchRange), open.location + 68)
                if maxSearchEnd > afterOpen {
                    let close = ns.range(of: "#>", options: [], range: NSRange(location: afterOpen, length: maxSearchEnd - afterOpen))
                    if close.location != NSNotFound {
                        return NSRange(location: open.location, length: NSMaxRange(close) - open.location)
                    }
                }
                cursor = open.location
            }
            return nil
        }

        if let found = findLastPlaceholder(in: NSRange(location: 0, length: min(sel.location, ns.length))) {
            textView.setSelectedRange(found)
            textView.scrollRangeToVisible(found)
            return true
        }
        if wrap, let wrapped = findLastPlaceholder(in: NSRange(location: min(NSMaxRange(sel), ns.length), length: ns.length - min(NSMaxRange(sel), ns.length))) {
            textView.setSelectedRange(wrapped)
            textView.scrollRangeToVisible(wrapped)
            return true
        }
        return false
    }

    func removeAllPlaceholders() {
        let ns = textView.string as NSString
        guard ns.length >= 4 else { return }
        var ranges: [NSRange] = []
        var pos = 0
        while pos < ns.length {
            let open = ns.range(of: "<#", options: [], range: NSRange(location: pos, length: ns.length - pos))
            guard open.location != NSNotFound else { break }
            let afterOpen = NSMaxRange(open)
            let close = ns.range(of: "#>", options: [], range: NSRange(location: afterOpen, length: min(64, ns.length - afterOpen)))
            if close.location != NSNotFound {
                ranges.append(NSRange(location: open.location, length: NSMaxRange(close) - open.location))
                pos = NSMaxRange(close)
            } else {
                pos = afterOpen
            }
        }
        guard !ranges.isEmpty else {
            project.statusMessage = "No placeholders found"
            project.notifyChange()
            return
        }
        let reversed = ranges.reversed()
        let nsValues = reversed.map(NSValue.init(range:))
        let empties = Array(repeating: "", count: reversed.count)
        if textView.shouldChangeText(inRanges: nsValues, replacementStrings: empties) {
            textView.textStorage?.beginEditing()
            for r in reversed { textView.replaceCharacters(in: r, with: "") }
            textView.textStorage?.endEditing()
            textView.didChangeText()
            project.statusMessage = "Removed \(ranges.count) placeholder(s)"
            project.notifyChange()
        }
    }

    // MARK: - Bookmarks

    func toggleBookmark(at line: Int? = nil) {
        guard let tab = project.activeTab else { return }
        let targetLine = line ?? tab.cursorLine
        if tab.bookmarkedLines.contains(targetLine) {
            tab.bookmarkedLines.remove(targetLine)
            tab.numberedBookmarks = tab.numberedBookmarks.filter { $0.value != targetLine }
            project.statusMessage = "Removed bookmark on line \(targetLine)"
        } else {
            tab.bookmarkedLines.insert(targetLine)
            project.statusMessage = "Bookmarked line \(targetLine)"
        }
        rulerView.bookmarkedLines = tab.bookmarkedLines
        rulerView.needsDisplay = true
        project.notifyChange()
    }

    func toggleNumberedBookmark(slot: Int) {
        guard (1...9).contains(slot), let tab = project.activeTab else { return }
        let curLine = tab.cursorLine
        if tab.numberedBookmarks[slot] == curLine {
            tab.numberedBookmarks.removeValue(forKey: slot)
            tab.bookmarkedLines.remove(curLine)
            project.statusMessage = "Cleared Bookmark \(slot)"
        } else {
            if let oldLine = tab.numberedBookmarks[slot] {
                tab.bookmarkedLines.remove(oldLine)
            }
            tab.numberedBookmarks[slot] = curLine
            tab.bookmarkedLines.insert(curLine)
            project.statusMessage = "Set Bookmark \(slot) on line \(curLine)"
        }
        rulerView.bookmarkedLines = tab.bookmarkedLines
        rulerView.needsDisplay = true
        project.notifyChange()
    }

    func jumpToNumberedBookmark(slot: Int) {
        guard (1...9).contains(slot), let tab = project.activeTab else { return }
        guard let line = tab.numberedBookmarks[slot] else {
            project.statusMessage = "Bookmark \(slot) is not set (use ⇧⌘\(slot) to set)"
            project.notifyChange()
            return
        }
        project.recordNavigationPoint()
        jumpTo(line: line, column: 0)
    }

    func jumpToBookmark(next: Bool) {
        guard let tab = project.activeTab else { return }
        let sorted = tab.bookmarkedLines.sorted()
        guard !sorted.isEmpty else {
            project.statusMessage = "No bookmarks in current file"
            project.notifyChange()
            return
        }
        let cur = tab.cursorLine
        let target: Int
        if next {
            target = sorted.first(where: { $0 > cur }) ?? sorted[0]
        } else {
            target = sorted.last(where: { $0 < cur }) ?? sorted[sorted.count - 1]
        }
        project.recordNavigationPoint()
        jumpTo(line: target, column: 0)
    }

    // MARK: - NSLayoutManagerDelegate (Non-Destructive Code Folding)

    nonisolated func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        MainActor.assumeIsolated {
            guard !foldedRanges.isEmpty else { return 0 }
            let count = glyphRange.length
            guard count > 0 else { return 0 }
            let firstChar = charIndexes[0]
            let lastChar = charIndexes[count - 1]
            let spansFold = foldedRanges.contains { r in
                r.location <= lastChar && NSMaxRange(r) > firstChar
            }
            guard spansFold else { return 0 }

            var modifiedProps = Array(UnsafeBufferPointer(start: props, count: count))
            var changed = false
            for i in 0..<count {
                let ci = charIndexes[i]
                for fr in foldedRanges {
                    if ci >= fr.location && ci < NSMaxRange(fr) {
                        modifiedProps[i] = .null
                        changed = true
                        break
                    }
                }
            }
            guard changed else { return 0 }
            modifiedProps.withUnsafeBufferPointer { buf in
                layoutManager.setGlyphs(glyphs, properties: buf.baseAddress!, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
            }
            return count
        }
    }

    nonisolated func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt charIndex: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        MainActor.assumeIsolated {
            guard !foldedRanges.isEmpty else { return action }
            for fr in foldedRanges {
                if charIndex >= fr.location && charIndex < NSMaxRange(fr) {
                    return .zeroAdvancement
                }
            }
            return action
        }
    }

    // MARK: - Appearance, Sync & Diagnostics

    override func viewDidLayout() {
        super.viewDidLayout()
        syncTextViewWidthToScrollView()
    }

    private func syncTextViewWidth(_ tv: NSTextView, in sv: NSScrollView) {
        let insets = sv.contentView.contentInsets
        let contentW = max(120, sv.contentSize.width - insets.left - insets.right)
        let contentH = max(0, sv.contentSize.height - insets.top - insets.bottom)
        guard sv.contentSize.width > 20 else { return }
        let wrap = project.settings.wordWrap
        tv.minSize = NSSize(width: wrap ? contentW : 0, height: contentH)
        tv.maxSize = NSSize(width: wrap ? contentW : CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        if wrap {
            if abs(tv.frame.size.width - contentW) > 0.5 {
                tv.setFrameSize(NSSize(width: contentW, height: max(tv.frame.size.height, contentH)))
            }
            tv.textContainer?.widthTracksTextView = true
            tv.textContainer?.containerSize = NSSize(width: contentW, height: CGFloat.greatestFiniteMagnitude)
        } else {
            tv.textContainer?.widthTracksTextView = false
            tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            if tv.frame.size.width < contentW {
                tv.setFrameSize(NSSize(width: contentW, height: max(tv.frame.size.height, contentH)))
            }
        }
    }

    private func syncTextViewWidthToScrollView() {
        syncTextViewWidth(textView, in: scrollView)
        if let secSV = secondaryPaneScrollView, let secTV = secondaryPaneTextView {
            syncTextViewWidth(secTV, in: secSV)
        }
        if let secScroll = secondaryScrollView, let secTV = secondaryTextView {
            syncTextViewWidth(secTV, in: secScroll)
        }
    }

    func applyAppearanceAndFont(force: Bool) {
        let isDark: Bool
        switch project.settings.appearanceMode {
        case .dark: isDark = true
        case .light: isDark = false
        case .system:
            isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
        let size = CGFloat(AppFontResolver.clampedEditorFontSize(project.settings.editorFontSize))
        let font = AppFontResolver.editorFont(named: project.settings.editorFontName, size: size)
        let lineSpacing = CGFloat(project.settings.editorLineSpacing)

        if force || currentTheme.isDark != isDark || currentFont != font || abs(currentLineSpacing - lineSpacing) > 0.001 {
            dismissHoverPreview()
            currentTheme = LatexSyntaxTheme(isDark: isDark)
            currentFont = font
            currentLineSpacing = lineSpacing
            let spacingAttrs = LatexSyntaxTheme.lineSpacingAttributes(font: font, lineHeightMultiple: lineSpacing)
            textView.theme = currentTheme
            textView.backgroundColor = currentTheme.backgroundColor
            scrollView.backgroundColor = currentTheme.backgroundColor
            textView.insertionPointColor = isDark ? .white : .black
            textView.font = font
            textView.defaultParagraphStyle = spacingAttrs.paragraphStyle
            secondaryTextView?.backgroundColor = currentTheme.backgroundColor
            secondaryScrollView?.backgroundColor = currentTheme.backgroundColor
            secondaryTextView?.insertionPointColor = isDark ? .white : .black
            secondaryTextView?.font = font
            secondaryTextView?.defaultParagraphStyle = spacingAttrs.paragraphStyle
            rulerView.theme = currentTheme
            rehighlight(target: textView, tab: project.activePrimaryTab, range: nil)
            rulerView.needsDisplay = true

            if let secTV = secondaryPaneTextView {
                applyThemeAndFontToSecondaryPane()
                rehighlight(target: secTV, tab: project.activeSecondaryTab, range: nil)
            }
        }

        textView.isContinuousSpellCheckingEnabled = project.settings.enableSpellCheck
        if force || lastTabBarFontName != currentTabFontName || abs(lastTabBarFontSize - currentTabFontSize) > 0.01 || lastTabBarIsDark != isDark {
            rebuildTabBar()
        }

        let wrap = project.settings.wordWrap
        scrollView.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        textView.autoresizingMask = wrap ? [.width] : []
        if scrollView.rulersVisible != project.settings.showLineNumbers {
            scrollView.rulersVisible = project.settings.showLineNumbers
            scrollView.tile()
        }
        if secondaryPaneTextView != nil {
            applyThemeAndFontToSecondaryPane()
        }
        syncTextViewWidthToScrollView()
    }

    private func diagnosticLineMap(for tab: EditorTab?) -> [Int: LatexDiagnostic.Severity] {
        let activeURL = tab?.fileURL?.standardizedFileURL
        var lineMap: [Int: LatexDiagnostic.Severity] = [:]
        for d in project.diagnostics {
            guard let line = d.line else { continue }
            if d.fileURL == nil || activeURL == nil || d.fileURL?.standardizedFileURL == activeURL {
                if let existing = lineMap[line] {
                    if d.severity < existing { lineMap[line] = d.severity }
                } else {
                    lineMap[line] = d.severity
                }
            }
        }
        return lineMap
    }

    func syncFromModel() {
        syncDualViewAndSplitOrientation()
        rebuildTabBar()
        applyAppearanceAndFont(force: false)

        // Primary pane tab sync
        let primaryTab = project.activePrimaryTab
        let primaryRev = primaryTab?.contentRevision ?? 0
        if loadedTabID != primaryTab?.id || loadedContentRevision != primaryRev {
            loadPrimaryTab(preserveScroll: loadedTabID == primaryTab?.id)
        }
        let primaryEditable = !(primaryTab?.isReadOnly ?? false)
        if textView.isEditable != primaryEditable {
            textView.isEditable = primaryEditable
        }
        secondaryTextView?.isEditable = primaryEditable

        let bmarks = primaryTab?.bookmarkedLines ?? []
        if rulerView.bookmarkedLines != bmarks {
            rulerView.bookmarkedLines = bmarks
            rulerView.needsDisplay = true
        }
        let lineMap = diagnosticLineMap(for: primaryTab)
        if rulerView.diagnosticLines != lineMap {
            rulerView.diagnosticLines = lineMap
            applyDiagnosticUnderlines(lineMap, to: textView)
            rulerView.needsDisplay = true
        }

        // Secondary pane tab sync (when two-view mode is open)
        if isDualViewOpen, let secTV = secondaryPaneTextView, let secRuler = secondaryRulerView {
            let secTab = project.activeSecondaryTab
            let secRev = secTab?.contentRevision ?? 0
            if loadedSecondaryTabID != secTab?.id || loadedSecondaryContentRevision != secRev {
                loadSecondaryTab(preserveScroll: loadedSecondaryTabID == secTab?.id)
            }
            let secEditable = !(secTab?.isReadOnly ?? false)
            if secTV.isEditable != secEditable {
                secTV.isEditable = secEditable
            }
            let secBmarks = secTab?.bookmarkedLines ?? []
            if secRuler.bookmarkedLines != secBmarks {
                secRuler.bookmarkedLines = secBmarks
                secRuler.needsDisplay = true
            }
            let secLineMap = diagnosticLineMap(for: secTab)
            if secRuler.diagnosticLines != secLineMap {
                secRuler.diagnosticLines = secLineMap
                applyDiagnosticUnderlines(secLineMap, to: secTV)
                secRuler.needsDisplay = true
            }
        }

        if let jump = project.pendingJump, lastHandledJumpID != jump.id {
            lastHandledJumpID = jump.id
            jumpTo(line: jump.line, column: jump.column)
            project.pendingJump = nil
        }

        if let editReq = project.pendingEdit, lastHandledEditID != editReq.id {
            lastHandledEditID = editReq.id
            applyEditRequest(editReq)
            project.pendingEdit = nil
        }
    }

    private func applyDiagnosticUnderlines(_ lineMap: [Int: LatexDiagnostic.Severity], to tv: NSTextView) {
        guard let lm = tv.layoutManager else { return }
        let nsStr = tv.string as NSString
        let full = NSRange(location: 0, length: nsStr.length)
        lm.removeTemporaryAttribute(.underlineStyle, forCharacterRange: full)
        lm.removeTemporaryAttribute(.underlineColor, forCharacterRange: full)
        guard !lineMap.isEmpty, nsStr.length > 0 else { return }

        var line = 1
        var pos = 0
        while pos < nsStr.length {
            let lr = nsStr.lineRange(for: NSRange(location: pos, length: 0))
            if let sev = lineMap[line], sev == .error || sev == .warning {
                var contentLen = lr.length
                while contentLen > 0 {
                    let ch = nsStr.character(at: lr.location + contentLen - 1)
                    if ch == 10 || ch == 13 || ch == 32 || ch == 9 { contentLen -= 1 } else { break }
                }
                var lead = 0
                while lead < contentLen {
                    let ch = nsStr.character(at: lr.location + lead)
                    if ch == 32 || ch == 9 { lead += 1 } else { break }
                }
                if contentLen > lead {
                    let r = NSRange(location: lr.location + lead, length: contentLen - lead)
                    let style = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
                    let color: NSColor = (sev == .error) ? .systemRed : .systemOrange
                    lm.addTemporaryAttributes([.underlineStyle: style, .underlineColor: color], forCharacterRange: r)
                }
            }
            if NSMaxRange(lr) <= pos { break }
            pos = NSMaxRange(lr)
            line += 1
        }
    }

    // MARK: - Code Folding Management

    private func recomputeFoldRegions() {
        let regions = LatexFoldEngine.foldableRegions(in: textView.string)
        availableFoldRegions = regions
        var byStart: [Int: FoldRegion] = [:]
        for r in regions {
            if byStart[r.startLine] == nil { byStart[r.startLine] = r }
        }
        rulerView.foldableLines = byStart
        if !foldedRegionsByStartLine.isEmpty {
            var nextFolded: [Int: FoldRegion] = [:]
            for line in foldedRegionsByStartLine.keys {
                if let updated = byStart[line] {
                    nextFolded[line] = updated
                }
            }
            foldedRegionsByStartLine = nextFolded
            applyFoldedRanges()
        }
        rulerView.needsDisplay = true
    }

    func toggleFold(atStartLine line: Int) {
        if foldedRegionsByStartLine[line] != nil {
            foldedRegionsByStartLine.removeValue(forKey: line)
        } else if let region = rulerView.foldableLines[line] {
            foldedRegionsByStartLine[line] = region
        } else {
            return
        }
        applyFoldedRanges()
    }

    func toggleFoldAtCursor() {
        let line = project.activeTab?.cursorLine ?? 1
        if rulerView.foldableLines[line] != nil {
            toggleFold(atStartLine: line)
            return
        }
        if let enclosing = availableFoldRegions
            .filter({ line >= $0.startLine && line <= $0.endLine })
            .sorted(by: { ($0.endLine - $0.startLine) < ($1.endLine - $1.startLine) })
            .first {
            toggleFold(atStartLine: enclosing.startLine)
        }
    }

    func foldAllRegions() {
        foldedRegionsByStartLine = rulerView.foldableLines
        applyFoldedRanges()
    }

    func unfoldAllRegions() {
        guard !foldedRegionsByStartLine.isEmpty else { return }
        foldedRegionsByStartLine.removeAll()
        applyFoldedRanges()
    }

    private func unfoldRegionsContaining(line: Int) {
        let toRemove = foldedRegionsByStartLine.filter { line > $0.value.startLine && line <= $0.value.endLine }.map(\.key)
        guard !toRemove.isEmpty else { return }
        for k in toRemove { foldedRegionsByStartLine.removeValue(forKey: k) }
        applyFoldedRanges()
    }

    private func applyFoldedRanges() {
        let len = (textView.string as NSString).length
        let regions = foldedRegionsByStartLine.values.sorted { $0.hiddenUTF16Range.location < $1.hiddenUTF16Range.location }
        foldedRanges = regions.compactMap { r in
            guard r.hiddenUTF16Range.location >= 0 && NSMaxRange(r.hiddenUTF16Range) <= len else { return nil }
            return r.hiddenUTF16Range
        }
        textView.foldedBadges = regions.map { ($0.hiddenUTF16Range.location, max(1, $0.endLine - $0.startLine)) }
        rulerView.foldedStartLines = Set(foldedRegionsByStartLine.keys)

        if let lm = textView.layoutManager {
            let full = NSRange(location: 0, length: len)
            lm.invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
            lm.invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        }
        textView.needsDisplay = true
        rulerView.needsDisplay = true
    }

    // MARK: - Tab Bar

    private var currentTabFontName: String {
        project.settings.tabTitleFontName
    }

    private var currentTabFontSize: CGFloat {
        CGFloat(AppFontResolver.clampedUIFontSize(project.settings.tabTitleFontSize))
    }

    private func tabTitleFont(weight: NSFont.Weight) -> NSFont {
        AppFontResolver.font(named: currentTabFontName, size: currentTabFontSize, weight: weight)
    }

    private var currentTabBarHeight: CGFloat {
        let lineH = AppFontResolver.lineHeight(of: tabTitleFont(weight: .semibold))
        return max(28, lineH + 20)
    }

    var debugTabBarSnapshot: (firstTitleFont: NSFont?, barHeight: CGFloat) {
        let firstPill = tabBarStack.arrangedSubviews.first as? NSStackView
        let firstTitleBtn = firstPill?.arrangedSubviews.compactMap { $0 as? NSButton }.first
        let font = firstTitleBtn?.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            ?? firstTitleBtn?.font
        return (font, tabBarHeightConstraint?.constant ?? 0)
    }

    var debugDualViewSnapshot: (isDualViewOpen: Bool, isVerticalDivider: Bool, primaryTabCount: Int, secondaryTabCount: Int, primaryEditable: Bool, secondaryEditable: Bool) {
        (
            isDualViewOpen,
            editorSplit.isVertical,
            project.primaryTabs.count,
            project.secondaryTabs.count,
            textView.isEditable,
            secondaryPaneTextView?.isEditable ?? true
        )
    }

    func buildTabContextMenu(for tabID: UUID?, viewGroup: Int) -> NSMenu {
        let menu = NSMenu(title: "Tab Actions")
        menu.autoenablesItems = false

        // 1. Open documents quick-switcher list (disambiguate duplicate basenames)
        var titleCounts: [String: Int] = [:]
        for tab in project.tabs { titleCounts[tab.title, default: 0] += 1 }
        for tab in project.tabs {
            let label: String
            if (titleCounts[tab.title] ?? 0) > 1, let url = tab.fileURL {
                let parent = url.deletingLastPathComponent().lastPathComponent
                label = parent.isEmpty ? tab.title : "\(parent)/\(tab.title)"
            } else {
                label = tab.title
            }
            let item = NSMenuItem(title: label, action: #selector(contextSelectTab(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = tab.id
            item.state = (tab.id == project.activeTabID) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let targetTab = tabID.flatMap { id in project.tabs.first(where: { $0.id == id }) }

        // 2. Multi-view & Split Orientation actions
        if let tab = targetTab {
            let moveItem = NSMenuItem(title: "Move to other view", action: #selector(contextMoveToOtherView(_:)), keyEquivalent: "")
            moveItem.target = self
            moveItem.representedObject = tab.id
            moveItem.isEnabled = (tab.viewGroup == 1) || (project.primaryTabs.count > 1) || project.hasSecondaryView
            menu.addItem(moveItem)

            if tab.viewGroup == 0 {
                let moveOthersItem = NSMenuItem(title: "Move all others to other view", action: #selector(contextMoveAllOthersToOtherView(_:)), keyEquivalent: "")
                moveOthersItem.target = self
                moveOthersItem.representedObject = tab.id
                moveOthersItem.isEnabled = project.primaryTabs.count > 1
                menu.addItem(moveOthersItem)
            } else {
                let moveAllItem = NSMenuItem(title: "Move all to other view", action: #selector(contextMoveAllInViewToOtherView(_:)), keyEquivalent: "")
                moveAllItem.target = self
                moveAllItem.representedObject = tab.viewGroup
                menu.addItem(moveAllItem)
            }
        }

        let splitTitle = project.editorSplitStackedVertically ? "Split Horizontally" : "Split Vertically"
        let splitItem = NSMenuItem(title: splitTitle, action: #selector(contextToggleSplitOrientation), keyEquivalent: "")
        splitItem.target = self
        menu.addItem(splitItem)

        if let tab = targetTab {
            menu.addItem(.separator())

            // 3. File path & Finder actions
            let copyPathItem = NSMenuItem(title: "Copy file path", action: #selector(contextCopyFilePath(_:)), keyEquivalent: "")
            copyPathItem.target = self
            copyPathItem.representedObject = tab.id
            copyPathItem.isEnabled = (tab.fileURL != nil)
            menu.addItem(copyPathItem)

            let finderItem = NSMenuItem(title: "Show in Finder", action: #selector(contextShowInFinder(_:)), keyEquivalent: "")
            finderItem.target = self
            finderItem.representedObject = tab.id
            finderItem.isEnabled = tab.fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            menu.addItem(finderItem)

            menu.addItem(.separator())

            // 4. Read-Only toggle
            let roTitle = tab.isReadOnly ? "Unset Read-Only" : "Set Read-Only"
            let roItem = NSMenuItem(title: roTitle, action: #selector(contextToggleReadOnly(_:)), keyEquivalent: "")
            roItem.target = self
            roItem.representedObject = tab.id
            menu.addItem(roItem)

            menu.addItem(.separator())

            // 5. Close actions
            let closeItem = NSMenuItem(title: "Close", action: #selector(contextCloseTab(_:)), keyEquivalent: "")
            closeItem.target = self
            closeItem.representedObject = tab.id
            menu.addItem(closeItem)

            let closeOthersItem = NSMenuItem(title: "Close All Other Documents", action: #selector(contextCloseOtherTabs(_:)), keyEquivalent: "")
            closeOthersItem.target = self
            closeOthersItem.representedObject = tab.id
            closeOthersItem.isEnabled = project.tabs.count > 1
            menu.addItem(closeOthersItem)
        }

        return menu
    }

    private func populateTabBar(
        _ stack: TabContextStackView,
        tabs: [EditorTab],
        selectedTabID: UUID?,
        isFocusedView: Bool,
        viewGroup: Int
    ) {
        let tabFontSize = currentTabFontSize
        let activeFont = tabTitleFont(weight: .semibold)
        let inactiveFont = tabTitleFont(weight: .regular)
        let closeFont = NSFont.systemFont(ofSize: tabFontSize, weight: .medium)
        let lockCfg = NSImage.SymbolConfiguration(pointSize: max(9, tabFontSize - 2.5), weight: .medium)

        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        for tab in tabs {
            let isSelected = (tab.id == selectedTabID)
            let isFocusedActive = isSelected && isFocusedView
            let pill = TabContextStackView()
            pill.orientation = .horizontal
            pill.alignment = .centerY
            pill.spacing = 5
            pill.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 8)
            pill.wantsLayer = true
            pill.layer?.cornerRadius = 6
            let tabID = tab.id
            pill.onBuildContextMenu = { [weak self] in
                self?.buildTabContextMenu(for: tabID, viewGroup: viewGroup) ?? NSMenu()
            }

            if isFocusedActive {
                pill.layer?.backgroundColor = NSColor.controlAccentColor
                    .withAlphaComponent(currentTheme.isDark ? 0.26 : 0.16).cgColor
                pill.layer?.borderWidth = 0.75
                pill.layer?.borderColor = NSColor.controlAccentColor
                    .withAlphaComponent(currentTheme.isDark ? 0.45 : 0.30).cgColor
            } else if isSelected {
                pill.layer?.backgroundColor = NSColor.labelColor
                    .withAlphaComponent(currentTheme.isDark ? 0.12 : 0.08).cgColor
                pill.layer?.borderWidth = 0.75
                pill.layer?.borderColor = NSColor.separatorColor.cgColor
            } else {
                pill.layer?.backgroundColor = NSColor.clear.cgColor
                pill.layer?.borderWidth = 0
            }

            if tab.isReadOnly, let lockImg = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Read-Only")?.withSymbolConfiguration(lockCfg) {
                let lockIcon = NSImageView(image: lockImg)
                lockIcon.contentTintColor = .secondaryLabelColor
                lockIcon.toolTip = "Read-Only"
                pill.addArrangedSubview(lockIcon)
            }

            let titleStr = (tab.isDirty ? "● " : "") + tab.title
            let titleBtn = TabContextButton(title: titleStr, target: self, action: #selector(selectTabClicked(_:)))
            titleBtn.isBordered = false
            let titleFont = isSelected ? activeFont : inactiveFont
            let titleColor: NSColor = isSelected
                ? .labelColor
                : NSColor.labelColor.withAlphaComponent(0.78)
            titleBtn.font = titleFont
            titleBtn.attributedTitle = NSAttributedString(
                string: titleStr,
                attributes: [
                    .font: titleFont,
                    .foregroundColor: titleColor
                ]
            )
            titleBtn.identifier = NSUserInterfaceItemIdentifier(tab.id.uuidString)
            titleBtn.toolTip = tab.fileURL?.path ?? tab.title
            titleBtn.onBuildContextMenu = { [weak self] in
                self?.buildTabContextMenu(for: tabID, viewGroup: viewGroup) ?? NSMenu()
            }

            let closeBtn = TabContextButton(title: "×", target: self, action: #selector(closeTabClicked(_:)))
            closeBtn.isBordered = false
            closeBtn.font = closeFont
            closeBtn.attributedTitle = NSAttributedString(
                string: "×",
                attributes: [
                    .font: closeFont,
                    .foregroundColor: isSelected ? NSColor.labelColor.withAlphaComponent(0.75) : NSColor.secondaryLabelColor
                ]
            )
            closeBtn.identifier = NSUserInterfaceItemIdentifier(tab.id.uuidString)
            closeBtn.onBuildContextMenu = { [weak self] in
                self?.buildTabContextMenu(for: tabID, viewGroup: viewGroup) ?? NSMenu()
            }

            pill.addArrangedSubview(titleBtn)
            pill.addArrangedSubview(closeBtn)
            stack.addArrangedSubview(pill)
        }

        let plusCfg = NSImage.SymbolConfiguration(pointSize: max(10, tabFontSize - 1.0), weight: .medium)
        let addBtn = NSButton(
            image: NSImage(systemSymbolName: "plus", accessibilityDescription: "New Tab")!.withSymbolConfiguration(plusCfg)!,
            target: self,
            action: #selector(newTabClicked(_:))
        )
        addBtn.isBordered = false
        addBtn.tag = viewGroup
        addBtn.toolTip = "New Tab (⌘N)"
        stack.addArrangedSubview(addBtn)
        stack.needsLayout = true
    }

    private func rebuildTabBar() {
        let tabFontName = currentTabFontName
        let tabFontSize = currentTabFontSize
        let barHeight = currentTabBarHeight
        lastTabBarFontName = tabFontName
        lastTabBarFontSize = tabFontSize
        lastTabBarIsDark = currentTheme.isDark
        tabBarHeightConstraint?.constant = barHeight
        tabStackHeightConstraint?.constant = barHeight
        secondaryTabBarHeightConstraint?.constant = barHeight
        secondaryTabStackHeightConstraint?.constant = barHeight

        populateTabBar(
            tabBarStack,
            tabs: project.primaryTabs,
            selectedTabID: project.activePrimaryTab?.id,
            isFocusedView: !isDualViewOpen || project.activeViewGroup == 0,
            viewGroup: 0
        )

        if isDualViewOpen {
            populateTabBar(
                secondaryTabBarStack,
                tabs: project.secondaryTabs,
                selectedTabID: project.activeSecondaryTab?.id,
                isFocusedView: project.activeViewGroup == 1,
                viewGroup: 1
            )
        }

        view.needsLayout = true
    }

    @objc private func selectTabClicked(_ sender: NSButton) {
        if let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw) {
            project.selectTab(id)
            view.window?.makeFirstResponder(activeTextView)
        }
    }

    @objc private func closeTabClicked(_ sender: NSButton) {
        if let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw) {
            requestCloseTab(id)
        }
    }

    @objc private func newTabClicked(_ sender: NSButton) {
        project.createNewTab(inViewGroup: sender.tag)
    }

    private func requestCloseTab(_ id: UUID) {
        if let handler = onRequestCloseTab {
            handler(id)
        } else {
            project.closeTab(id)
        }
    }

    private func requestCloseOtherTabs(keeping id: UUID) {
        if let handler = onRequestCloseOtherTabs {
            handler(id)
        } else {
            project.closeOtherTabs(keeping: id)
        }
    }

    // MARK: - Tab Context Menu Actions

    @objc private func contextSelectTab(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        project.selectTab(id)
        view.window?.makeFirstResponder(activeTextView)
    }

    @objc private func contextMoveToOtherView(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        project.moveTabToOtherView(id)
    }

    @objc private func contextMoveAllOthersToOtherView(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        project.moveAllOthersToOtherView(keeping: id)
    }

    @objc private func contextMoveAllInViewToOtherView(_ sender: NSMenuItem) {
        guard let group = sender.representedObject as? Int else { return }
        project.moveAllTabsInViewToOtherView(from: group)
    }

    @objc private func contextToggleSplitOrientation() {
        project.toggleEditorSplitOrientation()
    }

    @objc private func contextCopyFilePath(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let tab = project.tabs.first(where: { $0.id == id }),
              let path = tab.fileURL?.path else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        project.statusMessage = "Copied file path: \(path)"
        project.notifyChange()
    }

    @objc private func contextShowInFinder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let tab = project.tabs.first(where: { $0.id == id }),
              let url = tab.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func contextToggleReadOnly(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        project.toggleReadOnly(for: id)
    }

    @objc private func contextCloseTab(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        requestCloseTab(id)
    }

    @objc private func contextCloseOtherTabs(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        requestCloseOtherTabs(keeping: id)
    }

    private func loadPrimaryTab(preserveScroll: Bool = false) {
        completionPopup.dismiss()
        dismissHoverPreview()
        let prevOrigin = scrollView.contentView.bounds.origin
        let prevSel = textView.selectedRange()
        let tab = project.activePrimaryTab

        loadedTabID = tab?.id
        loadedContentRevision = tab?.contentRevision ?? 0

        foldedRegionsByStartLine.removeAll()
        foldedRanges.removeAll()
        textView.foldedBadges.removeAll()

        isUpdatingProgrammatically = true
        textView.string = tab?.content ?? ""
        textView.isEditable = !(tab?.isReadOnly ?? false)
        secondaryTextView?.isEditable = textView.isEditable
        textView.undoManager?.removeAllActions()
        rehighlight(target: textView, tab: tab, range: nil)
        syncTextViewWidthToScrollView()
        if let tc = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: tc)
        }
        isUpdatingProgrammatically = false

        if preserveScroll {
            let maxLen = (textView.string as NSString).length
            let clampedLoc = min(prevSel.location, maxLen)
            textView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            scrollView.contentView.scroll(to: prevOrigin)
        } else {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            let insets = scrollView.contentView.contentInsets
            scrollView.contentView.scroll(to: NSPoint(x: -insets.left, y: -insets.top))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        rulerView.bookmarkedLines = tab?.bookmarkedLines ?? []
        recomputeFoldRegions()
        updateCursorInfo(for: textView, tab: tab, ruler: rulerView)
        updateBracketMatches(for: textView)
        rulerView.needsDisplay = true
    }

    private func loadSecondaryTab(preserveScroll: Bool = false) {
        guard let secTV = secondaryPaneTextView,
              let secSV = secondaryPaneScrollView,
              let secRuler = secondaryRulerView else { return }
        completionPopup.dismiss()
        dismissHoverPreview()
        let prevOrigin = secSV.contentView.bounds.origin
        let prevSel = secTV.selectedRange()
        let tab = project.activeSecondaryTab

        loadedSecondaryTabID = tab?.id
        loadedSecondaryContentRevision = tab?.contentRevision ?? 0

        isUpdatingProgrammatically = true
        secTV.string = tab?.content ?? ""
        secTV.isEditable = !(tab?.isReadOnly ?? false)
        secTV.undoManager?.removeAllActions()
        rehighlight(target: secTV, tab: tab, range: nil)
        syncTextViewWidth(secTV, in: secSV)
        if let tc = secTV.textContainer {
            secTV.layoutManager?.ensureLayout(for: tc)
        }
        isUpdatingProgrammatically = false

        if preserveScroll {
            let maxLen = (secTV.string as NSString).length
            let clampedLoc = min(prevSel.location, maxLen)
            secTV.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            secSV.contentView.scroll(to: prevOrigin)
        } else {
            secTV.setSelectedRange(NSRange(location: 0, length: 0))
            let insets = secSV.contentView.contentInsets
            secSV.contentView.scroll(to: NSPoint(x: -insets.left, y: -insets.top))
            secSV.reflectScrolledClipView(secSV.contentView)
        }

        secRuler.bookmarkedLines = tab?.bookmarkedLines ?? []
        updateCursorInfo(for: secTV, tab: tab, ruler: secRuler)
        updateBracketMatches(for: secTV)
        secRuler.needsDisplay = true
    }

    @objc private func boundsDidChange(_ note: Notification) {
        rulerView.needsDisplay = true
        secondaryRulerView?.needsDisplay = true
        completionPopup.dismiss()
        dismissHoverPreview()
    }

    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        let isSecondary = (textView === secondaryPaneTextView)
        let targetTab = isSecondary ? project.activeSecondaryTab : project.activePrimaryTab
        if targetTab?.isReadOnly == true {
            NSSound.beep()
            project.statusMessage = "\"\(targetTab?.title ?? "Document")\" is read-only"
            project.notifyChange()
            return false
        }
        if !isSecondary && !foldedRanges.isEmpty {
            let touched = foldedRegionsByStartLine.filter {
                NSIntersectionRange($0.value.hiddenUTF16Range, NSRange(location: affectedCharRange.location, length: max(1, affectedCharRange.length))).length > 0
            }.map(\.key)
            if !touched.isEmpty {
                for k in touched { foldedRegionsByStartLine.removeValue(forKey: k) }
                applyFoldedRanges()
            }
        }
        if let rep = replacementString {
            let r = NSRange(location: affectedCharRange.location, length: (rep as NSString).length)
            if isSecondary {
                editedSecondaryHighlightRange = r
            } else {
                editedHighlightRange = r
            }
        }
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard !isUpdatingProgrammatically else { return }
        dismissHoverPreview()
        if let secTV = secondaryPaneTextView, (notification.object as? NSTextView) === secTV {
            if let secTab = project.activeSecondaryTab {
                project.updateContent(of: secTab.id, to: secTV.string)
                rehighlight(target: secTV, tab: secTab, range: editedSecondaryHighlightRange)
                editedSecondaryHighlightRange = nil
                if let secRuler = secondaryRulerView {
                    updateCursorInfo(for: secTV, tab: secTab, ruler: secRuler)
                    secRuler.needsDisplay = true
                }
                updateBracketMatches(for: secTV)
                updateCompletionPopup(force: false)
            }
            return
        }
        if let primaryTab = project.activePrimaryTab {
            project.updateContent(of: primaryTab.id, to: textView.string)
        } else {
            project.updateActiveContent(textView.string)
        }
        rehighlight(target: textView, tab: project.activePrimaryTab, range: editedHighlightRange)
        editedHighlightRange = nil
        recomputeFoldRegions()
        updateCursorInfo(for: textView, tab: project.activePrimaryTab, ruler: rulerView)
        updateBracketMatches(for: textView)
        rulerView.needsDisplay = true
        updateCompletionPopup(force: false)
    }

    func textDidEndEditing(_ notification: Notification) {
        completionPopup.dismiss()
        dismissHoverPreview()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !isUpdatingProgrammatically else { return }
        let isSecondary = (secondaryPaneTextView != nil && (notification.object as? NSTextView) === secondaryPaneTextView)
        let tv = isSecondary ? (secondaryPaneTextView ?? textView) : textView
        let tab = isSecondary ? project.activeSecondaryTab : project.activePrimaryTab
        let ruler: LineNumberRulerView = isSecondary ? (secondaryRulerView ?? rulerView) : rulerView

        let prevLine = tab?.cursorLine ?? 1
        updateCursorInfo(for: tv, tab: tab, ruler: ruler)
        updateBracketMatches(for: tv)
        tv.needsDisplay = true
        ruler.needsDisplay = true
        onCursorMoved?()

        // Optional PDF Scrolling-Follows-Cursor mode
        let newLine = tab?.cursorLine ?? 1
        if project.settings.pdfScrollFollowsCursor && newLine != prevLine && project.pdfURL != nil && tab?.id == project.activeTabID {
            followSyncTask?.cancel()
            followSyncTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 380_000_000)
                guard !Task.isCancelled else { return }
                self?.project.performForwardSync()
            }
        }
    }

    private func updateBracketMatches(for tv: LatexTextView? = nil) {
        let targetTV = tv ?? activeTextView
        let sel = targetTV.selectedRange()
        let nsStr = targetTV.string as NSString
        targetTV.matchedBracketRanges = LatexBracketMatcher.matchingDelimiter(in: nsStr, at: sel.location)
        if let envPair = LatexBracketMatcher.findEnvironmentPair(in: nsStr, at: sel.location) {
            let onBegin = NSLocationInRange(sel.location, NSRange(location: envPair.beginTagRange.location, length: envPair.beginTagRange.length + 1))
            let onEnd = NSLocationInRange(sel.location, NSRange(location: envPair.endTagRange.location, length: envPair.endTagRange.length + 1))
            targetTV.matchedEnvRanges = (onBegin || onEnd) ? (envPair.beginTagRange, envPair.endTagRange) : nil
        } else {
            targetTV.matchedEnvRanges = nil
        }
    }

    private func rehighlight(target tv: LatexTextView, tab: EditorTab?, range: NSRange?) {
        guard let storage = tv.textStorage else { return }
        let isBib = tab?.isBibTeX ?? false
        currentTheme.apply(
            to: storage,
            in: range,
            font: currentFont,
            lineHeightMultiple: currentLineSpacing,
            isBibTeX: isBib
        )
        let spacing = LatexSyntaxTheme.lineSpacingAttributes(font: currentFont, lineHeightMultiple: currentLineSpacing)
        tv.defaultParagraphStyle = spacing.paragraphStyle
        tv.typingAttributes = [
            .font: currentFont,
            .foregroundColor: currentTheme.baseTextColor,
            .paragraphStyle: spacing.paragraphStyle,
            .baselineOffset: spacing.baselineOffset
        ]
    }

    private func updateCursorInfo(for tv: LatexTextView? = nil, tab explicitTab: EditorTab? = nil, ruler explicitRuler: LineNumberRulerView? = nil) {
        let targetTV = tv ?? activeTextView
        let targetTab = explicitTab ?? project.activeTab
        let targetRuler = explicitRuler ?? activeRulerView
        guard let tab = targetTab else { return }
        let sel = targetTV.selectedRange()
        let nsStr = targetTV.string as NSString
        let loc = min(sel.location, nsStr.length)

        var line = 1
        var lastNewline = -1
        var pos = 0
        while pos < loc {
            let r = nsStr.range(of: "\n", options: [], range: NSRange(location: pos, length: loc - pos))
            if r.location == NSNotFound { break }
            line += 1
            lastNewline = r.location
            pos = r.location + 1
        }
        tab.cursorLine = line
        tab.cursorColumn = max(1, loc - lastNewline)
        tab.selectionRange = sel
        tab.selectedText = (sel.length > 0 && NSMaxRange(sel) <= nsStr.length) ? nsStr.substring(with: sel) : ""
        targetRuler.currentLine = line
    }

    func jumpTo(line targetLine: Int, column targetColumn: Int) {
        let tv = activeTextView
        let ruler = activeRulerView
        if tv === textView {
            unfoldRegionsContaining(line: targetLine)
        }
        let nsStr = tv.string as NSString
        guard nsStr.length > 0 else { return }
        var currentLine = 1
        var offset = 0
        while currentLine < targetLine && offset < nsStr.length {
            let r = nsStr.range(of: "\n", options: [], range: NSRange(location: offset, length: nsStr.length - offset))
            if r.location == NSNotFound { break }
            offset = r.location + 1
            currentLine += 1
        }
        let lineRange = nsStr.lineRange(for: NSRange(location: min(offset, nsStr.length), length: 0))
        let colOffset = min(max(0, targetColumn), max(0, lineRange.length - 1))
        tv.setSelectedRange(NSRange(location: lineRange.location + colOffset, length: 0))
        tv.scrollRangeToVisible(lineRange)
        tv.showFindIndicator(for: lineRange)
        tv.window?.makeFirstResponder(tv)
        updateCursorInfo(for: tv, tab: project.activeTab, ruler: ruler)
        updateBracketMatches(for: tv)
        ruler.needsDisplay = true
        onCursorMoved?()
    }

    func applyEditRequest(_ req: EditorEditRequest) {
        let tv = activeTextView
        let isMutating: Bool
        switch req.mode {
        case .expandSelectionToWord, .toggleFoldAtCursor, .foldAll, .unfoldAll,
             .toggleBookmark, .nextBookmark, .previousBookmark,
             .toggleNumberedBookmark, .jumpToNumberedBookmark,
             .jumpNextPlaceholder, .jumpPreviousPlaceholder, .triggerInlinePreview:
            isMutating = false
        default:
            isMutating = true
        }
        if isMutating && (project.activeTab?.isReadOnly == true || !tv.isEditable) {
            NSSound.beep()
            project.statusMessage = "\"\(project.activeTab?.title ?? "Document")\" is read-only"
            project.notifyChange()
            return
        }

        let sel = tv.selectedRange()
        let nsStr = tv.string as NSString
        switch req.mode {
        case .toggleComment:
            tv.toggleCommentOnSelection()
        case .uncommentSelection:
            tv.uncommentSelection()
        case .expandSelectionToWord:
            tv.expandSelectionToWord()
        case .closeOpenEnvironment:
            if let closer = LatexBracketMatcher.closingTextForLatestOpen(in: nsStr, before: sel.location) {
                let prefix = closer.hasPrefix("\\end{") && sel.location > 0 && nsStr.character(at: sel.location - 1) != 10 ? "\n" : ""
                replaceUndoable(sel, with: prefix + closer)
            } else {
                project.statusMessage = "No unclosed environment or delimiter before cursor"
                project.notifyChange()
            }
        case .moveLineUp:
            tv.moveCurrentLine(up: true)
        case .moveLineDown:
            tv.moveCurrentLine(up: false)
        case .duplicateLine:
            tv.duplicateCurrentLine()
        case .deleteLine:
            tv.deleteCurrentLine()
        case .alignTable:
            let curLine = project.activeTab?.cursorLine ?? 1
            if let aligned = LatexTableFormatter.alignTabular(in: tv.string, cursorLine: curLine) {
                replaceUndoable(aligned.replacementRange, with: aligned.alignedText)
                project.statusMessage = "Aligned table columns"
                project.notifyChange()
            } else {
                project.statusMessage = "Place cursor inside a tabular / align environment to align columns"
                project.notifyChange()
            }
        case .addTableRow:
            let curLine = project.activeTab?.cursorLine ?? 1
            if let added = LatexTableFormatter.addRow(in: tv.string, cursorLine: curLine) {
                let ins = NSRange(location: added.insertionOffset, length: 0)
                replaceUndoable(ins, with: added.rowText, selectFirstPlaceholder: true)
            }
        case .addTableColumn:
            let curLine = project.activeTab?.cursorLine ?? 1
            if let updated = LatexTableFormatter.addColumn(in: tv.string, cursorLine: curLine) {
                replaceUndoable(updated.replacementRange, with: updated.updatedText)
                project.statusMessage = "Added table column"
                project.notifyChange()
            }
        case .removeTableColumn:
            let curLine = project.activeTab?.cursorLine ?? 1
            if let updated = LatexTableFormatter.removeColumn(in: tv.string, cursorLine: curLine) {
                replaceUndoable(updated.replacementRange, with: updated.updatedText)
                project.statusMessage = "Removed last table column"
                project.notifyChange()
            }
        case .pasteCSVAsTable:
            if let clip = NSPasteboard.general.string(forType: .string), !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let tableTex = LatexTableFormatter.csvToBooktabsTable(clip)
                replaceUndoable(sel, with: tableTex, selectFirstPlaceholder: true)
                project.statusMessage = "Converted clipboard CSV/TSV to booktabs table"
                project.notifyChange()
            }
        case .pasteAsLatex:
            if let clip = NSPasteboard.general.string(forType: .string) {
                let escaped = LatexProseAnalyzer.escapeForLatex(clip)
                replaceUndoable(sel, with: escaped)
            }
        case .convertSelectionToLatex:
            guard sel.length > 0 else { return }
            let raw = nsStr.substring(with: sel)
            replaceUndoable(sel, with: LatexProseAnalyzer.escapeForLatex(raw))
        case .hardWrap(let width):
            let targetRange = sel.length > 0 ? sel : nsStr.lineRange(for: sel)
            let wrapped = LatexProseAnalyzer.hardWrap(nsStr.substring(with: targetRange), columnWidth: width)
            replaceUndoable(targetRange, with: wrapped)
        case .transformCase(let kind):
            guard sel.length > 0 else { return }
            let raw = nsStr.substring(with: sel)
            let out: String
            switch kind {
            case .upper: out = raw.uppercased()
            case .lower: out = raw.lowercased()
            case .titleSmart: out = LatexProseAnalyzer.toSmartTitleCase(raw)
            }
            replaceUndoable(sel, with: out)
            tv.setSelectedRange(NSRange(location: sel.location, length: (out as NSString).length))
        case .sortSelectedLines:
            let lineRange = nsStr.lineRange(for: sel)
            let raw = nsStr.substring(with: lineRange)
            let hasTrailingNL = raw.hasSuffix("\n")
            var lines = (hasTrailingNL ? String(raw.dropLast()) : raw).components(separatedBy: "\n")
            lines.sort { $0.localizedStandardCompare($1) == .orderedAscending }
            let sorted = lines.joined(separator: "\n") + (hasTrailingNL ? "\n" : "")
            replaceUndoable(lineRange, with: sorted)
        case .renameEnvironment(let newName):
            let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let pair = LatexBracketMatcher.findEnvironmentPair(in: nsStr, at: sel.location) else {
                project.statusMessage = "Place cursor inside a \\begin{...} environment to rename"
                project.notifyChange()
                return
            }
            let ranges = [pair.endNameRange, pair.beginNameRange]
            let vals = [trimmed, trimmed]
            if tv.shouldChangeText(inRanges: ranges.map(NSValue.init(range:)), replacementStrings: vals) {
                tv.textStorage?.beginEditing()
                tv.replaceCharacters(in: pair.endNameRange, with: trimmed)
                tv.replaceCharacters(in: pair.beginNameRange, with: trimmed)
                tv.textStorage?.endEditing()
                tv.didChangeText()
                project.statusMessage = "Renamed environment '\\(pair.name)' → '\\(trimmed)'"
                project.notifyChange()
            }
        case .toggleFoldAtCursor:
            toggleFoldAtCursor()
        case .foldAll:
            foldAllRegions()
        case .unfoldAll:
            unfoldAllRegions()
        case .toggleBookmark:
            toggleBookmark()
        case .nextBookmark:
            jumpToBookmark(next: true)
        case .previousBookmark:
            jumpToBookmark(next: false)
        case .toggleNumberedBookmark(let slot):
            toggleNumberedBookmark(slot: slot)
        case .jumpToNumberedBookmark(let slot):
            jumpToNumberedBookmark(slot: slot)
        case .jumpNextPlaceholder:
            _ = selectNextPlaceholder(wrap: true)
        case .jumpPreviousPlaceholder:
            _ = selectPreviousPlaceholder(wrap: true)
        case .removePlaceholders:
            removeAllPlaceholders()
        case .triggerInlinePreview:
            showInlinePreviewAtCursor()
        case .replaceEntireDocument:
            let full = NSRange(location: 0, length: nsStr.length)
            replaceUndoable(full, with: req.text)
        case .wrapSelection(let prefix, let suffix):
            let inner = sel.length > 0 ? nsStr.substring(with: sel) : ""
            let wrapped = prefix + inner + suffix
            if tv.shouldChangeText(in: sel, replacementString: wrapped) {
                tv.replaceCharacters(in: sel, with: wrapped)
                tv.didChangeText()
                if sel.length == 0 {
                    tv.setSelectedRange(NSRange(location: sel.location + (prefix as NSString).length, length: 0))
                } else {
                    tv.setSelectedRange(NSRange(location: sel.location, length: (wrapped as NSString).length))
                }
            }
        case .replaceSelectionOrInsert:
            replaceUndoable(sel, with: req.text, selectFirstPlaceholder: true)
        case .insertAtCursor:
            let ins = NSRange(location: NSMaxRange(sel), length: 0)
            replaceUndoable(ins, with: req.text, selectFirstPlaceholder: true)
        }
        tv.window?.makeFirstResponder(tv)
    }

    private func replaceUndoable(_ range: NSRange, with text: String, selectFirstPlaceholder: Bool = false) {
        let tv = activeTextView
        guard tv.isEditable else { return }
        if tv.shouldChangeText(in: range, replacementString: text) {
            tv.replaceCharacters(in: range, with: text)
            tv.didChangeText()
            if selectFirstPlaceholder && text.contains("<#") {
                tv.setSelectedRange(NSRange(location: range.location, length: 0))
                if selectNextPlaceholder(wrap: false) { return }
            }
            tv.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
        }
    }

    private func updateCompletionPopup(force: Bool) {
        let tv = activeTextView
        guard tv.isEditable, let window = tv.window else { return }
        let sel = tv.selectedRange()
        guard sel.length == 0 else { completionPopup.dismiss(); return }
        let nsStr = tv.string as NSString
        guard let result = project.cwlEngine.complete(
            text: nsStr,
            cursorUTF16Offset: sel.location,
            structure: project.structure,
            limit: 25
        ), !result.items.isEmpty else {
            completionPopup.dismiss()
            return
        }
        if !force && result.replacementRange.length == 0 && result.items.first?.kind == .command {
            completionPopup.dismiss()
            return
        }
        dismissHoverPreview()
        let screenRect = tv.firstRect(forCharacterRange: NSRange(location: sel.location, length: 0), actualRange: nil)
        completionPopup.show(items: result.items, replacementRange: result.replacementRange, at: screenRect.origin, parentWindow: window)
    }

    private func insertCompletion(_ item: CompletionItem, range: NSRange) {
        let tv = activeTextView
        guard tv.isEditable else { return }
        let nsStr = tv.string as NSString
        guard range.location >= 0 && NSMaxRange(range) <= nsStr.length else { return }
        if tv.shouldChangeText(in: range, replacementString: item.insertText) {
            tv.replaceCharacters(in: range, with: item.insertText)
            tv.didChangeText()
            if item.insertText.contains("<#") {
                tv.setSelectedRange(NSRange(location: range.location, length: 0))
                if selectNextPlaceholder(wrap: false) { return }
            }
            let endPos = range.location + (item.insertText as NSString).length
            tv.setSelectedRange(NSRange(location: max(range.location, endPos - item.cursorBackOffset), length: 0))
        }
    }
}
