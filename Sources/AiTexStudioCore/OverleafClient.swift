import Foundation
import Security

// MARK: - Overleaf Data Models

public struct OverleafStoredCookie: Codable, Equatable, Sendable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String
    public let isSecure: Bool
    public let isHTTPOnly: Bool
    public let expiresDate: Date?

    public init(
        name: String,
        value: String,
        domain: String,
        path: String = "/",
        isSecure: Bool = true,
        isHTTPOnly: Bool = true,
        expiresDate: Date? = nil
    ) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.isSecure = isSecure
        self.isHTTPOnly = isHTTPOnly
        self.expiresDate = expiresDate
    }

    public init(from cookie: HTTPCookie) {
        self.name = cookie.name
        self.value = cookie.value
        self.domain = cookie.domain
        self.path = cookie.path
        self.isSecure = cookie.isSecure
        self.isHTTPOnly = cookie.isHTTPOnly
        self.expiresDate = cookie.expiresDate
    }

    public func toHTTPCookie() -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]
        if isSecure { props[.secure] = "TRUE" }
        if let exp = expiresDate { props[.expires] = exp }
        return HTTPCookie(properties: props)
    }
}

public struct OverleafSession: Codable, Equatable, Sendable {
    public var baseURL: String
    public var email: String?
    public var csrfToken: String
    public var cookies: [OverleafStoredCookie]
    public var savedAt: Date

    public init(
        baseURL: String = "https://www.overleaf.com",
        email: String? = nil,
        csrfToken: String,
        cookies: [OverleafStoredCookie],
        savedAt: Date = Date()
    ) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.email = email
        self.csrfToken = csrfToken
        self.cookies = cookies
        self.savedAt = savedAt
    }

    public static func normalizeBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "https://www.overleaf.com" }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "https://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    public var hostDisplayName: String {
        URL(string: baseURL)?.host ?? baseURL
    }
}

public struct OverleafProject: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let lastUpdated: String?
    public let accessLevel: String?
    public let ownerEmail: String?
    public let archived: Bool
    public let trashed: Bool

    public init(
        id: String,
        name: String,
        lastUpdated: String? = nil,
        accessLevel: String? = nil,
        ownerEmail: String? = nil,
        archived: Bool = false,
        trashed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.lastUpdated = lastUpdated
        self.accessLevel = accessLevel
        self.ownerEmail = ownerEmail
        self.archived = archived
        self.trashed = trashed
    }
}

public struct OverleafDocRef: Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct OverleafFileRef: Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct OverleafFolder: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public var folders: [OverleafFolder]
    public var docs: [OverleafDocRef]
    public var fileRefs: [OverleafFileRef]

    public init(
        id: String,
        name: String,
        folders: [OverleafFolder] = [],
        docs: [OverleafDocRef] = [],
        fileRefs: [OverleafFileRef] = []
    ) {
        self.id = id
        self.name = name
        self.folders = folders
        self.docs = docs
        self.fileRefs = fileRefs
    }
}

public struct OverleafProjectTree: Codable, Equatable, Sendable {
    public var rootFolder: OverleafFolder
    public var rootDocID: String?
    public var compiler: String?

    public init(rootFolder: OverleafFolder, rootDocID: String? = nil, compiler: String? = nil) {
        self.rootFolder = rootFolder
        self.rootDocID = rootDocID
        self.compiler = compiler
    }

    /// Finds the relative path of `rootDocID` inside `rootFolder`, if present.
    public func rootDocRelativePath() -> String? {
        guard let targetID = rootDocID else { return nil }
        return findDocPath(id: targetID, in: rootFolder, prefix: "")
    }

    private func findDocPath(id: String, in folder: OverleafFolder, prefix: String) -> String? {
        for doc in folder.docs where doc.id == id {
            return prefix.isEmpty ? doc.name : "\(prefix)/\(doc.name)"
        }
        for sub in folder.folders {
            let subPrefix = prefix.isEmpty ? sub.name : "\(prefix)/\(sub.name)"
            if let found = findDocPath(id: id, in: sub, prefix: subPrefix) {
                return found
            }
        }
        return nil
    }

    /// Looks up a remote entity (doc or file) by relative path (case-insensitive folder matching).
    public func findEntity(relativePath: String) -> (entityType: String, id: String)? {
        let parts = relativePath.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard let fileName = parts.last else { return nil }
        var cur = rootFolder
        for dir in parts.dropLast() {
            guard let next = cur.folders.first(where: { $0.name.lowercased() == dir.lowercased() }) else {
                return nil
            }
            cur = next
        }
        if let doc = cur.docs.first(where: { $0.name == fileName }) {
            return ("doc", doc.id)
        }
        if let file = cur.fileRefs.first(where: { $0.name == fileName }) {
            return ("file", file.id)
        }
        return nil
    }

    /// Resolves an existing folder ID for directory components, or returns the deepest existing folder and remaining path components to create.
    public func resolveFolderPath(_ dirComponents: [String]) -> (folderID: String, remainingToCreate: [String]) {
        var cur = rootFolder
        for (idx, part) in dirComponents.enumerated() {
            if let match = cur.folders.first(where: { $0.name.lowercased() == part.lowercased() }) {
                cur = match
            } else {
                return (cur.id, Array(dirComponents[idx...]))
            }
        }
        return (cur.id, [])
    }

    /// Inserts a newly created remote subfolder into the cached local tree.
    public mutating func insertFolder(_ newFolder: OverleafFolder, underParentID parentID: String) {
        _ = insertFolderRecursive(newFolder, parentID: parentID, in: &rootFolder)
    }

    private func insertFolderRecursive(_ newFolder: OverleafFolder, parentID: String, in current: inout OverleafFolder) -> Bool {
        if current.id == parentID {
            if !current.folders.contains(where: { $0.id == newFolder.id }) {
                current.folders.append(newFolder)
            }
            return true
        }
        for i in current.folders.indices {
            if insertFolderRecursive(newFolder, parentID: parentID, in: &current.folders[i]) {
                return true
            }
        }
        return false
    }
}

