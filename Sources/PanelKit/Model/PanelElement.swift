import Foundation
import CoreGraphics
import AppKit

// MARK: - Element

package struct PanelElement: Codable, Hashable, Identifiable {
    package var id = UUID()
    package var kind: ElementKind
    package var name: String = ""
    package var isHidden: Bool? = nil            // optional so old documents decode cleanly
    package var groupID: UUID? = nil             // elements sharing a groupID act as one
    package var x: CGFloat = 0, y: CGFloat = 0, w: CGFloat = 30, h: CGFloat = 30
    package var rotation: CGFloat = 0            // degrees clockwise
    package var fill: ColorSpec = .swatch("Orange")
    /// Theme facility: when true, this element ignores its own `fill` and
    /// draws in the document's active ink colour instead (`PanelDocument.
    /// ink(for:)`) -- e.g. a text label that should read white on a dark
    /// panel and black on a light one. `fill` is left untouched either way,
    /// so turning this off (or opening the document somewhere theme-unaware)
    /// falls straight back to whatever colour was last set explicitly.
    package var followsInk: Bool = false
    /// The other half of the theme facility: draws in the document's active
    /// *paper* colour (`PanelDocument.paper(for:)`) instead of ink. For a
    /// shape whose job is to blend into the panel background rather than
    /// read as foreground content -- e.g. a small patch that obscures part
    /// of a delineation box's boundary line -- not the same thing as
    /// `followsInk` with the roles swapped: ink and paper are deliberately
    /// near-opposites of each other (that contrast is the whole point of
    /// ink), so following ink on a background-matching shape makes it stand
    /// out instead of disappear. `fill` is left untouched either way, same
    /// as `followsInk`.
    package var followsPaper: Bool = false
    package var stroke: ColorSpec? = nil         // outline (shapes only); nil = none
    package var strokeWidth: CGFloat = 1.5
    package var params = ElementParams()

    // Component binding — what this element becomes in generated widget code.
    // Defaults to .decoration so documents written before this existed keep
    // exporting exactly as they always did.
    package var role: ComponentRole = .decoration
    /// Identifier stem, e.g. "CUTOFF" → CUTOFF_PARAM. Empty means "derive it".
    package var enumName: String = ""
    package var widgetSource: WidgetSource = .stock
    /// Rack ComponentLibrary type when `widgetSource == .stock`.
    package var stockWidget: String = ""
    /// Struct name to generate when `widgetSource == .custom`, e.g. LcarsKnob.
    package var customWidgetName: String = ""
    /// For a composed widget: this part turns with the parameter, so it lands
    /// in the `-fg` file that Rack rotates. Everything else is background.
    /// Only knobs rotate; for other widget types the split is not used yet.
    package var rotatesWithValue: Bool = false
    /// Set on a text element made by "Label Selection…": the component it
    /// annotates. Re-running the command replaces its own labels rather than
    /// stacking a second copy on the first — invisible on canvas, doubled in
    /// the export.
    package var labelOwner: UUID? = nil
    /// In a template document: the house element this belongs to ("title",
    /// "logo", "footer", "other"). Panels linked to the template draw it.
    package var houseSlot: String? = nil
    /// How a house element follows a panel of another width: "centre"
    /// (default), "left", "right", or "beforeTitle" (a logo kept in front of
    /// the module title, at the template's gap).
    package var houseAnchor: String? = nil
    /// SVG path data for a `.path` element, normalised into a 0…1 box so the
    /// frame drives its size. Optional so every document written before the
    /// importer existed decodes unchanged.
    package var pathData: String? = nil
    /// Imported tracing template: drawn faintly, never exported, and not
    /// selectable by clicking through it. Draw over it, then delete it.
    package var isTemplate: Bool? = nil

    package var frame: CGRect {
        get { CGRect(x: x, y: y, width: w, height: h) }
        set { x = newValue.origin.x; y = newValue.origin.y
              w = newValue.size.width; h = newValue.size.height }
    }
    package var center: CGPoint { CGPoint(x: x + w / 2, y: y + h / 2) }

    /// Centre in millimetres — the unit both `mm2px()` and MetaModule's
    /// `x_mm`/`y_mm` are expressed in, so one table serves both targets.
    package var centerMM: CGPoint {
        CGPoint(x: PanelMetrics.mm(center.x), y: PanelMetrics.mm(center.y))
    }

    /// Widget type to instantiate: the custom struct name when there is one,
    /// otherwise the chosen Rack type.
    package var widgetClass: String {
        if widgetSource == .custom { return customWidgetName.isEmpty ? "SvgKnob" : customWidgetName }
        // An LED left on the default type is emitted as the Rack light that
        // matches what is drawn — a yellow 3.2 mm lamp is MediumLight<
        // YellowLight>, not the red default. Choosing a type keeps it.
        if kind == .led, stockWidget.isEmpty || stockWidget == ElementKind.led.defaultStockWidget {
            return matchingRackLight
        }
        return stockWidget
    }

    /// Rack's ComponentLibrary light nearest this LED's drawn size and fill.
    package var matchingRackLight: String {
        let sizes: [(String, CGFloat)] = [("TinyLight", 1.088), ("SmallLight", 2.176),
                                         ("MediumLight", 3.176), ("LargeLight", 5.179)]
        let d = PanelMetrics.mm(min(w, h))
        let size = sizes.min { abs($0.1 - d) < abs($1.1 - d) }!.0
        // Rack's scheme colours (componentlibrary.hpp).
        let colours: [(String, Double, Double, Double)] = [
            ("WhiteLight", 1, 1, 1), ("RedLight", 0xED / 255.0, 0x2C / 255.0, 0x24 / 255.0),
            ("GreenLight", 0x90 / 255.0, 0xC7 / 255.0, 0x3E / 255.0),
            ("BlueLight", 0x29 / 255.0, 0xB2 / 255.0, 0xEF / 255.0),
            ("YellowLight", 1, 0xD7 / 255.0, 0x14 / 255.0),
        ]
        let f = fill
        let colour = colours.min {
            pow($0.1 - f.r, 2) + pow($0.2 - f.g, 2) + pow($0.3 - f.b, 2)
                < pow($1.1 - f.r, 2) + pow($1.2 - f.g, 2) + pow($1.3 - f.b, 2)
        }!.0
        return "\(size)<\(colour)>"
    }

    /// `enumName` if set, otherwise something usable derived from the layer
    /// name — uppercased, non-alphanumerics collapsed to underscores.
    package var identifierStem: String {
        var raw = enumName.isEmpty ? name : enumName
        // An untouched layer name is the kind's display name — good in the
        // palette, useless in an enum.
        if enumName.isEmpty && name == kind.displayName { raw = kind.shortIdentifier }
        let mapped = raw.uppercased().map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "_"
        }
        var s = String(mapped)
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if let first = s.first, first.isNumber { s = "_" + s }
        return s.isEmpty ? "UNNAMED" : s
    }

    /// Apply a palette preset. The palette carries these as a suffix on the
    /// pasteboard (`kind#preset`), which is how one element kind appears as
    /// several entries without multiplying ElementKind. Symbols take their id
    /// as the preset; everything else is owned by a design language (Styles/).
    package mutating func applyPreset(_ id: String) {
        if kind == .symbol {
            // A style's own symbol preset (Paperface's ink-coloured glyphs)
            // first; otherwise the id is a catalogue symbol.
            if !DesignLanguage.applyPreset(id, to: &self) { applySymbol(id) }
        } else {
            DesignLanguage.applyPreset(id, to: &self)
        }
    }

    /// Switch this element to a symbol, taking that symbol's own defaults for
    /// the four parameter slots — otherwise a pulse's width would survive as
    /// an ADSR's attack.
    package mutating func applySymbol(_ id: String) {
        let spec = SymbolCatalogue.spec(id)
        params.symbol = spec.id
        params.symbolA = spec.defaults[0]
        params.symbolB = spec.defaults[1]
        params.symbolC = spec.defaults[2]
        params.symbolD = spec.defaults[3]
    }

    package func contains(globalPoint p: CGPoint) -> Bool {
        frame.contains(Geo.rotate(p, around: center, degrees: -rotation))
    }
}

