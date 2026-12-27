import SceneKit
import UIKit

/// Extruded body panels, glasshouse and trim in car space: +x forward, y from the body origin.
enum CarShell {
    private static func extrude(_ points: UIBezierPath, depth: Double, z: Double, material: SCNMaterial) -> SCNNode {
        points.flatness = 0.005
        let shape = SCNShape(path: points, extrusionDepth: CGFloat(depth))
        shape.chamferRadius = 0.015
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        node.position = ProceduralCar.v3(0, 0, z)
        return node
    }

    private static func polygon(_ points: [(Double, Double)]) -> UIBezierPath {
        let path = UIBezierPath()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: point.0, y: point.1)
            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.close()
        return path
    }

    static func build(into body: SCNNode, wheelBase: Double, track: Double, wheelRadius: Double, cg: Double, hood: Bool,
                      paint: SCNMaterial, trim: SCNMaterial, glass: SCNMaterial, head: SCNMaterial, tail: SCNMaterial) {
        let half = wheelBase * 0.5, end = wheelBase * 0.69
        let sill = -0.24, arch = wheelRadius * 1.14
        let chrome = ProceduralCar.material(UIColor(white: 0.75, alpha: 1), metalness: 0.9, roughness: 0.2)
        let black = ProceduralCar.material(UIColor(white: 0.03, alpha: 1), metalness: 0.0, roughness: 0.6)

        func part(_ w: Double, _ h: Double, _ l: Double, _ x: Double, _ y: Double, _ z: Double, _ material: SCNMaterial) -> SCNNode {
            let node = ProceduralCar.box(w, h, l, material: material)
            (node.geometry as? SCNBox)?.chamferRadius = CGFloat(min(w, h, l) * 0.3)
            node.position = ProceduralCar.v3(x, y, z)
            body.addChildNode(node)
            return node
        }

        // Side panels with open wheel arches and fender flares.
        let side = UIBezierPath()
        side.move(to: CGPoint(x: -end, y: sill))
        for center in [-half, half] {
            side.addLine(to: CGPoint(x: center - arch, y: sill))
            side.addArc(withCenter: CGPoint(x: center, y: sill), radius: CGFloat(arch), startAngle: .pi, endAngle: 0, clockwise: false)
        }
        for point in [(end, sill), (end + 0.03, -0.02), (end - 0.08, 0.1), (half - 0.45, 0.18), (-half - 0.05, 0.19), (-end, 0.1)] {
            side.addLine(to: CGPoint(x: point.0, y: point.1))
        }
        side.close()

        for s in [-1.0, 1.0] {
            body.addChildNode(extrude(side, depth: 0.08, z: s * track * 0.40, material: paint))
            for center in [-half, half] {
                let flare = UIBezierPath(arcCenter: CGPoint(x: center, y: sill), radius: CGFloat(arch + 0.035), startAngle: .pi, endAngle: 0, clockwise: false)
                flare.addArc(withCenter: CGPoint(x: center, y: sill), radius: CGFloat(arch), startAngle: 0, endAngle: .pi, clockwise: true)
                flare.close()
                body.addChildNode(extrude(flare, depth: 0.14, z: s * track * 0.43, material: trim))
            }
            // Pillars, door seam, handle and mirror.
            let pillars = [(half - 0.53, 0.37, 0.62), (-wheelBase * 0.1, 0.39, 0.0), (-half + 0.14, 0.38, -0.55)]
            for pillar in pillars {
                part(0.06, 0.46, 0.05, pillar.0, pillar.1, s * track * 0.375, paint).eulerAngles.z = Float(pillar.2)
            }
            _ = part(0.012, 0.36, 0.005, -wheelBase * 0.1, -0.03, s * (track * 0.40 + 0.042), black)
            _ = part(0.13, 0.03, 0.025, -wheelBase * 0.02, 0.08, s * (track * 0.40 + 0.05), chrome)
            _ = part(0.09, 0.11, 0.17, half - 0.42, 0.26, s * (track * 0.48), paint)
            _ = part(0.07, 0.12, 0.26, end + 0.04, -0.02, s * track * 0.28, chrome)
            _ = part(0.075, 0.09, 0.22, end + 0.05, -0.02, s * track * 0.28, head)
            _ = part(0.06, 0.14, 0.24, -end - 0.01, 0.0, s * track * 0.29, tail)
        }

        _ = part(wheelBase * 0.86, 0.08, track * 0.74, -0.02, sill + 0.02, 0, black)
        _ = part(end - half + 0.45, 0.3, track * 0.76, -half - 0.05, 0.03, 0, paint)
        if hood {
            _ = part(end - half + 0.42, 0.05, track * 0.76, half - 0.02, 0.135, 0, paint)
        }
        body.addChildNode(extrude(polygon([(-half + 0.02, 0.16), (half - 0.4, 0.16), (half - 0.66, 0.57), (-half + 0.27, 0.58)]),
                                  depth: track * 0.72, z: 0, material: glass))
        _ = part(wheelBase - 0.86, 0.06, track * 0.77, -0.19, 0.6, 0, paint)

        // Grille, bumpers, plates and exhaust.
        _ = part(0.05, 0.14, track * 0.34, end + 0.02, -0.03, 0, black)
        for row in 0..<4 {
            _ = part(0.02, 0.012, track * 0.34, end + 0.05, -0.08 + Double(row) * 0.033, 0, chrome)
        }
        for x in [end + 0.07, -end - 0.05] {
            _ = part(0.14, 0.12, track * 0.94, x, -0.17, 0, trim)
            _ = part(0.01, 0.07, 0.3, x + (x > 0 ? 0.075 : -0.075), -0.17, 0, chrome)
        }
        let pipe = ProceduralCar.cylinder(radius: 0.035, height: 0.3, material: chrome)
        pipe.position = ProceduralCar.v3(-end - 0.02, -0.27, track * 0.26)
        pipe.eulerAngles.z = .pi / 2
        body.addChildNode(pipe)
    }

    /// Tire tread, sidewalls, five-spoke rim, hub and brake disc. The axle runs along z.
    static func detailWheel(_ spin: SCNNode, radius: Double, tire: SCNMaterial, rim: SCNMaterial) {
        func ring(_ ringRadius: Double, _ pipe: Double, _ z: Double, _ material: SCNMaterial) {
            let torus = SCNTorus(ringRadius: CGFloat(ringRadius), pipeRadius: CGFloat(pipe))
            torus.materials = [material]
            let node = SCNNode(geometry: torus)
            node.eulerAngles.x = .pi / 2
            node.position = ProceduralCar.v3(0, 0, z)
            spin.addChildNode(node)
        }
        let iron = ProceduralCar.material(UIColor(white: 0.28, alpha: 1), metalness: 0.55, roughness: 0.5)
        ring(radius - 0.07, 0.07, -0.045, tire)
        ring(radius - 0.07, 0.07, 0.045, tire)
        for z in [-0.11, 0.11] {
            ring(radius * 0.6, 0.014, z, rim)
            let hub = ProceduralCar.cylinder(radius: radius * 0.16, height: 0.04, material: rim)
            hub.eulerAngles.x = .pi / 2
            hub.position = ProceduralCar.v3(0, 0, z)
            spin.addChildNode(hub)
            for index in 0..<5 {
                let holder = SCNNode()
                holder.eulerAngles.z = Float(index) * 2 * .pi / 5
                let spoke = ProceduralCar.box(0.045, radius * 0.48, 0.025, material: rim)
                spoke.position = ProceduralCar.v3(0, radius * 0.36, z)
                holder.addChildNode(spoke)
                spin.addChildNode(holder)
            }
        }
        let disc = ProceduralCar.cylinder(radius: radius * 0.48, height: 0.03, material: iron)
        disc.eulerAngles.x = .pi / 2
        spin.addChildNode(disc)
    }
}
