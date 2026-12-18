import Foundation
import JavaScriptCore

public struct UserMacro: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case snippet = "Snippet"
        case javascript = "JavaScript"
    }

    public let id: UUID
    public var name: String
    public var kind: Kind
    public var body: String
    public var trigger: String
    public var description: String

    public init(
        id: UUID = UUID(),
        name: String,
        kind: Kind,
        body: String,
        trigger: String = "",
        description: String = ""
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.body = body
        self.trigger = trigger
        self.description = description
    }

    public static let builtInDefaults: [UserMacro] = [
        UserMacro(
            name: "Theorem + Proof",
            kind: .snippet,
            body: #"""
            \begin{theorem}[<#Theorem Title#>]
                \label{thm:<#label#>}
                <#Statement#>
            \end{theorem}
            \begin{proof}
                <#Proof details#>
            \end{proof}
            """#,
            trigger: "!thm",
            description: "Insert a labeled theorem and proof environment"
        ),
        UserMacro(
            name: "Two Subfigures",
            kind: .snippet,
            body: #"""
            \begin{figure}[htbp]
                \centering
                \begin{subfigure}[b]{0.48\linewidth}
                    \centering
                    \includegraphics[width=\linewidth]{<#fig_a#>}
                    \caption{<#Caption A#>}
                    \label{fig:<#label_a#>}
                \end{subfigure}
                \hfill
                \begin{subfigure}[b]{0.48\linewidth}
                    \centering
                    \includegraphics[width=\linewidth]{<#fig_b#>}
                    \caption{<#Caption B#>}
                    \label{fig:<#label_b#>}
                \end{subfigure}
                \caption{<#Overall caption#>}
                \label{fig:<#overall#>}
            \end{figure}
            """#,
            trigger: "!subfig",
            description: "Side-by-side subfigures (requires subcaption)"
        ),
        UserMacro(
            name: "Algorithm Block",
            kind: .snippet,
            body: #"""
            \begin{algorithm}[htbp]
                \caption{<#Algorithm Title#>}
                \label{alg:<#label#>}
                \begin{algorithmic}[1]
                    \Require <#Input#>
                    \Ensure <#Output#>
                    \For{$t = 1, \dots, T$}
                        \State <#Step#>
                    \EndFor
                    \State \Return <#Result#>
                \end{algorithmic}
            \end{algorithm}
            """#,
            trigger: "!alg",
            description: "Insert algorithm + algorithmic block"
        ),
        UserMacro(
            name: "Highlight Selection in Blue (JS)",
            kind: .javascript,
            body: """
            var sel = editor.selection || "<#text#>";
            editor.replaceSelection("\\\\textcolor{blue}{" + sel + "}");
            editor.status("Wrapped selection in blue highlight");
            """,
            description: "JavaScript macro wrapping selection in \\textcolor{blue}{...}"
        ),
        UserMacro(
            name: "Sort Selected Lines (JS)",
            kind: .javascript,
            body: """
            if (!editor.selection) {
                editor.status("Select multiple lines first");
            } else {
                var lines = editor.selection.split("\\n");
                lines.sort(function(a, b) { return a.localeCompare(b); });
                editor.replaceSelection(lines.join("\\n"));
                editor.status("Sorted " + lines.length + " lines");
            }
            """,
            description: "Alphabetically sort selected lines using JavaScriptCore"
        ),
        UserMacro(
            name: "Insert Revision Timestamp (JS)",
            kind: .javascript,
            body: """
            var d = new Date().toISOString().slice(0, 10);
            editor.insertText("% Revised: " + d + "\\n");
            """,
            description: "Insert an ISO date revision comment at cursor"
        )
    ]
}

public struct MacroExecutionResult: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case none
        case insertText(String)
        case replaceSelection(String)
        case replaceEntireDocument(String)
    }

    public let action: Action
    public let statusMessage: String?
    public let error: String?

    public init(action: Action = .none, statusMessage: String? = nil, error: String? = nil) {
        self.action = action
        self.statusMessage = statusMessage
        self.error = error
    }
}

/// Executes snippet macros and TeXstudio-style JavaScript macros via Apple's built-in JavaScriptCore.
public enum UserMacroEngine {
    public static func execute(
        macro: UserMacro,
        documentText: String,
        selection: String,
        line: Int,
        fileName: String
    ) -> MacroExecutionResult {
        switch macro.kind {
        case .snippet:
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            var expanded = macro.body
                .replacingOccurrences(of: "%DATE%", with: df.string(from: Date()))
                .replacingOccurrences(of: "%FILE%", with: fileName)
                .replacingOccurrences(of: "%SEL%", with: selection)
            // Support TeXstudio's %<placeholder%> syntax alongside <#placeholder#>
            if let rx = try? NSRegularExpression(pattern: #"%<([^%>]+)%>"#) {
                expanded = rx.stringByReplacingMatches(
                    in: expanded,
                    range: NSRange(location: 0, length: (expanded as NSString).length),
                    withTemplate: "<#$1#>"
                )
            }
            return MacroExecutionResult(action: .replaceSelection(expanded), statusMessage: "Ran macro '\(macro.name)'")

        case .javascript:
            return executeJavaScript(
                script: macro.body,
                macroName: macro.name,
                documentText: documentText,
                selection: selection,
                line: line,
                fileName: fileName
            )
        }
    }

    private static func executeJavaScript(
        script: String,
        macroName: String,
        documentText: String,
        selection: String,
        line: Int,
        fileName: String
    ) -> MacroExecutionResult {
        guard let ctx = JSContext() else {
            return MacroExecutionResult(error: "Unable to initialize JavaScriptCore context.")
        }

        var jsError: String?
        ctx.exceptionHandler = { _, exception in
            jsError = exception?.toString() ?? "Unknown JavaScript error"
        }

        var finalAction: MacroExecutionResult.Action = .none
        var statusMsg: String?

        let insertBlock: @convention(block) (String) -> Void = { text in
            finalAction = .insertText(text)
        }
        let replaceBlock: @convention(block) (String) -> Void = { text in
            finalAction = .replaceSelection(text)
        }
        let setTextBlock: @convention(block) (String) -> Void = { text in
            finalAction = .replaceEntireDocument(text)
        }
        let statusBlock: @convention(block) (String) -> Void = { msg in
            statusMsg = msg
        }

        let editorObj = JSValue(newObjectIn: ctx)!
        editorObj.setObject(documentText, forKeyedSubscript: "text" as NSString)
        editorObj.setObject(selection, forKeyedSubscript: "selection" as NSString)
        editorObj.setObject(line, forKeyedSubscript: "line" as NSString)
        editorObj.setObject(fileName, forKeyedSubscript: "fileName" as NSString)
        editorObj.setObject(unsafeBitCast(insertBlock, to: AnyObject.self), forKeyedSubscript: "insertText" as NSString)
        editorObj.setObject(unsafeBitCast(replaceBlock, to: AnyObject.self), forKeyedSubscript: "replaceSelection" as NSString)
        editorObj.setObject(unsafeBitCast(setTextBlock, to: AnyObject.self), forKeyedSubscript: "setText" as NSString)
        editorObj.setObject(unsafeBitCast(statusBlock, to: AnyObject.self), forKeyedSubscript: "status" as NSString)
        // TeXstudio compatibility alias: editor.write(...)
        editorObj.setObject(unsafeBitCast(replaceBlock, to: AnyObject.self), forKeyedSubscript: "write" as NSString)

        ctx.setObject(editorObj, forKeyedSubscript: "editor" as NSString)
        ctx.evaluateScript(script)

        if let err = jsError {
            return MacroExecutionResult(error: "Macro '\(macroName)' error: \(err)")
        }
        return MacroExecutionResult(action: finalAction, statusMessage: statusMsg ?? "Ran JS macro '\(macroName)'")
    }
}

/// Persistent storage for user macros and user-created LaTeX templates.
public enum UserMacroStore {
    private static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("AiTexStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var macrosFileURL: URL { appSupportDir.appendingPathComponent("macros.json") }
    public static var userTemplatesDir: URL {
        let dir = appSupportDir.appendingPathComponent("templates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func loadMacros(from url: URL = macrosFileURL) -> [UserMacro] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([UserMacro].self, from: data) else {
            return UserMacro.builtInDefaults
        }
        return decoded
    }

    public static func saveMacros(_ macros: [UserMacro], to url: URL = macrosFileURL) {
        if let data = try? JSONEncoder().encode(macros) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func saveUserTemplate(name: String, content: String, in dir: URL = userTemplatesDir) throws -> URL {
        let safeName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let finalName = safeName.isEmpty ? "Custom_Template" : safeName
        let fileURL = dir.appendingPathComponent("template_\(finalName).tex")
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }
}
