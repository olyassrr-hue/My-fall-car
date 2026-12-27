import UIKit

/// Drag to orbit, pinch to zoom and tap to pick in the garage SceneKit view.
/// The controller owns the camera; this class only converts touches into deltas
/// and reports them through the closures below.
final class TouchOrbitControls: NSObject, UIGestureRecognizerDelegate {
    /// Pan delta in points since the last callback.
    var onPan: ((CGPoint) -> Void)?
    /// Relative pinch scale since the last callback (above 1 = fingers moved apart).
    var onPinch: ((CGFloat) -> Void)?
    /// Tap location in view coordinates.
    var onTap: ((CGPoint) -> Void)?
    /// Double tap (used to reset the camera).
    var onDoubleTap: (() -> Void)?

    private weak var view: UIView?
    private var lastPanPoint: CGPoint = .zero
    private var lastPinchScale: CGFloat = 1.0
    private var installedRecognizers: [UIGestureRecognizer] = []

    /// Installs the recognizers once on the given view. Calling it again with the
    /// same view does nothing.
    func attach(to view: UIView) {
        guard self.view !== view else { return }
        self.view = view
        for recognizer in installedRecognizers {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }
        installedRecognizers.removeAll()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.delegate = self

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.requiresExclusiveTouchType = false
        tap.delegate = self
        tap.require(toFail: doubleTap)

        view.isMultipleTouchEnabled = true
        for recognizer in [pan, pinch, doubleTap, tap] {
            view.addGestureRecognizer(recognizer)
            installedRecognizers.append(recognizer)
        }
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let view = view else { return }
        let location = recognizer.location(in: view)
        switch recognizer.state {
        case .began:
            lastPanPoint = location
        case .changed:
            let delta = CGPoint(x: location.x - lastPanPoint.x, y: location.y - lastPanPoint.y)
            lastPanPoint = location
            onPan?(delta)
        default:
            lastPanPoint = location
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            lastPinchScale = 1.0
            onPinch?(recognizer.scale)
            lastPinchScale = recognizer.scale
        case .changed:
            guard lastPinchScale > 0.0001 else { lastPinchScale = recognizer.scale; return }
            let relative = recognizer.scale / lastPinchScale
            lastPinchScale = recognizer.scale
            onPinch?(relative)
        default:
            lastPinchScale = 1.0
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let view = view else { return }
        onTap?(recognizer.location(in: view))
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        onDoubleTap?()
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Pinch and two-finger orbit can overlap; single-finger pan and tap stay exclusive.
        let isPinch = gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer
        return isPinch
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Let SwiftUI controls layered above the scene take their touches first.
        return !(touch.view is UIControl)
    }
}
