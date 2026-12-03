import AppKit
import CoreGraphics
import PanelKit

/// The panel editing surface. Owns the live document during an editing session,
/// the undo stack and the selection; reports changes back via closures.
package final class CanvasView: NSView {

    static let margin: CGFloat = 48

    // MARK: State

    package var document = PanelDocument() {
        didSet {
            resizeToFitDocument()
            needsDisplay = true
            notifyChange()
        }
    }

    package let edits = UndoManager()

    package internal(set) var selection: Set<UUID> = []
    /// Elements a ⌘-drop in progress would replace; drawn as a highlight.
    var dropReplaceTargets: Set<UUID> = []
    /// The pen tool's shape in progress; nil when the pen is not active.
    var pen: PenSession?
    /// Point editing of one freeform element; nil when not editing points.
    var pointEdit: PointEditSession?
    /// Called when the pen or point editing starts or stops, so the window
    /// can update its menus and hint.
    package var onToolChange: (() -> Void)?
    package var snapEnabled = true
    /// Grid step in panel pixels. 15 px is 1 HP (5.08 mm); the default is a
    /// quarter of that, fine enough not to fight hand placement but still a
    /// grid. Change it in View ▸ Snap Step.
    package var snapStep: CGFloat = PanelMetrics.pixelsPerHP / 4

    /// Which snap system placement/movement uses. `.sergeGrid` is the
    /// default: it snaps element *centres* to Serge's non-uniform row/column
    /// grid (see `SergeGrid`). `.customGrid` snaps to a plain, editable N x M
    /// grid (see `CustomGrid`) for panels whose real layout doesn't follow
    /// Serge's own -- e.g. an imported module with a different column count.
    /// `.uniform` is the older single-step grid, still used verbatim for
    /// resize handles and arrow-key nudging in all three modes, since "snap
    /// to grid lines" isn't a coherent idea for a resize.
    package enum SnapMode { case uniform, sergeGrid, customGrid, paperfaceGrid }
    package var snapMode: SnapMode = .sergeGrid
    /// Which theme variant the canvas currently draws -- editing preview
    /// only (View ▸ Theme); never persisted to the document itself. Defaults
    /// to `.dark`, matching every document's own untouched colours, so this
    /// has zero effect on a panel that hasn't opted into theming.
    package var themePreview: ThemeVariant = .dark
    package var zoom: CGFloat = 1 {
        didSet { zoom = min(max(zoom, 0.25), 8); resizeToFitDocument(); needsDisplay = true }
    }

    package var onChange: (() -> Void)?
    package var onSelectionChange: (() -> Void)?

    /// Read-only panels shown flush against the left and right edges, on the
    /// same grid, for aligning one module with the one it sits next to in
    /// Rack. Drawn and snapped to; never selected, edited or saved.
    /// Nearest first: [0] butts against the panel, each next one further out.
    package var leftNeighbours: [NeighbourPanel] = [] {
        didSet { referencePick = nil; resizeToFitDocument(); needsDisplay = true }
    }
    package var rightNeighbours: [NeighbourPanel] = [] {
        didSet { referencePick = nil; resizeToFitDocument(); needsDisplay = true }
    }
    /// The panel's template, shown outermost on the right. Separate from the
    /// reference panels, so showing or hiding it leaves them alone.
    package var templateNeighbour: NeighbourPanel? {
        didSet { referencePick = nil; resizeToFitDocument(); needsDisplay = true }
    }
    /// The element last clicked on a reference or template panel: the source
    /// for Apply Reference Style. `dx` is where its panel is drawn.
    package internal(set) var referencePick: (element: PanelElement, dx: CGFloat)?

    private var suppressNotifications = false
    var suppressUndoRegistration = false
    var lastUndoName: String?
    private var lastUndoTime = Date.distantPast

    package enum Paste {
        package static let elementType = NSPasteboard.PasteboardType("dev.peet.panelgenerator.element-kind")
        /// Marks a payload as a saved fragment rather than an element kind.
        /// Kinds are raw values of `ElementKind`, none of which contain a
        /// colon, so the two never collide.
        package static let stampPrefix = "stamp:"
    }

    // MARK: Init / metrics

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }
    private func commonInit() {
        registerForDraggedTypes([Paste.elementType])
        // Pointer movement without a button down: the pen's rubber band.
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
        resizeToFitDocument()
    }

    package override var isFlipped: Bool { true }
    package override var acceptsFirstResponder: Bool { true }

    /// Where the panel's top-left corner sits inside the canvas.
    ///
    /// The canvas is never smaller than the scroll view's visible area, so the
    /// panel ends up centred in the window and every visible pixel belongs to
    /// this view. That is what lets a click anywhere outside the panel reach
    /// the canvas at all — previously the surrounding dead space belonged to
    /// the scroll view, which swallows clicks, and only the 48 pt margin was
    /// live.
    var contentOrigin: CGPoint {
        let s = workspaceSize
        return CGPoint(x: max(Self.margin, (bounds.width  - s.width  * zoom) / 2) + leftExtent * zoom,
                       y: max(Self.margin, (bounds.height - s.height * zoom) / 2))
    }

    func resizeToFitDocument() {
        let s = workspaceSize
        var newSize = CGSize(width: s.width * zoom + Self.margin * 2,
                             height: s.height * zoom + Self.margin * 2)
        if let visible = enclosingScrollView?.contentView.bounds.size {
            newSize.width = max(newSize.width, visible.width)
            newSize.height = max(newSize.height, visible.height)
        }
        if frame.size != newSize {
            frame.size = newSize
        }
    }

    package override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        if let clip = enclosingScrollView?.contentView {
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(visibleAreaChanged),
                                                   name: NSView.frameDidChangeNotification, object: clip)
        }
        resizeToFitDocument()
    }

    @objc private func visibleAreaChanged() {
        resizeToFitDocument()
        needsDisplay = true
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// Convert a window event location into panel pixel coordinates.
    func panelPoint(from event: NSEvent) -> CGPoint {
        panelPoint(fromViewPoint: convert(event.locationInWindow, from: nil))
    }
    func panelPoint(fromWindowLocation loc: NSPoint) -> CGPoint {
        panelPoint(fromViewPoint: convert(loc, from: nil))
    }
    func panelPoint(fromViewPoint p: CGPoint) -> CGPoint {
        let o = contentOrigin
        return CGPoint(x: (p.x - o.x) / zoom, y: (p.y - o.y) / zoom)
    }

    func notifyChange() {
        guard !suppressNotifications else { return }
        onChange?()
    }

    // MARK: Mutation core

    package func beginLoad() { suppressNotifications = true }
    package func endLoad() {
        suppressNotifications = false
        selection = []
        edits.removeAllActions()
        resizeToFitDocument()
        needsDisplay = true
        onSelectionChange?()
    }

    /// Whole-document change — panel settings included — with undo support and
    /// the selection preserved. `apply(elements:name:)` covers element edits;
    /// this covers everything else (name, HP, format, background). Both
    /// coalesce on `name` within 0.6 s, so a continuously-firing control
    /// (colour well, slider) collapses into one undo step.
    package func applyDocument(_ newDocument: PanelDocument, name: String) {
        if !suppressUndoRegistration {
            let now = Date()
            let coalesce = (name == lastUndoName && now.timeIntervalSince(lastUndoTime) < 0.6)
            if !coalesce {
                let old = document
                edits.registerUndo(withTarget: self) { target in
                    target.applyDocument(old, name: name)
                }
                lastUndoName = name
                lastUndoTime = now
            }
        }
        let keep = selection
        document = newDocument   // didSet: resize, redraw, notifyChange
        selection = keep.intersection(Set(newDocument.elements.map(\.id)))
        needsDisplay = true
    }

    package func apply(elements newElements: [PanelElement], name: String) {
        if !suppressUndoRegistration {
            let now = Date()
            let coalesce = (name == lastUndoName && now.timeIntervalSince(lastUndoTime) < 0.6)
            if !coalesce {
                let old = document.elements
                edits.registerUndo(withTarget: self) { target in
                    target.apply(elements: old, name: name)
                }
                lastUndoName = name
                lastUndoTime = now
            }
        }
        document.elements = newElements
        needsDisplay = true
        notifyChange()
    }

    package func mutateSelection(_ name: String, _ transform: (inout PanelElement) -> Void) {
        var els = document.elements
        for i in els.indices where selection.contains(els[i].id) {
            transform(&els[i])
        }
        apply(elements: els, name: name)
    }

    package func insert(_ newElements: [PanelElement], name: String) {
        apply(elements: document.elements + newElements, name: name)
        setSelection(Set(newElements.map(\.id)))
    }

    // Stored state for CanvasView+Clipboard (extensions cannot hold stored properties).
    static let pasteType = NSPasteboard.PasteboardType("dev.peet.PanelGenerator.elements")
    package var canPaste: Bool { !clipboardElements.isEmpty }

    // Stored state for CanvasView+Commands (extensions cannot hold stored properties).
    /// Stand-in element for a homogeneous multi-selection; nil for a mixed one.
    package var uniformSelection: PanelElement? { document.uniformSelection(ids: selection) }

    // MARK: Keyboard

    package override func keyDown(with event: NSEvent) {
        if penKey(event) || pointEditKey(event) { return }
        let chars = event.charactersIgnoringModifiers ?? ""
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty

        // P: the pen. Return on a single freeform shape: edit its points.
        if plain, chars.lowercased() == "p" {
            togglePen()
            return
        }
        if plain, event.keyCode == 36 || event.keyCode == 76, selection.count == 1,
           let id = selection.first, document.elements.first(where: { $0.id == id })?.kind == .path {
            beginPointEdit(id)
            return
        }

        // Escape clears the selection wherever the pointer happens to be.
        if event.keyCode == 53 {
            setSelection([])
            return
        }

        // ⌫ (backspace) and ⌦ (forward delete) both delete the selection.
        if chars == "\u{7F}" || chars == "\u{F728}" || event.keyCode == 51 || event.keyCode == 117 {
            deleteSelection()
            return
        }

        // Arrow keys nudge the selection (⇧ nudges by the snap-grid step).
        let step: CGFloat = event.modifierFlags.contains(.shift) ? snapStep : 1
        let delta: CGVector
        switch chars {
        case "\u{F700}": delta = CGVector(dx: 0, dy: -step)  // up
        case "\u{F701}": delta = CGVector(dx: 0, dy: step)   // down
        case "\u{F702}": delta = CGVector(dx: -step, dy: 0)  // left
        case "\u{F703}": delta = CGVector(dx: step, dy: 0)   // right
        default:
            super.keyDown(with: event)
            return
        }
        guard !selection.isEmpty else { return }
        // Labels belonging to a nudged control travel with it.
        let moving = selection.union(document.labelsFollowing(selection))
        var els = document.elements
        for i in els.indices where moving.contains(els[i].id) {
            els[i].frame.origin.x += delta.dx
            els[i].frame.origin.y += delta.dy
        }
        apply(elements: els, name: "Nudge")
    }

    // Stored state for CanvasView+Drawing (extensions cannot hold stored properties).
    var marqueeRect: CGRect?
    /// Marquee takes only elements entirely inside it, rather than any it
    /// touches. Set from the app (Edit ▸ Select ▸ Marquee Selects Enclosed Only).
    package var marqueeEnclosedOnly = false
    /// ⌥-click cycling through the elements under one spot.
    var pickCycle: (point: CGPoint, index: Int)?
    /// The element the last mouse-down picked, so mouse-up agrees with it.
    var pickedID: UUID?
    /// Snap to other elements' edges and centres (smart guides). Set from the
    /// app (View ▸ Snap to Elements); works with or without grid snapping.
    package var snapToElements = true
    /// The guide lines that caught during the current gesture, for drawing.
    var activeGuides: GuideSnap?
    /// Guide reach on screen, independent of zoom.
    var guideThreshold: CGFloat { 6 / zoom }

    // Stored state for CanvasView+Handles (extensions cannot hold stored properties).
    var handleSize: CGFloat { 8 / zoom }
    var overlayHandleSize: CGFloat { 14 / zoom }
    var overlayHandleOffset: CGFloat { 20 / zoom }

    // Stored state for CanvasView+Mouse (extensions cannot hold stored properties).
    var dragMode: DragMode = .idle
    /// The element under the cursor when a move began. It is the one that lands
    /// on the grid; everything else keeps its offset from it.
    var moveAnchor: UUID?
    /// True from mouseDown until mouseUp. Views that care about the document's
    /// *shape* rather than its coordinates — the layer list — can skip work
    /// while this is set: a drag moves elements, it does not rename or reorder
    /// them, and `onChange` fires from the document's didSet on every frame.
    package internal(set) var isGestureActive = false
    var downPanelPoint = CGPoint.zero
    var didDrag = false
    let minSize: CGFloat = 6
    /// Screen pixels of travel before a rotate gesture engages at all.
    let rotateDeadZone: CGFloat = 3
    /// Degrees within which rotation collapses to exactly upright.
    let rotateSnapToZero: CGFloat = 0.25

}
