import Foundation
import CoreGraphics

/// Templates: a plugin bundle's house style in one ordinary `.panelgen`.
///
/// In the template, decoration is marked with a house slot — title, logo,
/// footer or other — and an anchor. A panel that links the template draws
/// those elements itself, fitted to its own width, instead of carrying
/// copies that drift apart from panel to panel. The template is edited like
/// any panel (and can be shown beside one as a reference); every panel
/// linking it follows on its next draw or emit.
///
/// - title: a text element whose font, size, weight, tracking, colour and
///   height are the module title's; the text is the panel's own `title`.
/// - logo with anchor "beforeTitle": kept in front of the title at the
///   template's gap, the pair centred together (the Kurkesmurfer lockup).
/// - anything else: moved sideways as a group by its anchor — centred, or
///   held to the left or right edge — and left at the template's height.
///
/// Elements without a slot are the template's own (example components,
/// notes) and are never drawn on a panel.
///
/// A template that cannot be found draws nothing of its own: the panel falls
/// back to its design language's title, and emit warns.
package enum Template {

    package static let slots = ["title", "logo", "footer", "other"]
    package static let anchors = ["centre", "left", "right", "beforeTitle", "stretch", "scale"]

    // MARK: Paths

    /// A template path as stored in a file at `url`: relative to its folder.
    package static func relative(_ path: String, from url: URL) -> String {
        guard path.hasPrefix("/") else { return path }
        let base = url.deletingLastPathComponent().standardizedFileURL.pathComponents
        let target = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        var i = 0
        while i < min(base.count, target.count), base[i] == target[i] { i += 1 }
        guard i > 1 else { return path }        // nothing shared but "/"
        let ups = Array(repeating: "..", count: base.count - i)
        return (ups + target[i...]).joined(separator: "/")
    }

    /// A stored template path made absolute against the file at `url`.
    package static func absolute(_ path: String, from url: URL) -> String {
        if path.hasPrefix("/") { return path }
        return url.deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL.path
    }

    // MARK: Loading

    private static var cache: [String: (stamp: Date, doc: PanelDocument)] = [:]
    private static let lock = NSLock()

    /// The template at an absolute path, re-read when the file changes.
    package static func load(_ path: String) -> PanelDocument? {
        guard path.hasPrefix("/"),
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let stamp = attrs[.modificationDate] as? Date else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[path], hit.stamp == stamp { return hit.doc }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              var doc = try? JSONDecoder().decode(PanelDocument.self, from: data) else { return nil }
        doc.template = nil                       // a template does not chain
        cache[path] = (stamp, doc)
        return doc
    }

    /// A short fingerprint of what a template contributes, for the emitted
    /// SVG's header: a template change shows up as changed artwork.
    package static func digest(_ t: PanelDocument) -> String {
        let house = t.elements.filter { $0.houseSlot != nil }
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in (try? enc.encode(house)) ?? Data() {
            hash ^= UInt64(byte); hash = hash &* 0x100000001b3
        }
        return String(format: "%08x", UInt32(truncatingIfNeeded: hash))
    }
}

extension Template {

