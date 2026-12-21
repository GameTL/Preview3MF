import XCTest
import SceneKit
import simd
@testable import Preview3MF

final class ThumbnailFramingTests: XCTestCase {
    private let icon = CGRect(x: 0, y: 0, width: 256, height: 256)

    // MARK: - Slicer pictures

    /// A picture that is `background` all over except for one red box (origin bottom left).
    private func picture(width: Int, height: Int, box: CGRect?, background: CGColor? = nil) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if let background {
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        if let box {
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(box)
        }
        return try XCTUnwrap(context.makeImage())
    }

    func testContentBoundsFindTheOpaquePartRightWayUp() throws {
        let image = try picture(width: 200, height: 100, box: CGRect(x: 20, y: 10, width: 40, height: 30))
        let bounds = try XCTUnwrap(ThumbnailFraming.contentBounds(of: image))
        XCTAssertEqual(bounds.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(bounds.minY, 0.1, accuracy: 0.001)
        XCTAssertEqual(bounds.width, 0.2, accuracy: 0.001)
        XCTAssertEqual(bounds.height, 0.3, accuracy: 0.001)
    }

    func testContentBoundsIgnoreAFaintShadow() throws {
        let image = try picture(width: 100, height: 100, box: CGRect(x: 40, y: 40, width: 20, height: 20),
                                background: CGColor(red: 0, green: 0, blue: 0, alpha: 0.02))
        let bounds = try XCTUnwrap(ThumbnailFraming.contentBounds(of: image))
        XCTAssertEqual(bounds.width, 0.2, accuracy: 0.001)
    }

    func testPhotosAndBlankPicturesAreLeftAlone() throws {
        let photo = try picture(width: 240, height: 180, box: CGRect(x: 80, y: 60, width: 40, height: 40),
                                background: CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        XCTAssertNil(ThumbnailFraming.zoomedRect(for: photo, in: icon, current: icon))
        let blank = try picture(width: 100, height: 100, box: nil)
        XCTAssertNil(ThumbnailFraming.zoomedRect(for: blank, in: icon, current: icon))
    }

    func testZoomedPictureCentresTheModelInsideThePadding() throws {
        // A wide, small box down in one corner of the plate.
        let image = try picture(width: 512, height: 512, box: CGRect(x: 32, y: 64, width: 128, height: 64))
        let rect = try XCTUnwrap(ThumbnailFraming.zoomedRect(for: image, in: icon, current: icon))
        let drawn = CGRect(x: rect.minX + rect.width * 32 / 512, y: rect.minY + rect.height * 64 / 512,
                           width: rect.width * 128 / 512, height: rect.height * 64 / 512)
        XCTAssertEqual(drawn.midX, icon.midX, accuracy: 0.5)
        XCTAssertEqual(drawn.midY, icon.midY, accuracy: 0.5)
        XCTAssertEqual(drawn.width, icon.width * (1 - 2 * ThumbnailFraming.padding), accuracy: 0.5)
        XCTAssertEqual(rect.width, rect.height, accuracy: 0.001, "Must not stretch the picture")
    }

    func testAModelAlreadyFillingItsPictureIsNotShrunk() throws {
        let image = try picture(width: 512, height: 512, box: CGRect(x: 2, y: 2, width: 508, height: 508))
        XCTAssertNil(ThumbnailFraming.zoomedRect(for: image, in: icon, current: icon))
    }

    // MARK: - Rendered models

    private func box(size: SIMD3<Float>, at origin: SIMD3<Float> = .zero) -> BuildItem {
        let corners = (0..<8).map { i in
            origin + size * SIMD3(Float(i & 1), Float(i >> 1 & 1), Float(i >> 2 & 1))
        }
        return BuildItem(
            mesh: MeshData(vertices: corners, triangles: [
                (0, 2, 1), (1, 2, 3), (4, 5, 6), (5, 7, 6), (0, 1, 4), (1, 5, 4),
                (2, 6, 3), (3, 6, 7), (0, 4, 2), (2, 4, 6), (1, 3, 5), (3, 7, 5),
            ]),
            transform: matrix_identity_float4x4)
    }

    /// Where the model lands in the picture, -1...1 on each axis.
    private func outline(of scene: SCNScene, aspect: Float) throws -> (low: SIMD2<Float>, high: SIMD2<Float>) {
        let cameraNode = try XCTUnwrap(scene.rootNode.childNodes.first { $0.camera != nil })
        let camera = try XCTUnwrap(cameraNode.camera)
        let slope = tanf(Float(camera.fieldOfView) * .pi / 360)
        let flat = camera.usesOrthographicProjection ? Float(camera.orthographicScale) : nil
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        scene.rootNode.enumerateHierarchy { node, _ in
            guard let source = node.geometry?.sources(for: .vertex).first else { return }
            source.data.withUnsafeBytes { raw in
                for i in 0..<source.vectorCount {
                    let at = source.dataOffset + i * source.dataStride
                    let local = SIMD4(raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self), 1)
                    let p = cameraNode.simdWorldTransform.inverse * (node.simdWorldTransform * local)
                    XCTAssertLessThan(p.z, 0, "Must be in front of the camera")
                    let seen = SIMD2(p.x / aspect, p.y) / (flat ?? -p.z * slope)
                    low = simd_min(low, seen)
                    high = simd_max(high, seen)
                }
            }
        }
        return (low, high)
    }

    private func assertFits(_ items: [BuildItem], aspect: Float = 1, line: UInt = #line) throws {
        for fit in [ThumbnailFraming.fitCamera, ThumbnailFraming.fitOrthographicCamera] {
            let scene = SceneBuilder.buildScene(from: items, showBuildPlate: false)
            fit(scene, CGFloat(aspect))
            let (low, high) = try outline(of: scene, aspect: aspect)
            let edge = 1 - 2 * Float(ThumbnailFraming.padding)
            XCTAssertEqual(max(high.x, high.y), edge, accuracy: 0.005, "Should reach the padding", line: line)
            XCTAssertEqual(low.x, -high.x, accuracy: 0.01, "Should be centred across", line: line)
            XCTAssertEqual(low.y, -high.y, accuracy: 0.01, "Should be centred up and down", line: line)
        }
    }

    func testCameraFitsModelsOfAnyShape() throws {
        try assertFits([box(size: SIMD3(20, 20, 20))])
        try assertFits([box(size: SIMD3(80, 20, 3))])               // a nametag
        try assertFits([box(size: SIMD3(5, 5, 200))])               // a tower
        try assertFits([box(size: SIMD3(0.01, 0.02, 0.01))])
        try assertFits([box(size: SIMD3(30, 30, 0), at: SIMD3(500, -900, 0))])
        try assertFits([box(size: SIMD3(10, 10, 10)), box(size: SIMD3(40, 5, 5), at: SIMD3(150, 90, 0))])
    }

    func testCameraFitsAPictureThatIsNotSquare() throws {
        try assertFits([box(size: SIMD3(80, 20, 3))], aspect: 2)
        try assertFits([box(size: SIMD3(80, 20, 3))], aspect: 0.5)
    }

    func testFittingKeepsTheViewingAngle() throws {
        let scene = SceneBuilder.buildScene(from: [box(size: SIMD3(80, 20, 3))], showBuildPlate: false)
        let cameraNode = try XCTUnwrap(scene.rootNode.childNodes.first { $0.camera != nil })
        let before = cameraNode.simdWorldFront
        ThumbnailFraming.fitCamera(in: scene, aspect: 1)
        XCTAssertLessThan(simd_distance(before, cameraNode.simdWorldFront), 0.0001)
        ThumbnailFraming.fitOrthographicCamera(in: scene, aspect: 1)
        XCTAssertLessThan(simd_distance(before, cameraNode.simdWorldFront), 0.0001)
    }

    func testOrthographicWithoutZoomKeepsTheModelsSize() throws {
        // Small and far from the camera, so perspective hardly changes its outline.
        let scene = SceneBuilder.buildScene(from: [box(size: SIMD3(1, 1, 1))], showBuildPlate: false)
        let cameraNode = try XCTUnwrap(scene.rootNode.childNodes.first { $0.camera != nil })
        cameraNode.simdPosition *= 100
        let before = try outline(of: scene, aspect: 1)
        ThumbnailFraming.makeOrthographic(scene)
        XCTAssertEqual(cameraNode.camera?.usesOrthographicProjection, true)
        let after = try outline(of: scene, aspect: 1)
        XCTAssertEqual(after.high.x, before.high.x, accuracy: before.high.x * 0.02)
        XCTAssertEqual(after.high.y, before.high.y, accuracy: before.high.y * 0.02)
    }

    func testAnEmptySceneLeavesTheCameraAlone() throws {
        let scene = SceneBuilder.buildScene(from: [], showBuildPlate: false)
        let cameraNode = try XCTUnwrap(scene.rootNode.childNodes.first { $0.camera != nil })
        let fieldOfView = cameraNode.camera?.fieldOfView
        ThumbnailFraming.fitCamera(in: scene, aspect: 1)
        ThumbnailFraming.fitOrthographicCamera(in: scene, aspect: 1)
        XCTAssertEqual(cameraNode.camera?.fieldOfView, fieldOfView)
        XCTAssertEqual(cameraNode.camera?.usesOrthographicProjection, false)
    }
}
