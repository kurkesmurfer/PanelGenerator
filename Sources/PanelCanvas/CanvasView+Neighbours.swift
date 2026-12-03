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

    var leftExtent: CGFloat { leftNeighbour?.document.pixelSize.width ?? 0 }
    var rightExtent: CGFloat {
        (rightNeighbour?.document.pixelSize.width ?? 0) + (templateNeighbour?.document.pixelSize.width ?? 0)
    }

    /// Everything drawn: the panel and its neighbours side by side.
    package var workspaceSize: CGSize {
        let s = document.pixelSize
        let h = [s.height, leftNeighbour?.document.pixelSize.height ?? 0,
                 rightNeighbour?.document.pixelSize.height ?? 0,
                 templateNeighbour?.document.pixelSize.height ?? 0].max() ?? s.height
        return CGSize(width: leftExtent + s.width + rightExtent, height: h)
    }

    /// Neighbours with the x offset they are drawn at.
    var placedNeighbours: [(panel: NeighbourPanel, dx: CGFloat)] {
        var out: [(NeighbourPanel, CGFloat)] = []
        if let l = leftNeighbour { out.append((l, -l.document.pixelSize.width)) }
        var x = document.pixelSize.width
        if let r = rightNeighbour { out.append((r, x)); x += r.document.pixelSize.width }
        if let t = templateNeighbour { out.append((t, x)) }
        return out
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
            let templateDX = document.pixelSize.width + (rightNeighbour?.document.pixelSize.width ?? 0)
            let kind = templateNeighbour != nil && abs(dx - templateDX) < 0.01 ? "TEMPLATE" : "REFERENCE"
            let label = "\(kind) · \(name) (\(doc.widthHP) HP)" as NSString
            let size = label.size(withAttributes: attrs)
            label.draw(at: CGPoint(x: (rect.width - size.width) / 2, y: -size.height - 4 / zoom),
                       withAttributes: attrs)
            ctx.restoreGState()
        }
        // The seams, where one panel ends and the next begins.
        if !placedNeighbours.isEmpty {
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemTeal.withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(1 / zoom)
            let h = workspaceSize.height
            if leftNeighbour != nil { ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: 0, y: h)) }
            for dx in placedNeighbours.map(\.dx) where dx > 0 {
                ctx.move(to: CGPoint(x: dx, y: 0)); ctx.addLine(to: CGPoint(x: dx, y: h))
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
}