/// Persisted inside a synced local project folder as `.aitexstudio-overleaf.json`.
public struct OverleafProjectBinding: Codable, Equatable, Sendable {
    public static let metadataFileName = ".aitexstudio-overleaf.json"

    public let projectID: String
    public var projectName: String
    public var baseURL: String
    public var rootDocPath: String?
    public var lastSyncedAt: Date
    public var autoPushOnSave: Bool
    public var compileOnOverleaf: Bool

    public init(
        projectID: String,
        projectName: String,
        baseURL: String = "https://www.overleaf.com",
        rootDocPath: String? = nil,
        lastSyncedAt: Date = Date(),
        autoPushOnSave: Bool = true,
        compileOnOverleaf: Bool = true
    ) {
        self.projectID = projectID
        self.projectName = projectName
        self.baseURL = OverleafSession.normalizeBaseURL(baseURL)
        self.rootDocPath = rootDocPath
        self.lastSyncedAt = lastSyncedAt
        self.autoPushOnSave = autoPushOnSave
        self.compileOnOverleaf = compileOnOverleaf
    }

    public var webURL: URL? {
        URL(string: "\(baseURL)/project/\(projectID)")
    }

    public static func load(from directory: URL) -> OverleafProjectBinding? {
        let url = directory.appendingPathComponent(metadataFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OverleafProjectBinding.self, from: data)
    }

    public func save(to directory: URL) {
        let url = directory.appendingPathComponent(Self.metadataFileName)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

public struct OverleafCompileOutputFile: Codable, Equatable, Sendable {
    public let path: String
    public let url: String
    public let type: String

    public init(path: String, url: String, type: String) {
        self.path = path
        self.url = url
        self.type = type
    }
}

public struct OverleafCompileResponse: Codable, Equatable, Sendable {
    public let status: String
    public let outputFiles: [OverleafCompileOutputFile]?
    public let compileGroup: String?
    public let clsiServerId: String?

    public init(
        status: String,
        outputFiles: [OverleafCompileOutputFile]? = nil,
        compileGroup: String? = nil,
        clsiServerId: String? = nil
    ) {
        self.status = status
        self.outputFiles = outputFiles
        self.compileGroup = compileGroup
        self.clsiServerId = clsiServerId
    }

    /// Builds the full authenticated download URL for an output artifact, preserving `compileGroup` and `clsiserverid`.
    public func resolvedURL(for file: OverleafCompileOutputFile, baseURL: String) -> URL? {
        let raw = (file.url.hasPrefix("http://") || file.url.hasPrefix("https://"))
            ? file.url
            : OverleafSession.normalizeBaseURL(baseURL) + (file.url.hasPrefix("/") ? file.url : "/" + file.url)
        guard var comps = URLComponents(string: raw) else { return nil }
        var items = comps.queryItems ?? []
        if let cg = compileGroup, !cg.isEmpty, !items.contains(where: { $0.name == "compileGroup" }) {
            items.append(URLQueryItem(name: "compileGroup", value: cg))
        }
        if let cs = clsiServerId, !cs.isEmpty, !items.contains(where: { $0.name.lowercased() == "clsiserverid" }) {
            items.append(URLQueryItem(name: "clsiserverid", value: cs))
        }
        comps.queryItems = items.isEmpty ? nil : items
        return comps.url
    }
}

public struct OverleafCompileResult: Sendable {
    public let status: String
    public let succeeded: Bool
    public let duration: TimeInterval
    public let pdfURL: URL?
    public let synctexURL: URL?
    public let logText: String
    public let diagnostics: [LatexDiagnostic]

    public init(
        status: String,
        succeeded: Bool,
        duration: TimeInterval,
        pdfURL: URL?,
        synctexURL: URL?,
        logText: String,
        diagnostics: [LatexDiagnostic]
    ) {
        self.status = status
        self.succeeded = succeeded
        self.duration = duration
        self.pdfURL = pdfURL
        self.synctexURL = synctexURL
        self.logText = logText
        self.diagnostics = diagnostics
    }
}

public enum OverleafError: LocalizedError, Sendable {
    case notSignedIn
    case sessionExpired
    case rateLimited
    case invalidURL(String)
    case httpError(Int, String)
    case parseError(String)
    case realtimeError(String)
    case uploadFailed(String)
    case compileFailed(String)
    case zipExtractionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in to Overleaf. Click Sign in to Overleaf first."
        case .sessionExpired: return "Overleaf session expired. Please sign in to Overleaf again."
        case .rateLimited: return "Overleaf rate limit reached. Please wait a moment and try again."
        case .invalidURL(let s): return "Invalid Overleaf URL: \(s)"
        case .httpError(let code, let msg): return "Overleaf returned HTTP \(code): \(msg)"
        case .parseError(let msg): return "Could not parse Overleaf response: \(msg)"
        case .realtimeError(let msg): return "Overleaf real-time sync error: \(msg)"
        case .uploadFailed(let msg): return "Overleaf upload failed: \(msg)"
        case .compileFailed(let msg): return "Overleaf compile failed: \(msg)"
        case .zipExtractionFailed(let msg): return "Failed to unpack Overleaf project ZIP: \(msg)"
        }
    }
}

// MARK: - Persistence for Overleaf Session (0600 owner-only) & Git Token

public enum OverleafSessionStore {
    private static let service = "com.qingyaoai.AiTexStudio.overleaf"
    private static let sessionAccount = "overleaf-web-session"
    private static let gitTokenAccount = "overleaf-git-token"

