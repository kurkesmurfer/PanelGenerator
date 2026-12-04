import Foundation
import CoreGraphics

extension PanelElement {

    /// Takes `source`'s look, keeping this element's own text, identity and
    /// centre. Text takes font, size, weight, tracking and colours (and is
    /// re-fitted round its centre); shapes take fill, stroke and the theme
    /// switches (boxes their corner radii too); a component takes size,
    /// colours and style from another of its own kind. Returns false when
    /// the two do not match up (text from a shape, a jack from a knob).
    @discardableResult
    package mutating func adoptStyle(from source: PanelElement) -> Bool {
        let c = center
        func recentre() { x = c.x - w / 2; y = c.y - h / 2 }
        func colours() {
            fill = source.fill
            stroke = source.stroke
            strokeWidth = source.strokeWidth
            followsInk = source.followsInk
            followsPaper = source.followsPaper
        }
        switch (kind == .text, source.kind == .text) {
        case (true, true):
            params.fontName = source.params.fontName
            params.fontSize = source.params.fontSize
            params.bold = source.params.bold
            params.tracking = source.params.tracking
            colours()
            let size = Renderer.textSize(for: self)
            w = size.width; h = size.height
            recentre()
            return true
        case (false, false):
            if role.isComponent || source.role.isComponent {
                guard kind == source.kind, role.isComponent, source.role.isComponent else { return false }
                w = source.w; h = source.h
                recentre()
                fill = source.fill
                stroke = source.stroke
                strokeWidth = source.strokeWidth
                params.knobStyle = source.params.knobStyle
                return true
            }
            colours()
            if kind == .box && source.kind == .box {
                params.cornerTL = source.params.cornerTL; params.cornerTR = source.params.cornerTR
                params.cornerBR = source.params.cornerBR; params.cornerBL = source.params.cornerBL
            }
            return true
        default:
            return false
        }
    }
}
