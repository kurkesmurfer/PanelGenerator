import AppKit
import UniformTypeIdentifiers
import PanelKit
import PanelCanvas

// View ▸ Reference Panel Left/Right: another .panelgen shown read-only beside
// this one, on the same grid. Remembered per document (in the app's
// preferences, not in the file, so a panel's contents and digest never
// change because of what it was viewed next to) and re-read from disk when
// the app comes back to the front, so editing the neighbour in another
// window shows up here.

extension MainWindowController {

    private enum Side: String { case left, right }

    @objc func pgReferenceLeft(_ sender: Any?) { chooseNeighbour(.left) }
    @objc func pgReferenceRight(_ sender: Any?) { chooseNeighbour(.right) }

    @objc func pgClearReferences(_ sender: Any?) {
        canvas.leftNeighbour = nil
        canvas.rightNeighbour = nil
        storeNeighbours()
        pgZoomFit(nil)
    }

    @objc func pgReloadReferences(_ sender: Any?) { reloadNeighbours() }

    private func chooseNeighbour(_ side: Side) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: PanelDocument.fileExtension) ?? .json]
        panel.message = "Shown read-only to the \(side.rawValue) of this panel, on the same grid."
        if let dir = fileURL?.deletingLastPathComponent() { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let n = NeighbourPanel(url: url, document: try PanelDocument.load(from: url))
            if side == .left { canvas.leftNeighbour = n } else { canvas.rightNeighbour = n }
            if n.document.format != canvas.document.format {
                NSSound.beep()
            }
            storeNeighbours()
            pgZoomFit(nil)
        } catch {
            showError("Could not open reference panel", error)
        }
    }

    private var neighbourKey: String? { fileURL.map { "pg.neighbours." + $0.resolvingSymlinksInPath().path } }

    private func storeNeighbours() {
        guard let key = neighbourKey else { return }
        var paths: [String: String] = [:]
        if let l = canvas.leftNeighbour { paths[Side.left.rawValue] = l.url.path }
        if let r = canvas.rightNeighbour { paths[Side.right.rawValue] = r.url.path }
        if paths.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(paths, forKey: key) }
    }

    /// After a document is loaded: bring back the neighbours it was last
    /// shown with, or none.
    func restoreNeighbours() {
        let paths = neighbourKey.flatMap { UserDefaults.standard.dictionary(forKey: $0) as? [String: String] } ?? [:]
        func load(_ side: Side) -> NeighbourPanel? {
            guard let p = paths[side.rawValue] else { return nil }
            let url = URL(fileURLWithPath: p)
            guard let doc = try? PanelDocument.load(from: url) else { return nil }
            return NeighbourPanel(url: url, document: doc)
        }
        canvas.leftNeighbour = load(.left)
        canvas.rightNeighbour = load(.right)
    }

    /// Re-read both from disk; a neighbour that has gone is dropped.
    func reloadNeighbours() {
        func reload(_ n: NeighbourPanel?) -> NeighbourPanel? {
            guard let n, let doc = try? PanelDocument.load(from: n.url) else { return nil }
            return NeighbourPanel(url: n.url, document: doc)
        }
        guard canvas.leftNeighbour != nil || canvas.rightNeighbour != nil else { return }
        canvas.leftNeighbour = reload(canvas.leftNeighbour)
        canvas.rightNeighbour = reload(canvas.rightNeighbour)
    }

    func observeNeighbourChanges() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reloadNeighbours()
            self?.refreshTemplateNeighbour()
            self?.canvas.needsDisplay = true      // a template may have changed
            self?.reloadInspector()
        }
    }
}
