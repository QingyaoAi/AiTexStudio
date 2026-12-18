import AppKit
import UniformTypeIdentifiers
import AiTexStudioCore

// MARK: - Native Preferences Window (with Profiles & Restore Defaults)

@MainActor
final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private enum FontPanelTarget {
        case editor
        case sidebar
        case tabTitle
    }

    private static let chooseFontTitle = "Choose Font…"
    private static let chooseFontSentinel = "__choose_font__"

    let settings: AppSettings
    private let tabView = NSTabView()
    private let shortcutSearchField = NSSearchField()
    private let shortcutsTable = NSTableView()
    private var filteredShortcuts: [TeXstudioShortcutEntry] = TeXstudioShortcutCatalog.all
    private var activeFontPanelTarget: FontPanelTarget?
    private var isApplyingControlChange = false

    // Editor controls
    private let appearancePopup = NSPopUpButton()
    private let fontPopup = NSPopUpButton()
    private let fontSizeSlider = NSSlider(value: 13.5, minValue: 10, maxValue: 24, target: nil, action: nil)
    private let fontSizeLabel = NSTextField(labelWithString: "13.5 pt")
    private let lineSpacingSlider = NSSlider(value: 1.45, minValue: 1.0, maxValue: 2.0, target: nil, action: nil)
    private let lineSpacingLabel = NSTextField(labelWithString: "1.45×")
    private let sidebarFontPopup = NSPopUpButton()
    private let sidebarFontSlider = NSSlider(value: 13.5, minValue: 9, maxValue: 24, target: nil, action: nil)
    private let sidebarFontLabel = NSTextField(labelWithString: "13.5 pt")
    private let tabTitleFontPopup = NSPopUpButton()
    private let tabTitleFontSlider = NSSlider(value: 14.0, minValue: 9, maxValue: 24, target: nil, action: nil)
    private let tabTitleFontLabel = NSTextField(labelWithString: "14.0 pt")
    private let wordWrapCheck = NSButton(checkboxWithTitle: "Wrap long lines", target: nil, action: nil)
    private let wrapColField = NSTextField(string: "80")
    private let lineNumCheck = NSButton(checkboxWithTitle: "Show line numbers, bookmarks & fold chevrons", target: nil, action: nil)
    private let liveLintCheck = NSButton(checkboxWithTitle: "Live LaTeX linting (undefined \\ref/\\cite, unclosed envs)", target: nil, action: nil)
    private let spellCheck = NSButton(checkboxWithTitle: "Check spelling while typing (macOS spellchecker)", target: nil, action: nil)
    private let ltURLField = NSTextField()
    private let restoreSessionCheck = NSButton(checkboxWithTitle: "Restore open tabs & folder from last session", target: nil, action: nil)

    // LaTeX Build controls
    private let enginePopup = NSPopUpButton()
    private let chainPopup = NSPopUpButton()
    private let magicCommentsCheck = NSButton(checkboxWithTitle: "Respect %! TeX program magic comments", target: nil, action: nil)
    private let shellEscapeCheck = NSButton(checkboxWithTitle: "Enable -shell-escape (required for minted / external TikZ)", target: nil, action: nil)
    private let autoCompileCheck = NSButton(checkboxWithTitle: "Auto-compile on Save (⌘S)", target: nil, action: nil)
    private let extraFlagsField = NSTextField()
    private let customCmdField = NSTextField()
    private let texBinField = NSTextField()
    private let detectedTexLabel = NSTextField(wrappingLabelWithString: "")

    // AI controls
    private let aiProviderPopup = NSPopUpButton()
    private let aiURLField = NSTextField()
    private let aiModelField = NSTextField()
    private let aiKeyField = NSSecureTextField()
    private let aiKeyStatus = NSTextField(labelWithString: "")

    private let editorFontOptions = AppFontResolver.editorFontPresets
    private let uiFontOptions = AppFontResolver.uiFontPresets

    init(settings: AppSettings) {
        self.settings = settings
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 545),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "AiTexStudio Settings"
        window.center()
        super.init(window: window)
        window.delegate = self
        setupUI()
        loadValues()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleExternalSettingsChanged),
            name: .aiTexStudioSettingsDidChange,
            object: settings
        )
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func windowWillClose(_ notification: Notification) {
        if NSFontManager.shared.target === self {
            NSFontManager.shared.target = nil
            NSFontManager.shared.action = #selector(NSFontChanging.changeFont(_:))
        }
        activeFontPanelTarget = nil
    }

    private func setupUI() {
        tabView.translatesAutoresizingMaskIntoConstraints = false

        let editorItem = NSTabViewItem(identifier: "editor")
        editorItem.label = "Editor & Grammar"
        editorItem.view = buildEditorTab()
        tabView.addTabViewItem(editorItem)

        let buildItem = NSTabViewItem(identifier: "build")
        buildItem.label = "LaTeX Build"
        buildItem.view = buildLatexTab()
        tabView.addTabViewItem(buildItem)

        let aiItem = NSTabViewItem(identifier: "ai")
        aiItem.label = "AI Assistant"
        aiItem.view = buildAITab()
        tabView.addTabViewItem(aiItem)

        let shortcutsItem = NSTabViewItem(identifier: "shortcuts")
        shortcutsItem.label = "Shortcuts"
        shortcutsItem.view = buildShortcutsTab()
        tabView.addTabViewItem(shortcutsItem)

        let exportBtn = NSButton(title: "Export Profile…", target: self, action: #selector(exportProfileClicked))
        exportBtn.bezelStyle = .rounded; exportBtn.controlSize = .small
        let importBtn = NSButton(title: "Import Profile…", target: self, action: #selector(importProfileClicked))
        importBtn.bezelStyle = .rounded; importBtn.controlSize = .small
        let resetBtn = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaultsClicked))
        resetBtn.bezelStyle = .rounded; resetBtn.controlSize = .small

        let footer = NSStackView(views: [exportBtn, importBtn, NSView(), resetBtn])
        footer.orientation = .horizontal
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        guard let content = window?.contentView else { return }
        content.addSubview(tabView)
        content.addSubview(footer)
        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            tabView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            tabView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            tabView.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -10),

            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            footer.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    private func makeRow(_ label: String, control: NSView) -> NSStackView {
        let lbl = NSTextField(labelWithString: label)
        lbl.alignment = .right
        lbl.widthAnchor.constraint(equalToConstant: 135).isActive = true
        let row = NSStackView(views: [lbl, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func configureFontPopup(_ popup: NSPopUpButton, presets: [String], action: Selector) {
        popup.removeAllItems()
        popup.addItems(withTitles: presets)
        popup.menu?.addItem(.separator())
        let chooseItem = NSMenuItem(title: Self.chooseFontTitle, action: nil, keyEquivalent: "")
        chooseItem.representedObject = Self.chooseFontSentinel
        popup.menu?.addItem(chooseItem)
        popup.target = self
        popup.action = action
        popup.widthAnchor.constraint(equalToConstant: 160).isActive = true
    }

    private func selectFont(in popup: NSPopUpButton, named fontName: String, presets: [String]) {
        if let existing = popup.item(withTitle: fontName),
           (existing.representedObject as? String) != Self.chooseFontSentinel {
            popup.select(existing)
            return
        }
        // Rebuild cleanly: presets + optional custom font + separator + Choose Font…
        popup.removeAllItems()
        popup.addItems(withTitles: presets)
        let trimmed = fontName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !presets.contains(trimmed) {
            popup.addItem(withTitle: trimmed)
        }
        popup.menu?.addItem(.separator())
        let chooseItem = NSMenuItem(title: Self.chooseFontTitle, action: nil, keyEquivalent: "")
        chooseItem.representedObject = Self.chooseFontSentinel
        popup.menu?.addItem(chooseItem)
        popup.selectItem(withTitle: trimmed.isEmpty ? (presets.first ?? "") : trimmed)
    }

    private func makeFontRow(popup: NSPopUpButton, slider: NSSlider, sizeLabel: NSTextField) -> NSStackView {
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 145).isActive = true
        sizeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        sizeLabel.alignment = .right
        sizeLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let row = NSStackView(views: [popup, slider, sizeLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func buildEditorTab() -> NSView {
        appearancePopup.addItems(withTitles: AppearanceMode.allCases.map(\.rawValue))
        appearancePopup.target = self
        appearancePopup.action = #selector(appearanceChanged)

        configureFontPopup(fontPopup, presets: editorFontOptions, action: #selector(fontChanged))
        fontSizeSlider.target = self
        fontSizeSlider.action = #selector(fontSizeChanged)
        let editorFontRow = makeFontRow(popup: fontPopup, slider: fontSizeSlider, sizeLabel: fontSizeLabel)

        lineSpacingSlider.isContinuous = true
        lineSpacingSlider.target = self
        lineSpacingSlider.action = #selector(lineSpacingChanged)
        lineSpacingSlider.widthAnchor.constraint(equalToConstant: 313).isActive = true
        lineSpacingLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        lineSpacingLabel.alignment = .right
        lineSpacingLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let spacingRow = NSStackView(views: [lineSpacingSlider, lineSpacingLabel])
        spacingRow.orientation = .horizontal
        spacingRow.alignment = .centerY
        spacingRow.spacing = 8

        configureFontPopup(sidebarFontPopup, presets: uiFontOptions, action: #selector(sidebarFontNameChanged))
        sidebarFontSlider.target = self
        sidebarFontSlider.action = #selector(sidebarFontSizeChanged)
        let sidebarFontRow = makeFontRow(popup: sidebarFontPopup, slider: sidebarFontSlider, sizeLabel: sidebarFontLabel)

        configureFontPopup(tabTitleFontPopup, presets: uiFontOptions, action: #selector(tabTitleFontNameChanged))
        tabTitleFontSlider.target = self
        tabTitleFontSlider.action = #selector(tabTitleFontSizeChanged)
        let tabTitleFontRow = makeFontRow(popup: tabTitleFontPopup, slider: tabTitleFontSlider, sizeLabel: tabTitleFontLabel)

        wrapColField.widthAnchor.constraint(equalToConstant: 56).isActive = true
        wrapColField.target = self
        wrapColField.action = #selector(editorFieldsChanged)
        let wrapRow = NSStackView(views: [wordWrapCheck, NSTextField(labelWithString: "Hard-wrap col:"), wrapColField])
        wrapRow.orientation = .horizontal
        wrapRow.spacing = 8

        for chk in [wordWrapCheck, lineNumCheck, liveLintCheck, spellCheck, restoreSessionCheck] {
            chk.target = self
            chk.action = #selector(editorChecksChanged)
        }

        ltURLField.placeholderString = "http://localhost:8081/v2/check"
        ltURLField.widthAnchor.constraint(equalToConstant: 369).isActive = true
        ltURLField.target = self
        ltURLField.action = #selector(editorFieldsChanged)

        let stack = NSStackView(views: [
            makeRow("Appearance:", control: appearancePopup),
            makeRow("Editor Font:", control: editorFontRow),
            makeRow("Line Spacing:", control: spacingRow),
            makeRow("Left Panel Font:", control: sidebarFontRow),
            makeRow("Tab Title Font:", control: tabTitleFontRow),
            makeRow("Line Wrap:", control: wrapRow),
            makeRow("Gutter:", control: lineNumCheck),
            makeRow("Live Linting:", control: liveLintCheck),
            makeRow("Spellcheck:", control: spellCheck),
            makeRow("LanguageTool URL:", control: ltURLField),
            makeRow("Session:", control: restoreSessionCheck),
            NSView()
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        return stack
    }

    private func buildLatexTab() -> NSView {
        enginePopup.addItems(withTitles: LatexEngine.allCases.map(\.rawValue))
        enginePopup.target = self
        enginePopup.action = #selector(engineChanged)

        chainPopup.addItems(withTitles: BuildChain.allCases.map(\.rawValue))
        chainPopup.target = self
        chainPopup.action = #selector(chainChanged)

        for chk in [magicCommentsCheck, shellEscapeCheck, autoCompileCheck] {
            chk.target = self
            chk.action = #selector(buildChecksChanged)
        }

        extraFlagsField.placeholderString = "e.g. -halt-on-error --output-directory=out"
        extraFlagsField.target = self
        extraFlagsField.action = #selector(buildFieldsChanged)
        extraFlagsField.widthAnchor.constraint(equalToConstant: 335).isActive = true

        customCmdField.placeholderString = "e.g. pdflatex %f && bibtex %m && pdflatex %f"
        customCmdField.target = self
        customCmdField.action = #selector(buildFieldsChanged)
        customCmdField.widthAnchor.constraint(equalToConstant: 335).isActive = true

        texBinField.placeholderString = "/Library/TeX/texbin (auto-detected if empty)"
        texBinField.target = self
        texBinField.action = #selector(buildFieldsChanged)
        texBinField.widthAnchor.constraint(equalToConstant: 335).isActive = true

        detectedTexLabel.font = NSFont.systemFont(ofSize: 11.5)

        let stack = NSStackView(views: [
            makeRow("Compiler Engine:", control: enginePopup),
            makeRow("Build Chain:", control: chainPopup),
            makeRow("Magic Comments:", control: magicCommentsCheck),
            makeRow("Shell Escape:", control: shellEscapeCheck),
            makeRow("Auto-Compile:", control: autoCompileCheck),
            makeRow("Extra TeX Flags:", control: extraFlagsField),
            makeRow("Custom Command:", control: customCmdField),
            makeRow("Custom TeX Bin:", control: texBinField),
            makeRow("Toolchain Status:", control: detectedTexLabel),
            NSView()
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        return stack
    }

    private func buildAITab() -> NSView {
        aiProviderPopup.addItems(withTitles: AIProvider.allCases.map(\.rawValue))
        aiProviderPopup.target = self
        aiProviderPopup.action = #selector(aiProviderChanged)

        aiURLField.widthAnchor.constraint(equalToConstant: 330).isActive = true
        aiURLField.target = self; aiURLField.action = #selector(aiFieldsChanged)

        aiModelField.widthAnchor.constraint(equalToConstant: 330).isActive = true
        aiModelField.target = self; aiModelField.action = #selector(aiFieldsChanged)

        aiKeyField.placeholderString = "Stored securely in macOS Keychain"
        aiKeyField.widthAnchor.constraint(equalToConstant: 245).isActive = true

        let saveKeyBtn = NSButton(title: "Save Key", target: self, action: #selector(saveKeyClicked))
        saveKeyBtn.bezelStyle = .rounded

        let keyRow = NSStackView(views: [aiKeyField, saveKeyBtn])
        keyRow.orientation = .horizontal
        keyRow.spacing = 8

        aiKeyStatus.font = NSFont.systemFont(ofSize: 11)
        aiKeyStatus.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            makeRow("Provider:", control: aiProviderPopup),
            makeRow("Base URL:", control: aiURLField),
            makeRow("Model Name:", control: aiModelField),
            makeRow("API Key:", control: keyRow),
            makeRow("", control: aiKeyStatus),
            NSView()
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 14, bottom: 16, right: 14)
        return stack
    }

    private func syncFontControls() {
        selectFont(in: fontPopup, named: settings.editorFontName, presets: editorFontOptions)
        fontSizeSlider.doubleValue = settings.editorFontSize
        fontSizeLabel.stringValue = String(format: "%.1f pt", settings.editorFontSize)
        lineSpacingSlider.doubleValue = settings.editorLineSpacing
        lineSpacingLabel.stringValue = String(format: "%.2f×", settings.editorLineSpacing)
        selectFont(in: sidebarFontPopup, named: settings.sidebarFontName, presets: uiFontOptions)
        sidebarFontSlider.doubleValue = settings.sidebarFontSize
        sidebarFontLabel.stringValue = String(format: "%.1f pt", settings.sidebarFontSize)
        selectFont(in: tabTitleFontPopup, named: settings.tabTitleFontName, presets: uiFontOptions)
        tabTitleFontSlider.doubleValue = settings.tabTitleFontSize
        tabTitleFontLabel.stringValue = String(format: "%.1f pt", settings.tabTitleFontSize)
    }

    @objc private func handleExternalSettingsChanged() {
        guard !isApplyingControlChange else { return }
        syncFontControls()
    }

    func loadValues() {
        appearancePopup.selectItem(withTitle: settings.appearanceMode.rawValue)
        syncFontControls()
        wordWrapCheck.state = settings.wordWrap ? .on : .off
        wrapColField.stringValue = "\(settings.hardWrapColumn)"
        lineNumCheck.state = settings.showLineNumbers ? .on : .off
        liveLintCheck.state = settings.enableLiveLinter ? .on : .off
        spellCheck.state = settings.enableSpellCheck ? .on : .off
        ltURLField.stringValue = settings.languageToolURL
        restoreSessionCheck.state = settings.restoreLastSession ? .on : .off

        enginePopup.selectItem(withTitle: settings.texEngine.rawValue)
        chainPopup.selectItem(withTitle: settings.buildChain.rawValue)
        magicCommentsCheck.state = settings.respectMagicComments ? .on : .off
        shellEscapeCheck.state = settings.shellEscape ? .on : .off
        autoCompileCheck.state = settings.autoCompileOnSave ? .on : .off
        extraFlagsField.stringValue = settings.extraTexFlags
        customCmdField.stringValue = settings.customUserCommand
        texBinField.stringValue = settings.customTexBinPath
        refreshDetectedTex()

        aiProviderPopup.selectItem(withTitle: settings.aiProvider.rawValue)
        aiURLField.stringValue = settings.aiBaseURL
        aiModelField.stringValue = settings.aiModel
        aiKeyField.stringValue = settings.currentAPIKey()
        aiKeyStatus.stringValue = settings.aiProvider.requiresAPIKey
            ? (aiKeyField.stringValue.isEmpty ? "No key saved yet." : "Key loaded from macOS Keychain.")
            : "Ollama runs locally without an API key."
    }

    private func refreshDetectedTex() {
        if let dir = TeXToolchain.detectTexBinDirectory(customPath: settings.customTexBinPath) {
            detectedTexLabel.stringValue = "✓ Found TeX binaries in \(dir)"
            detectedTexLabel.textColor = .systemGreen
        } else {
            detectedTexLabel.stringValue = "⚠ pdflatex not found. Install MacTeX / BasicTeX."
            detectedTexLabel.textColor = .systemOrange
        }
    }

    @objc private func appearanceChanged() {
        if let title = appearancePopup.titleOfSelectedItem, let mode = AppearanceMode(rawValue: title) {
            settings.appearanceMode = mode
        }
    }

    private func openFontPanel(for target: FontPanelTarget) {
        activeFontPanelTarget = target
        let currentFont: NSFont
        switch target {
        case .editor:
            currentFont = AppFontResolver.editorFont(named: settings.editorFontName, size: CGFloat(settings.editorFontSize))
        case .sidebar:
            currentFont = AppFontResolver.font(named: settings.sidebarFontName, size: CGFloat(settings.sidebarFontSize))
        case .tabTitle:
            currentFont = AppFontResolver.font(named: settings.tabTitleFontName, size: CGFloat(settings.tabTitleFontSize))
        }
        NSFontManager.shared.target = self
        NSFontManager.shared.action = #selector(changeFont(_:))
        NSFontManager.shared.setSelectedFont(currentFont, isMultiple: false)
        NSFontManager.shared.orderFrontFontPanel(self)
    }

    @objc func changeFont(_ sender: NSFontManager?) {
        guard let sender, let target = activeFontPanelTarget else { return }
        let currentFont: NSFont
        switch target {
        case .editor:
            currentFont = AppFontResolver.editorFont(named: settings.editorFontName, size: CGFloat(settings.editorFontSize))
        case .sidebar:
            currentFont = AppFontResolver.font(named: settings.sidebarFontName, size: CGFloat(settings.sidebarFontSize))
        case .tabTitle:
            currentFont = AppFontResolver.font(named: settings.tabTitleFontName, size: CGFloat(settings.tabTitleFontSize))
        }
        let converted = sender.convert(currentFont)
        let newName = AppFontResolver.storedName(for: converted)
        let roundedSize = (Double(converted.pointSize) * 2).rounded() / 2

        isApplyingControlChange = true
        defer {
            isApplyingControlChange = false
            syncFontControls()
        }
        switch target {
        case .editor:
            settings.editorFontName = newName
            settings.editorFontSize = AppFontResolver.clampedEditorFontSize(roundedSize)
        case .sidebar:
            settings.sidebarFontName = newName
            settings.sidebarFontSize = AppFontResolver.clampedUIFontSize(roundedSize)
        case .tabTitle:
            settings.tabTitleFontName = newName
            settings.tabTitleFontSize = AppFontResolver.clampedUIFontSize(roundedSize)
        }
    }

    @objc private func fontChanged() {
        if (fontPopup.selectedItem?.representedObject as? String) == Self.chooseFontSentinel {
            selectFont(in: fontPopup, named: settings.editorFontName, presets: editorFontOptions)
            openFontPanel(for: .editor)
            return
        }
        if let title = fontPopup.titleOfSelectedItem {
            isApplyingControlChange = true
            settings.editorFontName = title
            isApplyingControlChange = false
        }
    }

    @objc private func fontSizeChanged() {
        let rounded = AppFontResolver.clampedEditorFontSize((fontSizeSlider.doubleValue * 2).rounded() / 2)
        fontSizeLabel.stringValue = String(format: "%.1f pt", rounded)
        isApplyingControlChange = true
        settings.editorFontSize = rounded
        isApplyingControlChange = false
    }

    @objc private func lineSpacingChanged() {
        let rounded = (lineSpacingSlider.doubleValue * 20).rounded() / 20
        lineSpacingLabel.stringValue = String(format: "%.2f×", rounded)
        isApplyingControlChange = true
        settings.editorLineSpacing = rounded
        isApplyingControlChange = false
    }

    @objc private func sidebarFontNameChanged() {
        if (sidebarFontPopup.selectedItem?.representedObject as? String) == Self.chooseFontSentinel {
            selectFont(in: sidebarFontPopup, named: settings.sidebarFontName, presets: uiFontOptions)
            openFontPanel(for: .sidebar)
            return
        }
        if let title = sidebarFontPopup.titleOfSelectedItem {
            isApplyingControlChange = true
            settings.sidebarFontName = title
            isApplyingControlChange = false
        }
    }

    @objc private func sidebarFontSizeChanged() {
        let rounded = AppFontResolver.clampedUIFontSize((sidebarFontSlider.doubleValue * 2).rounded() / 2)
        sidebarFontLabel.stringValue = String(format: "%.1f pt", rounded)
        isApplyingControlChange = true
        settings.sidebarFontSize = rounded
        isApplyingControlChange = false
    }

    @objc private func tabTitleFontNameChanged() {
        if (tabTitleFontPopup.selectedItem?.representedObject as? String) == Self.chooseFontSentinel {
            selectFont(in: tabTitleFontPopup, named: settings.tabTitleFontName, presets: uiFontOptions)
            openFontPanel(for: .tabTitle)
            return
        }
        if let title = tabTitleFontPopup.titleOfSelectedItem {
            isApplyingControlChange = true
            settings.tabTitleFontName = title
            isApplyingControlChange = false
        }
    }

    @objc private func tabTitleFontSizeChanged() {
        let rounded = AppFontResolver.clampedUIFontSize((tabTitleFontSlider.doubleValue * 2).rounded() / 2)
        tabTitleFontLabel.stringValue = String(format: "%.1f pt", rounded)
        isApplyingControlChange = true
        settings.tabTitleFontSize = rounded
        isApplyingControlChange = false
    }

    @objc private func editorChecksChanged() {
        settings.wordWrap = (wordWrapCheck.state == .on)
        settings.showLineNumbers = (lineNumCheck.state == .on)
        settings.enableLiveLinter = (liveLintCheck.state == .on)
        settings.enableSpellCheck = (spellCheck.state == .on)
        settings.restoreLastSession = (restoreSessionCheck.state == .on)
    }

    @objc private func editorFieldsChanged() {
        if let col = Int(wrapColField.stringValue), col >= 40 && col <= 200 {
            settings.hardWrapColumn = col
        }
        settings.languageToolURL = ltURLField.stringValue
    }

    @objc private func engineChanged() {
        if let title = enginePopup.titleOfSelectedItem, let eng = LatexEngine(rawValue: title) {
            settings.texEngine = eng
        }
    }

    @objc private func chainChanged() {
        if let title = chainPopup.titleOfSelectedItem, let ch = BuildChain(rawValue: title) {
            settings.buildChain = ch
        }
    }

    @objc private func buildChecksChanged() {
        settings.respectMagicComments = (magicCommentsCheck.state == .on)
        settings.shellEscape = (shellEscapeCheck.state == .on)
        settings.autoCompileOnSave = (autoCompileCheck.state == .on)
    }

    @objc private func buildFieldsChanged() {
        settings.extraTexFlags = extraFlagsField.stringValue
        settings.customUserCommand = customCmdField.stringValue
        settings.customTexBinPath = texBinField.stringValue
        refreshDetectedTex()
    }

    @objc private func aiProviderChanged() {
        if let title = aiProviderPopup.titleOfSelectedItem, let prov = AIProvider(rawValue: title) {
            settings.aiProvider = prov
            aiURLField.stringValue = settings.aiBaseURL
            aiModelField.stringValue = settings.aiModel
            aiKeyField.stringValue = settings.currentAPIKey()
            aiKeyStatus.stringValue = prov.requiresAPIKey
                ? (aiKeyField.stringValue.isEmpty ? "No key saved yet." : "Key loaded from macOS Keychain.")
                : "Ollama runs locally without an API key."
        }
    }

    @objc private func aiFieldsChanged() {
        settings.aiBaseURL = aiURLField.stringValue
        settings.aiModel = aiModelField.stringValue
    }

    @objc private func saveKeyClicked() {
        settings.aiBaseURL = aiURLField.stringValue
        settings.aiModel = aiModelField.stringValue
        settings.setAPIKey(aiKeyField.stringValue)
        aiKeyStatus.stringValue = "✓ Saved securely to macOS Keychain."
        aiKeyStatus.textColor = .systemGreen
    }

    func selectEditorTab() {
        tabView.selectTabViewItem(withIdentifier: "editor")
    }

    func selectShortcutsTab() {
        tabView.selectTabViewItem(withIdentifier: "shortcuts")
    }

    private func buildShortcutsTab() -> NSView {
        let root = NSView()

        shortcutSearchField.placeholderString = "Filter TeXstudio shortcuts (e.g. F5, comment, math, bookmark)…"
        shortcutSearchField.controlSize = .small
        shortcutSearchField.target = self
        shortcutSearchField.action = #selector(filterShortcutsChanged)
        shortcutSearchField.translatesAutoresizingMaskIntoConstraints = false

        let tip = NSTextField(wrappingLabelWithString: "Standard TeXstudio macOS shortcuts are active. On MacBooks using media keys, hold Fn+F5 (or enable standard function keys in macOS Keyboard Settings).")
        tip.font = NSFont.systemFont(ofSize: 10.5)
        tip.textColor = .secondaryLabelColor
        tip.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        shortcutsTable.usesAlternatingRowBackgroundColors = true
        shortcutsTable.rowHeight = 22
        shortcutsTable.dataSource = self
        shortcutsTable.delegate = self

        let catCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("cat"))
        catCol.title = "Category"
        catCol.width = 105
        let actCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("act"))
        actCol.title = "Action"
        actCol.width = 250
        let keyCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("key"))
        keyCol.title = "Shortcut"
        keyCol.width = 155
        shortcutsTable.addTableColumn(catCol)
        shortcutsTable.addTableColumn(actCol)
        shortcutsTable.addTableColumn(keyCol)
        scroll.documentView = shortcutsTable

        root.addSubview(shortcutSearchField)
        root.addSubview(tip)
        root.addSubview(scroll)
        NSLayoutConstraint.activate([
            shortcutSearchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            shortcutSearchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            shortcutSearchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            tip.topAnchor.constraint(equalTo: shortcutSearchField.bottomAnchor, constant: 6),
            tip.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            tip.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            scroll.topAnchor.constraint(equalTo: tip.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])
        return root
    }

    @objc private func filterShortcutsChanged() {
        let q = shortcutSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty {
            filteredShortcuts = TeXstudioShortcutCatalog.all
        } else {
            filteredShortcuts = TeXstudioShortcutCatalog.all.filter {
                $0.category.lowercased().contains(q) ||
                $0.action.lowercased().contains(q) ||
                $0.shortcut.lowercased().contains(q)
            }
        }
        shortcutsTable.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filteredShortcuts.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < filteredShortcuts.count, let colId = tableColumn?.identifier.rawValue else { return nil }
        let entry = filteredShortcuts[row]
        let cellId = NSUserInterfaceItemIdentifier("ShortcutCell_\(colId)")
        let tf = (tableView.makeView(withIdentifier: cellId, owner: nil) as? NSTextField) ?? {
            let f = NSTextField(labelWithString: "")
            f.identifier = cellId
            f.lineBreakMode = .byTruncatingTail
            if colId == "key" {
                f.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
                f.textColor = .controlAccentColor
            } else if colId == "cat" {
                f.font = NSFont.systemFont(ofSize: 11, weight: .medium)
                f.textColor = .secondaryLabelColor
            } else {
                f.font = NSFont.systemFont(ofSize: 11.5)
            }
            return f
        }()
        switch colId {
        case "cat": tf.stringValue = entry.category
        case "act": tf.stringValue = entry.action
        default: tf.stringValue = entry.shortcut
        }
        return tf
    }

    @objc private func exportProfileClicked() {
        guard let data = settings.exportProfileJSON() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AiTexStudio-Profile.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }

    @objc private func importProfileClicked() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            if settings.importProfileJSON(data) {
                loadValues()
            }
        }
    }

    @objc private func restoreDefaultsClicked() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Restore default settings?"
        alert.informativeText = "Resets editor, build, and PDF viewer preferences to factory defaults (API keys in Keychain are kept)."
        alert.addButton(withTitle: "Restore Defaults")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            settings.restoreDefaults()
            loadValues()
        }
    }
}

// MARK: - Native About AiTexStudio Window

@MainActor
final class AboutWindowController: NSWindowController {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "About AiTexStudio"
        window.center()
        super.init(window: window)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 20, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let splashURL = Bundle.main.url(forResource: "splash", withExtension: "png")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("images/splash.png")
        if let img = NSImage(contentsOf: splashURL) {
            let imgView = NSImageView(image: img)
            imgView.imageScaling = .scaleProportionallyUpOrDown
            imgView.wantsLayer = true
            imgView.layer?.cornerRadius = 10
            imgView.layer?.masksToBounds = true
            imgView.widthAnchor.constraint(equalToConstant: 440).isActive = true
            imgView.heightAnchor.constraint(equalToConstant: 264).isActive = true
            stack.addArrangedSubview(imgView)
        }

        let title = NSTextField(labelWithString: "AiTexStudio 1.0")
        title.font = NSFont.systemFont(ofSize: 18, weight: .bold)

        let sub = NSTextField(labelWithString: "Native macOS LaTeX & AI Academic Editor")
        sub.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        sub.textColor = .secondaryLabelColor

        let desc = NSTextField(wrappingLabelWithString: "Built natively in Swift + AppKit + Apple PDFKit + embedded C SyncTeX + JavaScriptCore.\nZero Qt / Zero Poppler · Inspired by TeXstudio (GPL).")
        desc.alignment = .center
        desc.font = NSFont.systemFont(ofSize: 11)
        desc.textColor = .secondaryLabelColor

        let linkBtn = NSButton(title: "github.com/QingyaoAi/AiTexStudio", target: self, action: #selector(openGitHub))
        linkBtn.isBordered = false
        linkBtn.contentTintColor = .linkColor
        linkBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        stack.addArrangedSubview(desc)
        stack.addArrangedSubview(linkBtn)

        guard let content = window?.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
    }

    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/QingyaoAi/AiTexStudio") {
            NSWorkspace.shared.open(url)
        }
    }
}
