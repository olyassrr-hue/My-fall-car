import SceneKit
import UIKit
import simd

private func mat(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, rough: CGFloat = 0.7) -> SCNMaterial {
    ProceduralCar.material(UIColor(red: r, green: g, blue: b, alpha: 1), metalness: 0.0, roughness: rough)
}

@discardableResult
private func add(_ parent: SCNNode, _ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ x: Float, _ y: Float, _ z: Float, _ material: SCNMaterial, chamfer: CGFloat = 0.02) -> SCNNode {
    let geometry = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.position = SCNVector3(x, y, z)
    parent.addChildNode(node)
    return node
}

private func shape(_ parent: SCNNode, _ geometry: SCNGeometry, _ position: SCNVector3, _ material: SCNMaterial) -> SCNNode {
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.position = position
    parent.addChildNode(node)
    return node
}

/// First-person interior in car space: +x forward, +y up, +z right. Left-hand drive.
final class Cockpit {
    let node = SCNNode()
    let eye = SCNVector3(-0.22, 0.68, -0.34)
    private let wheel = SCNNode()
    private var hands: [SCNNode] = []
    private var arms: [SCNNode] = []
    private var angle: Float = 0

    init(paint: UIColor) {
        let plastic = mat(0.07, 0.07, 0.08)
        let cloth = mat(0.5, 0.47, 0.42, rough: 0.9)
        let trim = mat(0.12, 0.17, 0.25)
        let body = ProceduralCar.material(paint, metalness: 0.5, roughness: 0.35)

        add(node, 0.34, 0.2, 1.4, 0.62, 0.3, 0, plastic, chamfer: 0.07)
        add(node, 0.2, 0.08, 0.42, 0.52, 0.42, -0.34, plastic, chamfer: 0.035)
        add(node, 0.9, 0.06, 1.36, 1.25, 0.34, 0, body, chamfer: 0.025)
        add(node, 0.6, 0.18, 0.2, 0.3, 0.08, 0, plastic, chamfer: 0.05)
        add(node, 0.7, 0.04, 1.4, -0.1, 0.98, 0, cloth)
        add(node, 0.16, 0.03, 0.42, 0.24, 0.94, -0.36, cloth)
        add(node, 0.16, 0.03, 0.42, 0.24, 0.94, 0.36, cloth)
        add(node, 0.04, 0.09, 0.26, 0.36, 0.87, 0.02, plastic)
        for side: Float in [-1, 1] {
            let pillar = add(node, 0.07, 0.76, 0.07, 0.48, 0.66, side * 0.69, plastic)
            pillar.eulerAngles.z = 0.6
            add(node, 1.1, 0.42, 0.08, -0.05, 0.14, side * 0.72, trim, chamfer: 0.03)
            add(node, 0.08, 0.1, 0.18, 0.55, 0.45, side * 0.82, body, chamfer: 0.035)
            let wiper = add(node, 0.02, 0.015, 0.55, 0.82, 0.4, side * 0.3, plastic)
            wiper.eulerAngles.y = 0.12
        }
        for z: Float in [-0.43, -0.25] {
            let dial = shape(node, SCNTorus(ringRadius: 0.06, pipeRadius: 0.008), SCNVector3(0.43, 0.38, z), mat(0.6, 0.6, 0.62, rough: 0.3))
            dial.eulerAngles.z = 1.35
            let needle = add(node, 0.005, 0.05, 0.006, 0.43, 0.395, z, mat(0.9, 0.3, 0.1))
            needle.eulerAngles.x = 0.6
        }
        let stick = shape(node, SCNCylinder(radius: 0.012, height: 0.24), SCNVector3(0.28, 0.26, -0.05), plastic)
        stick.eulerAngles.z = 0.25
        _ = shape(node, SCNSphere(radius: 0.035), SCNVector3(0.25, 0.39, -0.05), plastic)

        let tilt = SCNNode()
        tilt.position = SCNVector3(0.32, 0.31, -0.34)
        tilt.eulerAngles.z = 1.2
        node.addChildNode(tilt)
        tilt.addChildNode(wheel)
        _ = shape(wheel, SCNTorus(ringRadius: 0.18, pipeRadius: 0.019), SCNVector3(0, 0, 0), plastic)
        _ = shape(wheel, SCNCylinder(radius: 0.055, height: 0.04), SCNVector3(0, 0, 0), plastic)
        add(wheel, 0.025, 0.015, 0.36, 0, 0, 0, plastic)
        add(wheel, 0.17, 0.015, 0.025, -0.085, 0, 0, plastic)

        let glove = mat(0.45, 0.36, 0.22, rough: 0.85)
        for side: Float in [-1, 1] {
            let hand = shape(wheel, SCNCapsule(capRadius: 0.033, height: 0.11), SCNVector3(0.04, 0.012, side * 0.175), glove)
            hand.eulerAngles.z = .pi / 2
            add(hand, 0.025, 0.06, 0.025, 0.028, -0.01, -side * 0.018, glove, chamfer: 0.012)
            hands.append(hand)
            arms.append(shape(node, SCNCapsule(capRadius: 0.038, height: 0.4), SCNVector3(0, 0, 0), mat(0.62, 0.43, 0.32)))
        }
        update(steer: 0, shake: 0)
    }

