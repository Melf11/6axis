import Foundation
import simd

/// A solid body produced by the timeline. Tessellation and topology info are computed lazily and cached.
public final class BuiltBody: @unchecked Sendable {
    public let id: UUID
    public let shape: Shape
    /// Feature that last modified this body.
    public let sourceFeature: UUID

    public init(id: UUID, shape: Shape, sourceFeature: UUID) {
        self.id = id
        self.shape = shape
        self.sourceFeature = sourceFeature
    }

    /// Exact bounds, cached. Unlike `shape.boundingBox` it does not depend on whether the body is already
    /// tessellated, so it can place geometry (pivot of a move). Locked: the builder and the manipulator may ask
    /// from different threads.
    public var exactBounds: (min: Vec3, max: Vec3)? {
        boundsLock.lock()
        defer { boundsLock.unlock() }
        if !boundsDone { cachedBounds = shape.exactBoundingBox; boundsDone = true }
        return cachedBounds
    }
    /// The edges a fillet or chamfer of the whole body works on, cached and locked like `exactBounds`.
    public var sharpEdges: [Int] {
        boundsLock.lock()
        defer { boundsLock.unlock() }
        if let cachedSharpEdges { return cachedSharpEdges }
        let edges = shape.sharpEdges
        cachedSharpEdges = edges
        return edges
    }
    private var cachedSharpEdges: [Int]?
    private let boundsLock = NSLock()
    private var cachedBounds: (min: Vec3, max: Vec3)?
    private var boundsDone = false

    public private(set) lazy var mesh: TriangleMesh? = {
        guard let bb = shape.boundingBox else { return nil }
        let size = simd_length(bb.max - bb.min)
        return try? shape.mesh(linearDeflection: max(0.005, size * 0.0008), angularDeflection: 0.25)
    }()

    /// Cached: the status bar shows these with every change, and the kernel takes a while on larger bodies.
    public private(set) lazy var volume: Double = shape.volume
    public private(set) lazy var area: Double = shape.area

    /// Boundary length of one face, cached like `sharpEdges`: the status bar asks for it while it is selected.
    public func facePerimeter(_ index: Int) -> Double? {
        boundsLock.lock()
        defer { boundsLock.unlock() }
        if let known = cachedPerimeters[index] { return known }
        guard let face = try? shape.face(index) else { return nil }
        let perimeter = face.perimeter
        cachedPerimeters[index] = perimeter
        return perimeter
    }
    private var cachedPerimeters: [Int: Double] = [:]

    public private(set) lazy var faceInfos: [FaceInfo?] = (0..<shape.faceCount).map { shape.faceInfo($0) }
    public private(set) lazy var edgeInfos: [EdgeInfo?] = (0..<shape.edgeCount).map { shape.edgeInfo($0) }

    /// Face/edge info, or nil for an index from a stale pick.
    public func faceInfo(at i: Int) -> FaceInfo? { i >= 0 && i < faceInfos.count ? faceInfos[i] : nil }
    public func edgeInfo(at i: Int) -> EdgeInfo? { i >= 0 && i < edgeInfos.count ? edgeInfos[i] : nil }

    public func faceRef(_ index: Int) -> FaceRef? {
        guard index < faceInfos.count, let f = faceInfos[index] else { return nil }
        var ref = FaceRef(index: index, centroid: f.centroid, normal: f.normal)
        ref.count = faceInfos.count
        return ref
    }

    public func edgeRef(_ index: Int) -> EdgeRef? {
        guard index < edgeInfos.count, let e = edgeInfos[index] else { return nil }
        var ref = EdgeRef(index: index, midpoint: e.midpoint)
        ref.count = edgeInfos.count
        ref.kind = e.kind.rawValue
        ref.direction = Self.direction(e)
        return ref
    }

