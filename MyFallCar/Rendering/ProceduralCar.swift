import Foundation
import SceneKit
import UIKit
import MyFallCarCore

enum CarSceneStyle {
    case garage
    case driving
}

/// Node handles for one procedurally built car. Local axes: +x forward, +y up, +z left.
struct CarNodeRig {
    let root: SCNNode
    let body: SCNNode
    let wheelPivots: [SCNNode]
    let wheels: [SCNNode]
    let partNodes: [PartID: SCNNode]
    let boltRoot: SCNNode
    let cgHeight: Double
    let wheelRadius: Double
}

/// Builds the car visuals from the same catalog data that drives the physics:
/// body shell in the profile colour, coil-overs and box placeholders for every installed
/// part at its catalog mount position, wheels at the four corners and bolt markers for
/// the selected part (red = loose, yellow = snug, green = full torque).
enum ProceduralCar {

    // MARK: - Small helpers

    static func v3(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
        SCNVector3(x: Float(x), y: Float(y), z: Float(z))
    }

    static func uiColor(_ rgb: RGBColor) -> UIColor {
        UIColor(red: CGFloat(clamp01(rgb.r)), green: CGFloat(clamp01(rgb.g)), blue: CGFloat(clamp01(rgb.b)), alpha: 1.0)
    }