    public static var sessionFileURL: URL {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = appSup.appendingPathComponent("AiTexStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("overleaf-session.json")
    }

    public static func saveSession(_ session: OverleafSession, to url: URL = sessionFileURL) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func loadSession(from url: URL = sessionFileURL) -> OverleafSession? {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(OverleafSession.self, from: data) {
            return decoded
        }
        return nil
    }

    public static func clearSession(at url: URL = sessionFileURL) {
        try? FileManager.default.removeItem(at: url)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func saveGitToken(_ token: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: gitTokenAccount
        ]
        SecItemDelete(query as CFDictionary)
        guard !token.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(add as CFDictionary, nil)
    }

    public static func loadGitToken() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: gitTokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else { return "" }
        return token
    }
}

// MARK: - Explicit Thread-Safe HTTP Cookie Jar (avoids Foundation HTTPCookieStorage() nil-store bug)

public final class OverleafCookieJar: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: OverleafStoredCookie] = [:]

    public init(cookies: [OverleafStoredCookie] = []) {
        for c in cookies {
            let key = Self.storageKey(domain: c.domain, path: c.path, name: c.name)
            entries[key] = c
        }
    }

    private static func storageKey(domain: String, path: String, name: String) -> String {
        "\(domain.lowercased())|\(path)|\(name)"
    }

    public func allCookies(now: Date = Date()) -> [OverleafStoredCookie] {
        lock.lock()
        defer { lock.unlock() }
        return entries.values.filter { c in
            if let exp = c.expiresDate, exp <= now { return false }
            return true
        }
    }

    public func upsert(_ cookie: OverleafStoredCookie, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        let key = Self.storageKey(domain: cookie.domain, path: cookie.path, name: cookie.name)
        if let exp = cookie.expiresDate, exp <= now {
            entries.removeValue(forKey: key)
        } else {
            entries[key] = cookie
        }
    }

    public func absorbResponse(_ response: HTTPURLResponse, url: URL) {
        var stringHeaders: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                stringHeaders[ks] = vs
            }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        guard !parsed.isEmpty else { return }
        let now = Date()
        for httpCookie in parsed {
            upsert(OverleafStoredCookie(from: httpCookie), now: now)
        }
    }

    public func cookieHeader(for url: URL, now: Date = Date()) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let isHTTPS = (url.scheme?.lowercased() == "https")
        let reqPath = url.path.isEmpty ? "/" : url.path

        lock.lock()
        let snapshot = Array(entries.values)
        lock.unlock()

        var matched: [OverleafStoredCookie] = []
        for c in snapshot {
            if let exp = c.expiresDate, exp <= now { continue }
            if c.isSecure && !isHTTPS { continue }
            guard Self.domainMatches(cookieDomain: c.domain, requestHost: host) else { continue }
            guard Self.pathMatches(cookiePath: c.path, requestPath: reqPath) else { continue }
            matched.append(c)
        }
        guard !matched.isEmpty else { return nil }

        // Most specific path/domain first; deduplicate by cookie name
        matched.sort { a, b in
            if a.path.count != b.path.count { return a.path.count > b.path.count }
            return a.domain.count > b.domain.count
        }
        var seen: Set<String> = []
        var pairs: [String] = []
        for c in matched {
            if seen.insert(c.name).inserted {
                pairs.append("\(c.name)=\(c.value)")
            }
        }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }

    public static func domainMatches(cookieDomain: String, requestHost: String) -> Bool {
        let cd = cookieDomain.lowercased()
        let rh = requestHost.lowercased()
        if cd.hasPrefix(".") {
            let bare = String(cd.dropFirst())
            return rh == bare || rh.hasSuffix("." + bare)
        }
        return rh == cd || rh.hasSuffix("." + cd)
    }

    public static func pathMatches(cookiePath: String, requestPath: String) -> Bool {
        if cookiePath.isEmpty || cookiePath == "/" { return true }
        if requestPath == cookiePath { return true }
        if requestPath.hasPrefix(cookiePath) {
            if cookiePath.hasSuffix("/") { return true }
            let nextIdx = requestPath.index(requestPath.startIndex, offsetBy: cookiePath.count)
            return requestPath[nextIdx] == "/"
        }
        return false
    }
}

private final class OverleafRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let cookieJar: OverleafCookieJar
    private let allowedHost: String

    init(cookieJar: OverleafCookieJar, baseURL: String) {
        self.cookieJar = cookieJar
        self.allowedHost = URL(string: baseURL)?.host?.lowercased() ?? "overleaf.com"
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let prevURL = response.url ?? task.currentRequest?.url {
            cookieJar.absorbResponse(response, url: prevURL)
        }
        var nextReq = request
        if let nextURL = nextReq.url, let nextHost = nextURL.host?.lowercased() {
            let sameDomain = OverleafCookieJar.domainMatches(cookieDomain: allowedHost, requestHost: nextHost)
                || OverleafCookieJar.domainMatches(cookieDomain: nextHost, requestHost: allowedHost)
            if sameDomain, let header = cookieJar.cookieHeader(for: nextURL) {
                nextReq.setValue(header, forHTTPHeaderField: "Cookie")
            } else {
                nextReq.setValue(nil, forHTTPHeaderField: "Cookie")
                nextReq.setValue(nil, forHTTPHeaderField: "X-Csrf-Token")
            }
        }
        completionHandler(nextReq)
    }
}

// MARK: - Pure HTML & Socket.IO Parsers (Zero Third-Party Dependencies)