    /// Outward normals of the planar and cylindrical faces meeting at an edge, taken at its midpoint.
    public func edgeFaceNormals(_ index: Int) -> [Vec3] {
        guard let mid = edgeInfo(at: index)?.midpoint else { return [] }
        let tol = 1e-6
        return faceInfos.compactMap { f -> Vec3? in
            guard let f else { return nil }
            var n: Vec3
            switch f.surface {
            case .plane:
                guard abs(simd_dot(mid - f.origin, f.normal)) < tol else { return nil }
                n = f.normal
            case .cylinder:
                func radial(_ p: Vec3) -> Vec3 { p - f.axisOrigin - f.axisDir * simd_dot(p - f.axisOrigin, f.axisDir) }
                let r = radial(mid)
                guard abs(simd_length(r) - f.radius) < tol else { return nil }
                // The face's normal (at its own sample point) tells whether it faces away from the axis (bolt) or towards it (hole).
                n = simd_normalize(r) * (simd_dot(f.normal, radial(f.origin)) < 0 ? -1 : 1)
            default:
                return nil
            }
            guard (try? shape.face(f.index))?.contains(mid) == true else { return nil }
            return n
        }
    }

    static func direction(_ e: EdgeInfo) -> Vec3? {
        guard e.kind == .line, simd_distance(e.start, e.end) > 1e-9 else { return nil }
        return simd_normalize(e.end - e.start)
    }

    static func sameDirection(_ a: Vec3?, _ b: Vec3?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(simd_dot(a, b)) > 0.999
    }

    public func resolve(_ ref: FaceRef) -> Int? {
        let infos = faceInfos
        if ref.index >= 0, ref.index < infos.count, let f = infos[ref.index],
           simd_distance(f.centroid, ref.centroid) < 1e-6, simd_dot(f.normal, ref.normal) > 0.999 {
            return ref.index
        }
        // Same topology (parameters changed sizes only): the index still names the same face.
        if ref.count == infos.count, ref.index >= 0, ref.index < infos.count, let f = infos[ref.index],
           simd_dot(f.normal, ref.normal) > 0.999 {
            return ref.index
        }
        var best: (Int, Double)?
        for case let f? in infos {
            let align = simd_dot(f.normal, ref.normal)
            // Prefer faces with the same orientation; penalize others heavily.
            let score = simd_distance(f.centroid, ref.centroid) + (align > 0.99 ? 0 : 1e6 * (2 - align))
            if best == nil || score < best!.1 { best = (f.index, score) }
        }
        return best?.0
    }

    public func resolve(_ ref: EdgeRef) -> Int? {
        let infos = edgeInfos
        if ref.index >= 0, ref.index < infos.count, let e = infos[ref.index], simd_distance(e.midpoint, ref.midpoint) < 1e-6 {
            return ref.index
        }
        if ref.count == infos.count, ref.index >= 0, ref.index < infos.count, let e = infos[ref.index],
           ref.kind == e.kind.rawValue, Self.sameDirection(ref.direction, Self.direction(e)) {
            return ref.index
        }
        var best: (Int, Double)?
        for case let e? in infos {
            let d = simd_distance(e.midpoint, ref.midpoint)
            if best == nil || d < best!.1 { best = (e.index, d) }
        }
        return best?.0
    }
}

/// A closed region of a sketch, usable as extrude/revolve profile.
public final class SketchRegion: @unchecked Sendable {
    public let index: Int
    public let face: Shape
    /// Point inside the region (sketch coordinates); used as a stable reference.
    public let sample: Vec2
    public let mesh: TriangleMesh?
    public let area: Double
    /// Visual center for handles and labels (sketch coordinates).
    public let center: Vec2

    init(index: Int, face: Shape, plane: Plane) {
        self.index = index
        self.face = face
        self.area = face.area
        // The fine value holds up to about 100 mm; a region as big as a hall needs no hundredths of a millimetre.
        let size = face.boundingBox.map { simd_length($0.max - $0.min) } ?? 0
        // The mesher's time grows with the square of its nodes, so an outline of thousands of edges (imported drawings)
        // gets a coarse fill. It is only the fill: the outline itself is drawn from the curves.
        let mesh = face.edgeCount > 200
            ? try? face.mesh(linearDeflection: size * 0.005, angularDeflection: 0.8)
            : try? face.mesh(linearDeflection: max(0.02, size * 0.0002), angularDeflection: 0.2)
        self.mesh = mesh
        var best = Vec2.zero
        var bestArea = -1.0
        if let m = mesh {
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let a = m.positions[Int(m.indices[t])], b = m.positions[Int(m.indices[t + 1])], c = m.positions[Int(m.indices[t + 2])]
                let ar = Double(simd_length(simd_cross(b - a, c - a)))
                if ar > bestArea {
                    bestArea = ar
                    let centroid = (a + b + c) / 3
                    best = plane.project(Vec3(Double(centroid.x), Double(centroid.y), Double(centroid.z)))
                }
            }
        }
        self.sample = best
        // Prefer the true centroid as display anchor when it lies inside the region (not for rings).
        if let c = face.faceInfo(0)?.centroid, face.contains(c) {
            self.center = plane.project(c)
        } else {
            self.center = best
        }
    }
}

