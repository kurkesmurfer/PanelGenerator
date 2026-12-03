import AppKit
import PanelKit
import PanelCanvas

extension InspectorView {

    /// Panel ▸ Template: which file, whether it was found, and the buttons
    /// that link, unlink and show it.
    func buildTemplateRow() {
        label("Template")
        let field = NSTextField(labelWithString: "")
        field.font = NSFont.systemFont(ofSize: 11)
        field.lineBreakMode = .byTruncatingMiddle
        if let t = document.template, !t.isEmpty {
            let name = (t as NSString).lastPathComponent
            if document.templateMissing {
                field.stringValue = "⚠ \(name) — not found"
                field.textColor = .systemOrange
            } else {
                field.stringValue = name
            }
            field.toolTip = t
        } else {
            field.stringValue = "None"
            field.textColor = .secondaryLabelColor
        }
        addControl(field)

        let wc = window?.windowController as? MainWindowController
        var buttons: [NSButton] = [makeButton("Link…") { wc?.pgLinkTemplate(nil) }]
        if document.template != nil {
            let shown = canvas?.templateNeighbour != nil
            buttons.append(makeButton(shown ? "Hide" : "Show") { wc?.pgShowTemplateBeside(nil) })
            buttons.append(makeButton("Unlink") { wc?.pgUnlinkTemplate(nil) })
        }
        addButtonRow(buttons)
    }

    /// Element ▸ House: the slot and anchor this element has in a template.
    func buildHouseRow(for el: PanelElement) {
        guard let slot = el.houseSlot else { return }
        label("House")
        let anchor = el.houseAnchor ?? "centre"
        let text = NSTextField(labelWithString: "\(slot.capitalized) · \(anchor == "beforeTitle" ? "before title" : anchor)")
        text.font = NSFont.systemFont(ofSize: 11)
        text.toolTip = "Drawn on every panel that links this template. Edit ▸ House Slot / House Anchor."
        addControl(text)
    }

    /// Buttons side by side, each keeping the handler `makeButton` gave it.
    func addButtonRow(_ buttons: [NSButton]) {
        guard !buttons.isEmpty else { return }
        let w = contentW - labelW
        let each = (w - CGFloat(buttons.count - 1) * 6) / CGFloat(buttons.count)
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: pad + labelW + CGFloat(i) * (each + 6), y: cursorY, width: each, height: rowH)
            addSubview(b)
        }
        cursorY += rowH + gap
    }
}