    /// A rule broken around centred text — two strokes with a gap at the
    /// panel's centre, the Serge line either side of SERGE MODULAR. The gap
    /// keeps its width, so the text stays clear; the outer ends keep their
    /// margins (stretch) or their distance from the centre in proportion to
    /// the width (scale). Nil for a path that is not split at the centre;
    /// that one stretches or scales as a whole.
    static func splitRule(_ e: PanelElement, anchor: String, width W: CGFloat,
                          templateWidth tW: CGFloat) -> (x: CGFloat, w: CGFloat, pathData: String)? {
        guard e.kind == .path, let d = e.pathData, let unit = SVGPath.path(fromD: d), e.w > 0 else { return nil }
        let c = tW / 2, c2 = W / 2, eps: CGFloat = 0.5
        func absX(_ u: CGFloat) -> CGFloat { e.x + u * e.w }

        var xs: [CGFloat] = []
        var crosses = false
        var current: CGFloat?
        unit.applyWithBlock { el in
            let n: Int
            switch el.pointee.type {
            case .moveToPoint, .addLineToPoint: n = 1
            case .addQuadCurveToPoint: n = 2
            case .addCurveToPoint: n = 3
            default: n = 0
            }
            guard n > 0 else { return }
            let end = absX(el.pointee.points[n - 1].x)
            for i in 0..<n { xs.append(absX(el.pointee.points[i].x)) }
            if el.pointee.type != .moveToPoint, let p = current,
               (p < c - eps && end > c + eps) || (p > c + eps && end < c - eps) { crosses = true }
            current = end
        }
        let left = xs.filter { $0 < c }, right = xs.filter { $0 >= c }
        guard !crosses, let outL = left.min(), let inL = left.max(),
              let inR = right.min(), let outR = right.max(), inL < c - eps, inR > c + eps else { return nil }

        let inL2 = c2 - (c - inL), inR2 = c2 + (inR - c)
        var outL2 = anchor == "stretch" ? outL : c2 - (c - outL) * W / tW
        var outR2 = anchor == "stretch" ? outR + (W - tW) : c2 + (outR - c) * W / tW
        outL2 = min(outL2, inL2); outR2 = max(outR2, inR2)
        func map(_ x: CGFloat) -> CGFloat {
            if x < c {
                return inL - outL < 0.001 ? inL2 : outL2 + (x - outL) * (inL2 - outL2) / (inL - outL)
            }
            return outR - inR < 0.001 ? inR2 : inR2 + (x - inR) * (outR2 - inR2) / (outR - inR)
        }
        let nx = outL2, nw = max(outR2 - outL2, 0.01)
        func unitPoint(_ p: CGPoint) -> CGPoint { CGPoint(x: (map(absX(p.x)) - nx) / nw, y: p.y) }
        let out = CGMutablePath()
        unit.applyWithBlock { el in
            let pts = el.pointee.points
            switch el.pointee.type {
            case .moveToPoint: out.move(to: unitPoint(pts[0]))
            case .addLineToPoint: out.addLine(to: unitPoint(pts[0]))
            case .addQuadCurveToPoint: out.addQuadCurve(to: unitPoint(pts[1]), control: unitPoint(pts[0]))
            case .addCurveToPoint:
                out.addCurve(to: unitPoint(pts[2]), control1: unitPoint(pts[0]), control2: unitPoint(pts[1]))
            case .closeSubpath: out.closeSubpath()
            @unknown default: break
            }
        }
        return (nx, nw, PathSVG.d(out, decimals: 6))
    }
}

extension PanelDocument {

    /// The linked template, or nil when there is none or it is missing.
    package var templateDocument: PanelDocument? {
        guard let t = template, !t.isEmpty else { return nil }
        return Template.load(t)
    }

    /// A template is linked but cannot be read.
    package var templateMissing: Bool {
        guard let t = template, !t.isEmpty else { return false }
        return templateDocument == nil
    }