public struct SketchBuild: @unchecked Sendable {
    public var featureId: UUID
    public var plane: Plane
    public var sketch: Sketch
    public var solve: SolveResult
    public var regions: [SketchRegion]

    /// The region a profile reference names: the anchored point first (follows parameter changes),
    /// then the stored sample.
    public func resolve(_ ref: ProfileRef) -> SketchRegion? {
        if let a = ref.anchor?.position(in: sketch), let r = region(containing: a) { return r }
        return region(containing: ref.sample)
    }

    /// Reference to a region, anchored to the sketch points around it.
    public func profileRef(_ region: SketchRegion) -> ProfileRef {
        // Prefer the visual center when it is inside (more robust than the largest-triangle sample).
        let sample = self.region(containing: region.center) === region ? region.center : region.sample
        return ProfileRef(sketch: featureId, sample: sample, anchor: ProfileAnchor.make(for: sample, in: sketch))
    }

    public func region(containing p: Vec2) -> SketchRegion? {
        // Smallest region containing the point (nested profiles).
        regions.filter { $0.face.contains(plane.point(p)) }.min { $0.area < $1.area }
    }
}

/// The model state after applying a prefix of the timeline.
public struct ModelState: @unchecked Sendable {
    public var bodyOrder: [UUID] = []
    public var bodies: [UUID: BuiltBody] = [:]
    public var sketches: [UUID: SketchBuild] = [:]
    public var errors: [UUID: String] = [:]
    /// Construction planes and axes by feature.
    public var planes: [UUID: Plane] = [:]
    public var axes: [UUID: Axis3] = [:]
    /// Tool geometry of material-adding/removing features, so patterns can apply it again.
    public var tools: [UUID: FeatureTool] = [:]
    /// Threads that are only marked, not modeled (drawing callouts).
    public var threadMarks: [ThreadMark] = []
    /// Copies: copy → original body, and the feature that made the copy (component instances).
    public var copyOf: [UUID: UUID] = [:]
    public var copiedBy: [UUID: UUID] = [:]
    /// Rigid joints: instance → instance it is attached to.
    public var attachments: [InstanceKey: InstanceKey] = [:]
    /// Tessellated tool of the cutting feature being edited (shown as removed material), see `prepareForDisplay`.
    public var cutPreview: (feature: UUID, meshes: [TriangleMesh])?

    public init() {}

    public var orderedBodies: [BuiltBody] { bodyOrder.compactMap { bodies[$0] } }

    /// Centre of the common exact bounding box of some bodies (pivot of a move).
    public func center(of ids: [UUID]) -> Vec3? {
        let boxes = ids.compactMap { bodies[$0]?.exactBounds }
        guard let first = boxes.first else { return nil }
        let lo = boxes.dropFirst().reduce(first.min) { simd_min($0, $1.min) }
        let hi = boxes.dropFirst().reduce(first.max) { simd_max($0, $1.max) }
        return (lo + hi) / 2
    }

    /// Computes tessellation and topology info of every body up front (call off the main thread),
    /// so the UI never triggers OpenCASCADE work or races on the lazy caches.
    /// With `previewing`, also tessellates the tool of that feature if it removes material.
    public mutating func prepareForDisplay(previewing feature: UUID? = nil) {
        for body in bodies.values {
            _ = body.mesh
            _ = body.faceInfos
            _ = body.edgeInfos
            _ = body.volume
            _ = body.area
        }
        cutPreview = nil
        guard let feature, let tool = tools[feature], tool.operation == .cut else { return }
        let meshes = tool.shapes.compactMap { s -> TriangleMesh? in
            guard let bb = s.boundingBox else { return nil }
            return try? s.mesh(linearDeflection: max(0.005, simd_length(bb.max - bb.min) * 0.0008), angularDeflection: 0.25)
        }
        if !meshes.isEmpty { cutPreview = (feature, meshes) }
    }

