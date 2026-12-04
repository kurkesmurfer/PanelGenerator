import AppKit
import CoreGraphics
import PanelKit

/// A panel shown beside the one being edited, for reference only.
package struct NeighbourPanel {
    package let url: URL
    package let document: PanelDocument
    package init(url: URL, document: PanelDocument) {
        self.url = url
        self.document = document
    }
}

// Canvas: reference neighbours. Panel coordinates stay the edited panel's
// own; the left neighbour lives at negative x, the right one starts at its
// width. Both butt against it as they would in Rack, so HP lines, Serge or
// Paperface rows and element edges continue straight across the seam.

extension CanvasView {

    var leftExtent: CGFloat { leftNeighbours.reduce(0) { $0 + $1.document.pixelSize.width } }
    var rightExtent: CGFloat {
        rightNeighbours.reduce(0) { $0 + $1.document.pixelSize.width }
            + (templateNeighbour?.document.pixelSize.width ?? 0)
    }

    /// Everything drawn: the panel and its neighbours side by side.
    package var workspaceSize: CGSize {
        let s = document.pixelSize
        let h = placedNeighbours.map(\.panel.document.pixelSize.height).reduce(s.height, max)
        return CGSize(width: leftExtent + s.width + rightExtent, height: h)
    }

    /// Neighbours with the x offset they are drawn at, the template last.
    var placedNeighbours: [(panel: NeighbourPanel, dx: CGFloat)] {
        var out: [(NeighbourPanel, CGFloat)] = []
        var x: CGFloat = 0
        for l in leftNeighbours { x -= l.document.pixelSize.width; out.append((l, x)) }
        x = document.pixelSize.width
        for r in rightNeighbours { out.append((r, x)); x += r.document.pixelSize.width }
        if let t = templateNeighbour { out.append((t, x)) }
        return out
    }

    /// Where the template is drawn, if it is shown.
    var templateDX: CGFloat? {
        templateNeighbour == nil ? nil
            : document.pixelSize.width + rightNeighbours.reduce(0) { $0 + $1.document.pixelSize.width }
    }

