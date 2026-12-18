import AppKit
import UniformTypeIdentifiers
import AiTexStudioCore

/// Native macOS modal helpers: Go to Line, Rename Environment, and Insert Graphic with live preview.
@MainActor
enum LatexHelperDialogs {
    static func showGoToLine(currentLine: Int, maxLine: Int) -> Int? {
        let alert = NSAlert()
        alert.messageText = "Go to Line"
        alert.informativeText = "Enter a line number (1–\(max(1, maxLine))):"
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.stringValue = "\(currentLine)"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let val = Int(field.stringValue.trimmingCharacters(in: .whitespaces))
        return val.map { max(1, $0) }
    }

    static func showRenameEnvironment(currentName: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Rename Environment"
        alert.informativeText = "Rename both \\begin{\(currentName)} and \\end{\(currentName)} to:"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = currentName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func showInsertGraphic(baseDirectory: URL?) -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose Graphic to Insert"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.pdf, .png, .jpeg, .svg, .tiff, .gif]
        if let dir = baseDirectory { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return nil }

        let relPath = relativePath(from: baseDirectory, to: selectedURL)
        let defaultLabel = "fig:" + selectedURL.deletingPathExtension().lastPathComponent
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")

        let alert = NSAlert()
        alert.messageText = "Insert Graphic"
        alert.informativeText = "Configure figure options for \(selectedURL.lastPathComponent):"
        alert.addButton(withTitle: "Insert Figure")
        alert.addButton(withTitle: "Cancel")

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 8
        container.frame = NSRect(x: 0, y: 0, width: 340, height: 210)

        // Thumbnail preview if image is readable
        if let img = NSImage(contentsOf: selectedURL) {
            let preview = NSImageView(image: img)
            preview.imageScaling = .scaleProportionallyDown
            preview.wantsLayer = true
            preview.layer?.cornerRadius = 6
            preview.layer?.borderWidth = 0.5
            preview.layer?.borderColor = NSColor.separatorColor.cgColor
            preview.widthAnchor.constraint(equalToConstant: 330).isActive = true
            preview.heightAnchor.constraint(equalToConstant: 90).isActive = true
            container.addArrangedSubview(preview)
        }

        let widthField = NSTextField(string: "0.8\\linewidth")
        widthField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let captionField = NSTextField(string: selectedURL.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " "))
        captionField.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let labelField = NSTextField(string: defaultLabel)
        labelField.widthAnchor.constraint(equalToConstant: 230).isActive = true

        func row(_ title: String, _ view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: title)
            lbl.alignment = .right
            lbl.widthAnchor.constraint(equalToConstant: 70).isActive = true
            let r = NSStackView(views: [lbl, view])
            r.orientation = .horizontal
            r.spacing = 8
            return r
        }

        container.addArrangedSubview(row("Width:", widthField))
        container.addArrangedSubview(row("Caption:", captionField))
        container.addArrangedSubview(row("Label:", labelField))
        alert.accessoryView = container

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let widthSpec = widthField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let optArg = widthSpec.isEmpty ? "" : "[width=\(widthSpec)]"
        let caption = captionField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        return """
        \\begin{figure}[htbp]
            \\centering
            \\includegraphics\(optArg){\(relPath)}
            \\caption{\(caption)}
            \\label{\(label)}
        \\end{figure}
        """
    }

    private static func relativePath(from base: URL?, to target: URL) -> String {
        guard let base = base?.standardizedFileURL else { return target.lastPathComponent }
        let targetStd = target.standardizedFileURL
        let baseComps = base.pathComponents
        let targetComps = targetStd.pathComponents
        var common = 0
        while common < baseComps.count && common < targetComps.count && baseComps[common] == targetComps[common] {
            common += 1
        }
        let ups = Array(repeating: "..", count: max(0, baseComps.count - common))
        let downs = targetComps[common...]
        let combined = (ups + downs).joined(separator: "/")
        return combined.isEmpty ? target.lastPathComponent : combined
    }
}