    mutating func setBody(_ b: BuiltBody) {
        if bodies[b.id] == nil { bodyOrder.append(b.id) }
        bodies[b.id] = b
    }

    mutating func removeBody(_ id: UUID) {
        bodies[id] = nil
        bodyOrder.removeAll { $0 == id }
    }
}

/// Replays the feature timeline into geometry. Each prefix of the timeline is cached by content hash,
/// so editing the last feature (live preview) only recomputes that feature.
public final class ModelBuilder: @unchecked Sendable {
    private var cache: [Int: ModelState] = [:]
    private let lock = NSLock()
    /// Drawing mode: modeled threads are only marked (ISO representation instead of helix geometry).
    public let markThreads: Bool

    public init(markThreads: Bool = false) {
        self.markThreads = markThreads
    }

    public func build(_ doc: CADDocument, upTo count: Int? = nil) -> ModelState {
        let n = min(count ?? doc.activeCount, doc.features.count)
        var evaluator = Evaluator(parameters: doc.parameters)
        var key: Int = {
            var h = Hasher()
            h.combine(doc.parameters)
            return h.finalize()
        }()
        var state = ModelState()
        var liveKeys: Set<Int> = []
        do {
            var h = Hasher()
            h.combine(key)
            h.combine(doc.components)
            key = h.finalize()
        }
        for i in 0..<n {
            let f = doc.features[i]
            var h = Hasher()
            h.combine(key)
            h.combine(f)
            key = h.finalize()
            liveKeys.insert(key)
            lock.lock()
            let cached = cache[key]
            lock.unlock()
            if let cached {
                state = cached
                continue
            }
            if !f.suppressed {
                apply(f, to: &state, evaluator: &evaluator, components: doc.components)
            }
            lock.lock()
            cache[key] = state
            lock.unlock()
        }
        lock.lock()
        if cache.count > 400 { cache = cache.filter { liveKeys.contains($0.key) } }
        lock.unlock()
        return state
    }

    // MARK: Feature application

    func apply(_ f: Feature, to state: inout ModelState, evaluator: inout Evaluator, components: [ComponentDef] = []) {
        do {
            switch f.kind {
            case let .sketch(sk):
                state.sketches[f.id] = try buildSketch(f.id, sk, state: state, evaluator: evaluator)
                if let sb = state.sketches[f.id], !sb.solve.converged {
                    state.errors[f.id] = String(localized: "Skizze ist überbestimmt oder widersprüchlich")
                }
            case let .extrude(e):
                try applyExtrude(f, e, &state, &evaluator)
            case let .revolve(r):
                try applyRevolve(f, r, &state, &evaluator)
            case let .fillet(fi):
                let r = try evaluator.evaluate(fi.radius)
                try modifyEdges(fi.edges, wholeBodies: fi.bodies ?? [], &state, f.id) { try $0.filleted(edges: $1, radius: r) }
            case let .chamfer(c):
                let d = try evaluator.evaluate(c.distance)
                try modifyEdges(c.edges, wholeBodies: c.bodies ?? [], &state, f.id) { try $0.chamfered(edges: $1, distance: d) }
            case let .shell(s):
                try applyShell(f, s, &state, &evaluator)
            case let .importStep(imp):
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("6axis-import-\(f.id).step")
                try imp.stepText.write(to: url, atomically: true, encoding: .utf8)
                defer { try? FileManager.default.removeItem(at: url) }
                let shape = try Shape.readSTEP(from: url)
                state.setBody(BuiltBody(id: f.id, shape: shape, sourceFeature: f.id))
            case let .removeBodies(ids):
                for id in ids { state.removeBody(id) }
            case let .plane(p):
                state.planes[f.id] = try constructionPlane(p, state, &evaluator)
            case let .axis(a):
                state.axes[f.id] = try constructionAxis(a, state)
            case let .hole(h):
                try applyHole(f, h, &state, &evaluator)
            case let .thread(t):
                try applyThread(f, t, &state)
            case let .pattern(p):
                try applyPattern(f, p, &state, &evaluator)
            case let .move(m):
                try applyMove(f, m, &state, &evaluator)
            case let .combine(c):
                try applyCombine(f, c, &state)
            case let .joint(j):
                try applyJoint(f, j, components, &state, &evaluator)
            }
        } catch {
            state.errors[f.id] = (error as? LocalizedError)?.errorDescription ?? "\(error)"
        }
    }