    /// The template's house elements fitted to this panel, plus the module
    /// title. Without a template (or with a missing one) this is the design
    /// language's title alone, exactly as before templates existed.
    package func houseElements() -> [PanelElement] {
        guard let t = templateDocument else { return titleElements() }
        let width = pixelSize.width
        let tWidth = t.pixelSize.width
        var out: [PanelElement] = []

        func fresh(_ e: PanelElement) -> PanelElement {
            var c = e
            c.id = UUID(); c.groupID = nil; c.isTemplate = nil
            return c
        }
        let house = t.elements.filter { $0.houseSlot != nil && $0.isHidden != true && !$0.role.isComponent }
        let titleProto = house.first { $0.houseSlot == "title" && $0.kind == .text }
        let lockup = house.filter { $0.houseSlot == "logo" && $0.houseAnchor == "beforeTitle" }

        // Title, with a logo kept in front of it.
        let raw = title?.trimmingCharacters(in: .whitespaces) ?? ""
        if let proto = titleProto {
            if !raw.isEmpty {
                var text = fresh(proto)
                let p = proto.params.text
                let upper = p == p.uppercased() && p != p.lowercased()
                text.params.text = upper ? raw.uppercased() : raw
                text.name = "Module Title"
                let size = Renderer.textSize(for: text)
                text.w = size.width; text.h = size.height
                text.y = proto.center.y - text.h / 2

                var markW: CGFloat = 0, gap: CGFloat = 0, markMinX: CGFloat = 0
                if let b = bounds(lockup) {
                    markW = b.width; markMinX = b.minX
                    gap = max(0, proto.frame.minX - b.maxX)
                }
                let total = markW + (lockup.isEmpty ? 0 : gap) + text.w
                let left: CGFloat
                switch proto.houseAnchor {
                case "left":  left = proto.frame.minX - (lockup.isEmpty ? 0 : markW + gap)
                case "right": left = width - (tWidth - proto.frame.maxX) - total
                default:      left = (width - total) / 2
                }
                for e in lockup {
                    var c = fresh(e); c.x += left - markMinX; out.append(c)
                }
                text.x = left + (lockup.isEmpty ? 0 : markW + gap)
                out.append(text)
            }
        } else {
            out += titleElements()
        }

        // Everything else, each by its own anchor. Centre, left and right
        // move every element of a slot by the same amount, so a group keeps
        // its shape; stretch and scale change an element's width (a rule, a
        // frame), never a text's.
        let rest = house.filter { e in
            !(e.houseSlot == "title" && e.kind == .text) && !lockup.contains { $0.id == e.id }
        }
        for slot in Template.slots {
            for e in rest where e.houseSlot == slot {
                var c = fresh(e)
                if let a = e.houseAnchor, a == "stretch" || a == "scale",
                   let split = Template.splitRule(e, anchor: a, width: width, templateWidth: tWidth) {
                    c.x = split.x; c.w = split.w; c.pathData = split.pathData
                    out.append(c)
                    continue
                }
                switch (e.houseAnchor, e.kind == .text) {
                case ("left", _):        break
                case ("right", _):       c.x += width - tWidth
                case ("stretch", false): c.w = max(1, e.w + width - tWidth)
                case ("scale", false):   c.x = e.x * width / tWidth; c.w = max(1, e.w * width / tWidth)
                default:                 c.x += (width - tWidth) / 2
                }
                out.append(c)
            }
        }
        return out
    }

    private func bounds(_ els: [PanelElement]) -> CGRect? {
        els.map(\.frame).reduce(nil as CGRect?) { $0?.union($1) ?? $1 }
    }

    // MARK: Linking

    /// Links `path` and removes this panel's loose copies of what the
    /// template now draws: text with the same words as a template footer or
    /// title, and elements named like the template's logo parts at about the
    /// same height. Returns what was removed, for the report.
    @discardableResult
    package mutating func adoptTemplate(_ path: String) -> [String] {
        template = path
        guard let t = Template.load(path) else { return [] }
        let house = t.elements.filter { $0.houseSlot != nil }
        let near = 8 / PanelMetrics.mmPerPixel
        var removed: [String] = []
        // A title set by hand as a loose label: any text in the template
        // title's band at about its size. Its words become the panel's Title,
        // so the template draws it instead of losing it.
        let titleProto = house.first { $0.houseSlot == "title" && $0.kind == .text }
        var takenTitle: String?
        elements.removeAll { e in
            guard !e.role.isComponent else { return false }
            if let tp = titleProto, e.kind == .text, abs(tp.center.y - e.center.y) <= near,
               e.params.fontSize >= tp.params.fontSize * 0.8,
               !e.params.text.trimmingCharacters(in: .whitespaces).isEmpty {
                if takenTitle == nil { takenTitle = e.params.text }
                removed.append("“\(e.params.text)” (now the module title)")
                return true
            }
            let hit = house.contains { h in
                guard abs(h.center.y - e.center.y) <= near else { return false }
                if e.kind == .text && h.kind == .text {
                    let a = e.params.text.lowercased(), b = h.params.text.lowercased()
                    return a == b || (h.houseSlot == "title" && a == (title ?? "").lowercased())
                }
                return e.kind == h.kind && !h.name.isEmpty && e.name == h.name
            }
            if hit { removed.append(e.kind == .text ? "“\(e.params.text)”" : e.name) }
            return hit
        }
        if (title ?? "").trimmingCharacters(in: .whitespaces).isEmpty, let t = takenTitle {
            title = t
        }
        return removed
    }

    /// Unlinks the template, keeping what it drew as the panel's own loose
    /// elements (the title among them, so the look does not change).
    package mutating func detachTemplate() {
        guard templateDocument != nil else { template = nil; return }
        let drawn = houseElements()
        title = nil
        template = nil
        elements += drawn.map { var e = $0; e.houseSlot = nil; e.houseAnchor = nil; return e }
    }
}
