import AppKit
import WebKit
import AiTexStudioCore

// MARK: - Native WKWebView Overleaf Sign-In Window

@MainActor
final class OverleafSignInWindowController: NSWindowController, WKNavigationDelegate, WKUIDelegate {
    var onSignedIn: ((OverleafSession, [OverleafProject]?) -> Void)?

    private static let webDataStoreID = UUID(uuidString: "7B6E38D2-4A7C-4D31-9C25-8E3A54F2D901")!

    static func clearWebStore() {
        let store = WKWebsiteDataStore(forIdentifier: webDataStoreID)
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }

    private let serverField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "Sign in below (supports Email, Google, ORCID, IEEE & SSO). AiTexStudio connects automatically when your dashboard loads.")
    private let spinner = NSProgressIndicator()
    private var webView: WKWebView!
    private var currentBaseURL: String
    private var didCaptureSession = false
    private var isCapturing = false

    init(initialBaseURL: String = "https://www.overleaf.com") {
        self.currentBaseURL = OverleafSession.normalizeBaseURL(initialBaseURL)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign in to Overleaf — AiTexStudio"
        window.minSize = NSSize(width: 640, height: 500)
        window.center()
        super.init(window: window)
        setupUI()
        loadLoginPage()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        let topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let serverLbl = NSTextField(labelWithString: "Overleaf Server:")
        serverLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)

        serverField.stringValue = currentBaseURL
        serverField.placeholderString = "https://www.overleaf.com"
        serverField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        serverField.target = self
        serverField.action = #selector(goClicked)

        let goBtn = NSButton(title: "Load Login", target: self, action: #selector(goClicked))
        goBtn.bezelStyle = .rounded
        goBtn.controlSize = .small

        let reloadBtn = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Reload")!, target: self, action: #selector(reloadClicked))
        reloadBtn.bezelStyle = .rounded
        reloadBtn.controlSize = .small

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let topRow = NSStackView(views: [serverLbl, serverField, goBtn, reloadBtn, spinner])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(topRow)
        topBar.addSubview(statusLabel)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        // Dedicated persistent data store isolated to AiTexStudio (cleared on Sign Out)
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.webDataStoreID)
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent = OverleafClient.browserUserAgent
        webView.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(topBar)
        content.addSubview(sep)
        content.addSubview(webView)

        NSLayoutConstraint.activate([
            topRow.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 10),
            topRow.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            topRow.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),

            statusLabel.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 5),
            statusLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),

            topBar.topAnchor.constraint(equalTo: content.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            sep.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            webView.topAnchor.constraint(equalTo: sep.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
    }

    @objc private func goClicked() {
        currentBaseURL = OverleafSession.normalizeBaseURL(serverField.stringValue)
        serverField.stringValue = currentBaseURL
        didCaptureSession = false
        isCapturing = false
        loadLoginPage()
    }

    @objc private func reloadClicked() {
        webView.reload()
    }

    private func loadLoginPage() {
        guard let url = URL(string: "\(currentBaseURL)/login") else {
            statusLabel.stringValue = "Invalid Overleaf URL"
            return
        }
        statusLabel.stringValue = "Loading \(url.absoluteString)…"
        spinner.startAnimation(nil)
        webView.load(URLRequest(url: url))
    }

    // MARK: - WKUIDelegate (allows Google / ORCID / Institutional SSO popups in-window)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        spinner.startAnimation(nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimation(nil)
        if let url = webView.url {
            checkIfDashboardReached(url: url)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimation(nil)
        statusLabel.stringValue = "Navigation error: \(error.localizedDescription)"
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimation(nil)
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        statusLabel.stringValue = "Could not load Overleaf: \(error.localizedDescription)"
    }

    private func checkIfDashboardReached(url: URL) {
        guard !didCaptureSession, !isCapturing else { return }
        guard let targetHost = URL(string: currentBaseURL)?.host?.lowercased(),
              let actualHost = url.host?.lowercased() else { return }
        let hostMatches = (actualHost == targetHost) || ("www.\(actualHost)" == targetHost) || (actualHost == "www.\(targetHost)")
        guard hostMatches else { return }

        let path = url.path.lowercased()
        guard path == "/project" || path.hasPrefix("/project/") else { return }

        if let scheme = url.scheme {
            currentBaseURL = "\(scheme)://\(actualHost)" + (url.port.map { ":\($0)" } ?? "")
        }

        isCapturing = true
        statusLabel.stringValue = "Signed in! Verifying Overleaf session…"
        spinner.startAnimation(nil)
        captureAuthenticatedSession()
    }

    private func captureAuthenticatedSession() {
        let js = """
        (function() {
            function meta(name) {
                var el = document.querySelector('meta[name="' + name + '"]');
                return el ? el.getAttribute('content') : null;
            }
            return {
                csrf: meta('ol-csrfToken') || '',
                email: meta('ol-usersEmail') || '',
                user: meta('ol-user') || '',
                projectsBlob: meta('ol-prefetchedProjectsBlob') || '',
                legacyProjects: meta('ol-projects') || ''
            };
        })();
        """

        Task { @MainActor [weak self] in
            guard let self, !self.didCaptureSession else { return }
            defer {
                self.isCapturing = false
                self.spinner.stopAnimation(nil)
            }

            // Wait briefly for WKHTTPCookieStore to flush session cookies after navigation finishes
            var matchingCookies: [HTTPCookie] = []
            let host = URL(string: self.currentBaseURL)?.host?.lowercased() ?? "overleaf.com"
            for attempt in 0..<6 {
                let cookies = await self.webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                matchingCookies = cookies.filter { c in
                    let cd = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    return host == cd || host.hasSuffix("." + cd) || cd.hasSuffix("." + host)
                }
                let hasSessionCookie = matchingCookies.contains {
                    let n = $0.name.lowercased()
                    return n == "overleaf_session2" || n == "overleaf_session" || n == "sharelatex.sid" || n == "overleaf.sid"
                }
                if hasSessionCookie { break }
                if attempt < 5 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                }
            }

            let hasSessionCookie = matchingCookies.contains {
                let n = $0.name.lowercased()
                return n == "overleaf_session2" || n == "overleaf_session" || n == "sharelatex.sid" || n == "overleaf.sid"
            }
            guard hasSessionCookie else {
                self.statusLabel.stringValue = "Waiting for Overleaf session cookie… if already signed in, click Reload."
                return
            }

            let result = try? await self.webView.evaluateJavaScript(js)
            let dict = result as? [String: Any] ?? [:]
            let csrf = (dict["csrf"] as? String) ?? ""
            var email = (dict["email"] as? String) ?? ""
            if email.isEmpty, let userStr = dict["user"] as? String,
               let data = userStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let e = obj["email"] as? String {
                email = e
            }

            var projects: [OverleafProject]? = {
                let blob = (dict["projectsBlob"] as? String) ?? ""
                let legacy = (dict["legacyProjects"] as? String) ?? ""
                let raw = !blob.isEmpty ? blob : legacy
                guard !raw.isEmpty else { return nil }
                let fakeHTML = "<meta name=\"ol-prefetchedProjectsBlob\" content=\"\(raw.replacingOccurrences(of: "\"", with: "&quot;"))\">"
                return OverleafHTMLParser.extractProjects(from: fakeHTML)
            }()

            var session = OverleafSession(
                baseURL: self.currentBaseURL,
                email: email.isEmpty ? nil : email,
                csrfToken: csrf,
                cookies: matchingCookies.map(OverleafStoredCookie.init(from:))
            )

            // Self-verify the captured cookies via URLSession before closing, so we know sync/build will work immediately!
            let verifier = OverleafClient(session: session)
            if let verified = try? await verifier.fetchDashboard() {
                session = verified.updatedSession
                projects = verified.projects
            }

            self.didCaptureSession = true
            self.onSignedIn?(session, projects)
            self.close()
        }
    }
}