public enum OverleafHTMLParser {
    /// Decodes standard HTML named and numeric character entities (`&quot;`, `&amp;`, `&#39;`, `&#x27;`, etc.).
    public static func decodeHTMLEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var out = ""
        out.reserveCapacity(input.count)
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i] == "&" {
                var j = i + 1
                while j < chars.count && j - i <= 12 && chars[j] != ";" && chars[j] != "&" {
                    j += 1
                }
                if j < chars.count && chars[j] == ";" {
                    let entity = String(chars[(i + 1)..<j])
                    if let decoded = decodeSingleEntity(entity) {
                        out.append(decoded)
                        i = j + 1
                        continue
                    }
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    private static func decodeSingleEntity(_ entity: String) -> String? {
        switch entity {
        case "quot": return "\""
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "apos": return "'"
        case "nbsp": return " "
        default:
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                if let code = UInt32(entity.dropFirst(2), radix: 16), let scalar = UnicodeScalar(code) {
                    return String(scalar)
                }
            } else if entity.hasPrefix("#") {
                if let code = UInt32(entity.dropFirst(1), radix: 10), let scalar = UnicodeScalar(code) {
                    return String(scalar)
                }
            }
            return nil
        }
    }

    /// Extracts the decoded `content` attribute of `<meta name="<metaName>" content="...">` regardless of attribute order or quote style.
    public static func extractMetaContent(named metaName: String, from html: String) -> String? {
        let lowerHTML = html.lowercased()
        let lowerTarget = metaName.lowercased()
        var searchStart = lowerHTML.startIndex

        while let metaRange = lowerHTML.range(of: "<meta", range: searchStart..<lowerHTML.endIndex) {
            guard let closeIdx = lowerHTML[metaRange.upperBound...].firstIndex(of: ">") else { break }
            let tagSlice = String(html[metaRange.lowerBound...closeIdx])
            searchStart = lowerHTML.index(after: closeIdx)

            let attrs = parseTagAttributes(tagSlice)
            if let nameVal = attrs["name"], nameVal.lowercased() == lowerTarget, let contentVal = attrs["content"] {
                return decodeHTMLEntities(contentVal)
            }
        }
        return nil
    }

    private static func parseTagAttributes(_ tag: String) -> [String: String] {
        var result: [String: String] = [:]
        let chars = Array(tag)
        var i = 0
        // Skip "<meta"
        while i < chars.count && !chars[i].isWhitespace && chars[i] != ">" { i += 1 }
        while i < chars.count {
            while i < chars.count && (chars[i].isWhitespace || chars[i] == "/" || chars[i] == ">") { i += 1 }
            if i >= chars.count { break }
            let nameStart = i
            while i < chars.count && !chars[i].isWhitespace && chars[i] != "=" && chars[i] != ">" { i += 1 }
            let attrName = String(chars[nameStart..<i]).lowercased()
            while i < chars.count && chars[i].isWhitespace { i += 1 }
            guard i < chars.count && chars[i] == "=" else { continue }
            i += 1
            while i < chars.count && chars[i].isWhitespace { i += 1 }
            guard i < chars.count else { break }

            let quote = chars[i]
            if quote == "\"" || quote == "'" {
                i += 1
                let valStart = i
                while i < chars.count && chars[i] != quote { i += 1 }
                result[attrName] = String(chars[valStart..<i])
                if i < chars.count { i += 1 }
            } else {
                let valStart = i
                while i < chars.count && !chars[i].isWhitespace && chars[i] != ">" { i += 1 }
                result[attrName] = String(chars[valStart..<i])
            }
        }
        return result
    }

    public static func extractCSRFToken(from html: String) -> String? {
        extractMetaContent(named: "ol-csrfToken", from: html)
    }

    public static func extractUserEmail(from html: String) -> String? {
        if let direct = extractMetaContent(named: "ol-usersEmail", from: html), !direct.isEmpty {
            return direct
        }
        if let userBlob = extractMetaContent(named: "ol-user", from: html),
           let data = userBlob.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let email = obj["email"] as? String, !email.isEmpty {
            return email
        }
        return nil
    }

    /// Parses Overleaf's project list from either `ol-prefetchedProjectsBlob` (current) or `ol-projects` (legacy).
    public static func extractProjects(from html: String, includeArchivedOrTrashed: Bool = false) -> [OverleafProject]? {
        let rawJSON = extractMetaContent(named: "ol-prefetchedProjectsBlob", from: html)
            ?? extractMetaContent(named: "ol-projects", from: html)
        guard let jsonStr = rawJSON, let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        let rawArray: [[String: Any]]
        if let dict = parsed as? [String: Any], let arr = dict["projects"] as? [[String: Any]] {
            rawArray = arr
        } else if let arr = parsed as? [[String: Any]] {
            rawArray = arr
        } else {
            return nil
        }

        var projects: [OverleafProject] = []
        for item in rawArray {
            guard let id = (item["id"] as? String) ?? (item["_id"] as? String),
                  let name = item["name"] as? String else { continue }
            let archived = (item["archived"] as? Bool) ?? false
            let trashed = (item["trashed"] as? Bool) ?? false
            if !includeArchivedOrTrashed && (archived || trashed) { continue }

            let ownerEmail = (item["owner"] as? [String: Any])?["email"] as? String
            projects.append(OverleafProject(
                id: id,
                name: name,
                lastUpdated: item["lastUpdated"] as? String,
                accessLevel: item["accessLevel"] as? String,
                ownerEmail: ownerEmail,
                archived: archived,
                trashed: trashed
            ))
        }
        return projects
    }
}

public enum OverleafRealtimeParser {
    /// Splits a Socket.IO 0.9 `xhr-polling` response body into individual packets.
    /// Multi-packet frames use `\u{FFFD}<length>\u{FFFD}<packet>...`.
    public static func decodePackets(from body: String) -> [String] {
        guard !body.isEmpty else { return [] }
        let sep: Character = "\u{FFFD}"
        if body.first == sep {
            let parts = body.split(separator: sep, omittingEmptySubsequences: false).map(String.init)
            var packets: [String] = []
            var idx = 2
            while idx < parts.count {
                packets.append(parts[idx])
                idx += 2
            }
            return packets
        }
        return [body]
    }

    public enum SocketEvent: Equatable, Sendable {
        case heartbeat
        case joinProject(OverleafProjectTree)
        case connectionRejected(String)
        case protocolError(String)
        case disconnected
        case ignored
    }