    public func plane(for ref: PlaneRef, in state: ModelState) throws -> Plane {
        switch ref {
        case .xy: return .xy
        case .xz: return .xz
        case .yz: return .yz
        case let .face(bf):
            guard let body = state.bodies[bf.body], let idx = body.resolve(bf.face), let info = body.faceInfos[idx] else {
                throw KernelError("Skizzenebene nicht gefunden")
            }
            guard info.isPlanar else { throw KernelError("Skizzenebene ist nicht eben") }
            return Plane.forFace(point: info.origin, normal: info.normal)
        case let .construction(id):
            guard let p = state.planes[id] else { throw KernelError("Konstruktionsebene nicht gefunden") }
            return p
        }
    }

    func buildSketch(_ id: UUID, _ sk: Sketch, state: ModelState, evaluator: Evaluator) throws -> SketchBuild {
        let plane = try self.plane(for: sk.plane, in: state)
        var solved = sk
        let result = SketchSolver(evaluator: evaluator).solve(&solved)
        let segments = solved.segments()
        var regions: [SketchRegion] = []
        if !segments.isEmpty {
            let compound = try Shape.sketchRegions(plane: plane, segments: segments)
            regions = compound.faces.enumerated().map { SketchRegion(index: $0.offset, face: $0.element, plane: plane) }
        }
        return SketchBuild(featureId: id, plane: plane, sketch: solved, solve: result, regions: regions)
    }

    /// Profile faces with their extrusion normal.
    func profileFaces(_ profiles: [ProfileRef], _ faces: [BodyFaceRef], _ state: ModelState) throws -> [(Shape, Vec3)] {
        var out: [(Shape, Vec3)] = []
        for p in profiles {
            guard let sb = state.sketches[p.sketch] else { throw KernelError("Skizze für Profil fehlt") }
            guard let region = sb.resolve(p) else { throw KernelError("Profil nicht mehr gefunden") }
            out.append((region.face, sb.plane.normal))
        }
        for fr in faces {
            guard let body = state.bodies[fr.body], let idx = body.resolve(fr.face), let info = body.faceInfos[idx] else {
                throw KernelError("Fläche nicht mehr gefunden")
            }
            guard info.isPlanar else { throw KernelError("Nur ebene und zylindrische Flächen können extrudiert werden") }
            out.append((try body.shape.face(idx), info.normal))
        }
        if out.isEmpty { throw KernelError("Kein Profil ausgewählt") }
        return out
    }

    func applyExtrude(_ f: Feature, _ e: ExtrudeFeature, _ state: inout ModelState, _ ev: inout Evaluator) throws {
        let d1 = try ev.evaluate(e.distance)
        let d2 = e.extent == .twoSides ? try ev.evaluate(e.distance2) : 0
        // Range along the normal the material spans.
        let (a, b): (Double, Double)
        switch e.extent {
        case .oneSide: (a, b) = (0, d1)
        case .symmetric: (a, b) = (-d1 / 2, d1 / 2)
        case .twoSides: (a, b) = (-d2, d1)
        }
        var tools: [Shape] = []
        let round = e.faces.filter { isCylinderFace($0, state) }
        let flat = e.faces.filter { !round.contains($0) }
        let flatFaces = round.isEmpty || !e.profiles.isEmpty || !flat.isEmpty ? try profileFaces(e.profiles, flat, state) : []
        for (face, n) in flatFaces {
            tools.append(a == 0 ? try face.extruded(n * b) : try face.translated(n * a).extruded(n * (b - a)))
        }
        // Round faces move along their radius: pulling the bore or the outside of a tube changes its radius.
        for fr in round {
            guard let body = state.bodies[fr.body], let idx = body.resolve(fr.face) else { throw KernelError("Fläche nicht mehr gefunden") }
            tools.append(try body.shape.cylinderFaceOffset(face: idx, from: a, to: b))
        }
        state.tools[f.id] = FeatureTool(shapes: tools, operation: e.operation, targets: e.targets)
        try combine(tools, op: e.operation, targets: e.targets, preferred: e.faces.map(\.body), feature: f.id, &state)
    }

