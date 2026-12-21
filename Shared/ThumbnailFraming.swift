import CoreGraphics
import SceneKit
import simd

/// Zooms a thumbnail in on the model, so a small print on a big plate, or a long thin one,
/// fills its icon instead of floating in the middle of it.
enum ThumbnailFraming {
    /// Space left on each side of the model, as a fraction of the icon.
    static let padding: CGFloat = 0.07

    /// Alpha below this is a faint shadow or antialiasing fringe, not the model.
    private static let visibleAlpha: UInt8 = 13
    /// Finding the model's edges to within 1/512 of the picture is plenty for an icon.
    private static let scanSize: CGFloat = 512

    /// Where to draw a slicer's picture so the model in it fills `rect`, less the padding.
    ///
    /// Slicers render the plate on a transparent background, so the model is whatever isn't
    /// transparent. Nil when there is nothing to zoom in on: a photo cover, which has no
    /// transparent margin, or a model that would come out no bigger than in `current`.
    static func zoomedRect(for image: CGImage, in rect: CGRect, current: CGRect) -> CGRect? {
        guard let content = contentBounds(of: image) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let area = rect.insetBy(dx: rect.width * padding, dy: rect.height * padding)
        let scale = min(area.width / (content.width * size.width),
                        area.height / (content.height * size.height))
        guard scale.isFinite, size.width * scale > current.width else { return nil }
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: rect.midX - content.midX * width, y: rect.midY - content.midY * height,
                      width: width, height: height)
    }

    /// The part of a picture that isn't transparent, as fractions of its size with the origin
    /// at the bottom left. Nil for a picture with no transparency, or nothing but.
    static func contentBounds(of image: CGImage) -> CGRect? {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return nil
        default: break
        }
        let shrink = min(1, scanSize / CGFloat(max(image.width, image.height)))
        let width = max(1, Int(CGFloat(image.width) * shrink))
        let height = max(1, Int(CGFloat(image.height) * shrink))
        var alpha = [UInt8](repeating: 0, count: width * height)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        var minX = width, maxX = -1, minRow = height, maxRow = -1
        for row in 0..<height {
            for x in 0..<width where alpha[row * width + x] >= visibleAlpha {
                minX = min(minX, x); maxX = max(maxX, x)
                minRow = min(minRow, row); maxRow = max(maxRow, row)
            }
        }
        guard maxX >= 0, maxX - minX + 1 < width || maxRow - minRow + 1 < height else { return nil }
        // Bitmap rows run down from the top.
        return CGRect(x: CGFloat(minX) / CGFloat(width),
                      y: CGFloat(height - 1 - maxRow) / CGFloat(height),
                      width: CGFloat(maxX - minX + 1) / CGFloat(width),
                      height: CGFloat(maxRow - minRow + 1) / CGFloat(height))
    }

    /// Moves a scene's camera, without turning it, to where the model just fills the picture,
    /// less the padding. `aspect` is the picture's width over its height.
    ///
    /// Works from the model's vertices rather than its bounding box, whose corners are often
    /// empty and would leave the model small and off centre.
    static func fitCamera(in scene: SCNScene, aspect: CGFloat) {
        guard aspect > 0, aspect.isFinite,
              let cameraNode = scene.rootNode.childNodes.first(where: { $0.camera != nil }),
              let camera = cameraNode.camera,
              let model = scene.rootNode.childNode(
                withName: SceneBuilder.turntableNodeName, recursively: false) else { return }

        // A longer lens than the preview's: moved in close, the default one would exaggerate
        // the near end of the model.
        let fieldOfView: CGFloat = 30
        let usable = Float(tan(fieldOfView * .pi / 360) * (1 - 2 * padding))
        let slope = SIMD2<Float>(usable * Float(aspect), usable)

        // Everything below is in the camera's axes (it looks down -z) but centred on the scene.
        let turn = cameraNode.simdWorldOrientation.inverse

        // A camera at (c, d) sees a point p when |p.x - c| <= slope * (d - p.z). The points
        // that push hardest from either side fix both the distance and the centre.
        var right = SIMD2<Float>(repeating: -.infinity), left = right
        var nearest = -Float.infinity
        forEachVertex(under: model, turnedBy: turn) { p in
            let sideways = SIMD2(p.x, p.y) / slope
            right = simd_max(right, sideways + p.z)
            left = simd_max(left, p.z - sideways)
            nearest = max(nearest, p.z)
        }
        let distance = ((right + left) / 2).max()
        guard distance.isFinite, distance > nearest else { return }
        var center = slope * (right - left) / 2

        // That centres the axis that decided the distance. On the other the model has room
        // to spare, and perspective leaves it slightly to one side; settle it in the middle.
        for _ in 0..<2 {
            var low = SIMD2<Float>(repeating: .infinity), high = -low
            forEachVertex(under: model, turnedBy: turn) { p in
                let seen = (SIMD2(p.x, p.y) - center) / (distance - p.z)
                low = simd_min(low, seen)
                high = simd_max(high, seen)
            }
            center += (low + high) / 2 * distance
        }

        camera.projectionDirection = .vertical
        camera.fieldOfView = fieldOfView
        cameraNode.simdWorldPosition = cameraNode.simdWorldOrientation.act(
            SIMD3(center.x, center.y, distance))
    }

    /// Takes the perspective out of a scene, so parallel edges stay parallel. The model keeps
    /// the size it had at the centre of the picture.
    static func makeOrthographic(_ scene: SCNScene) {
        guard let cameraNode = scene.rootNode.childNodes.first(where: { $0.camera != nil }),
              let camera = cameraNode.camera else { return }
        let distance = CGFloat(simd_length(cameraNode.simdWorldPosition))
        camera.projectionDirection = .vertical
        camera.orthographicScale = distance * tan(camera.fieldOfView * .pi / 360)
        camera.usesOrthographicProjection = true
    }

    /// `fitCamera` for a picture without perspective: distance no longer changes the model's
    /// size, so the model's outline sets the scale and centre directly.
    static func fitOrthographicCamera(in scene: SCNScene, aspect: CGFloat) {
        guard aspect > 0, aspect.isFinite,
              let cameraNode = scene.rootNode.childNodes.first(where: { $0.camera != nil }),
              let camera = cameraNode.camera,
              let model = scene.rootNode.childNode(
                withName: SceneBuilder.turntableNodeName, recursively: false) else { return }

        var low = SIMD3<Float>(repeating: .infinity), high = -low
        forEachVertex(under: model, turnedBy: cameraNode.simdWorldOrientation.inverse) { p in
            low = simd_min(low, p)
            high = simd_max(high, p)
        }
        let size = high - low
        // The scale is half the height of what the camera sees.
        let halfHeight = max(size.y, size.x / Float(aspect)) / 2
        guard halfHeight.isFinite, halfHeight > 0 else { return }

        camera.projectionDirection = .vertical
        camera.orthographicScale = CGFloat(halfHeight) / (1 - 2 * padding)
        camera.usesOrthographicProjection = true
        // Far enough back to have the whole model in front of the camera.
        let center = (low + high) / 2
        cameraNode.simdWorldPosition = cameraNode.simdWorldOrientation.act(
            SIMD3(center.x, center.y, high.z + max(size.z, halfHeight)))
    }

    private static func forEachVertex(under root: SCNNode, turnedBy turn: simd_quatf,
                                      _ body: (SIMD3<Float>) -> Void) {
        root.enumerateHierarchy { node, _ in
            guard let source = node.geometry?.sources(for: .vertex).first,
                  source.usesFloatComponents, source.bytesPerComponent == 4,
                  source.componentsPerVector >= 3 else { return }
            let transform = simd_float4x4(turn) * node.simdWorldTransform
            source.data.withUnsafeBytes { raw in
                for i in 0..<source.vectorCount {
                    let at = source.dataOffset + i * source.dataStride
                    let p = transform * SIMD4(
                        raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self), 1)
                    guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { continue }
                    body(SIMD3(p.x, p.y, p.z))
                }
            }
        }
    }
}
