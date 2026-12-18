import AppKit
import AiTexStudioCore

@MainActor
final class AIAssistantViewController: NSViewController, NSTextFieldDelegate {
    let project: ProjectModel
    var onOpenSettings: (() -> Void)?

    private let modelLabel = NSTextField(labelWithString: "")
    private let chatStack = NSStackView()
    private let chatScroll = NSScrollView()
    private let inputField = NSTextField()
    private let sendButton = NSButton()
    private let selCheckbox = NSButton(checkboxWithTitle: "Selection", target: nil, action: nil)
    private let errCheckbox = NSButton(checkboxWithTitle: "Errors", target: nil, action: nil)

    private var lastRenderedHash: Int = 0
    private var renderedCodeBlocks: [String] = []

    init(project: ProjectModel) {
        self.project = project
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true

        // Header
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false

        let sparkle = NSImageView(image: NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)!)
        sparkle.contentTintColor = .systemIndigo

        let title = NSTextField(labelWithString: "AI Assistant")
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)

        modelLabel.font = NSFont.systemFont(ofSize: 10.5)
        modelLabel.textColor = .secondaryLabelColor
        modelLabel.lineBreakMode = .byTruncatingTail

        let historyBtn = NSButton(image: NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: "Chat History")!, target: self, action: #selector(showHistoryMenu(_:)))
        historyBtn.isBordered = false
        historyBtn.toolTip = "Saved Conversations"

        let favBtn = NSButton(image: NSImage(systemSymbolName: "star", accessibilityDescription: "Favorite Prompts")!, target: self, action: #selector(showFavoritesMenu(_:)))
        favBtn.isBordered = false
        favBtn.toolTip = "Favorite Prompts"

        let settingsBtn = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "AI Settings")!, target: self, action: #selector(openSettingsClicked))
        settingsBtn.isBordered = false
        settingsBtn.toolTip = "Configure AI Provider & API Key (⌘,)"

        let clearBtn = NSButton(image: NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "New Chat")!, target: self, action: #selector(clearClicked))
        clearBtn.isBordered = false
        clearBtn.toolTip = "New Chat"

        let headerStack = NSStackView(views: [sparkle, title, modelLabel, NSView(), historyBtn, favBtn, settingsBtn, clearBtn])
        headerStack.orientation = .horizontal
        headerStack.spacing = 5
        headerStack.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 8)
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerStack)

        // Quick actions strip (2 compact rows of 3)
        let quickRow1 = NSStackView()
        let quickRow2 = NSStackView()
        for row in [quickRow1, quickRow2] {
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 4
        }
        for (idx, action) in AIQuickAction.allCases.enumerated() {
            let btn = NSButton(title: action.rawValue, target: self, action: #selector(quickActionClicked(_:)))
            btn.bezelStyle = .recessed
            btn.controlSize = .small
            btn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            btn.tag = idx
            if idx < 3 { quickRow1.addArrangedSubview(btn) } else { quickRow2.addArrangedSubview(btn) }
        }
        let quickBox = NSStackView(views: [quickRow1, quickRow2])
        quickBox.orientation = .vertical
        quickBox.spacing = 4
        quickBox.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        quickBox.translatesAutoresizingMaskIntoConstraints = false

        let sep1 = NSBox(); sep1.boxType = .separator; sep1.translatesAutoresizingMaskIntoConstraints = false
        let sep2 = NSBox(); sep2.boxType = .separator; sep2.translatesAutoresizingMaskIntoConstraints = false
        let sep3 = NSBox(); sep3.boxType = .separator; sep3.translatesAutoresizingMaskIntoConstraints = false

        // Flipped clip view for top-aligned scrollable chat
        final class FlippedView: NSView {
            override var isFlipped: Bool { true }
        }
        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false

        chatStack.orientation = .vertical
        chatStack.alignment = .leading
        chatStack.spacing = 8
        chatStack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        chatStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(chatStack)

        chatScroll.hasVerticalScroller = true
        chatScroll.drawsBackground = false
        chatScroll.documentView = docView
        chatScroll.translatesAutoresizingMaskIntoConstraints = false

        // Bottom composer
        selCheckbox.state = project.aiIncludeSelection ? .on : .off
        selCheckbox.controlSize = .small
        selCheckbox.target = self
        selCheckbox.action = #selector(contextToggled)

        errCheckbox.state = project.aiIncludeErrors ? .on : .off
        errCheckbox.controlSize = .small
        errCheckbox.target = self
        errCheckbox.action = #selector(contextToggled)

        let ctxRow = NSStackView(views: [selCheckbox, errCheckbox, NSView()])
        ctxRow.orientation = .horizontal
        ctxRow.spacing = 10

        inputField.placeholderString = "Ask AI to polish, fix, or write LaTeX…"
        inputField.font = NSFont.systemFont(ofSize: 12)
        inputField.delegate = self

        sendButton.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Send")
        sendButton.isBordered = false
        sendButton.contentTintColor = .controlAccentColor
        sendButton.target = self
        sendButton.action = #selector(sendOrStopClicked)

        let inputRow = NSStackView(views: [inputField, sendButton])
        inputRow.orientation = .horizontal
        inputRow.spacing = 6

        let composer = NSStackView(views: [ctxRow, inputRow])
        composer.orientation = .vertical
        composer.spacing = 6
        composer.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 8, right: 8)
        composer.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(sep1)
        root.addSubview(quickBox)
        root.addSubview(sep2)
        root.addSubview(chatScroll)
        root.addSubview(sep3)
        root.addSubview(composer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 36),

            headerStack.topAnchor.constraint(equalTo: header.topAnchor),
            headerStack.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerStack.trailingAnchor.constraint(equalTo: header.trailingAnchor),

            sep1.topAnchor.constraint(equalTo: header.bottomAnchor),
            sep1.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sep1.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            quickBox.topAnchor.constraint(equalTo: sep1.bottomAnchor),
            quickBox.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            quickBox.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            sep2.topAnchor.constraint(equalTo: quickBox.bottomAnchor),
            sep2.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sep2.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            composer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            composer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            composer.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            sep3.bottomAnchor.constraint(equalTo: composer.topAnchor),
            sep3.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sep3.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            chatScroll.topAnchor.constraint(equalTo: sep2.bottomAnchor),
            chatScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            chatScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            chatScroll.bottomAnchor.constraint(equalTo: sep3.topAnchor),

            docView.widthAnchor.constraint(equalTo: chatScroll.contentView.widthAnchor),
            chatStack.topAnchor.constraint(equalTo: docView.topAnchor),
            chatStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            chatStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            chatStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor)
        ])

        self.view = root
        syncFromModel()
    }

    func syncFromModel() {
        modelLabel.stringValue = "· \(project.settings.aiModel)"
        sendButton.image = NSImage(
            systemSymbolName: project.isAIStreaming ? "stop.circle.fill" : "arrow.up.circle.fill",
            accessibilityDescription: project.isAIStreaming ? "Stop" : "Send"
        )
        sendButton.contentTintColor = project.isAIStreaming ? .systemRed : .controlAccentColor

        var hasher = Hasher()
        hasher.combine(project.isAIStreaming)
        hasher.combine(project.settings.aiProvider.rawValue)
        hasher.combine(project.activeConversationID)
        for msg in project.aiMessages {
            hasher.combine(msg.id)
            hasher.combine(msg.content)
        }
        let h = hasher.finalize()
        guard h != lastRenderedHash else { return }
        lastRenderedHash = h
        rebuildChatTranscript()
    }

    private func rebuildChatTranscript() {
        for v in chatStack.arrangedSubviews {
            chatStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        renderedCodeBlocks.removeAll()

        if project.aiMessages.isEmpty {
            let intro = NSTextField(wrappingLabelWithString: "Select LaTeX in the editor or click a quick action above to polish academic prose, fix compile errors, generate booktabs tables, or check equations.\n\nUse the clock icon for saved chat history, the star for favorite prompts, and Settings (⌘,) to configure OpenAI, Claude, Gemini, or Ollama.")
            intro.font = NSFont.systemFont(ofSize: 11.5)
            intro.textColor = .secondaryLabelColor
            chatStack.addArrangedSubview(intro)
            intro.widthAnchor.constraint(equalTo: chatStack.widthAnchor, constant: -16).isActive = true
            return
        }

        for msg in project.aiMessages {
            let bubble = NSStackView()
            bubble.orientation = .vertical
            bubble.alignment = .leading
            bubble.spacing = 4
            bubble.edgeInsets = NSEdgeInsets(top: 7, left: 9, bottom: 7, right: 9)
            bubble.wantsLayer = true
            bubble.layer?.cornerRadius = 7
            bubble.layer?.backgroundColor = (msg.role == .user
                ? NSColor.controlAccentColor.withAlphaComponent(0.11)
                : NSColor.labelColor.withAlphaComponent(0.05)).cgColor

            let roleLbl = NSTextField(labelWithString: msg.role == .user ? "You" : "AiTexStudio AI")
            roleLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            roleLbl.textColor = msg.role == .user ? .secondaryLabelColor : .systemIndigo
            bubble.addArrangedSubview(roleLbl)

            let bodyText = msg.content.isEmpty && project.isAIStreaming ? "Thinking…" : msg.content
            let bodyLbl = NSTextField(wrappingLabelWithString: bodyText)
            bodyLbl.font = NSFont.systemFont(ofSize: 12)
            bodyLbl.isSelectable = true
            bubble.addArrangedSubview(bodyLbl)

            if msg.role == .assistant {
                let blocks = msg.extractCodeBlocks()
                for code in blocks {
                    let blockIdx = renderedCodeBlocks.count
                    renderedCodeBlocks.append(code)

                    let replaceBtn = NSButton(title: "Replace Selection", target: self, action: #selector(replaceSnippetClicked(_:)))
                    replaceBtn.bezelStyle = .rounded
                    replaceBtn.controlSize = .mini
                    replaceBtn.tag = blockIdx

                    let insertBtn = NSButton(title: "Insert", target: self, action: #selector(insertSnippetClicked(_:)))
                    insertBtn.bezelStyle = .rounded
                    insertBtn.controlSize = .mini
                    insertBtn.tag = blockIdx

                    let copyBtn = NSButton(title: "Copy", target: self, action: #selector(copySnippetClicked(_:)))
                    copyBtn.bezelStyle = .rounded
                    copyBtn.controlSize = .mini
                    copyBtn.tag = blockIdx

                    let btnBar = NSStackView(views: [replaceBtn, insertBtn, copyBtn, NSView()])
                    btnBar.orientation = .horizontal
                    btnBar.spacing = 4
                    bubble.addArrangedSubview(btnBar)
                }
            }

            chatStack.addArrangedSubview(bubble)
            bubble.widthAnchor.constraint(equalTo: chatStack.widthAnchor, constant: -16).isActive = true
        }

        // Scroll to bottom
        DispatchQueue.main.async { [weak self] in
            guard let self, let doc = self.chatScroll.documentView else { return }
            let bottom = NSPoint(x: 0, y: max(0, doc.bounds.height - self.chatScroll.contentView.bounds.height))
            self.chatScroll.contentView.scroll(to: bottom)
        }
    }

    // MARK: - Saved History & Favorite Prompts Menus

    @objc private func showHistoryMenu(_ sender: NSButton) {
        let menu = NSMenu(title: "Saved Conversations")
        let newItem = NSMenuItem(title: "New Conversation", action: #selector(clearClicked), keyEquivalent: "")
        newItem.target = self
        menu.addItem(newItem)

        let searchItem = NSMenuItem(title: "Search Chat History…", action: #selector(searchChatHistoryClicked), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)
        menu.addItem(.separator())

        if project.aiConversations.isEmpty {
            let empty = NSMenuItem(title: "No saved conversations yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let fmt = DateFormatter()
            fmt.dateStyle = .short
            fmt.timeStyle = .short
            for (idx, conv) in project.aiConversations.prefix(20).enumerated() {
                let item = NSMenuItem(title: "\(conv.title)  (\(fmt.string(from: conv.updatedAt)))", action: #selector(loadHistoryItem(_:)), keyEquivalent: "")
                item.target = self
                item.tag = idx
                item.state = (conv.id == project.activeConversationID) ? .on : .off
                menu.addItem(item)
            }
            if project.activeConversationID != nil {
                menu.addItem(.separator())
                let del = NSMenuItem(title: "Delete Active Conversation", action: #selector(deleteActiveConversation), keyEquivalent: "")
                del.target = self
                menu.addItem(del)
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func loadHistoryItem(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.aiConversations.count else { return }
        project.loadAIConversation(project.aiConversations[sender.tag].id)
    }

    @objc private func deleteActiveConversation() {
        if let id = project.activeConversationID {
            project.deleteAIConversation(id)
        }
    }

    @objc private func searchChatHistoryClicked() {
        let alert = NSAlert()
        alert.messageText = "Search Saved AI Conversations"
        alert.informativeText = "Filter past conversations by keyword:"
        alert.addButton(withTitle: "Find")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "e.g. equation, abstract, bibtex…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let q = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return }
        if let match = project.aiConversations.first(where: { conv in
            conv.title.lowercased().contains(q) || conv.messages.contains(where: { $0.content.lowercased().contains(q) })
        }) {
            project.loadAIConversation(match.id)
            project.statusMessage = "Loaded conversation: \(match.title)"
            project.notifyChange()
        } else {
            project.statusMessage = "No saved AI conversation matched '\(q)'"
            project.notifyChange()
        }
    }

    @objc private func showFavoritesMenu(_ sender: NSButton) {
        let menu = NSMenu(title: "Favorite Prompts")
        for (idx, fav) in project.aiFavorites.enumerated() {
            let item = NSMenuItem(title: fav.title, action: #selector(runFavoritePrompt(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let addItem = NSMenuItem(title: "Save New Favorite Prompt…", action: #selector(addFavoritePromptClicked), keyEquivalent: "")
        addItem.target = self
        menu.addItem(addItem)

        if !project.aiFavorites.isEmpty {
            let removeSubItem = NSMenuItem(title: "Remove Favorite", action: nil, keyEquivalent: "")
            let removeMenu = NSMenu(title: "Remove Favorite")
            for (idx, fav) in project.aiFavorites.enumerated() {
                let rm = NSMenuItem(title: fav.title, action: #selector(removeFavoritePrompt(_:)), keyEquivalent: "")
                rm.target = self
                rm.tag = idx
                removeMenu.addItem(rm)
            }
            removeSubItem.submenu = removeMenu
            menu.addItem(removeSubItem)
        }

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func runFavoritePrompt(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.aiFavorites.count else { return }
        project.sendAIMessage(project.aiFavorites[sender.tag].prompt, includeContext: true)
    }

    @objc private func removeFavoritePrompt(_ sender: NSMenuItem) {
        guard sender.tag >= 0 && sender.tag < project.aiFavorites.count else { return }
        project.removeAIFavorite(project.aiFavorites[sender.tag].id)
    }

    @objc private func addFavoritePromptClicked() {
        let alert = NSAlert()
        alert.messageText = "Save Favorite AI Prompt"
        alert.informativeText = "Give this prompt a short title and reusable instruction:"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: 100)

        let titleField = NSTextField(string: "")
        titleField.placeholderString = "Prompt title (e.g. NeurIPS Checklist Audit)"
        titleField.widthAnchor.constraint(equalToConstant: 310).isActive = true

        let promptField = NSTextField(string: inputField.stringValue)
        promptField.placeholderString = "Prompt text to send to AI…"
        promptField.widthAnchor.constraint(equalToConstant: 310).isActive = true
        promptField.heightAnchor.constraint(equalToConstant: 56).isActive = true

        stack.addArrangedSubview(titleField)
        stack.addArrangedSubview(promptField)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = titleField

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        project.addAIFavorite(title: titleField.stringValue, prompt: promptField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            sendOrStopClicked()
            return true
        }
        return false
    }

    @objc private func sendOrStopClicked() {
        if project.isAIStreaming {
            project.stopAIStreaming()
            return
        }
        let text = inputField.stringValue
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        inputField.stringValue = ""
        project.sendAIMessage(text, includeContext: true)
    }

    @objc private func quickActionClicked(_ sender: NSButton) {
        let all = AIQuickAction.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        project.runQuickAIAction(all[sender.tag])
    }

    @objc private func clearClicked() { project.clearAIChat() }
    @objc private func openSettingsClicked() { onOpenSettings?() }

    @objc private func contextToggled() {
        project.aiIncludeSelection = (selCheckbox.state == .on)
        project.aiIncludeErrors = (errCheckbox.state == .on)
    }

    @objc private func replaceSnippetClicked(_ sender: NSButton) {
        guard sender.tag < renderedCodeBlocks.count else { return }
        project.applyCodeToEditor(renderedCodeBlocks[sender.tag], replaceSelection: true)
    }

    @objc private func insertSnippetClicked(_ sender: NSButton) {
        guard sender.tag < renderedCodeBlocks.count else { return }
        project.applyCodeToEditor(renderedCodeBlocks[sender.tag], replaceSelection: false)
    }

    @objc private func copySnippetClicked(_ sender: NSButton) {
        guard sender.tag < renderedCodeBlocks.count else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(renderedCodeBlocks[sender.tag], forType: .string)
    }
}