    func isCylinderFace(_ fr: BodyFaceRef, _ state: ModelState) -> Bool {
        guard let body = state.bodies[fr.body], let idx = body.resolve(fr.face) else { return false }
        return body.faceInfos[idx]?.isCylinder == true
    }

    func applyRevolve(_ f: Feature, _ r: RevolveFeature, _ state: inout ModelState, _ ev: inout Evaluator) throws {
        let angle = try ev.evaluate(r.angle, kind: .angle) * .pi / 180
        guard let axisRef = r.axis else { throw KernelError("Keine Drehachse gewählt") }
        let (o, dir) = try axis(axisRef, state)
        let tools = try profileFaces(r.profiles, [], state).map { try $0.0.revolved(origin: o, axis: dir, angle: angle) }
        state.tools[f.id] = FeatureTool(shapes: tools, operation: r.operation, targets: r.targets)
        try combine(tools, op: r.operation, targets: r.targets, feature: f.id, &state)
    }

    public func axis(_ ref: AxisRef, _ state: ModelState) throws -> (Vec3, Vec3) {
        switch ref {
        case .x: return (.zero, Vec3(1, 0, 0))
        case .y: return (.zero, Vec3(0, 1, 0))
        case .z: return (.zero, Vec3(0, 0, 1))
        case let .sketchLine(sid, cid):
            guard let sb = state.sketches[sid], let c = sb.sketch.curve(cid), case let .line(a, b) = c.geometry,
                  let pa = sb.sketch.point(a), let pb = sb.sketch.point(b), simd_distance(pa, pb) > 1e-9 else {
                throw KernelError("Drehachse nicht gefunden")
            }
            let p0 = sb.plane.point(pa), p1 = sb.plane.point(pb)
            return (p0, simd_normalize(p1 - p0))
        case let .edge(be):
            guard let body = state.bodies[be.body], let idx = body.resolve(be.edge), let info = body.edgeInfos[idx] else {
                throw KernelError("Achse nicht mehr gefunden")
            }
            // Circular edges stand for their axis (e.g. the rim of a hole).
            if info.kind == .circle, info.radius > 0 { return (info.center, simd_normalize(info.axis)) }
            guard info.kind == .line else { throw KernelError("Drehachse muss eine gerade Kante sein") }
            return (info.start, simd_normalize(info.end - info.start))
        case let .cylinder(bf):
            guard let body = state.bodies[bf.body], let idx = body.resolve(bf.face), let info = body.faceInfos[idx],
                  info.surface == .cylinder || info.surface == .cone else { throw KernelError("Zylinderfläche nicht mehr gefunden") }
            return (info.axisOrigin, simd_normalize(info.axisDir))
        case let .construction(id):
            guard let a = state.axes[id] else { throw KernelError("Konstruktionsachse nicht gefunden") }
            return (a.origin, a.direction)
        }
    }

