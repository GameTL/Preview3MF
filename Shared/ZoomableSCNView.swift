import SceneKit
import AppKit

/// An `SCNView` that adds scroll-wheel zoom and panning to SceneKit's built-in camera
/// control. The default controller handles orbit (drag) and trackpad pinch, but ignores the
/// scroll wheel and the other mouse buttons. Scrolling dollies the camera toward/away from
/// its target; a two-finger click-drag (a right-drag to AppKit) or a middle-drag slides it.
final class ZoomableSCNView: SCNView {

    /// The initial framing distance, captured on first scroll, used to bound zoom range.
    private var baselineDistance: CGFloat?

    /// Left/right arrow, as -1/+1.
    ///
    /// Confirmed dead inside Quick Look and kept anyway, because this class is compiled
    /// into the host app too, where the keys do work. The extension is a remote view
    /// service: its view is hosted in the Quick Look panel's process, so nothing here can
    /// become first responder of that window, and the panel claims the arrows for stepping
    /// through the Finder selection regardless. The on-screen control is what has to work
    /// in both places.
    var onHorizontalArrow: ((Int) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    /// Same reasoning as `FirstMouseButton`: without this the first drag in an inactive
    /// Quick Look panel is spent activating it rather than orbiting the model.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: onHorizontalArrow?(-1)
        case 124: onHorizontalArrow?(1)
        default: super.keyDown(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard allowsCameraControl, let distance = targetDistance else {
            super.scrollWheel(with: event)
            return
        }

        let baseline = baselineDistance ?? distance
        baselineDistance = baseline

        // Trackpad precise deltas are pixel-scale (large); mouse-wheel deltas are
        // line-scale (small). Normalise so both gestures feel similar.
        var delta = event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas { delta /= 10 }

        // Proportional zoom: move a fraction of the current distance, so the feel is
        // consistent regardless of model size. Wheel up (delta > 0) zooms in.
        let fraction = max(-0.4, min(0.4, -delta * 0.03))
        var newDistance = distance * (1 + fraction)
        newDistance = max(baseline * 0.05, min(baseline * 12, newDistance))

        // Camera space +Z points backward, so a positive step moves the camera away.
        let step = newDistance - distance
        defaultCameraController.translateInCameraSpaceBy(x: 0, y: 0, z: Float(step))
    }

    /// Handled here rather than passed on, so the press that starts a pan can't open a menu.
    override func rightMouseDown(with event: NSEvent) {
        defaultCameraController.stopInertia()
    }

    override func rightMouseDragged(with event: NSEvent) {
        pan(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { super.otherMouseDown(with: event); return }
        defaultCameraController.stopInertia()
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard event.buttonNumber == 2 else { super.otherMouseDragged(with: event); return }
        pan(with: event)
    }

    /// Slides the camera so the model stays under the cursor, taking the orbit centre along
    /// so a later drag turns the view about what is now in the middle of it.
    private func pan(with event: NSEvent) {
        let controller = defaultCameraController
        guard allowsCameraControl, bounds.height > 0, let distance = targetDistance,
              let pov = controller.pointOfView, let camera = pov.camera else { return }

        // The field of view spans the view's height, so this is what a point covers at the
        // orbit centre's depth. `deltaY` is positive downwards.
        let unitsPerPoint = 2 * distance * tan(camera.fieldOfView * .pi / 360) / bounds.height
        let x = -event.deltaX * unitsPerPoint
        let y = event.deltaY * unitsPerPoint

        let shift = pov.convertVector(SCNVector3(x, y, 0), to: nil)
        let target = controller.target
        controller.translateInCameraSpaceBy(x: Float(x), y: Float(y), z: 0)
        controller.target = SCNVector3(target.x + shift.x, target.y + shift.y, target.z + shift.z)
    }

    /// Distance from the camera to the point it orbits; nil if there is none to speak of.
    private var targetDistance: CGFloat? {
        guard let cam = defaultCameraController.pointOfView?.worldPosition else { return nil }
        let tgt = defaultCameraController.target
        let dx = cam.x - tgt.x, dy = cam.y - tgt.y, dz = cam.z - tgt.z
        let distance = (dx * dx + dy * dy + dz * dz).squareRoot()
        return distance > 0 ? distance : nil
    }
}