    public static func parsePacket(_ packet: String) -> SocketEvent {
        let fields = splitMax(packet, separator: ":", maxSplits: 3)
        guard let kind = fields.first else { return .ignored }
        let data = fields.count >= 4 ? fields[3] : ""
        switch kind {
        case "2":
            return .heartbeat
        case "0":
            return .disconnected
        case "7":
            return .protocolError(data.isEmpty ? packet : data)
        case "5":
            guard let jsonData = data.data(using: .utf8),
                  let eventObj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let name = eventObj["name"] as? String else {
                return .ignored
            }
            let args = eventObj["args"] as? [Any] ?? []
            if name == "joinProjectResponse",
               let first = args.first as? [String: Any],
               let proj = first["project"] as? [String: Any],
               let tree = parseProjectTree(from: proj) {
                return .joinProject(tree)
            }
            if name == "connectionRejected" {
                let msg = (args.first as? [String: Any])?["message"] as? String
                    ?? (args.first as? String)
                    ?? "Connection rejected by Overleaf"
                return .connectionRejected(msg)
            }
            return .ignored
        default:
            return .ignored
        }
    }

    public static func parseProjectTree(from projectDict: [String: Any]) -> OverleafProjectTree? {
        guard let rootArr = projectDict["rootFolder"] as? [[String: Any]],
              let rootObj = rootArr.first,
              let rootFolder = parseFolder(from: rootObj) else {
            return nil
        }
        let rootDocID = projectDict["rootDoc_id"] as? String
        let compiler = projectDict["compiler"] as? String
        return OverleafProjectTree(rootFolder: rootFolder, rootDocID: rootDocID, compiler: compiler)
    }

    public static func parseFolder(from dict: [String: Any]) -> OverleafFolder? {
        guard let id = dict["_id"] as? String else { return nil }
        let name = (dict["name"] as? String) ?? "rootFolder"
        let subFolders = (dict["folders"] as? [[String: Any]] ?? []).compactMap(parseFolder(from:))
        let docs: [OverleafDocRef] = (dict["docs"] as? [[String: Any]] ?? []).compactMap { d in
            guard let did = d["_id"] as? String, let dname = d["name"] as? String else { return nil }
            return OverleafDocRef(id: did, name: dname)
        }
        let files: [OverleafFileRef] = (dict["fileRefs"] as? [[String: Any]] ?? []).compactMap { f in
            guard let fid = f["_id"] as? String, let fname = f["name"] as? String else { return nil }
            return OverleafFileRef(id: fid, name: fname)
        }
        return OverleafFolder(id: id, name: name, folders: subFolders, docs: docs, fileRefs: files)
    }

    private static func splitMax(_ s: String, separator: Character, maxSplits: Int) -> [String] {
        var result: [String] = []
        var curStart = s.startIndex
        var splits = 0
        var i = s.startIndex
        while i < s.endIndex && splits < maxSplits {
            if s[i] == separator {
                result.append(String(s[curStart..<i]))
                i = s.index(after: i)
                curStart = i
                splits += 1
            } else {
                i = s.index(after: i)
            }
        }
        result.append(String(s[curStart..<s.endIndex]))
        return result
    }
}

// MARK: - Authenticated Overleaf HTTP + Socket.IO Client