    func drawNeighbours(in ctx: CGContext) {
        for (n, dx) in placedNeighbours {
            let doc = n.document
            let rect = CGRect(origin: .zero, size: doc.pixelSize)
            ctx.saveGState()
            ctx.translateBy(x: dx, y: 0)
            ctx.setFillColor(doc.paper(for: themePreview).nsColor.cgColor)
            ctx.fill(rect)
            Renderer.drawBackground(doc, in: ctx, variant: themePreview)
            drawGrid(in: ctx, doc)
            if snapEnabled && snapMode == .sergeGrid { drawSergeGrid(in: ctx, doc) }
            if snapEnabled && snapMode == .paperfaceGrid { drawPaperfaceGrid(in: ctx, doc) }
            if snapEnabled && snapMode == .customGrid { drawCustomGrid(in: ctx, doc) }
            for el in doc.artwork where el.isHidden != true && el.isTemplate != true {
                Renderer.draw(el, in: ctx, doc: doc, variant: themePreview)
            }
            // Components too: what you align against in Rack includes them.
            // A faint veil says "not yours to edit" without hiding a line.
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.12).cgColor)
            ctx.fill(rect)
            let name = doc.title ?? doc.name
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10 / zoom, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.6)]
            let kind = templateDX.map { abs(dx - $0) < 0.01 } == true ? "TEMPLATE" : "REFERENCE"
            let label = "\(kind) · \(name) (\(doc.widthHP) HP)" as NSString
            let size = label.size(withAttributes: attrs)
            label.draw(at: CGPoint(x: (rect.width - size.width) / 2, y: -size.height - 4 / zoom),
                       withAttributes: attrs)
            ctx.restoreGState()
        }
        drawReferencePick(in: ctx)
        // The seams, where one panel ends and the next begins.
        if !placedNeighbours.isEmpty {
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemTeal.withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(1 / zoom)
            let h = workspaceSize.height
            for (n, dx) in placedNeighbours {
                for x in [dx, dx + n.document.pixelSize.width] {
                    ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: h))
                }
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Smart-guide candidates: this panel's own, plus every edge and centre
    /// on the neighbours, moved into this panel's coordinates.
    func guideLines(excluding: Set<UUID>) -> (xs: [CGFloat], ys: [CGFloat]) {
        var lines = document.guideLines(excluding: excluding)
        for (n, dx) in placedNeighbours {
            let l = n.document.guideLines(excluding: [])
            lines.xs += l.xs.map { $0 + dx }
            lines.ys += l.ys
        }
        return lines
    }

    func guideSnap(rect r: CGRect, excluding: Set<UUID>) -> GuideSnap {
        PanelDocument.guideSnap(probesX: [r.minX, r.midX, r.maxX], probesY: [r.minY, r.midY, r.maxY],
                                lines: guideLines(excluding: excluding), threshold: guideThreshold)
    }

    func guideSnap(point p: CGPoint) -> GuideSnap {
        PanelDocument.guideSnap(probesX: [p.x], probesY: [p.y],
                                lines: guideLines(excluding: []), threshold: guideThreshold)
    }

    // MARK: Picking from a reference

    /// The reference element under a canvas point, topmost first; nil inside
    /// the edited panel or over empty reference.
    func referenceElement(at p: CGPoint) -> (element: PanelElement, dx: CGFloat)? {
        guard !CGRect(origin: .zero, size: document.pixelSize).contains(p) else { return nil }
        for (n, dx) in placedNeighbours {
            let local = CGPoint(x: p.x - dx, y: p.y)
            guard CGRect(origin: .zero, size: n.document.pixelSize).contains(local) else { continue }
            if let hit = n.document.hitStack(at: local, tolerance: 4 / zoom).first { return (hit, dx) }
            // Drawn but not stored: a template's title, logo and footer.
            if let hit = n.document.artwork.reversed().first(where: {
                $0.isHidden != true && $0.frame.insetBy(dx: -2, dy: -2).contains(local)
            }) { return (hit, dx) }
            return nil
        }
        return nil
    }

    /// A click on a reference panel: pick the element there. With ⌥ held,
    /// also hand its style to the selection at once.
    func pickFromReference(at p: CGPoint, apply: Bool) -> Bool {
        guard let hit = referenceElement(at: p) else {
            if !CGRect(origin: .zero, size: document.pixelSize).contains(p),
               placedNeighbours.contains(where: {
                   CGRect(x: $0.dx, y: 0, width: $0.panel.document.pixelSize.width,
                          height: $0.panel.document.pixelSize.height).contains(p) }) {
                referencePick = nil; needsDisplay = true; onSelectionChange?()
                return true
            }
            return false
        }
        referencePick = hit
        needsDisplay = true
        if apply { _ = applyReferenceStyle() } else { onSelectionChange?() }
        return true
    }

    /// Gives every selected element the picked element's style; returns how
    /// many took it (text takes text style, shapes shape style, a component
    /// only another component of its own kind).
    @discardableResult
    package func applyReferenceStyle() -> Int {
        guard let src = referencePick?.element, !selection.isEmpty else { NSSound.beep(); return 0 }
        var n = 0
        mutateSelection("Apply Reference Style") { e in
            if e.adoptStyle(from: src) { n += 1 }
        }
        if n == 0 { NSSound.beep() }
        onSelectionChange?()
        return n
    }

    func drawReferencePick(in ctx: CGContext) {
        guard let pick = referencePick else { return }
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.systemTeal.cgColor)
        ctx.setLineWidth(1.5 / zoom)
        ctx.setLineDash(phase: 0, lengths: [4 / zoom, 3 / zoom])
        ctx.stroke(pick.element.frame.offsetBy(dx: pick.dx, dy: 0).insetBy(dx: -2 / zoom, dy: -2 / zoom))
        ctx.restoreGState()
    }
}