// MARK: - Tolerant decoding (see Decoding.swift)
//
// Kept beside the type: the synthesised CodingKeys are only visible in the
// file that declares it.

extension PanelElement {
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `kind` stays strict: there is no sane default, and guessing one would
        // quietly turn an element the reader does not understand into a box.
        let decodedKind = try c.decode(ElementKind.self, forKey: .kind)
        self.init(kind: decodedKind)
        id          = try c.decodeOr(.id, id)
        name        = try c.decodeOr(.name, name)
        isHidden    = try c.decodeIfPresent(Bool.self, forKey: .isHidden)
        groupID     = try c.decodeIfPresent(UUID.self, forKey: .groupID)
        x           = try c.decodeOr(.x, x)
        y           = try c.decodeOr(.y, y)
        w           = try c.decodeOr(.w, w)
        h           = try c.decodeOr(.h, h)
        rotation    = try c.decodeOr(.rotation, rotation)
        fill        = try c.decodeOr(.fill, fill)
        followsInk  = try c.decodeOr(.followsInk, followsInk)
        followsPaper = try c.decodeOr(.followsPaper, followsPaper)
        stroke      = try c.decodeIfPresent(ColorSpec.self, forKey: .stroke)
        strokeWidth = try c.decodeOr(.strokeWidth, strokeWidth)
        params      = try c.decodeOr(.params, params)
        role             = try c.decodeOr(.role, role)
        enumName         = try c.decodeOr(.enumName, enumName)
        widgetSource     = try c.decodeOr(.widgetSource, widgetSource)
        stockWidget      = try c.decodeOr(.stockWidget, stockWidget)
        customWidgetName = try c.decodeOr(.customWidgetName, customWidgetName)
        rotatesWithValue = try c.decodeOr(.rotatesWithValue, rotatesWithValue)
        labelOwner       = try c.decodeIfPresent(UUID.self, forKey: .labelOwner)
        pathData         = try c.decodeIfPresent(String.self, forKey: .pathData)
        isTemplate       = try c.decodeIfPresent(Bool.self, forKey: .isTemplate)
        houseSlot        = try c.decodeIfPresent(String.self, forKey: .houseSlot)
        houseAnchor      = try c.decodeIfPresent(String.self, forKey: .houseAnchor)
    }
}