public actor OverleafClient {
    public static let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private var session: OverleafSession
    private let cookieJar: OverleafCookieJar
    private let redirectDelegate: OverleafRedirectDelegate
    private let urlSession: URLSession

    private static let rateLimitWaitsSec: [UInt64] = [2, 5, 10]

    public init(session: OverleafSession) {
        self.session = session
        let jar = OverleafCookieJar(cookies: session.cookies)
        self.cookieJar = jar
        let delegate = OverleafRedirectDelegate(cookieJar: jar, baseURL: session.baseURL)
        self.redirectDelegate = delegate

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        self.urlSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    public func currentSessionSnapshot() -> OverleafSession {
        var updated = session
        let latest = cookieJar.allCookies()
        if !latest.isEmpty {
            updated.cookies = latest
        }
        return updated
    }

    private func makeURL(_ path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let base = session.baseURL
        let full = path.hasPrefix("http://") || path.hasPrefix("https://")
            ? path
            : base + (path.hasPrefix("/") ? path : "/" + path)
        guard var comps = URLComponents(string: full) else {
            throw OverleafError.invalidURL(full)
        }
        if !queryItems.isEmpty {
            var existing = comps.queryItems ?? []
            existing.append(contentsOf: queryItems)
            comps.queryItems = existing
        }
        guard let url = comps.url else { throw OverleafError.invalidURL(full) }
        return url
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var req = request
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        }
        if let url = req.url, let cookieHeader = cookieJar.cookieHeader(for: url) {
            req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        let method = (req.httpMethod ?? "GET").uppercased()
        if let base = URL(string: session.baseURL) {
            // Only send Origin on non-GET state-changing requests (matching real browsers)
            if method != "GET" && method != "HEAD" && req.value(forHTTPHeaderField: "Origin") == nil {
                req.setValue(session.baseURL, forHTTPHeaderField: "Origin")
            }
            if req.value(forHTTPHeaderField: "Referer") == nil {
                req.setValue(base.appendingPathComponent("project").absoluteString, forHTTPHeaderField: "Referer")
            }
        }

        for waitSec in Self.rateLimitWaitsSec {
            let (data, resp) = try await urlSession.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw OverleafError.httpError(0, "Non-HTTP response")
            }
            if let finalURL = http.url ?? req.url {
                cookieJar.absorbResponse(http, url: finalURL)
            }
            if http.statusCode != 429 {
                return (data, http)
            }
            try await Task.sleep(nanoseconds: waitSec * 1_000_000_000)
            if let url = req.url, let cookieHeader = cookieJar.cookieHeader(for: url) {
                req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }
        }

        let (data, resp) = try await urlSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw OverleafError.httpError(0, "Non-HTTP response")
        }
        if let finalURL = http.url ?? req.url {
            cookieJar.absorbResponse(http, url: finalURL)
        }
        if http.statusCode == 429 {
            throw OverleafError.rateLimited
        }
        return (data, http)
    }

    private func isLoginRedirect(_ response: HTTPURLResponse) -> Bool {
        if response.statusCode == 401 { return true }
        if let path = response.url?.path.lowercased(), path.hasPrefix("/login") { return true }
        return false
    }

    // MARK: - Dashboard & Project List

    public func fetchDashboard() async throws -> (projects: [OverleafProject], updatedSession: OverleafSession) {
        let url = try makeURL("/project")
        let req = URLRequest(url: url)
        let (data, http) = try await performRequest(req)
        if isLoginRedirect(http) { throw OverleafError.sessionExpired }
        guard (200..<300).contains(http.statusCode) else {
            throw OverleafError.httpError(http.statusCode, "Failed to load Overleaf dashboard")
        }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw OverleafError.parseError("Unreadable dashboard HTML")
        }
        if let csrf = OverleafHTMLParser.extractCSRFToken(from: html), !csrf.isEmpty {
            session.csrfToken = csrf
        }
        if let email = OverleafHTMLParser.extractUserEmail(from: html), !email.isEmpty {
            session.email = email
        }
        guard let projects = OverleafHTMLParser.extractProjects(from: html) else {
            if html.lowercased().contains("/login") && html.lowercased().contains("password") {
                throw OverleafError.sessionExpired
            }
            throw OverleafError.parseError("Could not find Overleaf project list on dashboard")
        }
        let snap = currentSessionSnapshot()
        session = snap
        return (projects, snap)
    }

    /// Ensures a fresh CSRF token is loaded for the given project before state-changing POST/DELETE requests.
    public func refreshProjectCSRF(projectID: String) async throws -> String {
        let url = try makeURL("/project/\(projectID)")
        let (data, http) = try await performRequest(URLRequest(url: url))
        if isLoginRedirect(http) { throw OverleafError.sessionExpired }
        if let html = String(data: data, encoding: .utf8),
           let csrf = OverleafHTMLParser.extractCSRFToken(from: html), !csrf.isEmpty {
            session.csrfToken = csrf
            return csrf
        }
        if !session.csrfToken.isEmpty { return session.csrfToken }
        throw OverleafError.sessionExpired
    }

    // MARK: - Download & Extract Project ZIP

    public func downloadProjectZip(projectID: String) async throws -> Data {
        let url = try makeURL("/project/\(projectID)/download/zip")
        let (data, http) = try await performRequest(URLRequest(url: url))
        if isLoginRedirect(http) { throw OverleafError.sessionExpired }
        guard (200..<300).contains(http.statusCode) else {
            throw OverleafError.httpError(http.statusCode, "Failed to download Overleaf project ZIP")
        }
        return data
    }

    public static func extractZip(_ zipData: Data, into destinationDirectory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let tmpZip = fm.temporaryDirectory.appendingPathComponent("aitexstudio-ol-\(UUID().uuidString).zip")
        try zipData.write(to: tmpZip, options: .atomic)
        defer { try? fm.removeItem(at: tmpZip) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-xk", tmpZip.path, destinationDirectory.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "ditto failed"
            throw OverleafError.zipExtractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - Real-Time Socket.IO Handshake (Fetch Remote File Tree)

    public func fetchProjectTree(projectID: String) async throws -> OverleafProjectTree {
        let nowMs = String(Int(Date().timeIntervalSince1970 * 1000))
        let handshakeURL = try makeURL("/socket.io/1/", queryItems: [
            URLQueryItem(name: "t", value: nowMs),
            URLQueryItem(name: "projectId", value: projectID)
        ])
        let (hsData, hsResp) = try await performRequest(URLRequest(url: handshakeURL))
        if isLoginRedirect(hsResp) { throw OverleafError.sessionExpired }
        guard (200..<300).contains(hsResp.statusCode),
              let hsText = String(data: hsData, encoding: .utf8) else {
            throw OverleafError.realtimeError("Socket.IO handshake returned HTTP \(hsResp.statusCode)")
        }
        let hsParts = hsText.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard hsParts.count >= 4 else {
            throw OverleafError.realtimeError("Unexpected Socket.IO handshake response")
        }
        let sid = hsParts[0]
        let transports = hsParts[3].split(separator: ",").map(String.init)
        guard transports.contains("xhr-polling") else {
            throw OverleafError.realtimeError("Overleaf server did not offer xhr-polling transport")
        }

        let pollBasePath = "/socket.io/1/xhr-polling/\(sid)"
        defer {
            Task { [weak self] in
                guard let self else { return }
                let t = String(Int(Date().timeIntervalSince1970 * 1000))
                if let discURL = try? await self.makeURL(pollBasePath, queryItems: [
                    URLQueryItem(name: "t", value: t),
                    URLQueryItem(name: "disconnect", value: "1")
                ]) {
                    _ = try? await self.performRequest(URLRequest(url: discURL))
                }
            }
        }

        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            let t = String(Int(Date().timeIntervalSince1970 * 1000))
            let pollURL = try makeURL(pollBasePath, queryItems: [URLQueryItem(name: "t", value: t)])
            let (pollData, pollResp) = try await performRequest(URLRequest(url: pollURL))
            if isLoginRedirect(pollResp) { throw OverleafError.sessionExpired }
            guard (200..<300).contains(pollResp.statusCode) else {
                throw OverleafError.realtimeError("Socket.IO poll failed with HTTP \(pollResp.statusCode)")
            }
            let body = String(data: pollData, encoding: .utf8) ?? ""
            for packet in OverleafRealtimeParser.decodePackets(from: body) {
                switch OverleafRealtimeParser.parsePacket(packet) {
                case .heartbeat:
                    var hbReq = URLRequest(url: try makeURL(pollBasePath))
                    hbReq.httpMethod = "POST"
                    hbReq.setValue("text/plain; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                    hbReq.httpBody = Data("2::".utf8)
                    _ = try? await performRequest(hbReq)
                case .joinProject(let tree):
                    return tree
                case .connectionRejected(let msg):
                    throw OverleafError.realtimeError(msg)
                case .protocolError(let msg):
                    throw OverleafError.realtimeError(msg)
                case .disconnected:
                    throw OverleafError.realtimeError("Overleaf closed the real-time connection")
                case .ignored:
                    break
                }
            }
        }
        throw OverleafError.realtimeError("Timed out waiting for project file tree from Overleaf")
    }

    // MARK: - Create Folder, Upload File, Delete File

    public func createFolder(projectID: String, parentFolderID: String, name: String) async throws -> OverleafFolder? {
        if session.csrfToken.isEmpty { _ = try await refreshProjectCSRF(projectID: projectID) }
        var req = URLRequest(url: try makeURL("/project/\(projectID)/folder"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "parent_folder_id": parentFolderID,
            "name": name
        ])
        let (data, http) = try await performRequest(req)
        if isLoginRedirect(http) { throw OverleafError.sessionExpired }
        if http.statusCode == 400 { return nil } // Folder already exists
        guard (200..<300).contains(http.statusCode),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OverleafError.httpError(http.statusCode, "Failed to create folder '\(name)'")
        }
        return OverleafRealtimeParser.parseFolder(from: dict)
    }

    /// Uploads (creates or replaces) a file on Overleaf, creating any missing intermediate directories automatically.
    public func uploadFile(
        projectID: String,
        tree: OverleafProjectTree,
        relativePath: String,
        fileData: Data
    ) async throws -> OverleafProjectTree {
        if session.csrfToken.isEmpty { _ = try await refreshProjectCSRF(projectID: projectID) }

        var mutableTree = tree
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        let components = normalized.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard let bareName = components.last else {
            throw OverleafError.uploadFailed("Empty filename")
        }
        let dirs = Array(components.dropLast())

        var (targetFolderID, missingDirs) = mutableTree.resolveFolderPath(dirs)
        if !missingDirs.isEmpty {
            for folderName in missingDirs {
                if let created = try await createFolder(projectID: projectID, parentFolderID: targetFolderID, name: folderName) {
                    mutableTree.insertFolder(created, underParentID: targetFolderID)
                    targetFolderID = created.id
                } else {
                    // Folder already existed remotely; refresh tree to get its ID
                    mutableTree = try await fetchProjectTree(projectID: projectID)
                    let resolved = mutableTree.resolveFolderPath(dirs)
                    targetFolderID = resolved.folderID
                    break
                }
            }
        }

        func performUploadAttempt() async throws -> (Data, HTTPURLResponse) {
            let uploadURL = try makeURL("/project/\(projectID)/upload", queryItems: [
                URLQueryItem(name: "folder_id", value: targetFolderID),
                URLQueryItem(name: "_csrf", value: session.csrfToken),
                URLQueryItem(name: "qquuid", value: UUID().uuidString.lowercased()),
                URLQueryItem(name: "qqfilename", value: normalized),
                URLQueryItem(name: "qqtotalfilesize", value: "\(fileData.count)")
            ])

            let boundary = "----AiTexStudioBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
            var body = Data()
            // Overleaf requires a plain multipart `name` field holding the bare filename (without '/').
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"name\"\r\n\r\n".utf8))
            body.append(Data("\(bareName)\r\n".utf8))
            // File bytes under `qqfile`
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"qqfile\"; filename=\"\(bareName)\"\r\n".utf8))
            body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
            body.append(fileData)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))

            var req = URLRequest(url: uploadURL)
            req.httpMethod = "POST"
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
            req.httpBody = body
            return try await performRequest(req)
        }

        var (respData, http) = try await performUploadAttempt()
        if http.statusCode == 403 {
            _ = try await refreshProjectCSRF(projectID: projectID)
            (respData, http) = try await performUploadAttempt()
        }
        if isLoginRedirect(http) || http.statusCode == 403 { throw OverleafError.sessionExpired }
        guard (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              (json["success"] as? Bool) == true else {
            let detail = String(data: respData, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw OverleafError.uploadFailed("\(relativePath): \(detail)")
        }
        return mutableTree
    }

    public func deleteRemoteFile(projectID: String, tree: OverleafProjectTree, relativePath: String) async throws -> Bool {
        guard let entity = tree.findEntity(relativePath: relativePath) else { return false }
        if session.csrfToken.isEmpty { _ = try await refreshProjectCSRF(projectID: projectID) }
        var req = URLRequest(url: try makeURL("/project/\(projectID)/\(entity.entityType)/\(entity.id)"))
        req.httpMethod = "DELETE"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
        req.httpBody = Data("{}".utf8)
        let (_, http) = try await performRequest(req)
        if isLoginRedirect(http) { throw OverleafError.sessionExpired }
        return http.statusCode == 204 || (200..<300).contains(http.statusCode)
    }

    // MARK: - Cloud Compilation on Overleaf CLSI

    public func compileProject(
        projectID: String,
        outputDirectory: URL,
        pdfOutputBaseName: String = "overleaf_output",
        draft: Bool = false,
        stopOnFirstError: Bool = false
    ) async throws -> OverleafCompileResult {
        let start = Date()
        if session.csrfToken.isEmpty { _ = try await refreshProjectCSRF(projectID: projectID) }

        func performCompileAttempt() async throws -> (Data, HTTPURLResponse) {
            let compileURL = try makeURL("/project/\(projectID)/compile", queryItems: [
                URLQueryItem(name: "enable_pdf_caching", value: "true")
            ])
            var req = URLRequest(url: compileURL)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "check": "silent",
                "draft": draft,
                "incrementalCompilesEnabled": true,
                "stopOnFirstError": stopOnFirstError
            ])
            return try await performRequest(req)
        }

        var (data, http) = try await performCompileAttempt()
        if http.statusCode == 403 {
            _ = try await refreshProjectCSRF(projectID: projectID)
            (data, http) = try await performCompileAttempt()
        }
        if isLoginRedirect(http) || http.statusCode == 403 { throw OverleafError.sessionExpired }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw OverleafError.compileFailed("HTTP \(http.statusCode): \(msg.prefix(200))")
        }
        guard let decoded = try? JSONDecoder().decode(OverleafCompileResponse.self, from: data) else {
            throw OverleafError.parseError("Unexpected Overleaf compile JSON response")
        }

        let files = decoded.outputFiles ?? []
        var logText = ""
        if let logEntry = files.first(where: { $0.type == "log" || $0.path.lowercased().hasSuffix(".log") }),
           let logURL = decoded.resolvedURL(for: logEntry, baseURL: session.baseURL) {
            var logReq = URLRequest(url: logURL)
            logReq.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
            if let (logData, logResp) = try? await performRequest(logReq), (200..<300).contains(logResp.statusCode) {
                logText = String(data: logData, encoding: .utf8) ?? String(data: logData, encoding: .isoLatin1) ?? ""
            }
        }

        var localPDFURL: URL?
        if decoded.status == "success",
           let pdfEntry = files.first(where: { $0.type == "pdf" || $0.path.lowercased().hasSuffix(".pdf") }),
           let pdfRemoteURL = decoded.resolvedURL(for: pdfEntry, baseURL: session.baseURL) {
            var pdfReq = URLRequest(url: pdfRemoteURL)
            pdfReq.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
            let (pdfData, pdfResp) = try await performRequest(pdfReq)
            if (200..<300).contains(pdfResp.statusCode) && !pdfData.isEmpty {
                let targetPDF = outputDirectory.appendingPathComponent("\(pdfOutputBaseName).pdf")
                try pdfData.write(to: targetPDF, options: .atomic)
                localPDFURL = targetPDF
            }
        }

        // Download SyncTeX file alongside the PDF when Overleaf exposes it so Forward/Inverse SyncTeX works natively!
        var localSyncTeXURL: URL?
        if let syncEntry = files.first(where: {
            $0.type.lowercased().contains("synctex") || $0.path.lowercased().hasSuffix(".synctex.gz") || $0.path.lowercased().hasSuffix(".synctex")
        }), let syncRemoteURL = decoded.resolvedURL(for: syncEntry, baseURL: session.baseURL) {
            var syncReq = URLRequest(url: syncRemoteURL)
            syncReq.setValue(session.csrfToken, forHTTPHeaderField: "X-Csrf-Token")
            if let (syncData, syncResp) = try? await performRequest(syncReq), (200..<300).contains(syncResp.statusCode), !syncData.isEmpty {
                let ext = syncEntry.path.lowercased().hasSuffix(".synctex.gz") ? "synctex.gz" : "synctex"
                let targetSync = outputDirectory.appendingPathComponent("\(pdfOutputBaseName).\(ext)")
                try? syncData.write(to: targetSync, options: .atomic)
                localSyncTeXURL = targetSync
            }
        }

        let rootTexURL = outputDirectory.appendingPathComponent("\(pdfOutputBaseName).tex")
        let diagnostics = logText.isEmpty ? [] : LatexLogParser.parse(log: logText, rootFileURL: rootTexURL)
        let succeeded = (decoded.status == "success" && localPDFURL != nil)
        return OverleafCompileResult(
            status: decoded.status,
            succeeded: succeeded,
            duration: Date().timeIntervalSince(start),
            pdfURL: localPDFURL,
            synctexURL: localSyncTeXURL,
            logText: logText,
            diagnostics: diagnostics
        )
    }

    // MARK: - Optional Overleaf Git Bridge Clone (Paid / Commons Plans)

    /// Clones an Overleaf project via Overleaf's official Git Bridge using a Git Authentication Token
    /// passed safely through a temporary `GIT_ASKPASS` helper (never written to `.git/config`).
    public static func cloneWithGitToken(
        projectIDOrURL: String,
        gitToken: String,
        destinationDirectory: URL
    ) async -> (succeeded: Bool, output: String) {
        let trimmed = projectIDOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let repoURL: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("git@") {
            repoURL = trimmed
        } else {
            repoURL = "https://git.overleaf.com/\(trimmed)"
        }

        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let askpass = fm.temporaryDirectory.appendingPathComponent("aitexstudio-ol-askpass-\(UUID().uuidString).sh")
            let script = """
            #!/bin/sh
            case "$1" in
                *Username*|*username*) printf '%s\\n' "git" ;;
                *) printf '%s\\n' "$AITEXSTUDIO_OL_GIT_TOKEN" ;;
            esac
            """
            do {
                try script.write(to: askpass, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpass.path)
            } catch {
                return (false, "Failed to prepare git credential helper: \(error.localizedDescription)")
            }
            defer { try? fm.removeItem(at: askpass) }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = ["clone", repoURL, destinationDirectory.path]
            var env = ProcessInfo.processInfo.environment
            env["GIT_ASKPASS"] = askpass.path
            env["GIT_TERMINAL_PROMPT"] = "0"
            env["AITEXSTUDIO_OL_GIT_TOKEN"] = gitToken
            proc.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                return (false, "Failed to launch git: \(error.localizedDescription)")
            }

            let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let combined = (outStr + "\n" + errStr).trimmingCharacters(in: .whitespacesAndNewlines)
            return (proc.terminationStatus == 0, combined)
        }.value
    }
}
