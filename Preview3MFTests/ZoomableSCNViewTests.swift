import XCTest
import SceneKit
@testable import Preview3MF

final class ZoomableSCNViewTests: XCTestCase {

    /// A view looking down -Z at the origin from 50 units away.
    private func makeView() -> ZoomableSCNView {
        let view = ZoomableSCNView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view.scene = makeScene()
        view.allowsCameraControl = true
        return view
    }

    private func makeScene() -> SCNScene {
        let scene = SCNScene()
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = SCNVector3(0, 0, 50)
        scene.rootNode.addChildNode(camera)
        return scene
    }

    /// `deltaY` is positive downwards, as AppKit reports it.
    private func drag(_ type: CGEventType, _ button: CGMouseButton, dx: Int64, dy: Int64) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type,
                                          mouseCursorPosition: .zero, mouseButton: button))
        event.setIntegerValueField(.mouseEventDeltaX, value: dx)
        event.setIntegerValueField(.mouseEventDeltaY, value: dy)
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    private func cameraPosition(_ view: ZoomableSCNView) throws -> SCNVector3 {
        try XCTUnwrap(view.defaultCameraController.pointOfView).worldPosition
    }

    /// Where a world point lands in the view, for a camera still facing -Z.
    private func screenOffset(of point: SCNVector3, in view: ZoomableSCNView) throws -> CGPoint {
        let camera = try cameraPosition(view)
        let fov = try XCTUnwrap(view.defaultCameraController.pointOfView?.camera).fieldOfView
        let pointsPerUnit = view.bounds.height / (2 * (camera.z - point.z) * tan(fov * .pi / 360))
        return CGPoint(x: (point.x - camera.x) * pointsPerUnit, y: (point.y - camera.y) * pointsPerUnit)
    }

    func testRightDragKeepsModelUnderCursor() throws {
        let view = makeView()
        view.rightMouseDragged(with: try drag(.rightMouseDragged, .right, dx: 60, dy: 40))

        // Right and down on screen, by exactly as far as the cursor went.
        let offset = try screenOffset(of: SCNVector3Zero, in: view)
        XCTAssertEqual(offset.x, 60, accuracy: 0.01)
        XCTAssertEqual(offset.y, -40, accuracy: 0.01)
        XCTAssertEqual(try cameraPosition(view).z, 50, accuracy: 0.001)
    }

    func testMiddleDragPansLikeRightDrag() throws {
        let view = makeView()
        view.otherMouseDragged(with: try drag(.otherMouseDragged, .center, dx: 60, dy: 40))

        let offset = try screenOffset(of: SCNVector3Zero, in: view)
        XCTAssertEqual(offset.x, 60, accuracy: 0.01)
        XCTAssertEqual(offset.y, -40, accuracy: 0.01)
    }

    func testOtherButtonsDoNotPan() throws {
        let view = makeView()
        let back = try XCTUnwrap(CGMouseButton(rawValue: 3))
        view.otherMouseDragged(with: try drag(.otherMouseDragged, back, dx: 60, dy: 40))
        XCTAssertEqual(try cameraPosition(view).x, 0, accuracy: 0.001)
    }

    func testPanTracksCursorWhenZoomedIn() throws {
        let view = makeView()
        view.defaultCameraController.translateInCameraSpaceBy(x: 0, y: 0, z: -40)
        view.rightMouseDragged(with: try drag(.rightMouseDragged, .right, dx: 60, dy: 0))
        XCTAssertEqual(try screenOffset(of: SCNVector3Zero, in: view).x, 60, accuracy: 0.01)
    }

    func testOrbitCentreFollowsPan() throws {
        let view = makeView()
        let controller = view.defaultCameraController
        // From the side, so camera axes and world axes differ.
        controller.rotateBy(x: 90, y: 0)
        let before = try cameraPosition(view)
        view.rightMouseDragged(with: try drag(.rightMouseDragged, .right, dx: 60, dy: 40))
        let after = try cameraPosition(view)

        XCTAssertGreaterThan(abs(after.z - before.z), 1)
        XCTAssertEqual(controller.target.x, after.x - before.x, accuracy: 0.001)
        XCTAssertEqual(controller.target.y, after.y - before.y, accuracy: 0.001)
        XCTAssertEqual(controller.target.z, after.z - before.z, accuracy: 0.001)
    }

    func testNewSceneResetsPan() throws {
        let view = makeView()
        view.rightMouseDragged(with: try drag(.rightMouseDragged, .right, dx: 60, dy: 40))
        view.scene = makeScene()
        XCTAssertEqual(try cameraPosition(view).x, 0, accuracy: 0.001)
        XCTAssertEqual(view.defaultCameraController.target.x, 0, accuracy: 0.001)
    }
}
