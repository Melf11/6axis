import XCTest
import simd
@testable import SixAxisCore

/// Pushing and pulling body faces: round faces change their radius, a join only reaches bodies it touches.
final class ExtrudeFaceTests: XCTestCase {
    /// Tube on the XY plane, extruded by `height`; returns the extrusion (= body) id.
    func tube(_ doc: inout CADDocument, inner: Double, outer: Double, height: Double = 20, at c: Vec2 = .zero) -> UUID {
        var sk = Sketch(plane: .xy)
        let cp = sk.addPoint(c)
        sk.addCircle(center: cp, radius: inner)
        sk.addCircle(center: cp, radius: outer)
        let s = Feature(name: "Skizze", kind: .sketch(sk))
        var ex = ExtrudeFeature()
        ex.profiles = [ProfileRef(sketch: s.id, sample: c + Vec2((inner + outer) / 2, 0))]
        ex.distance = "\(height)"
        let f = Feature(name: "Extrusion", kind: .extrude(ex))
        doc.features += [s, f]
        return f.id
    }

    func face(_ state: ModelState, _ body: UUID, where pick: (FaceInfo) -> Bool) throws -> BodyFaceRef {
        let b = try XCTUnwrap(state.bodies[body])
        let i = try XCTUnwrap(b.faceInfos.firstIndex { $0.map(pick) == true })
        return BodyFaceRef(body: body, face: try XCTUnwrap(b.faceRef(i)))
    }

    func pull(_ doc: inout CADDocument, _ face: BodyFaceRef, _ distance: String, _ op: BodyOperation) {
        var ex = ExtrudeFeature()
        ex.faces = [face]
        ex.distance = distance
        ex.operation = op
        doc.features.append(Feature(name: "Ziehen", kind: .extrude(ex)))
    }

    func ring(_ ri: Double, _ ro: Double, _ h: Double) -> Double { .pi * (ro * ro - ri * ri) * h }

    func testTubeRadiiByPullingRoundFaces() throws {
        let cases: [(inner: Bool, distance: String, op: BodyOperation, ri: Double, ro: Double)] = [
            (true, "2", .join, 10, 14),     // bore gets smaller
            (true, "-1", .cut, 13, 14),     // bore gets bigger
            (false, "3", .join, 12, 17),    // outside grows
            (false, "-1", .cut, 12, 13),    // outside shrinks
        ]
        for c in cases {
            var doc = CADDocument()
            let t = tube(&doc, inner: 12, outer: 14)
            let before = ModelBuilder().build(doc)
            let ref = try face(before, t) { $0.isCylinder && abs($0.radius - (c.inner ? 12 : 14)) < 1e-6 }
            pull(&doc, ref, c.distance, c.op)
            let state = ModelBuilder().build(doc)
            XCTAssertTrue(state.errors.isEmpty, "\(c): \(state.errors)")
            XCTAssertEqual(state.bodyOrder, [t], "\(c)")
            XCTAssertEqual(try XCTUnwrap(state.bodies[t]).shape.volume, ring(c.ri, c.ro, 20), accuracy: 0.05, "\(c)")
        }
    }

    func testRoundFaceCannotShrinkToNothing() throws {
        var doc = CADDocument()
        let t = tube(&doc, inner: 12, outer: 14)
        let ref = try face(ModelBuilder().build(doc), t) { $0.isCylinder && abs($0.radius - 12) < 1e-6 }
        pull(&doc, ref, "13", .join)
        XCTAssertFalse(ModelBuilder().build(doc).errors.isEmpty)
    }

    /// The tube sits inside the bounding box of an earlier, larger ring without touching it.
    /// Pulling the tube's top face with "join" must grow the tube, not merge everything into the ring.
    func testJoinOnlyReachesTouchedBodies() throws {
        var doc = CADDocument()
        let big = tube(&doc, inner: 30, outer: 40)
        let small = tube(&doc, inner: 12, outer: 14)
        let top = try face(ModelBuilder().build(doc), small) { $0.isPlanar && $0.normal.z > 0.9 }
        pull(&doc, top, "20", .join)
        let state = ModelBuilder().build(doc)
        XCTAssertTrue(state.errors.isEmpty, "\(state.errors)")
        XCTAssertEqual(Set(state.bodyOrder), [big, small])
        XCTAssertEqual(try XCTUnwrap(state.bodies[big]).shape.volume, ring(30, 40, 20), accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(state.bodies[small]).shape.volume, ring(12, 14, 40), accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(state.bodies[small]).shape.solidCount, 1)
    }

    /// A tool completely inside a body still counts as touching it.
    func testJoinFindsBodyContainingTheTool() throws {
        var doc = CADDocument()
        let t = tube(&doc, inner: 5, outer: 20)
        var sk = Sketch(plane: .xy)
        let cp = sk.addPoint(Vec2(12, 0))
        sk.addCircle(center: cp, radius: 2)
        let s = Feature(name: "Skizze", kind: .sketch(sk))
        var ex = ExtrudeFeature()
        ex.profiles = [ProfileRef(sketch: s.id, sample: Vec2(12, 0))]
        ex.distance = "5"
        ex.operation = .cut
        doc.features += [s, Feature(name: "Tasche", kind: .extrude(ex))]
        let state = ModelBuilder().build(doc)
        XCTAssertTrue(state.errors.isEmpty, "\(state.errors)")
        XCTAssertEqual(try XCTUnwrap(state.bodies[t]).shape.volume, ring(5, 20, 20) - .pi * 4 * 5, accuracy: 0.05)
    }
}
