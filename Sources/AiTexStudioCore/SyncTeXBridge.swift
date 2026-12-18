import Foundation
import CoreGraphics
import CSyncTeX

public struct SyncTeXForwardResult: Equatable, Sendable {
    /// 0-based page index for PDFKit.
    public let pageIndex: Int
    /// Rectangles in SyncTeX coordinates (top-left origin, PDF points).
    public let syncTeXRects: [CGRect]

    /// Converts SyncTeX top-left rects into PDFKit bottom-left rects for a given page height.
    public func pdfKitRects(pageHeight: CGFloat) -> [CGRect] {
        syncTeXRects.map { r in
            let pdfY = pageHeight - (r.origin.y + r.size.height)
            return CGRect(
                x: r.origin.x,
                y: pdfY,
                width: max(r.size.width, 14),
                height: max(r.size.height, 14)
            )
        }
    }
}

public struct SyncTeXInverseResult: Equatable, Sendable {
    public let fileURL: URL
    public let line: Int
    public let column: Int
}

/// Thread-safe Swift wrapper around the official C SyncTeX parser (`CSyncTeX`).
/// Automatically caches and refreshes the scanner when `.synctex.gz` changes on disk.
public final class SyncTeXBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var scanner: synctex_scanner_p?
    private var cachedPDFPath: String?
    private var cachedMTime: Date?

    public init() {}

    deinit {
        invalidateCache()
    }

    public func invalidateCache() {
        lock.lock()
        defer { lock.unlock() }
        if let sc = scanner {
            synctex_scanner_free(sc)
            scanner = nil
        }
        cachedPDFPath = nil
        cachedMTime = nil
    }

    public func forwardSearch(
        texURL: URL,
        line: Int,
        column: Int = 0,
        pdfURL: URL
    ) -> SyncTeXForwardResult? {
        lock.lock()
        defer { lock.unlock() }

        guard let sc = loadScannerLocked(for: pdfURL) else { return nil }
        guard let matchedName = findInputNameLocked(scanner: sc, texURL: texURL, pdfURL: pdfURL) else {
            return nil
        }

        let count = matchedName.withCString { cName in
            synctex_display_query(sc, cName, Int32(max(1, line)), Int32(max(0, column)), 0)
        }
        guard count > 0 else { return nil }

        var targetPage: Int32 = -1
        var rects: [CGRect] = []
        while let node = synctex_scanner_next_result(sc) {
            let page = synctex_node_page(node)
            if targetPage < 0 { targetPage = page }
            if page != targetPage { continue }
            let x = CGFloat(synctex_node_box_visible_h(node))
            let height = CGFloat(synctex_node_box_visible_height(node))
            let depth = CGFloat(synctex_node_box_visible_depth(node))
            let topY = CGFloat(synctex_node_box_visible_v(node)) - height
            let width = CGFloat(synctex_node_box_visible_width(node))
            rects.append(CGRect(x: x, y: topY, width: width, height: height + depth))
        }

        guard targetPage >= 1, !rects.isEmpty else { return nil }
        return SyncTeXForwardResult(pageIndex: Int(targetPage - 1), syncTeXRects: rects)
    }

    /// Performs inverse search from a PDFKit point (bottom-left origin) on a 0-based `pageIndex`.
    public func inverseSearch(
        pdfURL: URL,
        pageIndex: Int,
        pdfKitPoint: CGPoint,
        pageHeight: CGFloat
    ) -> SyncTeXInverseResult? {
        let syncTeXPoint = CGPoint(x: pdfKitPoint.x, y: pageHeight - pdfKitPoint.y)
        return inverseSearch(pdfURL: pdfURL, pageIndex: pageIndex, syncTeXPoint: syncTeXPoint)
    }

    /// Performs inverse search from a SyncTeX point (top-left origin) on a 0-based `pageIndex`.
    public func inverseSearch(
        pdfURL: URL,
        pageIndex: Int,
        syncTeXPoint: CGPoint
    ) -> SyncTeXInverseResult? {
        lock.lock()
        defer { lock.unlock() }

        guard let sc = loadScannerLocked(for: pdfURL) else { return nil }
        let status = synctex_edit_query(sc, Int32(pageIndex + 1), Float(syncTeXPoint.x), Float(syncTeXPoint.y))
        guard status > 0 else { return nil }
        guard let node = synctex_scanner_next_result(sc) else { return nil }

        let tag = synctex_node_tag(node)
        guard let rawNamePtr = synctex_scanner_get_name(sc, tag) else { return nil }
        let rawName = String(cString: rawNamePtr)
        let resolvedURL = resolveSyncTeXPath(rawName: rawName, pdfDir: pdfURL.deletingLastPathComponent())
        let line = max(1, Int(synctex_node_line(node)))
        let col = max(0, Int(synctex_node_column(node)))
        return SyncTeXInverseResult(fileURL: resolvedURL, line: line, column: col)
    }

    // MARK: - Internals

    private func loadScannerLocked(for pdfURL: URL) -> synctex_scanner_p? {
        let canonicalPDF = pdfURL.resolvingSymlinksInPath().standardizedFileURL
        let synctexURL = canonicalPDF.deletingPathExtension().appendingPathExtension("synctex.gz")
        let fallbackUncompressed = canonicalPDF.deletingPathExtension().appendingPathExtension("synctex")
        let activeSyncURL = FileManager.default.fileExists(atPath: synctexURL.path) ? synctexURL : fallbackUncompressed
        let mtime = (try? FileManager.default.attributesOfItem(atPath: activeSyncURL.path)[.modificationDate]) as? Date

        if let sc = scanner, cachedPDFPath == canonicalPDF.path, cachedMTime == mtime {
            return sc
        }

        if let old = scanner {
            synctex_scanner_free(old)
            scanner = nil
        }

        let sc = canonicalPDF.path.withCString { cPath in
            synctex_scanner_new_with_output_file(cPath, nil, 1)
        }
        scanner = sc
        cachedPDFPath = canonicalPDF.path
        cachedMTime = mtime
        return sc
    }

    private func findInputNameLocked(scanner sc: synctex_scanner_p, texURL: URL, pdfURL: URL) -> String? {
        let targetCanonical = texURL.resolvingSymlinksInPath().standardizedFileURL.path
        let targetBase = texURL.lastPathComponent
        let pdfDir = pdfURL.deletingLastPathComponent()

        var fallbackMatch: String?
        var node = synctex_scanner_input(sc)
        while let current = node {
            let tag = synctex_node_tag(current)
            if let cName = synctex_scanner_get_name(sc, tag) {
                let rawName = String(cString: cName)
                let candidate = resolveSyncTeXPath(rawName: rawName, pdfDir: pdfDir)
                if candidate.resolvingSymlinksInPath().standardizedFileURL.path == targetCanonical {
                    return rawName
                }
                if candidate.lastPathComponent == targetBase && fallbackMatch == nil {
                    fallbackMatch = rawName
                }
            }
            node = synctex_node_sibling(current)
        }
        return fallbackMatch
    }

    private func resolveSyncTeXPath(rawName: String, pdfDir: URL) -> URL {
        // Normalize "/./" artifacts common in pdflatex synctex output
        let normalized = rawName.replacingOccurrences(of: "/./", with: "/")
        if normalized.hasPrefix("/") {
            return URL(fileURLWithPath: normalized).standardizedFileURL
        }
        return pdfDir.appendingPathComponent(normalized).standardizedFileURL
    }
}
