import AppKit
import UniformTypeIdentifiers
import AiTexStudioCore

@MainActor
final class AiTexStudioAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let project = ProjectModel()
    private var mainWindowController: MainWindowController!
    private var settingsWindowController: SettingsWindowController?
    private var aboutWindowController: AboutWindowController?
    private var textAnalysisWindowController: TextAnalysisWindowController?
    private var macroManagerWindowController: MacroManagerWindowController?
    private var pdfSplitMergeWindowController: PDFSplitMergeWindowController?
    private var diffViewerWindowController: DiffViewerWindowController?
    private var overleafSignInController: OverleafSignInWindowController?

    private let recentFilesMenu = NSMenu(title: "Open Recent")
    private let userMacrosMenu = NSMenu(title: "Macros")
    private let encodingMenu = NSMenu(title: "Encoding")
    private let overleafMenu = NSMenu(title: "Overleaf")
    private let isSmokeTest = CommandLine.arguments.contains("--smoke-test")
    private var keyEventMonitor: Any?

    private static let macroFunctionKeys: [Int] = [
        NSF1FunctionKey, NSF2FunctionKey, NSF4FunctionKey, NSF5FunctionKey,
        NSF6FunctionKey, NSF7FunctionKey, NSF8FunctionKey, NSF9FunctionKey,
        NSF10FunctionKey, NSF11FunctionKey
    ]

    private func fnKey(_ scalar: Int) -> String {
        String(UnicodeScalar(scalar)!)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        if !Bundle.main.bundlePath.hasSuffix(".app") {
            let devIcon = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("images/appicon.png")
            if let img = NSImage(contentsOf: devIcon) {
                NSApp.applicationIconImage = img
            }
        }

        setupMainMenu()

        mainWindowController = MainWindowController(project: project)
        mainWindowController.onOpenFolder = { [weak self] in self?.openFolderPanel() }
        mainWindowController.onOpenSettings = { [weak self] in self?.showSettings() }
        mainWindowController.onRequestCloseTab = { [weak self] id in self?.confirmAndCloseTab(id) }
        mainWindowController.onRequestCloseOtherTabs = { [weak self] id in self?.confirmAndCloseOtherTabs(keeping: id) }
        mainWindowController.onRequestOverleafSignIn = { [weak self] in self?.showOverleafSignIn() }
        mainWindowController.onRequestOverleafGitClone = { [weak self] in self?.cloneOverleafGitToken() }
        mainWindowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        installTeXstudioShortcutMonitor()

        project.onExternalConflict = { [weak self] tab in
            self?.promptExternalConflict(for: tab)
        }
        project.onOverleafSessionExpired = { [weak self] in
            self?.showOverleafSignIn()
        }

        let cliPaths = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if !cliPaths.isEmpty {
            for path in cliPaths {
                let url = URL(fileURLWithPath: path).standardizedFileURL
                openURL(url)
            }
        } else if !isSmokeTest {
            _ = project.restoreSession()
        }

        if isSmokeTest {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { exit(1) }
                if !self.mainWindowController.verifySidebarResizable() {
                    exit(2)
                }
                if !self.mainWindowController.verifyPanelAndTabFontsAdjustable() {
                    exit(3)
                }
                if !self.mainWindowController.verifyTabContextMenuActions() {
                    exit(4)
                }
                NSApp.terminate(nil)
            }
        } else {
            project.startFileWatcher()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { openURL(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isSmokeTest { return .terminateNow }
        let dirty = project.dirtyTabs
        guard !dirty.isEmpty else { return .terminateNow }

        let names = dirty.prefix(4).map(\.title).joined(separator: ", ")
        let extra = dirty.count > 4 ? " and \(dirty.count - 4) more" : ""
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "You have \(dirty.count) unsaved document(s)"
        alert.informativeText = "Save changes to \(names)\(extra) before quitting?"
        alert.addButton(withTitle: "Save All")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard Changes")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            for tab in dirty {
                if tab.fileURL != nil {
                    _ = project.saveTab(tab)
                } else {
                    project.selectTab(tab.id)
                    guard saveFileAsReturningSuccess() else { return .terminateCancel }
                }
            }
            return .terminateNow
        case .alertThirdButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        project.stopFileWatcher()
        if !isSmokeTest { project.saveSession() }
    }

    private func promptExternalConflict(for tab: EditorTab) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "\"\(tab.title)\" was modified outside AiTexStudio"
        alert.informativeText = "You also have unsaved edits in this tab. Reload from disk or keep your current edits?"
        alert.addButton(withTitle: "Reload from Disk")
        alert.addButton(withTitle: "Keep My Edits")
        if alert.runModal() == .alertFirstButtonReturn {
            project.reloadTabFromDisk(tab, announce: true)
        } else {
            project.acknowledgeExternalConflict(tab)
        }
    }

    private func confirmAndCloseTab(_ id: UUID) {
        guard let tab = project.tabs.first(where: { $0.id == id }) else { return }
        guard tab.isDirty else { project.closeTab(id); return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Save changes to \"\(tab.title)\" before closing?"
        alert.informativeText = "Your unsaved changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if tab.fileURL != nil {
                if project.saveTab(tab) { project.closeTab(id) }
            } else {
                project.selectTab(tab.id)
                if saveFileAsReturningSuccess() { project.closeTab(id) }
            }
        case .alertThirdButtonReturn:
            project.closeTab(id)
        default:
            break
        }
    }

    private func confirmAndCloseOtherTabs(keeping keepID: UUID) {
        let others = project.tabs.filter { $0.id != keepID }
        guard !others.isEmpty else { return }
        let dirtyOthers = others.filter(\.isDirty)
        guard !dirtyOthers.isEmpty else {
            project.closeOtherTabs(keeping: keepID)
            return
        }

        let names = dirtyOthers.prefix(4).map(\.title).joined(separator: ", ")
        let extra = dirtyOthers.count > 4 ? " and \(dirtyOthers.count - 4) more" : ""
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Save changes to \(dirtyOthers.count) other document(s) before closing?"
        alert.informativeText = "Unsaved changes in \(names)\(extra) will be lost if you don't save them."
        alert.addButton(withTitle: "Save All & Close Others")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard & Close Others")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            for tab in dirtyOthers {
                if tab.fileURL != nil {
                    guard project.saveTab(tab) else { return }
                } else {
                    project.selectTab(tab.id)
                    guard saveFileAsReturningSuccess() else { return }
                }
            }
            project.closeOtherTabs(keeping: keepID)
        case .alertThirdButtonReturn:
            project.closeOtherTabs(keeping: keepID)
        default:
            break
        }
    }

    private func openURL(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            project.setProjectDirectory(url)
            let mainCandidate = url.appendingPathComponent("main.tex")
            if FileManager.default.fileExists(atPath: mainCandidate.path) {
                project.openFile(mainCandidate)
            }
        } else {
            project.openFile(url)
        }
    }

    // MARK: - NSMenuDelegate (Dynamic Recent Files, User Macros & Encoding Menus)

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentFilesMenu {
            menu.removeAllItems()
            if project.recentFiles.isEmpty {
                let empty = NSMenuItem(title: "No Recent Files", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
                return
            }
            for (idx, url) in project.recentFiles.enumerated() {
                let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecentFile(_:)), keyEquivalent: "")
                item.tag = idx
                item.toolTip = url.path
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "Clear Menu", action: #selector(clearRecentFiles), keyEquivalent: "")
            return
        }

        if menu === userMacrosMenu {
            menu.removeAllItems()
            for (idx, macro) in project.userMacros.enumerated() {
                let prefix = macro.kind == .javascript ? "[JS] " : ""
                let keyEq = idx < Self.macroFunctionKeys.count ? fnKey(Self.macroFunctionKeys[idx]) : ""
                let item = NSMenuItem(title: "\(prefix)\(macro.name)", action: #selector(runUserMacroItem(_:)), keyEquivalent: keyEq)
                if !keyEq.isEmpty { item.keyEquivalentModifierMask = [.shift] }
                item.tag = idx
                item.toolTip = macro.description
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "Edit Macros & JS Scripts…", action: #selector(openMacroManager), keyEquivalent: "")
            return
        }

        if menu === encodingMenu {
            menu.removeAllItems()
            let cur = project.activeTab?.encoding ?? .utf8
            for (idx, enc) in DocumentEncoding.allCases.enumerated() {
                let item = NSMenuItem(title: enc.rawValue, action: #selector(changeEncoding(_:)), keyEquivalent: "")
                item.tag = idx
                item.state = (enc == cur) ? .on : .off
                menu.addItem(item)
            }
            return
        }

        if menu === overleafMenu {
            menu.removeAllItems()
            if let sess = project.overleafSession {
                let acct = NSMenuItem(title: "Signed in: \(sess.email ?? sess.hostDisplayName)", action: nil, keyEquivalent: "")
                acct.isEnabled = false
                menu.addItem(acct)
                menu.addItem(withTitle: "Open Overleaf Projects Panel", action: #selector(openOverleafPanel), keyEquivalent: "")
                menu.addItem(withTitle: "Refresh Overleaf Projects", action: #selector(refreshOverleafProjects), keyEquivalent: "")
            } else {
                menu.addItem(withTitle: "Sign in to Overleaf…", action: #selector(showOverleafSignIn), keyEquivalent: "")
            }
            menu.addItem(.separator())

            let hasBinding = (project.activeOverleafBinding != nil)
            let pullItem = menu.addItem(withTitle: "Pull Latest from Overleaf", action: #selector(pullFromOverleaf), keyEquivalent: "")
            pullItem.isEnabled = hasBinding && project.isSignedInToOverleaf
            let pushFileItem = menu.addItem(withTitle: "Push Active File to Overleaf", action: #selector(pushActiveFileToOverleaf), keyEquivalent: "")
            pushFileItem.isEnabled = hasBinding && project.isSignedInToOverleaf
            let pushAllItem = menu.addItem(withTitle: "Push All Files to Overleaf", action: #selector(pushAllToOverleaf), keyEquivalent: "")
            pushAllItem.isEnabled = hasBinding && project.isSignedInToOverleaf
            let buildItem = menu.addItem(withTitle: "Build PDF on Overleaf Cloud", action: #selector(buildOnOverleaf), keyEquivalent: "")
            buildItem.isEnabled = hasBinding && project.isSignedInToOverleaf

            menu.addItem(.separator())
            let cloudModeItem = menu.addItem(withTitle: "Use Overleaf Cloud Compiler for F5", action: #selector(toggleOverleafCloudCompiler), keyEquivalent: "")
            cloudModeItem.isEnabled = hasBinding
            cloudModeItem.state = project.isUsingOverleafCloudBuild ? .on : .off

            let autoPushItem = menu.addItem(withTitle: "Auto-Sync File on Save (⌘S)", action: #selector(toggleOverleafAutoPush), keyEquivalent: "")
            autoPushItem.isEnabled = hasBinding
            autoPushItem.state = (project.activeOverleafBinding?.autoPushOnSave == true) ? .on : .off

            let openWebItem = menu.addItem(withTitle: "Open Current Project in Browser", action: #selector(openOverleafInBrowser), keyEquivalent: "")
            openWebItem.isEnabled = hasBinding

            menu.addItem(.separator())
            menu.addItem(withTitle: "Clone Project via Overleaf Git Token…", action: #selector(cloneOverleafGitToken), keyEquivalent: "")
            if project.isSignedInToOverleaf {
                menu.addItem(.separator())
                menu.addItem(withTitle: "Switch Account / Re-Sign In…", action: #selector(showOverleafSignIn), keyEquivalent: "")
                menu.addItem(withTitle: "Sign Out of Overleaf", action: #selector(signOutOverleaf), keyEquivalent: "")
            }
        }
    }

    // MARK: - Complete Native macOS Menu Bar

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "AiTexStudio")
        appMenu.addItem(withTitle: "About AiTexStudio", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide AiTexStudio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit AiTexStudio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // 2. File menu
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New File", action: #selector(newFile), keyEquivalent: "n")

        let tplMenuItem = NSMenuItem(title: "New from Template", action: nil, keyEquivalent: "")
        let tplSub = NSMenu(title: "New from Template")
        for (idx, tpl) in project.templates.prefix(15).enumerated() {
            let item = NSMenuItem(title: tpl.name, action: #selector(newFromTemplate(_:)), keyEquivalent: "")
            item.tag = idx
            tplSub.addItem(item)
        }
        tplMenuItem.submenu = tplSub
        fileMenu.addItem(tplMenuItem)
        fileMenu.addItem(withTitle: "Make Template from Document…", action: #selector(makeTemplate), keyEquivalent: "")

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Open File…", action: #selector(openFilePanel), keyEquivalent: "o")
        let openFolderItem = fileMenu.addItem(withTitle: "Open Folder…", action: #selector(openFolderPanel), keyEquivalent: "O")
        openFolderItem.keyEquivalentModifierMask = [.command, .shift]

        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recentFilesMenu.delegate = self
        recentItem.submenu = recentFilesMenu
        fileMenu.addItem(recentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Save", action: #selector(saveFile), keyEquivalent: "s")
        let saveAsItem = fileMenu.addItem(withTitle: "Save As…", action: #selector(saveFileAs), keyEquivalent: "S")
        saveAsItem.keyEquivalentModifierMask = [.command, .shift]
        let saveAllItem = fileMenu.addItem(withTitle: "Save All", action: #selector(saveAllFiles), keyEquivalent: "s")
        saveAllItem.keyEquivalentModifierMask = [.command, .option]
        fileMenu.addItem(withTitle: "Revert to Saved", action: #selector(revertToSaved), keyEquivalent: "")

        let encItem = NSMenuItem(title: "File Encoding", action: nil, keyEquivalent: "")
        encodingMenu.delegate = self
        encItem.submenu = encodingMenu
        fileMenu.addItem(encItem)

        let exportItem = NSMenuItem(title: "Export Document", action: nil, keyEquivalent: "")
        let exportSub = NSMenu(title: "Export Document")
        exportSub.addItem(withTitle: "Export Abridged Plaintext (.txt)…", action: #selector(exportPlaintext), keyEquivalent: "")
        exportSub.addItem(withTitle: "Export HTML5 + MathJax (.html)…", action: #selector(exportHTML), keyEquivalent: "")
        exportSub.addItem(withTitle: "Export Word (.docx via pandoc)…", action: #selector(exportDocx), keyEquivalent: "")
        exportItem.submenu = exportSub
        fileMenu.addItem(exportItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(closeCurrentTab), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Close All Tabs", action: #selector(closeAllTabs), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Print PDF…", action: #selector(printPDF), keyEquivalent: "p")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // 3. Edit menu
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pasteTex = editMenu.addItem(withTitle: "Paste as LaTeX (Escaped)", action: #selector(pasteAsLatex), keyEquivalent: "v")
        pasteTex.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(withTitle: "Convert Selection to LaTeX", action: #selector(convertSelectionToLatex), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(withTitle: "Expand Selection to Word", action: #selector(expandSelectionToWord), keyEquivalent: "d")
        editMenu.addItem(.separator())

        let findItem = NSMenuItem(title: "Find…", action: #selector(showFindBar), keyEquivalent: "f")
        editMenu.addItem(findItem)
        let replaceItem = NSMenuItem(title: "Find and Replace…", action: #selector(showReplaceBar), keyEquivalent: "r")
        editMenu.addItem(replaceItem)
        let findNextItem = NSMenuItem(title: "Find Next", action: #selector(findNextMatch), keyEquivalent: "g")
        editMenu.addItem(findNextItem)
        let findPrevItem = NSMenuItem(title: "Find Previous", action: #selector(findPrevMatch), keyEquivalent: "g")
        findPrevItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(findPrevItem)
        let findProjectItem = editMenu.addItem(withTitle: "Find in Files…", action: #selector(findInFiles), keyEquivalent: "f")
        findProjectItem.keyEquivalentModifierMask = [.command, .shift]

        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Go to Line…", action: #selector(goToLine), keyEquivalent: "l")
        let jumpDefItem = editMenu.addItem(withTitle: "Jump to Definition", action: #selector(jumpToDefinition), keyEquivalent: "f")
        jumpDefItem.keyEquivalentModifierMask = [.command, .option]
        editMenu.addItem(withTitle: "Jump to Next Placeholder (Tab / ⌃Tab)", action: #selector(jumpNextPlaceholder), keyEquivalent: "")
        editMenu.addItem(withTitle: "Jump to Previous Placeholder (⌃⇧Tab)", action: #selector(jumpPrevPlaceholder), keyEquivalent: "")
        let remPhItem = editMenu.addItem(withTitle: "Remove All Placeholders", action: #selector(removePlaceholders), keyEquivalent: "k")
        remPhItem.keyEquivalentModifierMask = [.command, .shift]
        let navBackItem = editMenu.addItem(withTitle: "Navigate Back", action: #selector(navigateBack), keyEquivalent: "[")
        navBackItem.keyEquivalentModifierMask = [.command, .control]
        let navFwdItem = editMenu.addItem(withTitle: "Navigate Forward", action: #selector(navigateForward), keyEquivalent: "]")
        navFwdItem.keyEquivalentModifierMask = [.command, .control]

        let bmItem = NSMenuItem(title: "Bookmarks", action: nil, keyEquivalent: "")
        let bmSub = NSMenu(title: "Bookmarks")
        let togBm = bmSub.addItem(withTitle: "Toggle Bookmark", action: #selector(toggleBookmark), keyEquivalent: "b")
        togBm.keyEquivalentModifierMask = [.command, .shift]
        bmSub.addItem(withTitle: "Next Bookmark", action: #selector(nextBookmark), keyEquivalent: "")
        bmSub.addItem(withTitle: "Previous Bookmark", action: #selector(previousBookmark), keyEquivalent: "")
        bmSub.addItem(.separator())
        let setBmInfo = NSMenuItem(title: "Numbered Bookmarks: ⇧⌘1–9 Set, ⌘1–9 Jump", action: nil, keyEquivalent: "")
        setBmInfo.isEnabled = false
        bmSub.addItem(setBmInfo)
        bmItem.submenu = bmSub
        editMenu.addItem(bmItem)

        let lineOpsItem = NSMenuItem(title: "Line & Text Operations", action: nil, keyEquivalent: "")
        let lineSub = NSMenu(title: "Line & Text Operations")
        lineSub.addItem(withTitle: "Move Line Up (⌥↑)", action: #selector(moveLineUp), keyEquivalent: "")
        lineSub.addItem(withTitle: "Move Line Down (⌥↓)", action: #selector(moveLineDown), keyEquivalent: "")
        let dupLineItem = lineSub.addItem(withTitle: "Duplicate Line", action: #selector(duplicateLine), keyEquivalent: "d")
        dupLineItem.keyEquivalentModifierMask = [.command, .option]
        lineSub.addItem(withTitle: "Delete Line", action: #selector(deleteLine), keyEquivalent: "k")
        lineSub.addItem(.separator())
        lineSub.addItem(withTitle: "Hard Line Break / Wrap Paragraph", action: #selector(hardWrapParagraph), keyEquivalent: "")
        lineSub.addItem(withTitle: "Sort Selected Lines", action: #selector(sortSelectedLines), keyEquivalent: "")
        lineSub.addItem(withTitle: "Transform to UPPERCASE", action: #selector(toUppercase), keyEquivalent: "")
        lineSub.addItem(withTitle: "Transform to lowercase", action: #selector(toLowercase), keyEquivalent: "")
        lineSub.addItem(withTitle: "Transform to Smart Title Case", action: #selector(toSmartTitleCase), keyEquivalent: "")
        lineOpsItem.submenu = lineSub
        editMenu.addItem(lineOpsItem)

        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // 4. LaTeX menu (authentic TeXstudio F5/F6/F7/F8/F9 & formatting shortcuts)
        let latexItem = NSMenuItem()
        let latexMenu = NSMenu(title: "LaTeX")
        let buildViewItem = latexMenu.addItem(withTitle: "Build & View", action: #selector(compileAndSync), keyEquivalent: fnKey(NSF5FunctionKey))
        buildViewItem.keyEquivalentModifierMask = []
        let compileItem = latexMenu.addItem(withTitle: "Compile", action: #selector(compileProject), keyEquivalent: fnKey(NSF6FunctionKey))
        compileItem.keyEquivalentModifierMask = []
        let viewSyncItem = latexMenu.addItem(withTitle: "View PDF / Forward Sync", action: #selector(viewPDFOrSync), keyEquivalent: fnKey(NSF7FunctionKey))
        viewSyncItem.keyEquivalentModifierMask = []
        let bibItem = latexMenu.addItem(withTitle: "Bibliography (BibTeX / Biber)", action: #selector(runBibliography), keyEquivalent: fnKey(NSF8FunctionKey))
        bibItem.keyEquivalentModifierMask = []
        let glossItem = latexMenu.addItem(withTitle: "Glossary (makeglossaries)", action: #selector(runGlossary), keyEquivalent: fnKey(NSF9FunctionKey))
        glossItem.keyEquivalentModifierMask = []
        latexMenu.addItem(withTitle: "Stop Compilation", action: #selector(stopCompile), keyEquivalent: ".")

        let toolsItem = NSMenuItem(title: "Run TeX Tool", action: nil, keyEquivalent: "")
        let toolsSub = NSMenu(title: "Run TeX Tool")
        for (idx, tool) in AuxiliaryTool.allCases.enumerated() {
            let ti = NSMenuItem(title: "Run \(tool.rawValue)", action: #selector(runAuxiliaryTool(_:)), keyEquivalent: "")
            ti.tag = idx
            toolsSub.addItem(ti)
        }
        toolsSub.addItem(.separator())
        let userCmdItem = toolsSub.addItem(withTitle: "Run Custom User Command", action: #selector(runCustomUserCommand), keyEquivalent: fnKey(NSF1FunctionKey))
        userCmdItem.keyEquivalentModifierMask = [.option, .shift]
        toolsItem.submenu = toolsSub
        latexMenu.addItem(toolsItem)

        latexMenu.addItem(.separator())
        let previewItem = latexMenu.addItem(withTitle: "Inline Preview (Math / TikZ / Image)", action: #selector(triggerInlinePreview), keyEquivalent: "p")
        previewItem.keyEquivalentModifierMask = [.command, .option]
        latexMenu.addItem(withTitle: "Jump to Next Error", action: #selector(jumpNextError), keyEquivalent: "'")
        let prevErrItem = latexMenu.addItem(withTitle: "Jump to Previous Error", action: #selector(jumpPrevError), keyEquivalent: "'")
        prevErrItem.keyEquivalentModifierMask = [.command, .shift]
        latexMenu.addItem(.separator())
        latexMenu.addItem(withTitle: "Toggle Comment", action: #selector(toggleComment), keyEquivalent: "t")
        latexMenu.addItem(withTitle: "Uncomment Selection", action: #selector(uncommentSelection), keyEquivalent: "u")
        latexMenu.addItem(withTitle: "Insert \\begin{env}…\\end{env}", action: #selector(insertGenericEnvironment), keyEquivalent: "e")
        let itemCmd = latexMenu.addItem(withTitle: "Insert \\item", action: #selector(insertItemCommand), keyEquivalent: "i")
        itemCmd.keyEquivalentModifierMask = [.command, .shift]
        latexMenu.addItem(withTitle: "Insert Newline (\\\\) (⌘↩)", action: #selector(insertLatexNewline), keyEquivalent: "")
        latexMenu.addItem(withTitle: "Close Open Environment / Delimiter (⌥↩)", action: #selector(closeOpenEnvironment), keyEquivalent: "")
        let renameEnvItem = latexMenu.addItem(withTitle: "Rename Environment…", action: #selector(renameEnvironment), keyEquivalent: "r")
        renameEnvItem.keyEquivalentModifierMask = [.command, .option]

        // Sectioning submenu
        let secItem = NSMenuItem(title: "Sectioning", action: nil, keyEquivalent: "")
        let secSub = NSMenu(title: "Sectioning")
        for cmd in ["part", "chapter", "section", "subsection", "subsubsection", "paragraph"] {
            let mi = NSMenuItem(title: "\\\(cmd){…}", action: #selector(wrapWithSnippet(_:)), keyEquivalent: "")
            mi.representedObject = ("\\\(cmd){", "}")
            secSub.addItem(mi)
        }
        secItem.submenu = secSub
        latexMenu.addItem(secItem)

        // Environments submenu
        let envItem = NSMenuItem(title: "Environments", action: nil, keyEquivalent: "")
        let envSub = NSMenu(title: "Environments")
        for env in ["itemize", "enumerate", "description", "abstract", "theorem", "lemma", "proof", "quote", "center", "verbatim", "lstlisting", "minipage"] {
            let mi = NSMenuItem(title: "\\begin{\(env)}", action: #selector(insertEnvironmentMenu(_:)), keyEquivalent: "")
            mi.representedObject = env
            envSub.addItem(mi)
        }
        envItem.submenu = envSub
        latexMenu.addItem(envItem)

        // Font Styles submenu (authentic TeXstudio shortcuts)
        let fontItem = NSMenuItem(title: "Font Styles", action: nil, keyEquivalent: "")
        let fontSub = NSMenu(title: "Font Styles")
        let fontDefs: [(String, String, String, NSEvent.ModifierFlags)] = [
            ("Bold (\\textbf)", "\\textbf{", "b", [.command]),
            ("Italic (\\textit)", "\\textit{", "i", [.command]),
            ("Emphasize (\\emph)", "\\emph{", "e", [.command, .shift]),
            ("Monospace (\\texttt)", "\\texttt{", "t", [.command, .shift]),
            ("Small Caps (\\textsc)", "\\textsc{", "c", [.command, .shift]),
            ("Sans Serif (\\textsf)", "\\textsf{", "a", [.command, .shift]),
            ("Underline (\\underline)", "\\underline{", "", []),
            ("Citation (\\cite)", "\\cite{", "", []),
            ("Reference (\\ref)", "\\ref{", "", [])
        ]
        for (title, cmd, key, mask) in fontDefs {
            let mi = NSMenuItem(title: title, action: #selector(wrapWithSnippet(_:)), keyEquivalent: key)
            if !key.isEmpty { mi.keyEquivalentModifierMask = mask }
            mi.representedObject = (cmd, "}")
            fontSub.addItem(mi)
        }
        fontItem.submenu = fontSub
        latexMenu.addItem(fontItem)

        // Table submenu
        let tableItem = NSMenuItem(title: "Table Manipulation", action: nil, keyEquivalent: "")
        let tableSub = NSMenu(title: "Table Manipulation")
        tableSub.addItem(withTitle: "Align Columns (&)", action: #selector(alignTableColumns), keyEquivalent: "")
        tableSub.addItem(withTitle: "Add Row Below", action: #selector(addTableRow), keyEquivalent: "")
        tableSub.addItem(withTitle: "Add Column", action: #selector(addTableColumn), keyEquivalent: "")
        tableSub.addItem(withTitle: "Remove Last Column", action: #selector(removeTableColumn), keyEquivalent: "")
        tableSub.addItem(.separator())
        tableSub.addItem(withTitle: "Paste CSV / TSV as Booktabs Table", action: #selector(pasteCSVAsTable), keyEquivalent: "")
        tableItem.submenu = tableSub
        latexMenu.addItem(tableItem)

        // Code Folding submenu
        let foldItem = NSMenuItem(title: "Code Folding", action: nil, keyEquivalent: "")
        let foldSub = NSMenu(title: "Code Folding")
        let toggleFoldItem = foldSub.addItem(withTitle: "Toggle Fold at Cursor", action: #selector(toggleFoldAtCursor), keyEquivalent: "[")
        toggleFoldItem.keyEquivalentModifierMask = [.command, .option]
        foldSub.addItem(withTitle: "Fold All Sections & Environments", action: #selector(foldAll), keyEquivalent: "")
        foldSub.addItem(withTitle: "Unfold All", action: #selector(unfoldAll), keyEquivalent: "")
        foldItem.submenu = foldSub
        latexMenu.addItem(foldItem)

        // Magic Comments submenu
        let magicItem = NSMenuItem(title: "Insert Magic Comment", action: nil, keyEquivalent: "")
        let magicSub = NSMenu(title: "Insert Magic Comment")
        for preset in ["%! TeX program = pdflatex", "%! TeX program = xelatex", "%! TeX program = lualatex", "%! TeX root = main.tex", "%! TeX encoding = UTF-8", "%! TeX spellcheck = en_US"] {
            let mi = NSMenuItem(title: preset, action: #selector(insertMagicComment(_:)), keyEquivalent: "")
            mi.representedObject = preset
            magicSub.addItem(mi)
        }
        magicItem.submenu = magicSub
        latexMenu.addItem(magicItem)

        latexMenu.addItem(.separator())
        latexMenu.addItem(withTitle: "Clean Auxiliary Files", action: #selector(cleanAux), keyEquivalent: "")
        latexItem.submenu = latexMenu
        mainMenu.addItem(latexItem)

        // 4b. Overleaf Cloud menu (dynamic)
        let overleafTopItem = NSMenuItem()
        overleafMenu.delegate = self
        overleafTopItem.submenu = overleafMenu
        mainMenu.addItem(overleafTopItem)

        // 5. Math menu (authentic TeXstudio math shortcuts)
        let mathItem = NSMenuItem()
        let mathMenu = NSMenu(title: "Math")
        let mathDefs: [(String, (String, String), String, NSEvent.ModifierFlags)] = [
            ("Inline Math ($…$)", ("$", "$"), "m", [.command, .shift]),
            ("Display Math (\\[…\\])", ("\\[ ", " \\]"), "m", [.option, .shift]),
            ("Fraction (\\frac{}{})", ("\\frac{", "}{<#den#>}"), "f", [.option, .shift]),
            ("Display Fraction (\\dfrac{}{})", ("\\dfrac{", "}{<#den#>}"), "", []),
            ("Square Root (\\sqrt{})", ("\\sqrt{", "}"), "q", [.option, .shift]),
            ("Subscript (_{})", ("_{", "}"), "d", [.command, .shift]),
            ("Superscript (^{})", ("^{", "}"), "u", [.command, .shift]),
            ("Autosize \\left", ("\\left ", ""), "l", [.command, .shift]),
            ("Autosize \\right", ("\\right ", ""), "r", [.command, .shift]),
            ("Bold Math (\\mathbf{})", ("\\mathbf{", "}"), "", []),
            ("Calligraphic (\\mathcal{})", ("\\mathcal{", "}"), "", []),
            ("Blackboard Bold (\\mathbb{})", ("\\mathbb{", "}"), "", []),
            ("Left-Right Parens", ("\\left( ", " \\right)"), "", []),
            ("Left-Right Brackets", ("\\left[ ", " \\right]"), "", []),
            ("Left-Right Braces", ("\\left\\{ ", " \\right\\}"), "", []),
            ("Hat Accent (\\hat{})", ("\\hat{", "}"), "", []),
            ("Tilde Accent (\\tilde{})", ("\\tilde{", "}"), "", []),
            ("Bar Accent (\\bar{})", ("\\bar{", "}"), "", []),
            ("Vector (\\vec{})", ("\\vec{", "}"), "", [])
        ]
        for (title, pair, key, mask) in mathDefs {
            let mi = NSMenuItem(title: title, action: #selector(wrapWithSnippet(_:)), keyEquivalent: key)
            if !key.isEmpty { mi.keyEquivalentModifierMask = mask }
            mi.representedObject = pair
            mathMenu.addItem(mi)
        }
        mathMenu.addItem(.separator())
        let eqItem = mathMenu.addItem(withTitle: "Insert Equation Environment", action: #selector(insertEquation), keyEquivalent: "n")
        eqItem.keyEquivalentModifierMask = [.command, .shift]
        mathMenu.addItem(withTitle: "Insert Align Environment", action: #selector(insertAlign), keyEquivalent: "")
        mathMenu.addItem(withTitle: "Open Math Symbols Palette", action: #selector(openMathSymbols), keyEquivalent: "")
        mathItem.submenu = mathMenu
        mainMenu.addItem(mathItem)

        // 6. Wizards menu
        let wizItem = NSMenuItem()
        let wizMenu = NSMenu(title: "Wizards")
        wizMenu.addItem(withTitle: "Quick Start Document…", action: #selector(wizardQuickStart), keyEquivalent: "")
        wizMenu.addItem(withTitle: "Quick Beamer Presentation…", action: #selector(wizardQuickBeamer), keyEquivalent: "")
        wizMenu.addItem(.separator())
        wizMenu.addItem(withTitle: "Quick Tabular…", action: #selector(wizardQuickTabular), keyEquivalent: "")
        wizMenu.addItem(withTitle: "Quick Array / Matrix…", action: #selector(wizardQuickMatrix), keyEquivalent: "")
        let insertGraphicItem = wizMenu.addItem(withTitle: "Insert Graphic…", action: #selector(insertGraphicDialog), keyEquivalent: "g")
        insertGraphicItem.keyEquivalentModifierMask = [.command, .option]
        wizMenu.addItem(.separator())
        wizMenu.addItem(withTitle: "Insert BibTeX / BibLaTeX Entry…", action: #selector(wizardBibTeXEntry), keyEquivalent: "")
        wizItem.submenu = wizMenu
        mainMenu.addItem(wizItem)

        // 7. Macros menu (dynamic)
        let macroItem = NSMenuItem()
        userMacrosMenu.delegate = self
        macroItem.submenu = userMacrosMenu
        mainMenu.addItem(macroItem)

        // 8. Tools menu
        let toolsTopItem = NSMenuItem()
        let toolsTopMenu = NSMenu(title: "Tools")
        let spellItem = toolsTopMenu.addItem(withTitle: "LaTeX-Aware Spellcheck", action: #selector(runLatexSpellCheck), keyEquivalent: fnKey(NSF7FunctionKey))
        spellItem.keyEquivalentModifierMask = [.command, .shift]
        toolsTopMenu.addItem(withTitle: "Check Grammar (LanguageTool)", action: #selector(runLanguageTool), keyEquivalent: "")
        toolsTopMenu.addItem(withTitle: "Analyse Text & Word Repetitions…", action: #selector(showTextAnalysis), keyEquivalent: "")
        toolsTopMenu.addItem(.separator())
        toolsTopMenu.addItem(withTitle: "Compare Two Files (Diff)…", action: #selector(compareTwoFiles), keyEquivalent: "")
        toolsTopMenu.addItem(withTitle: "Generate latexdiff Tracked Changes…", action: #selector(runLatexDiffDialog), keyEquivalent: "")
        toolsTopMenu.addItem(withTitle: "PDF Split & Merge…", action: #selector(openPDFSplitMerge), keyEquivalent: "")
        toolsTopMenu.addItem(.separator())
        toolsTopMenu.addItem(withTitle: "Git Version Control Panel", action: #selector(openGitPanel), keyEquivalent: "")
        toolsTopMenu.addItem(withTitle: "Embedded Terminal", action: #selector(openTerminal), keyEquivalent: "")
        toolsTopItem.submenu = toolsTopMenu
        mainMenu.addItem(toolsTopItem)

        // 9. AI Assistant menu
        let aiItem = NSMenuItem()
        let aiMenu = NSMenu(title: "AI Assistant")
        let toggleAIItem = aiMenu.addItem(withTitle: "Toggle AI Panel", action: #selector(toggleAI), keyEquivalent: "a")
        toggleAIItem.keyEquivalentModifierMask = [.command, .option]
        aiMenu.addItem(.separator())
        let polishItem = aiMenu.addItem(withTitle: "Polish Selection", action: #selector(aiPolish), keyEquivalent: "p")
        polishItem.keyEquivalentModifierMask = [.command, .shift]
        let fixItem = aiMenu.addItem(withTitle: "Fix Compile Error", action: #selector(aiFixError), keyEquivalent: "e")
        fixItem.keyEquivalentModifierMask = [.command, .option]
        aiMenu.addItem(withTitle: "Check Math & Notation", action: #selector(aiCheckMath), keyEquivalent: "")
        aiMenu.addItem(withTitle: "Generate Booktabs Table", action: #selector(aiMakeTable), keyEquivalent: "")
        aiItem.submenu = aiMenu
        mainMenu.addItem(aiItem)

        // 10. View menu
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Sidebar", action: #selector(toggleSidebar), keyEquivalent: "\\")
        viewMenu.addItem(withTitle: "Toggle Split Editor View", action: #selector(toggleSplitEditor), keyEquivalent: "")
        let pdfItem = viewMenu.addItem(withTitle: "Toggle PDF Preview", action: #selector(togglePDF), keyEquivalent: "v")
        pdfItem.keyEquivalentModifierMask = [.command, .option]
        let diagItem = viewMenu.addItem(withTitle: "Toggle Diagnostics & Terminal", action: #selector(toggleDiagnostics), keyEquivalent: "l")
        diagItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(.separator())
        let focusEdItem = viewMenu.addItem(withTitle: "Focus Editor", action: #selector(focusEditor), keyEquivalent: fnKey(NSLeftArrowFunctionKey))
        focusEdItem.keyEquivalentModifierMask = [.command, .option]
        let focusPdfItem = viewMenu.addItem(withTitle: "Focus PDF Viewer", action: #selector(focusViewer), keyEquivalent: fnKey(NSRightArrowFunctionKey))
        focusPdfItem.keyEquivalentModifierMask = [.command, .option]
        let prevTabItem = viewMenu.addItem(withTitle: "Previous Tab", action: #selector(selectPreviousTab), keyEquivalent: "[")
        prevTabItem.keyEquivalentModifierMask = [.command, .shift]
        let nextTabItem = viewMenu.addItem(withTitle: "Next Tab", action: #selector(selectNextTab), keyEquivalent: "]")
        nextTabItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Toggle PDF Table of Contents", action: #selector(togglePDFTOC), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Search in PDF…", action: #selector(searchInPDF), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Toggle Dark PDF Mode", action: #selector(toggleDarkPDF), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Toggle Grayscale PDF Mode", action: #selector(toggleGrayscalePDF), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Toggle PDF Magnifier Loupe (⌥+Drag)", action: #selector(togglePDFMagnifier), keyEquivalent: "")
        let presItem = viewMenu.addItem(withTitle: "PDF Presentation Mode", action: #selector(startPDFPresentation), keyEquivalent: "p")
        presItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(withTitle: "Detach / Dock PDF Window", action: #selector(toggleDetachPDF), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Toggle Scrolling Follows Cursor", action: #selector(toggleScrollFollowsCursor), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Toggle Cursor Follows Scrolling", action: #selector(toggleCursorFollowsScroll), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Increase Editor Font Size", action: #selector(increaseFont), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Decrease Editor Font Size", action: #selector(decreaseFont), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Reset Editor Font Size", action: #selector(resetFont), keyEquivalent: "0")

        let panelFontItem = NSMenuItem(title: "Left Panel & Tab Title Font", action: nil, keyEquivalent: "")
        let panelFontSub = NSMenu(title: "Left Panel & Tab Title Font")
        let incSb = panelFontSub.addItem(withTitle: "Increase Left Panel Font Size", action: #selector(increaseSidebarFont), keyEquivalent: "+")
        incSb.keyEquivalentModifierMask = [.command, .option]
        let decSb = panelFontSub.addItem(withTitle: "Decrease Left Panel Font Size", action: #selector(decreaseSidebarFont), keyEquivalent: "-")
        decSb.keyEquivalentModifierMask = [.command, .option]
        let rstSb = panelFontSub.addItem(withTitle: "Reset Left Panel Font Size", action: #selector(resetSidebarFont), keyEquivalent: "0")
        rstSb.keyEquivalentModifierMask = [.command, .option]
        panelFontSub.addItem(.separator())
        let incTab = panelFontSub.addItem(withTitle: "Increase Tab Title Font Size", action: #selector(increaseTabTitleFont), keyEquivalent: "+")
        incTab.keyEquivalentModifierMask = [.command, .control]
        let decTab = panelFontSub.addItem(withTitle: "Decrease Tab Title Font Size", action: #selector(decreaseTabTitleFont), keyEquivalent: "-")
        decTab.keyEquivalentModifierMask = [.command, .control]
        let rstTab = panelFontSub.addItem(withTitle: "Reset Tab Title Font Size", action: #selector(resetTabTitleFont), keyEquivalent: "0")
        rstTab.keyEquivalentModifierMask = [.command, .control]
        panelFontSub.addItem(.separator())
        panelFontSub.addItem(withTitle: "Customize Fonts…", action: #selector(showFontSettings), keyEquivalent: "")
        panelFontItem.submenu = panelFontSub
        viewMenu.addItem(panelFontItem)

        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // 11. Window menu
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        // 12. Help menu
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let shortcutsItem = helpMenu.addItem(withTitle: "TeXstudio Keyboard Shortcuts…", action: #selector(showKeyboardShortcuts), keyEquivalent: "/")
        shortcutsItem.keyEquivalentModifierMask = [.command, .option]
        helpMenu.addItem(.separator())
        helpMenu.addItem(withTitle: "Package Documentation (texdoc)…", action: #selector(openTexdoc), keyEquivalent: "")
        helpMenu.addItem(withTitle: "Check LaTeX Installation", action: #selector(checkLatexInstall), keyEquivalent: "")
        helpMenu.addItem(.separator())
        helpMenu.addItem(withTitle: "AiTexStudio on GitHub", action: #selector(openGitHubRepo), keyEquivalent: "")
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu
    }

    // MARK: - TeXstudio Global & Editor Keyboard Shortcut Monitor

    private static func digitForKeyCode(_ keyCode: UInt16) -> Int? {
        switch keyCode {
        case 18: return 1
        case 19: return 2
        case 20: return 3
        case 21: return 4
        case 23: return 5
        case 22: return 6
        case 26: return 7
        case 28: return 8
        case 25: return 9
        default: return nil
        }
    }

    private func installTeXstudioShortcutMonitor() {
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyDownEvent(event)
        }
    }

    private func handleKeyDownEvent(_ event: NSEvent) -> NSEvent? {
        guard NSApp.modalWindow == nil,
              let mainWin = mainWindowController?.window,
              event.window === mainWin else {
            return event
        }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers ?? ""
        let lower = chars.lowercased()
        let scalar = chars.unicodeScalars.first.map { Int($0.value) } ?? 0
        let isEditorFocused = (mainWin.firstResponder === mainWindowController.editorVC.activeTextView)

        // 1. Canonical TeXstudio Function Keys (work anywhere in the main window; prevents NSTextView F5 complete:)
        if mods.isEmpty {
            switch scalar {
            case NSF5FunctionKey, NSF1FunctionKey:
                compileAndSync()
                return nil
            case NSF6FunctionKey:
                compileProject()
                return nil
            case NSF7FunctionKey:
                viewPDFOrSync()
                return nil
            case NSF8FunctionKey:
                runBibliography()
                return nil
            case NSF9FunctionKey:
                runGlossary()
                return nil
            case NSF3FunctionKey:
                findNextMatch()
                return nil
            default:
                break
            }
            // Esc: close active PDF search bar or Diagnostics pane (when autocomplete popup is not open)
            if event.keyCode == 53,
               mainWindowController.editorVC.textView.completionController?.isVisible != true {
                if mainWindowController.closeActiveElement() {
                    return nil
                }
            }
        }

        // Shift+F3 = Find Previous; Shift+F1/F2/F4..F11 = User Macros 1..10
        if mods == .shift {
            if scalar == NSF3FunctionKey {
                findPrevMatch()
                return nil
            }
            if let macroIdx = Self.macroFunctionKeys.firstIndex(of: scalar),
               macroIdx < project.userMacros.count {
                project.runUserMacro(project.userMacros[macroIdx])
                return nil
            }
        }

        // Option+Shift+F1 = Run Custom User Command
        if mods == [.option, .shift] && scalar == NSF1FunctionKey {
            runCustomUserCommand()
            return nil
        }

        // Cmd+Shift+F7 = Check Spelling
        if mods == [.command, .shift] && scalar == NSF7FunctionKey {
            runLatexSpellCheck()
            return nil
        }

        // 2. Global Navigation, Zoom & Secondary Aliases
        if mods == .command {
            if chars == "/" {
                toggleComment()
                return nil
            }
            if chars == "=" || chars == "+" {
                increaseFont()
                return nil
            }
            if lower == "j" {
                viewPDFOrSync()
                return nil
            }
            if scalar == NSPageUpFunctionKey {
                selectPreviousTab()
                return nil
            }
            if scalar == NSPageDownFunctionKey {
                selectNextTab()
                return nil
            }
            if let digit = Self.digitForKeyCode(event.keyCode) {
                project.pendingEdit = EditorEditRequest(mode: .jumpToNumberedBookmark(slot: digit))
                project.notifyChange()
                return nil
            }
        }

        if mods == [.command, .shift] {
            if let digit = Self.digitForKeyCode(event.keyCode) {
                project.pendingEdit = EditorEditRequest(mode: .toggleNumberedBookmark(slot: digit))
                project.notifyChange()
                return nil
            }
        }

        if mods == [.command, .control] {
            if lower == "d" {
                jumpToDefinition()
                return nil
            }
            if chars == "=" || chars == "+" {
                increaseTabTitleFont()
                return nil
            }
            if chars == "-" {
                decreaseTabTitleFont()
                return nil
            }
            if chars == "0" {
                resetTabTitleFont()
                return nil
            }
        }

        if mods == [.command, .option] {
            if scalar == NSLeftArrowFunctionKey {
                focusEditor()
                return nil
            }
            if scalar == NSRightArrowFunctionKey {
                focusViewer()
                return nil
            }
            if chars == "=" || chars == "+" {
                increaseSidebarFont()
                return nil
            }
            if chars == "-" {
                decreaseSidebarFont()
                return nil
            }
            if chars == "0" {
                resetSidebarFont()
                return nil
            }
        }

        if mods == [.control, .shift] {
            if scalar == NSUpArrowFunctionKey {
                jumpPrevError()
                return nil
            }
            if scalar == NSDownArrowFunctionKey {
                jumpNextError()
                return nil
            }
        }

        // 3. Editor-Focused TeXstudio Shortcuts (Option/Control/Return keys that macOS NSTextView otherwise swallows)
        if isEditorFocused {
            let isReturn = (event.keyCode == 36 || event.keyCode == 76)
            if mods == .command && isReturn {
                insertLatexNewline()
                return nil
            }
            if mods == .option && isReturn {
                closeOpenEnvironment()
                return nil
            }
            if mods == .option && lower == "p" {
                triggerInlinePreview()
                return nil
            }
            if mods == [.option, .shift] {
                switch lower {
                case "m":
                    project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "\\[ ", suffix: " \\]"))
                    project.notifyChange()
                    return nil
                case "f":
                    project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "\\frac{", suffix: "}{<#den#>}"))
                    project.notifyChange()
                    return nil
                case "q":
                    project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: "\\sqrt{", suffix: "}"))
                    project.notifyChange()
                    return nil
                default:
                    break
                }
            }
            if mods == .control && event.keyCode == 48 { // Ctrl+Tab = Next Placeholder
                jumpNextPlaceholder()
                return nil
            }
            if mods == [.control, .shift] && event.keyCode == 48 { // Ctrl+Shift+Tab = Previous Placeholder
                jumpPrevPlaceholder()
                return nil
            }
        }

        return event
    }

    // MARK: - Actions

    @objc func showAbout() {
        if aboutWindowController == nil { aboutWindowController = AboutWindowController() }
        aboutWindowController?.showWindow(nil)
        aboutWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() {
        if settingsWindowController == nil { settingsWindowController = SettingsWindowController(settings: project.settings) }
        settingsWindowController?.loadValues()
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showFontSettings() {
        if settingsWindowController == nil { settingsWindowController = SettingsWindowController(settings: project.settings) }
        settingsWindowController?.loadValues()
        settingsWindowController?.selectEditorTab()
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showKeyboardShortcuts() {
        if settingsWindowController == nil { settingsWindowController = SettingsWindowController(settings: project.settings) }
        settingsWindowController?.loadValues()
        settingsWindowController?.selectShortcutsTab()
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func newFile() { project.createNewTab() }

    @objc private func newFromTemplate(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.templates.count else { return }
        project.createNewTab(from: project.templates[sender.tag])
    }

    @objc private func makeTemplate() {
        if let name = LatexWizards.showMakeTemplatePrompt() {
            _ = project.saveCurrentAsTemplate(name: name)
        }
    }

    @objc private func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "tex") ?? .plainText,
            UTType(filenameExtension: "bib") ?? .plainText,
            UTType(filenameExtension: "sty") ?? .plainText,
            UTType(filenameExtension: "cls") ?? .plainText,
            .plainText
        ]
        if panel.runModal() == .OK {
            for url in panel.urls { project.openFile(url) }
        }
    }

    @objc func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let dir = panel.url { openURL(dir) }
    }

    @objc private func openRecentFile(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.recentFiles.count else { return }
        project.openFile(project.recentFiles[sender.tag])
    }

    @objc private func clearRecentFiles() { project.clearRecentFiles() }

    @objc private func changeEncoding(_ sender: NSMenuItem) {
        let all = DocumentEncoding.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        project.changeActiveTabEncoding(all[sender.tag])
    }

    @objc private func exportPlaintext() {
        guard let tab = project.activeTab else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = (tab.title as NSString).deletingPathExtension + ".txt"
        save.allowedContentTypes = [.plainText]
        guard save.runModal() == .OK, let url = save.url else { return }
        let txt = LatexProseAnalyzer.exportPlaintext(tab.content)
        try? txt.write(to: url, atomically: true, encoding: .utf8)
        project.statusMessage = "Exported plaintext → \(url.lastPathComponent)"
        project.notifyChange()
    }

    @objc private func exportHTML() {
        guard let tab = project.activeTab else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = (tab.title as NSString).deletingPathExtension + ".html"
        save.allowedContentTypes = [.html]
        guard save.runModal() == .OK, let url = save.url else { return }
        let html = LatexProseAnalyzer.exportHTML(tab.content, title: tab.title)
        try? html.write(to: url, atomically: true, encoding: .utf8)
        project.statusMessage = "Exported HTML5 → \(url.lastPathComponent)"
        project.notifyChange()
    }

    @objc private func exportDocx() {
        guard let tab = project.activeTab, let texURL = tab.fileURL else {
            project.statusMessage = "Save .tex file first before exporting .docx"
            project.notifyChange()
            return
        }
        let save = NSSavePanel()
        save.nameFieldStringValue = texURL.deletingPathExtension().lastPathComponent + ".docx"
        guard save.runModal() == .OK, let outURL = save.url else { return }
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath
        Task {
            let res = await LatexBuildEngine.runPandocExport(texURL: texURL, outputURL: outURL, customTexBin: customBin)
            switch res {
            case .success(let u): project.statusMessage = "Exported Word → \(u.lastPathComponent)"
            case .failure(let err): project.statusMessage = err.localizedDescription
            }
            project.notifyChange()
        }
    }

    @objc private func saveFile() {
        if project.activeTab?.fileURL != nil { _ = project.saveActiveTab() }
        else { _ = saveFileAsReturningSuccess() }
    }

    @objc private func saveFileAs() { _ = saveFileAsReturningSuccess() }

    @discardableResult
    private func saveFileAsReturningSuccess() -> Bool {
        guard let tab = project.activeTab else { return false }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tab.title
        panel.allowedContentTypes = [UTType(filenameExtension: "tex") ?? .plainText]
        if let dir = project.projectDirectory { panel.directoryURL = dir }
        if panel.runModal() == .OK, let url = panel.url {
            return project.saveActiveTab(to: url)
        }
        return false
    }

    @objc private func saveAllFiles() {
        for tab in project.dirtyTabs {
            if tab.fileURL != nil { _ = project.saveTab(tab) }
            else { project.selectTab(tab.id); _ = saveFileAsReturningSuccess() }
        }
    }

    @objc private func revertToSaved() {
        guard let tab = project.activeTab, tab.fileURL != nil else { return }
        if tab.isDirty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Revert \"\(tab.title)\" to saved version?"
            alert.informativeText = "All unsaved edits in this tab will be discarded."
            alert.addButton(withTitle: "Revert")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        project.revertActiveTab()
    }

    @objc private func closeCurrentTab() { if let id = project.activeTabID { confirmAndCloseTab(id) } }

    @objc private func closeAllTabs() {
        if project.hasUnsavedChanges {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Close all tabs?"
            alert.informativeText = "Save all changes first or discard them?"
            alert.addButton(withTitle: "Save All & Close")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Discard & Close")
            switch alert.runModal() {
            case .alertFirstButtonReturn: saveAllFiles(); project.closeAllTabs()
            case .alertThirdButtonReturn: project.closeAllTabs()
            default: return
            }
        } else {
            project.closeAllTabs()
        }
    }

    @objc private func printPDF() { mainWindowController.pdfVC.printPDFClicked() }
    @objc private func findInFiles() { mainWindowController.focusFindInFiles() }
    @objc private func openMathSymbols() { mainWindowController.focusMathSymbols() }
    @objc private func openGitPanel() { mainWindowController.focusGitTab() }
    @objc private func openTerminal() { mainWindowController.focusTerminal() }
    @objc private func toggleSplitEditor() { mainWindowController.toggleSplitEditor() }
    @objc private func searchInPDF() { mainWindowController.openPDFSearch() }
    @objc private func togglePDFTOC() { mainWindowController.pdfVC.toggleTOC() }
    @objc private func toggleDarkPDF() { mainWindowController.pdfVC.toggleDarkPDF() }
    @objc private func toggleGrayscalePDF() { mainWindowController.pdfVC.toggleGrayscalePDF() }
    @objc private func togglePDFMagnifier() { mainWindowController.pdfVC.toggleMagnifier() }
    @objc private func startPDFPresentation() { mainWindowController.pdfVC.startPresentationMode() }
    @objc private func toggleDetachPDF() { mainWindowController.toggleDetachPDF() }

    @objc private func toggleScrollFollowsCursor() {
        project.settings.pdfScrollFollowsCursor.toggle()
        project.statusMessage = "PDF Scrolling Follows Cursor: \(project.settings.pdfScrollFollowsCursor ? "ON" : "OFF")"
        project.notifyChange()
    }
    @objc private func toggleCursorFollowsScroll() {
        project.settings.pdfCursorFollowsScroll.toggle()
        project.statusMessage = "Editor Cursor Follows PDF Scroll: \(project.settings.pdfCursorFollowsScroll ? "ON" : "OFF")"
        project.notifyChange()
    }

    @objc private func goToLine() {
        let cur = project.activeTab?.cursorLine ?? 1
        let maxLine = max(1, project.structure.lineCount)
        if let line = LatexHelperDialogs.showGoToLine(currentLine: cur, maxLine: maxLine) {
            project.jumpTo(fileURL: project.activeTab?.fileURL, line: line)
        }
    }

    @objc private func showFindBar() { performEditorFinderAction(.showFindInterface) }
    @objc private func showReplaceBar() { performEditorFinderAction(.showReplaceInterface) }
    @objc private func findNextMatch() { performEditorFinderAction(.nextMatch) }
    @objc private func findPrevMatch() { performEditorFinderAction(.previousMatch) }

    private func performEditorFinderAction(_ action: NSTextFinder.Action) {
        let tv = mainWindowController.editorVC.activeTextView
        mainWindowController.window?.makeFirstResponder(tv)
        let dummy = NSMenuItem()
        dummy.tag = action.rawValue
        tv.performTextFinderAction(dummy)
    }

    @objc private func expandSelectionToWord() { project.pendingEdit = EditorEditRequest(mode: .expandSelectionToWord); project.notifyChange() }
    @objc private func jumpToDefinition() {
        _ = project.jumpToDefinition(atUTF16Offset: project.activeTab?.selectionRange.location ?? 0)
    }
    @objc private func jumpNextPlaceholder() { project.pendingEdit = EditorEditRequest(mode: .jumpNextPlaceholder); project.notifyChange() }
    @objc private func jumpPrevPlaceholder() { project.pendingEdit = EditorEditRequest(mode: .jumpPreviousPlaceholder); project.notifyChange() }
    @objc private func removePlaceholders() { project.pendingEdit = EditorEditRequest(mode: .removePlaceholders); project.notifyChange() }
    @objc private func navigateBack() { project.navigateBack() }
    @objc private func navigateForward() { project.navigateForward() }
    @objc private func toggleBookmark() { project.pendingEdit = EditorEditRequest(mode: .toggleBookmark); project.notifyChange() }
    @objc private func nextBookmark() { project.pendingEdit = EditorEditRequest(mode: .nextBookmark); project.notifyChange() }
    @objc private func previousBookmark() { project.pendingEdit = EditorEditRequest(mode: .previousBookmark); project.notifyChange() }

    @objc private func pasteAsLatex() { project.pendingEdit = EditorEditRequest(mode: .pasteAsLatex); project.notifyChange() }
    @objc private func convertSelectionToLatex() { project.pendingEdit = EditorEditRequest(mode: .convertSelectionToLatex); project.notifyChange() }
    @objc private func moveLineUp() { project.pendingEdit = EditorEditRequest(mode: .moveLineUp); project.notifyChange() }
    @objc private func moveLineDown() { project.pendingEdit = EditorEditRequest(mode: .moveLineDown); project.notifyChange() }
    @objc private func duplicateLine() { project.pendingEdit = EditorEditRequest(mode: .duplicateLine); project.notifyChange() }
    @objc private func deleteLine() { project.pendingEdit = EditorEditRequest(mode: .deleteLine); project.notifyChange() }
    @objc private func hardWrapParagraph() { project.pendingEdit = EditorEditRequest(mode: .hardWrap(width: project.settings.hardWrapColumn)); project.notifyChange() }
    @objc private func sortSelectedLines() { project.pendingEdit = EditorEditRequest(mode: .sortSelectedLines); project.notifyChange() }
    @objc private func toUppercase() { project.pendingEdit = EditorEditRequest(mode: .transformCase(.upper)); project.notifyChange() }
    @objc private func toLowercase() { project.pendingEdit = EditorEditRequest(mode: .transformCase(.lower)); project.notifyChange() }
    @objc private func toSmartTitleCase() { project.pendingEdit = EditorEditRequest(mode: .transformCase(.titleSmart)); project.notifyChange() }

    @objc private func compileProject() { Task { await project.compileActiveProject() } }
    @objc private func compileAndSync() { Task { await project.compileAndSyncActiveProject() } }
    @objc private func viewPDFOrSync() { project.viewPDFOrForwardSync() }
    @objc private func runBibliography() { Task { await project.runBibliography() } }
    @objc private func runGlossary() { Task { await project.runAuxiliaryTool(.makeglossaries) } }
    @objc private func stopCompile() { project.stopBuild() }
    @objc private func runCustomUserCommand() { Task { await project.runCustomUserCommand() } }

    @objc private func runAuxiliaryTool(_ sender: NSMenuItem) {
        let all = AuxiliaryTool.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        Task { await project.runAuxiliaryTool(all[sender.tag]) }
    }

    @objc private func forwardSync() { project.viewPDFOrForwardSync() }
    @objc private func triggerInlinePreview() { project.pendingEdit = EditorEditRequest(mode: .triggerInlinePreview); project.notifyChange() }
    @objc private func jumpNextError() { project.jumpToNextError() }
    @objc private func jumpPrevError() { project.jumpToPreviousError() }
    @objc private func toggleComment() { project.pendingEdit = EditorEditRequest(mode: .toggleComment); project.notifyChange() }
    @objc private func uncommentSelection() { project.pendingEdit = EditorEditRequest(mode: .uncommentSelection); project.notifyChange() }
    @objc private func insertGenericEnvironment() {
        project.applyCodeToEditor("\\begin{<#environment#>}\n    <#content#>\n\\end{<#environment#>}\n", replaceSelection: false)
    }
    @objc private func insertItemCommand() { project.applyCodeToEditor("\\item ", replaceSelection: false) }
    @objc private func insertLatexNewline() { project.applyCodeToEditor("\\\\\n", replaceSelection: false) }
    @objc private func closeOpenEnvironment() { project.pendingEdit = EditorEditRequest(mode: .closeOpenEnvironment); project.notifyChange() }
    @objc private func alignTableColumns() { project.pendingEdit = EditorEditRequest(mode: .alignTable); project.notifyChange() }
    @objc private func addTableRow() { project.pendingEdit = EditorEditRequest(mode: .addTableRow); project.notifyChange() }
    @objc private func addTableColumn() { project.pendingEdit = EditorEditRequest(mode: .addTableColumn); project.notifyChange() }
    @objc private func removeTableColumn() { project.pendingEdit = EditorEditRequest(mode: .removeTableColumn); project.notifyChange() }
    @objc private func pasteCSVAsTable() { project.pendingEdit = EditorEditRequest(mode: .pasteCSVAsTable); project.notifyChange() }
    @objc private func toggleFoldAtCursor() { project.pendingEdit = EditorEditRequest(mode: .toggleFoldAtCursor); project.notifyChange() }
    @objc private func foldAll() { project.pendingEdit = EditorEditRequest(mode: .foldAll); project.notifyChange() }
    @objc private func unfoldAll() { project.pendingEdit = EditorEditRequest(mode: .unfoldAll); project.notifyChange() }

    @objc private func wrapWithSnippet(_ sender: NSMenuItem) {
        guard let (prefix, suffix) = sender.representedObject as? (String, String) else { return }
        project.pendingEdit = EditorEditRequest(mode: .wrapSelection(prefix: prefix, suffix: suffix))
        project.notifyChange()
    }

    @objc private func insertEnvironmentMenu(_ sender: NSMenuItem) {
        guard let env = sender.representedObject as? String else { return }
        let body = (env == "itemize" || env == "enumerate" || env == "description") ? "    \\item <#Item#>" : "    <#Content#>"
        project.applyCodeToEditor("\\begin{\(env)}\n\(body)\n\\end{\(env)}\n", replaceSelection: false)
    }

    @objc private func renameEnvironment() {
        guard let tab = project.activeTab else { return }
        let ns = tab.content as NSString
        guard let pair = LatexBracketMatcher.findEnvironmentPair(in: ns, at: tab.selectionRange.location) else {
            project.statusMessage = "Place cursor inside a \\begin{...} environment to rename"
            project.notifyChange()
            return
        }
        if let newName = LatexHelperDialogs.showRenameEnvironment(currentName: pair.name), newName != pair.name {
            project.pendingEdit = EditorEditRequest(mode: .renameEnvironment(newName: newName))
            project.notifyChange()
        }
    }

    @objc private func wizardQuickStart() {
        if let doc = LatexWizards.showQuickStart() {
            project.createNewTab(from: LatexTemplate(id: "wizard-quickstart", name: "Quick Start", subtitle: "", content: doc))
        }
    }

    @objc private func wizardQuickBeamer() {
        if let doc = LatexWizards.showQuickBeamer() {
            project.createNewTab(from: LatexTemplate(id: "wizard-beamer", name: "Beamer Deck", subtitle: "", content: doc))
        }
    }

    @objc private func wizardQuickTabular() {
        if let table = LatexWizards.showQuickTabular() {
            project.applyCodeToEditor(table, replaceSelection: true)
        }
    }

    @objc private func wizardQuickMatrix() {
        if let mat = LatexWizards.showQuickMatrix() {
            project.applyCodeToEditor(mat, replaceSelection: true)
        }
    }

    @objc private func wizardBibTeXEntry() {
        if let entry = LatexWizards.showBibTeXEntry() {
            project.applyCodeToEditor(entry, replaceSelection: false)
        }
    }

    @objc private func insertGraphicDialog() {
        let baseDir = project.activeTab?.fileURL?.deletingLastPathComponent() ?? project.projectDirectory
        if let snippet = LatexHelperDialogs.showInsertGraphic(baseDirectory: baseDir) {
            project.applyCodeToEditor(snippet + "\n", replaceSelection: false)
        }
    }

    @objc private func runUserMacroItem(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.userMacros.count else { return }
        project.runUserMacro(project.userMacros[sender.tag])
    }

    @objc private func openMacroManager() {
        let ctrl = MacroManagerWindowController(project: project)
        macroManagerWindowController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func runLatexSpellCheck() { project.runLatexSpellCheck() }
    @objc private func runLanguageTool() { Task { await project.runLanguageToolGrammarCheck() } }

    @objc private func showTextAnalysis() {
        guard let tab = project.activeTab else { return }
        let report = LatexProseAnalyzer.analyzeText(tab.content)
        let ctrl = TextAnalysisWindowController(report: report, documentTitle: tab.title) { [weak self] line in
            self?.project.jumpTo(fileURL: tab.fileURL, line: line)
        }
        textAnalysisWindowController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func compareTwoFiles() {
        let p = NSOpenPanel()
        p.title = "Select Original File to Compare Against Active Tab"
        p.allowedContentTypes = [UTType(filenameExtension: "tex") ?? .plainText, .plainText]
        guard p.runModal() == .OK, let oldURL = p.url,
              let oldText = DocumentEncoding.read(url: oldURL)?.text,
              let tab = project.activeTab else { return }
        let lines = TextDiffEngine.diff(old: oldText, new: tab.content, oldLabel: oldURL.lastPathComponent, newLabel: tab.title)
        let diffStr = lines.map(\.text).joined(separator: "\n")
        let ctrl = DiffViewerWindowController(title: "Diff: \(oldURL.lastPathComponent) → \(tab.title)", unifiedDiffText: diffStr)
        diffViewerWindowController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func runLatexDiffDialog() {
        guard let newURL = project.activeTab?.fileURL else {
            project.statusMessage = "Save current .tex file before running latexdiff"
            project.notifyChange()
            return
        }
        let p = NSOpenPanel()
        p.title = "Select Earlier .tex Revision for latexdiff"
        p.allowedContentTypes = [UTType(filenameExtension: "tex") ?? .plainText]
        guard p.runModal() == .OK, let oldURL = p.url else { return }
        let outURL = newURL.deletingLastPathComponent().appendingPathComponent(newURL.deletingPathExtension().lastPathComponent + "_diff.tex")
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath
        project.statusMessage = "Running latexdiff..."
        project.notifyChange()
        Task {
            let res = await LatexBuildEngine.runLatexDiff(oldURL: oldURL, newURL: newURL, outputURL: outURL, customTexBin: customBin)
            switch res {
            case .success(let diffURL):
                project.openFile(diffURL)
                project.statusMessage = "Generated \(diffURL.lastPathComponent) — press F5 to Build & View tracked changes PDF"
            case .failure(let err):
                project.statusMessage = "latexdiff error: \(err.localizedDescription)"
            }
            project.notifyChange()
        }
    }

    @objc private func openPDFSplitMerge() {
        let ctrl = PDFSplitMergeWindowController(initialPDF: project.pdfURL)
        pdfSplitMergeWindowController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openTexdoc() {
        let defaultPkg = project.structure.packages.first ?? "booktabs"
        guard let pkg = LatexWizards.showTexdocPrompt(defaultPackage: defaultPkg) else { return }
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath
        Task {
            let (_, msg) = await LatexBuildEngine.runTexdoc(package: pkg, customTexBin: customBin)
            project.statusMessage = msg
            project.notifyChange()
        }
    }

    @objc private func checkLatexInstall() {
        let customBin = project.settings.customTexBinPath.isEmpty ? nil : project.settings.customTexBinPath
        let report = TeXToolchain.checkInstallation(customTexBin: customBin)
        LatexWizards.showInstallationCheck(report: report, cwlPackageCount: project.cwlEngine.availablePackageCount())
    }

    @objc private func openGitHubRepo() {
        if let url = URL(string: "https://github.com/QingyaoAi/AiTexStudio") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func insertMagicComment(_ sender: NSMenuItem) {
        guard let comment = sender.representedObject as? String, let tab = project.activeTab else { return }
        tab.content = comment + "\n" + tab.content
        tab.isDirty = true
        tab.contentRevision += 1
        project.scheduleStructureParse(immediate: true)
        project.statusMessage = "Inserted \(comment)"
        project.notifyChange()
    }

    @objc private func cleanAux() { project.cleanAuxFiles() }
    @objc private func insertEquation() { project.applyCodeToEditor("\\begin{equation}\n    <#equation#>\n    \\label{eq:<#label#>}\n\\end{equation}\n", replaceSelection: false) }
    @objc private func insertAlign() { project.applyCodeToEditor("\\begin{align}\n    <#lhs#> &= <#rhs#> \\\\\n    \\label{eq:<#label#>}\n\\end{align}\n", replaceSelection: false) }

    @objc private func toggleSidebar() { mainWindowController.toggleSidebar() }
    @objc private func togglePDF() { mainWindowController.togglePDF() }
    @objc private func toggleAI() { mainWindowController.toggleAI() }
    @objc private func toggleDiagnostics() { mainWindowController.toggleDiagnostics() }
    @objc private func focusEditor() { mainWindowController.focusEditor() }
    @objc private func focusViewer() { mainWindowController.focusViewer() }
    @objc private func selectPreviousTab() { project.selectPreviousTab() }
    @objc private func selectNextTab() { project.selectNextTab() }
    @objc private func aiPolish() { project.runQuickAIAction(.polishAcademic) }
    @objc private func aiFixError() { project.runQuickAIAction(.fixError) }
    @objc private func aiCheckMath() { project.runQuickAIAction(.checkMath) }
    @objc private func aiMakeTable() { project.runQuickAIAction(.makeTable) }
    @objc private func increaseFont() { project.settings.editorFontSize = AppFontResolver.clampedEditorFontSize(project.settings.editorFontSize + 1) }
    @objc private func decreaseFont() { project.settings.editorFontSize = AppFontResolver.clampedEditorFontSize(project.settings.editorFontSize - 1) }
    @objc private func resetFont() { project.settings.editorFontSize = AppFontResolver.defaultEditorFontSize }

    @objc private func increaseSidebarFont() { project.settings.sidebarFontSize = AppFontResolver.clampedUIFontSize(project.settings.sidebarFontSize + 1) }
    @objc private func decreaseSidebarFont() { project.settings.sidebarFontSize = AppFontResolver.clampedUIFontSize(project.settings.sidebarFontSize - 1) }
    @objc private func resetSidebarFont() { project.settings.sidebarFontSize = AppFontResolver.defaultSidebarFontSize }

    @objc private func increaseTabTitleFont() { project.settings.tabTitleFontSize = AppFontResolver.clampedUIFontSize(project.settings.tabTitleFontSize + 1) }
    @objc private func decreaseTabTitleFont() { project.settings.tabTitleFontSize = AppFontResolver.clampedUIFontSize(project.settings.tabTitleFontSize - 1) }
    @objc private func resetTabTitleFont() { project.settings.tabTitleFontSize = AppFontResolver.defaultTabTitleFontSize }

    // MARK: - Overleaf Menu & Sign-In Actions

    @objc private func showOverleafSignIn() {
        let base = project.overleafSession?.baseURL ?? "https://www.overleaf.com"
        let ctrl = OverleafSignInWindowController(initialBaseURL: base)
        ctrl.onSignedIn = { [weak self] session, projects in
            guard let self else { return }
            self.project.setOverleafSession(session, initialProjects: projects)
            self.mainWindowController.focusOverleafTab()
            self.overleafSignInController = nil
        }
        overleafSignInController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openOverleafPanel() { mainWindowController.focusOverleafTab() }
    @objc private func refreshOverleafProjects() { Task { await project.refreshOverleafProjects() } }
    @objc private func pullFromOverleaf() { Task { await project.pullFromOverleaf() } }

    @objc private func pushActiveFileToOverleaf() {
        if let u = project.activeTab?.fileURL {
            if project.activeTab?.isDirty == true { _ = project.saveActiveTab() }
            Task { _ = await project.pushFileToOverleaf(u) }
        }
    }

    @objc private func pushAllToOverleaf() { Task { _ = await project.pushAllModifiedToOverleaf(forceAllSourceFiles: true) } }
    @objc private func buildOnOverleaf() { Task { await project.compileOnOverleafCloud() } }

    @objc private func toggleOverleafCloudCompiler() {
        project.setOverleafCompileMode(!project.isUsingOverleafCloudBuild)
    }

    @objc private func toggleOverleafAutoPush() {
        let cur = project.activeOverleafBinding?.autoPushOnSave ?? true
        project.setOverleafAutoPushOnSave(!cur)
    }

    @objc private func openOverleafInBrowser() {
        if let url = project.activeOverleafBinding?.webURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func cloneOverleafGitToken() {
        guard let req = OverleafGitCloneDialog.prompt() else { return }
        Task {
            _ = await project.cloneOverleafViaGitToken(
                projectIDOrURL: req.projectIDOrURL,
                gitToken: req.gitToken,
                destination: req.destination
            )
        }
    }

    @objc private func signOutOverleaf() {
        OverleafSignInWindowController.clearWebStore()
        project.signOutOverleaf()
    }
}

// Entry point (pure AppKit)
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AiTexStudioAppDelegate()
    app.delegate = delegate
    app.run()
}