    static func material(_ color: UIColor, metalness: CGFloat = 0.35, roughness: CGFloat = 0.5, emission: UIColor? = nil, xray: Bool = false) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.metalness.contents = metalness
        material.roughness.contents = roughness
        material.lightingModel = .physicallyBased
        if emission != nil {
            material.emission.intensity = xray ? 1.0 : 2.5
        } else {
            RenderingPipeline.classify(material, color: color, metalness: metalness, roughness: roughness)
        }
        if let emission = emission {
            material.emission.contents = emission
        }
        if xray {
            material.readsFromDepthBuffer = false
            material.writesToDepthBuffer = false
        }
        return material
    }

    static func box(_ width: Double, _ height: Double, _ length: Double, material: SCNMaterial) -> SCNNode {
        let geometry = SCNBox(width: CGFloat(width), height: CGFloat(height), length: CGFloat(length), chamferRadius: 0.02)
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    static func cylinder(radius: Double, height: Double, material: SCNMaterial) -> SCNNode {
        let geometry = SCNCylinder(radius: CGFloat(radius), height: CGFloat(height))
        geometry.radialSegmentCount = 18
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    static func sphere(radius: Double, material: SCNMaterial) -> SCNNode {
        let geometry = SCNSphere(radius: CGFloat(radius))
        geometry.segmentCount = 14
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    static func tightnessColor(_ tightness: Double) -> UIColor {
        if tightness >= 0.999 { return UIColor(red: 0.2, green: 0.9, blue: 0.35, alpha: 1) }
        if tightness >= 0.99 { return UIColor(red: 0.55, green: 0.95, blue: 0.3, alpha: 1) }
        if tightness >= 0.5 { return UIColor(red: 1.0, green: 0.75, blue: 0.15, alpha: 1) }
        return UIColor(red: 1.0, green: 0.25, blue: 0.2, alpha: 1)
    }

    // MARK: - Car builder

    static func makeCar(profile: CarProfile, assembly: CarAssembly, catalog: PartCatalog, style: CarSceneStyle, lifted: Bool = false, selectedPart: PartID? = nil) -> CarNodeRig {
        let root = SCNNode()
        root.name = "car"

        let cg = profile.cgHeight
        let wheelRadius = profile.wheelRadius
        let wheelBase = profile.wheelbase
        let trackWidth = profile.trackWidth
        let halfBase = wheelBase * 0.5
        let halfTrack = trackWidth * 0.5

        let body = SCNNode()
        body.name = "body"
        body.position = v3(0, lifted ? cg + 0.14 : cg, 0)
        root.addChildNode(body)

        let bodyMat = material(uiColor(profile.bodyColor), metalness: 0.5, roughness: 0.35)
        let accentMat = material(uiColor(profile.accentColor), metalness: 0.4, roughness: 0.5)
        let glassMat = material(UIColor(red: 0.08, green: 0.11, blue: 0.16, alpha: 1), metalness: 0.0, roughness: 0.15)

        let chassisLength = wheelBase * 1.34

        let lowerBody = box(chassisLength, 0.30, trackWidth * 0.84, material: bodyMat)
        lowerBody.position = v3(0, -0.12, 0)
        body.addChildNode(lowerBody)

        let belt = box(wheelBase * 0.60, 0.16, trackWidth * 0.78, material: bodyMat)
        belt.position = v3(-wheelBase * 0.06, 0.10, 0)
        body.addChildNode(belt)

        let cabin = box(wheelBase * 0.54, 0.40, trackWidth * 0.72, material: glassMat)
        cabin.position = v3(-wheelBase * 0.06, 0.36, 0)
        body.addChildNode(cabin)

        let roof = box(wheelBase * 0.42, 0.05, trackWidth * 0.68, material: bodyMat)
        roof.position = v3(-wheelBase * 0.08, 0.575, 0)
        body.addChildNode(roof)

        let frontBumper = box(0.16, 0.18, trackWidth * 0.88, material: accentMat)
        frontBumper.position = v3(chassisLength * 0.5 + 0.02, -0.16, 0)
        body.addChildNode(frontBumper)

        let rearBumper = box(0.16, 0.18, trackWidth * 0.88, material: accentMat)
        rearBumper.position = v3(-chassisLength * 0.5 - 0.02, -0.16, 0)
        body.addChildNode(rearBumper)

        let headlightMat = material(UIColor(red: 1.0, green: 0.97, blue: 0.85, alpha: 1), emission: UIColor(red: 1.0, green: 0.95, blue: 0.8, alpha: 1))
        let taillightMat = material(UIColor(red: 0.45, green: 0.04, blue: 0.04, alpha: 1), emission: UIColor(red: 0.55, green: 0.05, blue: 0.05, alpha: 1))
        for side in [-1.0, 1.0] {
            let headlight = box(0.06, 0.11, 0.26, material: headlightMat)
            headlight.position = v3(chassisLength * 0.5 + 0.10, 0.02, side * trackWidth * 0.27)
            body.addChildNode(headlight)

            let taillight = box(0.06, 0.10, 0.28, material: taillightMat)
            taillight.position = v3(-chassisLength * 0.5 - 0.10, 0.02, side * trackWidth * 0.27)
            body.addChildNode(taillight)
        }

        // Wheels: corner order FL, FR, RL, RR matches the physics and the catalog.
        var wheelPivots: [SCNNode] = []
        var wheels: [SCNNode] = []
        let cornerX: [Double] = [halfBase, halfBase, -halfBase, -halfBase]
        let cornerZ: [Double] = [halfTrack, -halfTrack, halfTrack, -halfTrack]
        let cornerIDs: [PartID] = [.wheelFL, .wheelFR, .wheelRL, .wheelRR]
        for index in 0..<4 {
            let built = makeWheel(radius: wheelRadius)
            built.pivot.position = v3(cornerX[index], wheelRadius, cornerZ[index])
            let installed = style == .driving || assembly.isInstalled(cornerIDs[index], catalog: catalog)
            built.pivot.isHidden = !installed
            built.pivot.name = installed ? "part|\(cornerIDs[index].rawValue)" : nil
            root.addChildNode(built.pivot)
            wheelPivots.append(built.pivot)
            wheels.append(built.spin)
        }

        // Installed parts.
        var partNodes: [PartID: SCNNode] = [:]
        for installed in assembly.installed {
            if installed.partID.isWheel {
                if let corner = installed.partID.cornerIndex, corner < wheelPivots.count {
                    partNodes[installed.partID] = wheelPivots[corner]
                }
                continue
            }
            let definition = catalog.definition(for: installed.partID)
            let node: SCNNode
            if installed.partID.isSuspension {
                let stiff = profile.id == .projectCar
                let springColor = stiff
                    ? UIColor(red: 0.85, green: 0.12, blue: 0.1, alpha: 1)
                    : UIColor(red: 0.9, green: 0.75, blue: 0.15, alpha: 1)
                node = cylinder(radius: 0.035, height: 0.46, material: material(springColor, metalness: 0.3, roughness: 0.5))
            } else {
                let size = partSize(for: installed.partID, definition: definition)
                node = box(size.x, size.y, size.z, material: material(partColor(for: definition.category), metalness: 0.55, roughness: 0.4))
            }
            node.name = "part|\(installed.partID.rawValue)"
            node.position = v3(definition.mountPosition.x, definition.mountPosition.y - cg, -definition.mountPosition.z)
            body.addChildNode(node)
            partNodes[installed.partID] = node
        }

        // Bolt markers for the selected part (garage only). X-ray materials keep them
        // visible even when they sit inside the body shell.
        let boltRoot = SCNNode()
        boltRoot.name = "bolts"
        body.addChildNode(boltRoot)

        if style == .garage, let selected = selectedPart, let installed = assembly.installedPart(selected) {
            let definition = catalog.definition(for: selected)
            for (index, bolt) in definition.bolts.enumerated() {
                let tightness = index < installed.tightness.count ? installed.tightness[index] : 0.0
                let boltColor = tightnessColor(tightness)
                let marker = sphere(radius: 0.055, material: material(boltColor, emission: boltColor, xray: true))
                marker.name = "bolt|\(selected.rawValue)|\(index)"
                marker.position = v3(
                    definition.mountPosition.x + bolt.offset.x,
                    definition.mountPosition.y + bolt.offset.y - cg,
                    -(definition.mountPosition.z + bolt.offset.z)
                )
                boltRoot.addChildNode(marker)
            }
        }

        if style == .garage, let selected = selectedPart, let node = partNodes[selected] {
            highlight(node)
        }

        return CarNodeRig(
            root: root,
            body: body,
            wheelPivots: wheelPivots,
            wheels: wheels,
            partNodes: partNodes,
            boltRoot: boltRoot,
            cgHeight: cg,
            wheelRadius: wheelRadius
        )
    }

    /// Makes the selected part glow and render through the body shell.
    static func highlight(_ node: SCNNode) {
        let glow = UIColor(red: 1.0, green: 0.82, blue: 0.2, alpha: 1)
        func apply(_ current: SCNNode) {
            if let materials = current.geometry?.materials {
                for material in materials {
                    material.emission.contents = glow
                    material.readsFromDepthBuffer = false
                    material.writesToDepthBuffer = false
                }
            }
            for child in current.childNodes {
                apply(child)
            }
        }
        apply(node)
    }

    // MARK: - Parts and wheels

    private static func makeWheel(radius: Double) -> (pivot: SCNNode, spin: SCNNode) {
        let pivot = SCNNode()
        let spin = SCNNode()
        pivot.addChildNode(spin)

        let tireMat = material(UIColor(white: 0.06, alpha: 1), metalness: 0.0, roughness: 0.95)
        let rimMat = material(UIColor(white: 0.74, alpha: 1), metalness: 0.8, roughness: 0.3)

        let tire = cylinder(radius: radius, height: 0.22, material: tireMat)
        tire.eulerAngles = v3(Double.pi / 2, 0, 0)
        spin.addChildNode(tire)

        let rim = cylinder(radius: radius * 0.62, height: 0.235, material: rimMat)
        rim.eulerAngles = v3(Double.pi / 2, 0, 0)
        spin.addChildNode(rim)

        return (pivot, spin)
    }

    private static func partSize(for partID: PartID, definition: PartDefinition) -> (x: Double, y: Double, z: Double) {
        switch partID {
        case .radiator, .performanceRadiator: return (0.08, 0.42, 0.70)
        case .coolingFan: return (0.08, 0.28, 0.28)
        case .battery, .highTorqueBattery: return (0.26, 0.20, 0.20)
        case .oilPan: return (0.34, 0.12, 0.26)
        case .gearbox: return (0.34, 0.22, 0.24)
        case .driveshaft: return (0.70, 0.06, 0.06)
        case .differential: return (0.22, 0.20, 0.24)
        case .clutchKit, .flywheel: return (0.06, 0.26, 0.26)
        case .turbocharger, .stage2Turbo: return (0.18, 0.18, 0.18)
        default:
            switch definition.category {
            case .engine: return (0.34, 0.20, 0.24)
            case .cooling: return (0.16, 0.24, 0.24)
            case .electrical: return (0.16, 0.16, 0.16)
            case .fuel: return (0.18, 0.16, 0.18)
            case .drivetrain: return (0.24, 0.20, 0.22)
            case .suspension: return (0.08, 0.40, 0.08)
            case .wheels: return (0.12, 0.30, 0.30)
            case .upgrade: return (0.24, 0.20, 0.24)
            }
        }
    }

    private static func partColor(for category: PartCategory) -> UIColor {
        switch category {
        case .engine: return UIColor(white: 0.42, alpha: 1)
        case .cooling: return UIColor(white: 0.72, alpha: 1)
        case .electrical: return UIColor(red: 0.16, green: 0.2, blue: 0.28, alpha: 1)
        case .fuel: return UIColor(red: 0.3, green: 0.28, blue: 0.22, alpha: 1)
        case .drivetrain: return UIColor(white: 0.32, alpha: 1)
        case .suspension: return UIColor(red: 0.9, green: 0.75, blue: 0.15, alpha: 1)
        case .wheels: return UIColor(white: 0.12, alpha: 1)
        case .upgrade: return UIColor(red: 0.8, green: 0.35, blue: 0.1, alpha: 1)
        }
    }
}