    /// Positive steer is a right turn (clockwise as the driver sees the wheel).
    func update(steer: Double, shake: Float) {
        angle += (Float(-steer) * 1.4 - angle) * 0.15
        wheel.eulerAngles.y = angle
        for (index, hand) in hands.enumerated() {
            let grip = node.simdConvertPosition(hand.simdPosition, from: wheel)
            let elbow = SIMD3<Float>(-0.08, 0.14 + shake, index == 0 ? -0.6 : -0.08)
            let reach = grip - elbow
            let arm = arms[index]
            (arm.geometry as? SCNCapsule)?.height = CGFloat(simd_length(reach))
            arm.simdPosition = (grip + elbow) * 0.5
            arm.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(reach))
        }
    }
}

/// Farmhouse and open timber garage either side of the start straight.
enum Homestead {
    static func build(into root: SCNNode, houseAt: SCNVector3 = SCNVector3(28, 0, -15), includeBarn: Bool = true) {
        let siding = mat(0.66, 0.64, 0.55), seam = mat(0.4, 0.39, 0.33), white = mat(0.85, 0.84, 0.8)
        let roof = mat(0.36, 0.24, 0.2), timber = mat(0.38, 0.22, 0.15), dark = mat(0.08, 0.1, 0.13, rough: 0.2)
        RenderingPipeline.apply(.wood, to: timber)

        let house = SCNNode()
        house.position = houseAt
        root.addChildNode(house)
        add(house, 7, 3.2, 8, 0, 1.6, 0, siding)
        for row in 1..<11 {
            add(house, 7.04, 0.025, 8.04, 0, Float(row) * 0.29, 0, seam, chamfer: 0)
        }
        for side: Float in [-1, 1] {
            let slope = add(house, 4.4, 0.14, 8.6, side * 1.85, 4.05, 0, roof)
            slope.eulerAngles.z = -side * 0.48
            add(house, 0.1, 1.3, 1.1, -3.52, 1.8, side * 2.6, white)
            add(house, 0.12, 1.1, 0.9, -3.53, 1.8, side * 2.6, dark)
            add(house, 0.14, 1.1, 0.06, -3.54, 1.8, side * 2.6, white)
            add(house, 0.12, 2.3, 0.12, -5.2, 1.45, side * 1.2, white)
            add(house, 1.6, 0.07, 0.07, -4.4, 1.3, side * 1.2, white)
        }
        add(house, 0.1, 2.2, 1.1, -3.52, 1.4, 0, timber)
        add(house, 1.8, 0.3, 2.8, -4.4, 0.15, 0, timber)
        add(house, 0.4, 0.15, 1.6, -5.5, 0.08, 0, timber)
        add(house, 2.0, 0.12, 3.0, -4.4, 2.65, 0, roof)

        guard includeBarn else { return }
        let barn = SCNNode()
        barn.position = SCNVector3(27, 0, 14)
        root.addChildNode(barn)
        add(barn, 0.2, 3.4, 8, 3, 1.7, 0, timber)
        for side: Float in [-1, 1] {
            add(barn, 6, 3.4, 0.2, 0, 1.7, side * 4, timber)
            let slope = add(barn, 6.6, 0.12, 4.6, 0, 3.95, side * 2.05, roof)
            slope.eulerAngles.x = side * 0.28
            let door = add(barn, 0.1, 3.0, 2.2, -3.8, 1.5, side * 4.5, timber)
            door.eulerAngles.y = side * 0.9
        }
        add(barn, 6, 0.06, 8, 0, 0.03, 0, mat(0.35, 0.35, 0.34, rough: 0.8))
        add(barn, 0.8, 0.9, 3, 2.4, 0.45, -1.8, timber)
        let lamp = RenderingPipeline.glow(.white, width: 0.1, height: 0.05, length: 2.2, intensity: 2.5)
        lamp.position = SCNVector3(0.5, 3.2, 0)
        barn.addChildNode(lamp)
    }
}

