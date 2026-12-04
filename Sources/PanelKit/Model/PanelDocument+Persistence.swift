import Foundation
import CoreGraphics
import AppKit

// Reading and writing .panelgen files.

extension PanelDocument {

    // MARK Persistence

    package static let fileExtension = "panelgen"

    package func save(to url: URL) throws {
        // Stamp on write: a document loaded from a pre-versioning file decodes
        // as 0, and without this it would carry that 0 for the rest of its life.
        var out = self
        out.schemaVersion = Self.currentSchemaVersion
        out.template = template.map { Template.relative($0, from: url) }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(out)
        FileCase.prepare(url)
        try data.write(to: url, options: [.atomic])
    }

    package static func load(from url: URL) throws -> PanelDocument {
        // A plugin's bundled fonts (res/fonts) are registered first, so labels
        // set in them render in their own face rather than the system font.
        FontLibrary.registerFonts(near: url)
        var doc = try JSONDecoder().decode(PanelDocument.self, from: Data(contentsOf: url))
        doc.template = doc.template.map { Template.absolute($0, from: url) }
        return doc
    }
}