// MARK: - Optional Overleaf Git Token Clone Dialog (for Paid / Commons Git Bridge)

@MainActor
enum OverleafGitCloneDialog {
    static func prompt() -> (projectIDOrURL: String, gitToken: String, destination: URL)? {
        let alert = NSAlert()
        alert.messageText = "Clone Overleaf Project via Git Bridge"
        alert.informativeText = "Enter your Overleaf project ID (or https://git.overleaf.com/<ID>) and your Overleaf Git Authentication Token (from Account Settings → Git Integration)."
        alert.addButton(withTitle: "Choose Folder & Clone…")
        alert.addButton(withTitle: "Cancel")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 86))

        let idLabel = NSTextField(labelWithString: "Project ID / Git URL:")
        idLabel.frame = NSRect(x: 0, y: 62, width: 420, height: 18)
        idLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)

        let idField = NSTextField(frame: NSRect(x: 0, y: 38, width: 420, height: 22))
        idField.placeholderString = "https://git.overleaf.com/65a1b2c3d4e5f6..."

        let tokLabel = NSTextField(labelWithString: "Git Authentication Token (saved securely in Keychain):")
        tokLabel.frame = NSRect(x: 0, y: 20, width: 420, height: 16)
        tokLabel.font = NSFont.systemFont(ofSize: 11.5)
        tokLabel.textColor = .secondaryLabelColor

        let tokField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 22))
        tokField.placeholderString = "olp_..."
        tokField.stringValue = OverleafSessionStore.loadGitToken()

        container.addSubview(idLabel)
        container.addSubview(idField)
        container.addSubview(tokLabel)
        container.addSubview(tokField)
        alert.accessoryView = container

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let rawID = idField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = tokField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawID.isEmpty, !token.isEmpty else { return nil }

        let savePanel = NSSavePanel()
        savePanel.title = "Choose Local Folder Name for Cloned Overleaf Project"
        savePanel.prompt = "Clone Here"
        let defaultName = (rawID as NSString).lastPathComponent.isEmpty ? "OverleafProject" : (rawID as NSString).lastPathComponent
        savePanel.nameFieldStringValue = defaultName
        savePanel.directoryURL = ProjectModel.overleafWorkspacesDirectory
        guard savePanel.runModal() == .OK, let dest = savePanel.url else { return nil }
        return (rawID, token, dest)
    }
}