    /// `preferred`: bodies the tool grows from (the owners of extruded faces); without explicit targets
    /// they come first, so a join keeps their identity.
    func combine(_ tools: [Shape], op: BodyOperation, targets: [UUID], preferred: [UUID] = [],
                 feature: UUID, _ state: inout ModelState) throws {
        guard !tools.isEmpty else { throw KernelError("Keine Geometrie erzeugt") }
        let tool = tools.count == 1 ? tools[0] : try Shape.fuseAll(tools)

        /// Bodies the tool really touches or overlaps. The bounding boxes only pre-filter: a box around
        /// a curved or hollow part (a bracket, a tube) overlaps much more than the part itself.
        func overlapping() -> [UUID] {
            guard let tb = tool.boundingBox else { return [] }
            let eps = 1e-6
            let hits = state.bodyOrder.filter { id in
                guard let shape = state.bodies[id]?.shape, let bb = shape.boundingBox else { return false }
                guard !(bb.max.x < tb.min.x - eps || bb.min.x > tb.max.x + eps ||
                        bb.max.y < tb.min.y - eps || bb.min.y > tb.max.y + eps ||
                        bb.max.z < tb.min.z - eps || bb.min.z > tb.max.z + eps) else { return false }
                guard let d = shape.distance(to: tool) else { return true }
                return d.distance <= 1e-5
            }
            return hits.filter { preferred.contains($0) } + hits.filter { !preferred.contains($0) }
        }
        let chosen = targets.isEmpty ? overlapping() : targets.filter { state.bodies[$0] != nil }

        switch op {
        case .newBody:
            state.setBody(BuiltBody(id: feature, shape: tool, sourceFeature: feature))
        case .join:
            guard let first = chosen.first, let base = state.bodies[first] else {
                state.setBody(BuiltBody(id: feature, shape: tool, sourceFeature: feature))
                return
            }
            var result = try base.shape.boolean(.fuse, tool)
            for other in chosen.dropFirst() {
                if let b = state.bodies[other] {
                    result = try result.boolean(.fuse, b.shape)
                    state.removeBody(other)
                }
            }
            state.setBody(BuiltBody(id: first, shape: result, sourceFeature: feature))
        case .cut:
            guard !chosen.isEmpty else { throw KernelError("Kein Körper zum Ausschneiden getroffen") }
            for id in chosen {
                guard let b = state.bodies[id] else { continue }
                let r = try b.shape.boolean(.cut, tool)
                if r.solidCount == 0 { state.removeBody(id) } else { state.setBody(BuiltBody(id: id, shape: r, sourceFeature: feature)) }
            }
        case .intersect:
            guard !chosen.isEmpty else { throw KernelError("Kein Körper zum Schneiden getroffen") }
            for id in chosen {
                guard let b = state.bodies[id] else { continue }
                let r = try b.shape.boolean(.common, tool)
                if r.solidCount == 0 { state.removeBody(id) } else { state.setBody(BuiltBody(id: id, shape: r, sourceFeature: feature)) }
            }
        }
    }

    func modifyEdges(_ edges: [BodyEdgeRef], wholeBodies: [UUID], _ state: inout ModelState, _ feature: UUID,
                     _ op: (Shape, [Int]) throws -> Shape) throws {
        guard !edges.isEmpty || !wholeBodies.isEmpty else { throw KernelError("Keine Kanten ausgewählt") }
        let byBody = Dictionary(grouping: edges, by: \.body)
        for bodyId in Set(byBody.keys).union(wholeBodies) {
            guard let body = state.bodies[bodyId] else { throw KernelError("Körper nicht mehr vorhanden") }
            // Whole bodies are resolved here, so new edges (a later hole in an earlier step) are included.
            let whole = wholeBodies.contains(bodyId)
            let idx = whole ? body.sharpEdges : Array(Set((byBody[bodyId] ?? []).compactMap { body.resolve($0.edge) })).sorted()
            guard !idx.isEmpty else { throw KernelError(whole ? "Der Körper hat keine Kanten" : "Kanten nicht mehr gefunden") }
            let result = try op(body.shape, idx)
            // OCCT also returns broken solids when a value does not fit between the edges.
            if whole && !result.isValid { throw KernelError("Der Wert ist zu groß für diesen Körper") }
            state.setBody(BuiltBody(id: bodyId, shape: result, sourceFeature: feature))
        }
    }

    func applyShell(_ f: Feature, _ s: ShellFeature, _ state: inout ModelState, _ ev: inout Evaluator) throws {
        let t = try ev.evaluate(s.thickness)
        var byBody = Dictionary(grouping: s.faces, by: \.body).mapValues { $0.map(\.face) }
        if byBody.isEmpty, let b = s.body { byBody[b] = [] }
        guard !byBody.isEmpty else { throw KernelError("Keine Fläche oder kein Körper ausgewählt") }
        for (bodyId, refs) in byBody {
            guard let body = state.bodies[bodyId] else { throw KernelError("Körper nicht mehr vorhanden") }
            let idx = Array(Set(refs.compactMap { body.resolve($0) })).sorted()
            state.setBody(BuiltBody(id: bodyId, shape: try body.shape.shelled(removing: idx, thickness: t), sourceFeature: f.id))
        }
    }
}
