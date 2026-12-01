import AppKit
import SwiftUI
import SixAxisCore

/// A command available from the search palette and the marking menu.
struct EditorCommand: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var shortcut: String? = nil
    var keywords: String = ""
    let available: Bool
    let run: () -> Void
}

extension Editor {
    var allCommands: [EditorCommand] {
        let inSketch = sketchId != nil
        let hasBodies = !state.bodyOrder.isEmpty
        var c: [EditorCommand] = [
            EditorCommand(id: "sketch", title: String(localized: "Skizze erstellen"), symbol: "pencil.and.outline", keywords: "sketch zeichnen", available: !inSketch) { self.beginCommand(.sketchPlane) },
            EditorCommand(id: "extrude", title: String(localized: "Extrusion"), symbol: "square.stack.3d.up.fill", shortcut: "E", keywords: "extrude ziehen press pull", available: true) { self.beginCommand(.extrude) },
            EditorCommand(id: "revolve", title: String(localized: "Drehung"), symbol: "arrow.trianglehead.2.clockwise.rotate.90", keywords: "revolve rotation", available: true) { self.beginCommand(.revolve) },
            EditorCommand(id: "fillet", title: String(localized: "Abrundung"), symbol: "button.roundedtop.horizontal", shortcut: "F", keywords: "fillet radius runden", available: hasBodies) { self.beginCommand(.fillet) },
            EditorCommand(id: "chamfer", title: String(localized: "Fase"), symbol: "triangle.bottomhalf.filled", keywords: "chamfer", available: hasBodies) { self.beginCommand(.chamfer) },
            EditorCommand(id: "shell", title: String(localized: "Wandstärke"), symbol: "shippingbox", keywords: "shell aushöhlen hohl", available: hasBodies) { self.beginCommand(.shell) },
            EditorCommand(id: "hole", title: String(localized: "Bohrung"), symbol: "circle.dotted.circle", shortcut: "H", keywords: "hole bohrung loch senkung senkkopf kernloch gewinde drill", available: hasBodies && !inSketch) { self.beginCommand(.hole) },
            EditorCommand(id: "thread", title: String(localized: "Gewinde"), symbol: "tornado", keywords: "thread gewinde schraube mutter bolzen metrisch", available: hasBodies && !inSketch) { self.beginCommand(.thread) },
            EditorCommand(id: "bodyRectPattern", title: String(localized: "Rechteckmuster (Körper/Elemente)"), symbol: PatternKind.rectangular.symbol, keywords: "pattern muster reihe raster array kopien", available: hasBodies && !inSketch) { self.beginCommand(.rectPattern) },
            EditorCommand(id: "bodyCircularPattern", title: String(localized: "Kreismuster (Körper/Elemente)"), symbol: PatternKind.circular.symbol, keywords: "pattern muster kreis lochkreis polar", available: hasBodies && !inSketch) { self.beginCommand(.circularPattern) },
            EditorCommand(id: "bodyMirror", title: String(localized: "Spiegeln (Körper/Elemente)"), symbol: PatternKind.mirror.symbol, keywords: "mirror spiegeln symmetrie", available: hasBodies && !inSketch) { self.beginCommand(.mirror) },
            EditorCommand(id: "move", title: String(localized: "Verschieben/Kopieren"), symbol: "arrow.up.and.down.and.arrow.left.and.right", keywords: "move verschieben kopieren drehen copy rotate", available: hasBodies && !inSketch) { self.beginCommand(.move) },
            EditorCommand(id: "combine", title: String(localized: "Kombinieren"), symbol: "square.on.square.intersection.dashed", keywords: "combine boolean vereinigen abziehen schneiden verbinden", available: state.bodyOrder.count > 1 && !inSketch) { self.beginCommand(.combine) },
            EditorCommand(id: "offsetPlane", title: String(localized: "Versetzte Ebene"), symbol: "square.3.layers.3d", keywords: "plane ebene konstruktionsebene offset versetzt", available: !inSketch) { self.beginPlane(.offset) },
            EditorCommand(id: "anglePlane", title: String(localized: "Ebene unter Winkel"), symbol: "rotate.3d", keywords: "plane ebene winkel schräg", available: !inSketch) { self.beginPlane(.angle) },
            EditorCommand(id: "midPlane", title: String(localized: "Mittelebene"), symbol: "square.split.1x2", keywords: "plane ebene mitte mittelebene symmetrie", available: !inSketch) { self.beginPlane(.midplane) },
            EditorCommand(id: "axis", title: String(localized: "Konstruktionsachse"), symbol: "line.diagonal", keywords: "axis achse konstruktionsachse", available: !inSketch) { self.beginCommand(.axis) },
            EditorCommand(id: "line", title: String(localized: "Linie"), symbol: "line.diagonal", shortcut: "L", keywords: "line", available: true) { self.setSketchTool(.line) },
            EditorCommand(id: "rect", title: String(localized: "Rechteck"), symbol: "rectangle", shortcut: "R", keywords: "rectangle", available: true) { self.setSketchTool(.rectangle) },
            EditorCommand(id: "crect", title: String(localized: "Mittelpunkt-Rechteck"), symbol: "rectangle.center.inset.filled", keywords: "center rectangle", available: true) { self.setSketchTool(.centerRectangle) },
            EditorCommand(id: "circle", title: String(localized: "Kreis"), symbol: "circle", shortcut: "C", keywords: "circle", available: true) { self.setSketchTool(.circle) },
            EditorCommand(id: "project", title: String(localized: "Projizieren"), symbol: "square.3.layers.3d.down.backward", shortcut: "P", keywords: "project projizieren kante fläche übernehmen", available: sketchId != nil) { self.setSketchTool(.project) },
            EditorCommand(id: "offset", title: String(localized: "Versatz"), symbol: "square.on.square.dashed", shortcut: "O", keywords: "offset versatz parallel wandstärke kontur", available: sketchId != nil) { self.setSketchTool(.offset) },
            EditorCommand(id: "mirror", title: String(localized: "Spiegeln"), symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", shortcut: nil, keywords: "mirror spiegeln symmetrie", available: sketchId != nil) { self.setSketchTool(.mirror) },
            EditorCommand(id: "rectPattern", title: String(localized: "Rechteckmuster"), symbol: "square.grid.3x1.below.line.grid.1x2", shortcut: nil, keywords: "pattern muster reihe lochreihe system 32", available: sketchId != nil) { self.setSketchTool(.rectPattern) },
            EditorCommand(id: "circularPattern", title: String(localized: "Kreismuster"), symbol: "circle.hexagongrid", shortcut: nil, keywords: "pattern muster kreis lochkreis", available: sketchId != nil) { self.setSketchTool(.circularPattern) },
            EditorCommand(id: "trim", title: String(localized: "Trimmen"), symbol: "scissors", shortcut: "T", keywords: "trim schneiden kürzen", available: sketchId != nil) { self.setSketchTool(.trim) },
            EditorCommand(id: "extend", title: String(localized: "Verlängern"), symbol: "arrow.right.to.line", shortcut: nil, keywords: "extend verlängern", available: sketchId != nil) { self.setSketchTool(.extend) },
            EditorCommand(id: "sketchFillet", title: String(localized: "Ecke abrunden"), symbol: "button.roundedtop.horizontal", shortcut: nil, keywords: "skizze abrundung radius fillet corner", available: sketchId != nil) { self.setSketchTool(.sketchFillet) },
            EditorCommand(id: "sketchChamfer", title: String(localized: "Ecke fasen"), symbol: "triangle.bottomhalf.filled", shortcut: nil, keywords: "skizze fase chamfer corner", available: sketchId != nil) { self.setSketchTool(.sketchChamfer) },
            EditorCommand(id: "text", title: String(localized: "Text"), symbol: "textformat", shortcut: nil, keywords: "text schrift gravur beschriftung", available: true) { self.setSketchTool(.text) },
            EditorCommand(id: "spline", title: String(localized: "Spline"), symbol: "scribble.variable", shortcut: nil, keywords: "spline kurve curve freiform", available: true) { self.setSketchTool(.spline) },
            EditorCommand(id: "arc", title: String(localized: "Bogen (3 Punkte)"), symbol: "point.topleft.down.to.point.bottomright.curvepath", shortcut: "A", keywords: "arc", available: true) { self.setSketchTool(.arc) },
            EditorCommand(id: "dim", title: String(localized: "Bemaßung"), symbol: "ruler", shortcut: "D", keywords: "dimension maß", available: inSketch) { self.setSketchTool(.dimension) },
            EditorCommand(id: "finish", title: String(localized: "Skizze fertigstellen"), symbol: "checkmark.circle", keywords: "finish", available: inSketch) { self.finishSketch() },
            EditorCommand(id: "settings", title: String(localized: "Einstellungen"), symbol: "gearshape", shortcut: "⌘,", keywords: "settings preferences maus scroll invertieren", available: true) {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            },
            EditorCommand(id: "params", title: String(localized: "Parameter ändern"), symbol: "function", keywords: "parameters variablen", available: true) { self.showParameters = true },
            EditorCommand(id: "sketchDrawing", title: String(localized: "Skizze als Zeichnung exportieren"), symbol: "doc.text", keywords: "skizze zeichnung pdf export 2d plan", available: hasSketchForDrawing) { self.exportSketchDrawing(as: .pdf) },
            EditorCommand(id: "drawing", title: String(localized: "Technische Zeichnung"), symbol: "doc.richtext", shortcut: "⇧⌘D", keywords: "zeichnung drawing 3-tafel ansicht bemaßung pdf", available: hasBodies) { self.openDrawingWindow() },
            EditorCommand(id: "component", title: String(localized: "Komponente aus Auswahl"), symbol: "shippingbox", keywords: "component komponente bauteil baugruppe gruppe", available: hasBodies && !inSketch) { self.createComponent() },
            EditorCommand(id: "joint", title: String(localized: "Gelenk"), symbol: "link", keywords: "joint gelenk scharnier tür schubkasten auszug drehen schieben starr", available: !doc.components.isEmpty && !inSketch) { self.beginCommand(.joint) },
            EditorCommand(id: "explode", title: String(localized: "Explosionsansicht"), symbol: "arrow.up.left.and.arrow.down.right", keywords: "explode explosion explosionszeichnung montage", available: hasBodies && !inSketch) { self.showExplode = true },
            EditorCommand(id: "milling", title: String(localized: "Fräsen"), symbol: "gearshape.2.fill", keywords: "cam fräsen cnc gcode g-code werkzeugbahn router", available: !inSketch) { self.setWorkspace(.cam) },
            EditorCommand(id: "machine", title: String(localized: "Maschine steuern"), symbol: "gearshape.arrow.triangle.2.circlepath", keywords: "cnc maschine fräse grbl steuerung joggen nullpunkt antasten estlcam", available: true) { self.openMachineWindow() },
            EditorCommand(id: "measure", title: String(localized: "Messen"), symbol: "ruler", shortcut: "M", keywords: "measure messen abstand winkel fläche durchmesser achsabstand", available: hasBodies && !inSketch) { self.toggleMeasure() },
            EditorCommand(id: "section", title: String(localized: "Schnittansicht"), symbol: "square.split.diagonal.2x2", keywords: "section schnitt schnittansicht innen", available: hasBodies && !inSketch) { self.toggleSection() },
            EditorCommand(id: "3mf", title: String(localized: "Als 3MF exportieren"), symbol: "cube", keywords: "export 3mf 3d druck print slicer einheiten", available: hasBodies) { self.export3MF() },
            EditorCommand(id: "stl", title: String(localized: "Als STL exportieren"), symbol: "square.and.arrow.up", keywords: "export 3d druck print", available: hasBodies) { self.exportSTL() },
            EditorCommand(id: "step", title: String(localized: "Als STEP exportieren"), symbol: "square.and.arrow.up.on.square", keywords: "export cad", available: hasBodies) { self.exportSTEP() },
            EditorCommand(id: "slicer", title: String(localized: "Im Slicer öffnen"), symbol: "printer.fill", keywords: "print druck prusa bambu orca cura", available: hasBodies) { self.openInSlicer() },
            EditorCommand(id: "import", title: "STEP importieren", symbol: "square.and.arrow.down", keywords: "import", available: true) { self.importSTEP() },
            EditorCommand(id: "importDWG", title: String(localized: "DWG importieren"), symbol: "square.and.arrow.down.on.square", keywords: "import dwg autocad zeichnung plan grundriss skizze", available: true) { self.importDWG() },
            EditorCommand(id: "fit", title: String(localized: "Alles einpassen"), symbol: "arrow.up.left.and.arrow.down.right", keywords: "zoom fit", available: true) { self.fitAll() },
            EditorCommand(id: "home", title: String(localized: "Ausgangsansicht"), symbol: "house", keywords: "home view", available: true) { self.homeView() },
            EditorCommand(id: "ortho", title: String(localized: "Orthografisch / Perspektive"), symbol: "perspective", shortcut: "O", keywords: "projection", available: true) { self.toggleProjection() },
            EditorCommand(id: "undo", title: String(localized: "Widerrufen"), symbol: "arrow.uturn.backward", shortcut: "⌘Z", keywords: "undo", available: canUndo) { self.undo() },
            EditorCommand(id: "redo", title: String(localized: "Wiederholen"), symbol: "arrow.uturn.forward", shortcut: "⇧⌘Z", keywords: "redo", available: canRedo) { self.redo() },
        ]
        for ct in ConstraintTool.allCases {
            c.append(EditorCommand(id: "c-\(ct.rawValue)", title: String(localized: "Abhängigkeit: \(ct.name)"), symbol: ct.symbol, keywords: "constraint", available: inSketch) {
                self.setSketchTool(.constraint(ct))
            })
        }
        return c
    }

    /// The entries of the right-click menu: about the object that was clicked, otherwise the usual commands.
    var markingMenuCommands: [EditorCommand] {
        let all = Dictionary(uniqueKeysWithValues: allCommands.map { ($0.id, $0) })
        func general(_ ids: [String]) -> [EditorCommand] { ids.compactMap { all[$0] } }
        guard let target = markingMenuTarget else {
            return general(sketchId != nil
                ? ["line", "rect", "circle", "dim", "finish", "arc", "undo", "c-coincident"]
                : ["sketch", "extrude", "fillet", "undo", "shell", "revolve", "chamfer", "fit"])
        }
        func command(_ id: String, _ title: String, _ symbol: String, available: Bool = true, run: @escaping () -> Void) -> EditorCommand {
            EditorCommand(id: id, title: title, symbol: symbol, available: available, run: run)
        }
        func editStep(_ feature: UUID?) -> [EditorCommand] {
            guard let feature, let f = doc.feature(feature) else { return [] }
            return [command("editStep", String(localized: "\(f.name) bearbeiten"), "slider.horizontal.3") { self.editFeature(feature) }]
        }
        func hideBody(_ b: UUID) -> EditorCommand {
            command("hideBody", String(localized: "Körper ausblenden"), "eye.slash") { self.toggleBodyVisibility(b) }
        }
        let tidy = general(["undo", "fit"])
        let inSketch = general(["undo", "finish"])
        let delete = command("deleteSelected", String(localized: "Löschen"), "trash") { self.deleteSketchSelection() }
        func dimension(_ pick: Pick) -> EditorCommand {
            command("dimensionOn", String(localized: "Bemaßen"), "ruler") { self.startDimension(on: pick) }
        }

        switch target {
        case let .profile(s, _) where s != sketchId, let .sketchCurve(s, _) where s != sketchId:
            let name = doc.feature(s)?.name ?? ""
            return [command("editSketch", String(localized: "Skizze bearbeiten"), "pencil.and.outline") { self.editFeature(s) }]
                + general(["extrude", "revolve"])
                + [command("hideSketch", String(localized: "Skizze ausblenden"), "eye.slash") { self.toggleSketchVisibility(s) },
                   command("sketchDrawing2", String(localized: "\(name) als Zeichnung"), "doc.text") { self.exportSketchDrawing(s, as: .pdf) },
                   command("deleteSketch", String(localized: "Skizze löschen"), "trash") { self.deleteFeature(s) }]
                + tidy
        case let .face(b, i):
            let info = state.bodies[b]?.faceInfo(at: i)
            let planar = info?.isPlanar == true
            return [command("sketchOnFace", String(localized: "Skizze auf dieser Fläche"), "pencil.and.outline", available: planar) { self.beginCommand(.sketchPlane) }]
                + (planar ? general(["extrude", "hole"]) : info?.isCylinder == true ? general(["extrude"]) : [])
                + general(["shell"])
                + editStep(state.bodies[b]?.sourceFeature)
                + [hideBody(b)]
                + tidy
        case let .edge(b, _):
            return general(["fillet", "chamfer"]) + editStep(state.bodies[b]?.sourceFeature) + [hideBody(b)] + tidy
        case let .body(b):
            return general(["fillet", "chamfer", "shell"]) + editStep(state.bodies[b]?.sourceFeature) + [hideBody(b)] + tidy
        case .sketchPoint:
            return [dimension(target), delete] + general(["c-coincident"]) + inSketch
        case let .sketchCurve(_, c):
            let helper = activeSketch?.curve(c)?.construction == true
            return [dimension(target),
                    command("constructionToggle", helper ? String(localized: "Normale Linie") : String(localized: "Hilfslinie"), "line.diagonal.arrow") { self.setConstruction([c], !helper) },
                    delete] + general(["trim", "offset"]) + inSketch
        case let .constraint(_, c):
            let isDimension = activeSketch?.constraints.first { $0.id == c }?.kind.isDimension == true
            return (isDimension ? [command("editDimension", String(localized: "Maß ändern"), "ruler") { self.editingDimension = c }] : []) + [delete] + inSketch
        case .profile:
            return general(["finish", "undo", "dim", "line"])
        default:
            return general(sketchId != nil
                ? ["line", "rect", "circle", "dim", "finish", "arc", "undo", "c-coincident"]
                : ["sketch", "extrude", "fillet", "undo", "shell", "revolve", "chamfer", "fit"])
        }
    }
}

/// "S" key command search, like Fusion's shortcut box.
struct CommandPalette: View {
    @Bindable var editor: Editor
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var results: [EditorCommand] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let available = editor.allCommands.filter(\.available)
        guard !q.isEmpty else { return Array(available.prefix(9)) }
        return available.filter { ($0.title + " " + $0.keywords).lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Befehl suchen …", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit(run)
                    .onKeyPress(.downArrow) { index = min(index + 1, max(results.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onExitCommand { editor.showCommandPalette = false }
                    .onChange(of: query) { index = 0 }
            }
            .padding(12)
            Divider().opacity(0.5)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, cmd in
                        HStack(spacing: 10) {
                            Image(systemName: cmd.symbol).frame(width: 20).foregroundStyle(i == index ? .white : Color.accentColor)
                            Text(cmd.title).font(.system(size: 13))
                            Spacer()
                            if let s = cmd.shortcut {
                                Text(s).font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(i == index ? .white.opacity(0.85) : .secondary)
                            }
                        }
                        .foregroundStyle(i == index ? .white : .primary)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 6).fill(i == index ? Color.accentColor : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture { index = i; run() }
                        .onHover { if $0 { index = i } }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel(radius: 14)
        .onAppear {
            query = ""
            index = 0
            DispatchQueue.main.async { focused = true }
        }
    }

    private func run() {
        guard index < results.count else { return }
        let cmd = results[index]
        editor.showCommandPalette = false
        DispatchQueue.main.async { cmd.run() }
    }
}

/// Fusion-style radial (marking) menu on right click. Selection works by *direction*:
/// a line runs from the center ring to the pointer and the item in that direction lights up,
/// so a click anywhere in that direction picks it.
struct MarkingMenu: View {
    @Bindable var editor: Editor
    let center: CGPoint
    @State private var appeared = false

    private var mouse: CGPoint? {
        get { editor.markingMenuPointer }
        nonmutating set { editor.markingMenuPointer = newValue }
    }

    private let ringRadius: CGFloat = 17
    private let deadZone: CGFloat = 24
    private let radiusX: CGFloat = 150
    private let radiusY: CGFloat = 118

    var body: some View {
        let items = editor.markingMenuCommands
        let positions = itemPositions(items.count)
        let active = highlighted(items, positions)
        ZStack {
            Color.black.opacity(0.001)

            Canvas { ctx, _ in drawGuide(ctx, items: items, positions: positions, active: active) }
                .allowsHitTesting(false)

            ForEach(Array(items.enumerated()), id: \.element.id) { i, cmd in
                itemView(cmd, isActive: active == i)
                    .position(appeared ? positions[i] : center)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case let .active(p) = phase { mouse = p }
        }
        .onTapGesture { p in
            mouse = p
            let pick = highlighted(items, positions)
            editor.markingMenu = nil
            if let pick { items[pick].run() }
        }
        .animation(.snappy(duration: 0.12), value: active)
        .onAppear {
            mouse = center
            withAnimation(.spring(duration: 0.22, bounce: 0.25)) { appeared = true }
        }
    }

    private func itemView(_ cmd: EditorCommand, isActive: Bool) -> some View {
        let fill: AnyShapeStyle = isActive ? AnyShapeStyle(Color.accentColor) : PanelStyle.fill
        return HStack(spacing: 6) {
            Image(systemName: cmd.symbol)
                .foregroundStyle(isActive ? Color.white : Color.accentColor)
            Text(cmd.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(isActive ? 0 : 0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(isActive ? 0.25 : 0.12), radius: isActive ? 8 : 6, y: 2)
        .scaleEffect(isActive ? 1.06 : 1)
        .opacity(cmd.available ? 1 : 0.4)
        .allowsHitTesting(false)
    }

    /// Items on an ellipse, starting at the top, clockwise.
    private func itemPositions(_ n: Int) -> [CGPoint] {
        let step: CGFloat = 2 * .pi / CGFloat(max(n, 1))
        return (0..<n).map { i -> CGPoint in
            let a: CGFloat = -.pi / 2 + CGFloat(i) * step
            return CGPoint(x: center.x + cos(a) * radiusX, y: center.y + sin(a) * radiusY)
        }
    }

    /// Item whose direction (seen from the center) is closest to the pointer's direction.
    private func highlighted(_ items: [EditorCommand], _ positions: [CGPoint]) -> Int? {
        guard let m = mouse, hypot(m.x - center.x, m.y - center.y) > deadZone else { return nil }
        let a = atan2(m.y - center.y, m.x - center.x)
        var best: (Int, CGFloat)?
        for (i, p) in positions.enumerated() {
            var d = abs(atan2(p.y - center.y, p.x - center.x) - a)
            if d > .pi { d = 2 * .pi - d }
            if best == nil || d < best!.1 { best = (i, d) }
        }
        guard let (i, _) = best, items[i].available else { return nil }
        return i
    }

    private func drawGuide(_ ctx: GraphicsContext, items: [EditorCommand], positions: [CGPoint], active: Int?) {
        let ring = Path(ellipseIn: CGRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2))
        ctx.fill(ring, with: .color(Color(nsColor: .windowBackgroundColor).opacity(0.85)))
        ctx.stroke(ring, with: .color(.primary.opacity(0.25)), lineWidth: 1.5)

        guard let m = mouse else { return }
        let dx = m.x - center.x, dy = m.y - center.y
        let dist = hypot(dx, dy)
        guard dist > deadZone else {
            // Small cross in the dead zone: clicking here closes the menu.
            var x = Path()
            x.move(to: CGPoint(x: center.x - 4, y: center.y - 4)); x.addLine(to: CGPoint(x: center.x + 4, y: center.y + 4))
            x.move(to: CGPoint(x: center.x + 4, y: center.y - 4)); x.addLine(to: CGPoint(x: center.x - 4, y: center.y + 4))
            ctx.stroke(x, with: .color(.secondary), lineWidth: 1.5)
            return
        }
        let ux = dx / dist, uy = dy / dist
        let color: Color = active != nil ? .accentColor : .secondary

        // Highlighted wedge on the ring, pointing towards the selection.
        let angle = atan2(uy, ux)
        let half = Double.pi / Double(max(items.count, 1))
        var wedge = Path()
        wedge.addArc(center: center, radius: ringRadius, startAngle: .radians(angle - half), endAngle: .radians(angle + half), clockwise: false)
        ctx.stroke(wedge, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))

        // Connection line from the ring to the pointer.
        var line = Path()
        line.move(to: CGPoint(x: center.x + ux * (ringRadius + 3), y: center.y + uy * (ringRadius + 3)))
        line.addLine(to: m)
        ctx.stroke(line, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7)), with: .color(color))
    }
}
