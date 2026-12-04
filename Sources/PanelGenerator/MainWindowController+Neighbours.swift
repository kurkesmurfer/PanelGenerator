import AppKit
import UniformTypeIdentifiers
import PanelKit
import PanelCanvas

// View ▸ Add Reference Left/Right: other .panelgen files shown read-only beside
// this one, on the same grid, as many as a row needs (a Paperface case of
// several panels). Each side is a list, nearest first. Remembered per
// document (in the app's preferences, not in the file, so a panel's contents
// and digest never change because of what it was viewed next to) and re-read
// from disk when the app comes back to the front, so editing a neighbour in
// another window shows up here.

extension MainWindowController {

    private enum Side: String { case left, right }

    @objc func pgReferenceLeft(_ sender: Any?) { addNeighbour(.left) }
    @objc func pgReferenceRight(_ sender: Any?) { addNeighbour(.right) }

    @objc func pgClearReferences(_ sender: Any?) {
        canvas.leftNeighbours = []
        canvas.rightNeighbours = []
        storeNeighbours()
        pgZoomFit(nil)
    }

    @objc func pgReloadReferences(_ sender: Any?) { reloadNeighbours() }

    /// Asks which reference to take away, listed in the order they sit.
    @objc func pgRemoveReference(_ sender: Any?) {
        let left = canvas.leftNeighbours.enumerated().reversed().map { (Side.left, $0.offset, $0.element) }
        let right = canvas.rightNeighbours.enumerated().map { (Side.right, $0.offset, $0.element) }
        let all = left + right
        guard !all.isEmpty else { NSSound.beep(); return }
        let alert = NSAlert()
        alert.messageText = "Remove which reference panel?"
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 26), pullsDown: false)
        for (side, _, n) in all {
            pop.addItem(withTitle: "\(side == .left ? "◀" : "▶")  \(n.url.lastPathComponent)")
        }
        alert.accessoryView = pop
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let (side, index, _) = all[pop.indexOfSelectedItem]
        if side == .left { canvas.leftNeighbours.remove(at: index) } else { canvas.rightNeighbours.remove(at: index) }
        storeNeighbours()
        pgZoomFit(nil)
    }

    private func addNeighbour(_ side: Side) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: PanelDocument.fileExtension) ?? .json]
        panel.allowsMultipleSelection = true
        panel.message = "Added read-only to the \(side.rawValue) of the row, on the same grid. "
            + "Several files are placed in the order chosen, outwards."
        if let dir = fileURL?.deletingLastPathComponent() { panel.directoryURL = dir }
        guard panel.runModal() == .OK else { return }
        var added: [NeighbourPanel] = []
        for url in panel.urls {
            do {
                added.append(NeighbourPanel(url: url, document: try PanelDocument.load(from: url)))
            } catch {
                showError("Could not open \(url.lastPathComponent)", error)
            }
        }
        if side == .left { canvas.leftNeighbours += added } else { canvas.rightNeighbours += added }
        storeNeighbours()
        pgZoomFit(nil)
    }

    private var neighbourKey: String? { fileURL.map { "pg.neighbours." + $0.resolvingSymlinksInPath().path } }

    private func storeNeighbours() {
        guard let key = neighbourKey else { return }
        let l = canvas.leftNeighbours.map(\.url.path), r = canvas.rightNeighbours.map(\.url.path)
        if l.isEmpty && r.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set([Side.left.rawValue: l, Side.right.rawValue: r], forKey: key) }
    }

    /// After a document is loaded: bring back the neighbours it was last
    /// shown with, or none. Reads the older one-per-side form too.
    func restoreNeighbours() {
        let stored = neighbourKey.flatMap { UserDefaults.standard.dictionary(forKey: $0) } ?? [:]
        func load(_ side: Side) -> [NeighbourPanel] {
            let paths = (stored[side.rawValue] as? [String]) ?? (stored[side.rawValue] as? String).map { [$0] } ?? []
            return paths.compactMap { p in
                let url = URL(fileURLWithPath: p)
                return (try? PanelDocument.load(from: url)).map { NeighbourPanel(url: url, document: $0) }
            }
        }
        canvas.leftNeighbours = load(.left)
        canvas.rightNeighbours = load(.right)
    }

    /// Re-read every neighbour from disk; one that has gone is dropped.
    func reloadNeighbours() {
        func reload(_ list: [NeighbourPanel]) -> [NeighbourPanel] {
            list.compactMap { n in
                (try? PanelDocument.load(from: n.url)).map { NeighbourPanel(url: n.url, document: $0) }
            }
        }
        guard !canvas.leftNeighbours.isEmpty || !canvas.rightNeighbours.isEmpty else { return }
        canvas.leftNeighbours = reload(canvas.leftNeighbours)
        canvas.rightNeighbours = reload(canvas.rightNeighbours)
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
