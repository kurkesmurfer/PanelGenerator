import AppKit
import UniformTypeIdentifiers
import PanelKit
import PanelCanvas

// Templates (Styles/Template.swift): linking a panel to its bundle's house
// style, marking house slots in a template, and showing the template beside
// the panel it styles.

extension MainWindowController {

    /// Lets the user pick a template file; nil if cancelled.
    func chooseTemplateFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: PanelDocument.fileExtension) ?? .json]
        panel.message = "The template this panel takes its logo, footer and title style from."
        if let dir = fileURL?.deletingLastPathComponent() { panel.directoryURL = dir }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Link a template without touching the panel's own elements.
    @objc func pgLinkTemplate(_ sender: Any?) {
        guard let url = chooseTemplateFile() else { return }
        canvas.applyDocument({ var d = canvas.document; d.template = url.path; return d }(), name: "Link Template")
        reloadInspector()
    }

    /// Link a template and remove the loose copies of what it now draws.
    @objc func pgAdoptTemplate(_ sender: Any?) {
        guard let url = chooseTemplateFile() else { return }
        var doc = canvas.document
        let removed = doc.adoptTemplate(url.path)
        canvas.applyDocument(doc, name: "Adopt Template")
        reloadInspector()
        let alert = NSAlert()
        alert.messageText = "Linked \(url.lastPathComponent)"
        alert.informativeText = removed.isEmpty
            ? "Nothing on this panel duplicated the template's house elements."
            : "Removed \(removed.count) element\(removed.count == 1 ? "" : "s") the template now draws:\n"
                + removed.joined(separator: ", ") + "\n\nEdit ▸ Undo puts them back."
        alert.runModal()
    }

    @objc func pgUnlinkTemplate(_ sender: Any?) {
        canvas.applyDocument({ var d = canvas.document; d.template = nil; return d }(), name: "Unlink Template")
        reloadInspector()
    }

    @objc func pgDetachTemplate(_ sender: Any?) {
        guard canvas.document.template != nil else { NSSound.beep(); return }
        var doc = canvas.document
        doc.detachTemplate()
        canvas.applyDocument(doc, name: "Detach from Template")
        reloadInspector()
    }

    /// The template as the right-hand reference panel.
    @objc func pgShowTemplateBeside(_ sender: Any?) {
        guard let path = canvas.document.template, let t = canvas.document.templateDocument else {
            NSSound.beep(); return
        }
        canvas.rightNeighbour = NeighbourPanel(url: URL(fileURLWithPath: path), document: t)
        pgZoomFit(nil)
    }

    /// Edit ▸ House Slot ▸ … (tag indexes Template.slots; -1 clears).
    @objc func pgSetHouseSlot(_ sender: Any?) {
        guard let mi = sender as? NSMenuItem, !canvas.selection.isEmpty else { NSSound.beep(); return }
        let slot = mi.tag >= 0 ? Template.slots[mi.tag] : nil
        canvas.mutateSelection("House Slot") { e in
            e.houseSlot = e.role.isComponent ? nil : slot
            if slot == nil { e.houseAnchor = nil }
        }
        reloadInspector()
    }

    /// Edit ▸ House Anchor ▸ … (tag indexes Template.anchors).
    @objc func pgSetHouseAnchor(_ sender: Any?) {
        guard let mi = sender as? NSMenuItem, !canvas.selection.isEmpty else { NSSound.beep(); return }
        let anchor = Template.anchors[mi.tag]
        canvas.mutateSelection("House Anchor") { $0.houseAnchor = anchor == "centre" ? nil : anchor }
        reloadInspector()
    }
}