extension Homestead {
    /// B&B Parts: storefront details on a 10 x 3.4 x 5 block whose front faces +z.
    static func dressShop(into root: SCNNode, at position: SCNVector3) {
        let shop = SCNNode()
        shop.position = position
        root.addChildNode(shop)
        let roof = mat(0.3, 0.12, 0.1), glass = mat(0.08, 0.11, 0.16, rough: 0.15), frame = mat(0.85, 0.84, 0.8)
        add(shop, 10.6, 0.25, 6, 0, 3.5, 0, roof)
        add(shop, 10.4, 0.14, 1.6, 0, 2.65, 3.2, roof)
        add(shop, 1.3, 2.3, 0.1, 0, 1.15, 2.53, roof)
        for x: Float in [-3, 3] {
            add(shop, 2.8, 1.5, 0.08, x, 1.45, 2.52, frame)
            add(shop, 2.6, 1.3, 0.1, x, 1.45, 2.53, glass)
            add(shop, 0.08, 1.3, 0.12, x, 1.45, 2.54, frame)
            add(shop, 0.14, 2.6, 0.14, x * 1.65, 1.3, 3.9, frame)
        }
        let text = SCNText(string: "B&B PARTS", extrusionDepth: 2)
        text.font = UIFont.systemFont(ofSize: 10, weight: .heavy)
        let sign = shape(shop, text, SCNVector3(-2.9, 2.75, 4.02), frame)
        sign.scale = SCNVector3(0.09, 0.09, 0.03)
    }

    /// Far hills that fade into the fog, plus a dirt drive with post-and-rail fencing by the start.
    static func landscape(into root: SCNNode) {
        let hill = mat(0.2, 0.3, 0.2, rough: 1), dirt = mat(0.36, 0.29, 0.2, rough: 1), wood = mat(0.34, 0.24, 0.16, rough: 0.85)
        let spots: [(Float, Float)] = [(-160, -120), (40, -190), (250, -110), (310, 120), (180, 330), (-20, 340), (-170, 160)]
        for spot in spots {
            let node = shape(root, SCNSphere(radius: 60), SCNVector3(spot.0, -6, spot.1), hill)
            node.scale = SCNVector3(1.4, 0.4, 1.4)
        }
        for x: Float in [27, 28] {
            add(root, 2.2, 0.02, 5, x, 0.02, x < 27.5 ? 8 : -8, dirt, chamfer: 0)
        }
        for index in 0..<14 {
            let x: Float = 6 + Float(index) * 2.5
            for z: Float in [-21, 20] {
                add(root, 0.14, 1.1, 0.14, x, 0.55, z, wood)
                add(root, 2.5, 0.1, 0.06, x + 1.25, 0.9, z, wood)
                add(root, 2.5, 0.1, 0.06, x + 1.25, 0.55, z, wood)
            }
        }
    }
}
