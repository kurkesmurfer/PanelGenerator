import AppKit
import PanelKit
import PanelCanvas

extension MainWindowController {

    /// Edit ▸ Name Layers from Identifiers: every selected component (all of
    /// them when nothing is selected) gets its identifier as its layer name,
    /// so the layer list, stamps and imports all say the same thing.
    @objc func pgNameLayersFromIdentifiers(_ sender: Any?) {
        let ids = canvas.selection
        var doc = canvas.document
        let names = CodeGen.identifiers(doc)
        var changed = 0
        for i in doc.elements.indices {
            let e = doc.elements[i]
            guard e.role.isComponent, ids.isEmpty || ids.contains(e.id) else { continue }
            let stem = e.enumName.isEmpty ? (names[e.id] ?? e.identifierStem) : e.enumName
            guard e.name != stem else { continue }
            doc.elements[i].name = stem
            changed += 1
        }
        guard changed > 0 else { NSSound.beep(); return }
        canvas.applyDocument(doc, name: "Name Layers from Identifiers")
        reloadInspector()
    }
}
