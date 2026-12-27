import Foundation
import SwiftUI
import SceneKit
import UIKit
import MyFallCarCore

/// Drives the 3D garage: orbit camera, the car rebuild from saved assembly state,
/// bolt markers for the selected part, and tap picking of parts and bolts.
final class GarageSceneController: NSObject {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    /// Thumbstick input, -1...1 (x = strafe right, y = forward).
    var move = CGSize.zero
    /// 0 = no car in reach, 1 = the car in the garage, 2 = the car outside.
    var onNearCar: ((Int) -> Void)?
    private var walkPosition = SCNVector3(4.6, 1.65, 4.2)
    private var walkYaw: Float = -2.4
    private var walkPitch: Float = -0.22
    private var orbiting = false
    private var nearCar = 0
    private var otherCar: SCNNode?
    let controls = TouchOrbitControls()

    /// Called when the player taps a bolt (`boltIndex != nil`), a part, or empty space.
    var onPick: ((PartID?, Int?) -> Void)?

    private weak var view: SCNView?
    private var carRig: CarNodeRig?
    private var jackStands = SCNNode()
    private var lastRevision = -1
    private var lastCar: CarID?
    private var lastSelectedPart: PartID?

    private var yaw: Double = 0.62
    private var pitch: Double = 0.42
    private var distance: Double = 7.6
    private let target = SCNVector3(x: 0, y: 0.72, z: 0)
    private let minDistance: Double = 3.2
    private let maxDistance: Double = 15.0
    private let defaultYaw: Double = 0.62
    private let defaultPitch: Double = 0.42
    private let defaultDistance: Double = 7.6

    override init() {
        super.init()
        buildStaticScene()
        applyCamera()
    }

    // MARK: - View attachment

    func attach(to view: SCNView) {
        self.view = view
        controls.attach(to: view)
        controls.onPan = { [weak self] delta in
            guard let self = self else { return }
            if !self.orbiting {
                self.walkYaw += Float(delta.x) * 0.006
                self.walkPitch = max(-1.1, min(1.0, self.walkPitch - Float(delta.y) * 0.005))
                self.applyCamera()
                return
            }
            self.yaw -= Double(delta.x) * 0.008
            self.pitch = clamp(self.pitch + Double(delta.y) * 0.006, 0.06, 1.25)
            self.applyCamera()
        }
        controls.onPinch = { [weak self] scale in
            guard let self = self else { return }
            let factor = Double(scale)
            guard factor > 0.01 else { return }
            self.distance = clamp(self.distance / factor, self.minDistance, self.maxDistance)
            self.applyCamera()
        }
        controls.onTap = { [weak self] point in
            self?.pick(at: point)
        }
        controls.onDoubleTap = { [weak self] in
            self?.resetCamera()
        }
    }

    func resetCamera() {
        yaw = defaultYaw
        pitch = defaultPitch
        distance = defaultDistance
        applyCamera()
    }

    // MARK: - Sync with game state

    /// Rebuilds the car when the assembly, car or selected part changed.
    func sync(carID: CarID, profile: CarProfile, assembly: CarAssembly, catalog: PartCatalog, selectedPart: PartID?, revision: Int) {
        if revision == lastRevision && carID == lastCar && selectedPart == lastSelectedPart { return }
        lastRevision = revision
        lastCar = carID
        lastSelectedPart = selectedPart
        orbiting = selectedPart != nil
        applyCamera()

        carRig?.root.removeFromParentNode()
        let hasAnyWheel = PartID.wheelCorners.contains { assembly.isInstalled($0, catalog: catalog) }
        let lifted = carID == .projectCar && !hasAnyWheel
        let rig = ProceduralCar.makeCar(
            profile: profile,
            assembly: assembly,
            catalog: catalog,
            style: .garage,
            lifted: lifted,
            selectedPart: selectedPart
        )
        rig.root.position = ProceduralCar.v3(0, 0, 0)
        scene.rootNode.addChildNode(rig.root)
        carRig = rig
        jackStands.isHidden = !lifted
    }

    // MARK: - Picking

    private func pick(at point: CGPoint) {
        guard let view = view else { return }
        let options: [SCNHitTestOption: Any] = [
            SCNHitTestOption.searchMode: SCNHitTestSearchMode.all.rawValue,
            SCNHitTestOption.ignoreHiddenNodes: true
        ]
        let results = view.hitTest(point, options: options)
        for result in results {
            var node: SCNNode? = result.node
            while let current = node {
                if let name = current.name {
                    if name.hasPrefix("bolt|") {
                        let pieces = name.split(separator: "|")
                        if pieces.count == 3, let part = PartID(rawValue: String(pieces[1])), let index = Int(pieces[2]) {
                            onPick?(part, index)
                            return
                        }
                    }
                    if name.hasPrefix("part|") {
                        let raw = String(name.dropFirst("part|".count))
                        onPick?(PartID(rawValue: raw), nil)
                        return
                    }
                }
                node = current.parent
            }
        }
        onPick?(nil, nil)
    }

    // MARK: - Garage details

    private func addGarageDetails() {
        let root = scene.rootNode
        // Overhead shop tubes, each with a soft shaft below.
        for x: Float in [-2.0, 2.0] {
            let tube = RenderingPipeline.glow(.white, width: 0.12, height: 0.06, length: 2.4, intensity: 3.0)
            tube.position = SCNVector3(x, 3.6, 0)
            root.addChildNode(tube)
            let shaft = RenderingPipeline.lightShaft(width: 1.6, height: 3.5)
            shaft.position = SCNVector3(x, 1.85, -1.2)
            root.addChildNode(shaft)
        }
        // Workbench, shelf, boxes and fasteners along the back wall.
        let timber = UIColor(red: 0.55, green: 0.4, blue: 0.27, alpha: 1)
        root.addChildNode(RenderingPipeline.repeated(SCNBox(width: 2.4, height: 0.08, length: 0.6, chamferRadius: 0.01), surface: .wood, color: timber, at: [SCNVector3(-3.6, 0.9, -4.9), SCNVector3(2.8, 1.8, -5.0)]))
        root.addChildNode(RenderingPipeline.repeated(SCNBox(width: 0.08, height: 0.9, length: 0.5, chamferRadius: 0), surface: .iron, color: .darkGray, at: [SCNVector3(-4.7, 0.45, -4.9), SCNVector3(-2.5, 0.45, -4.9)]))
        root.addChildNode(RenderingPipeline.repeated(SCNBox(width: 0.4, height: 0.3, length: 0.35, chamferRadius: 0.02), surface: nil, color: .brown, at: (0..<4).map { SCNVector3(2.0 + Float($0) * 0.55, 2.0, -5.0) }))
        var fasteners: [SCNVector3] = []
        for i in 0..<24 {
            let x: Float = -4.4 + Float(i % 12) * 0.08
            let z: Float = -4.85 + Float(i / 12) * 0.1
            fasteners.append(SCNVector3(x, 0.97, z))
        }
        root.addChildNode(RenderingPipeline.repeated(SCNCylinder(radius: 0.025, height: 0.06), surface: .aluminum, color: .lightGray, at: fasteners))

        let sparks = SCNNode()
        sparks.position = SCNVector3(-2.8, 1.0, -4.8)
        sparks.addParticleSystem(RenderingPipeline.particles(spark: true))
        root.addChildNode(sparks)
        let dust = SCNNode()
        dust.position = SCNVector3(0, 1.8, 0)
        dust.addParticleSystem(RenderingPipeline.particles(spark: false))
        root.addChildNode(dust)
    }

    // MARK: - Camera

    private func step() {
        guard !orbiting, move != .zero else { return }
        let forward = Float(move.height) * 0.045, side = Float(move.width) * 0.045
        let x = max(-5.8, min(26, walkPosition.x + cos(walkYaw) * forward - sin(walkYaw) * side))
        let z = max(-4.8, min(14, walkPosition.z + sin(walkYaw) * forward + cos(walkYaw) * side))
        // Test each axis on its own so you slide along walls and cars.
        if !blocked(x, walkPosition.z) { walkPosition.x = x }
        if !blocked(walkPosition.x, z) { walkPosition.z = z }
        applyCamera()
        updateNearCar(force: false)
    }

    private func blocked(_ x: Float, _ z: Float) -> Bool {
        let inBayCar = abs(x) < 2.1 && abs(z) < 1.1
        let inOtherCar = abs(x - 8) < 2.1 && abs(z - 3) < 1.1
        let inHouse = x > 14.4 && x < 23.9 && z > -8.4 && z < 0.4
        return inBayCar || inOtherCar || inHouse
    }

    func updateNearCar(force: Bool) {
        let bay = walkPosition.x * walkPosition.x + walkPosition.z * walkPosition.z
        let dx = walkPosition.x - 8, dz = walkPosition.z - 3
        let near = bay < 8 ? 1 : (dx * dx + dz * dz < 9 ? 2 : 0)
        if force || near != nearCar {
            nearCar = near
            DispatchQueue.main.async { [weak self] in self?.onNearCar?(near) }
        }
    }

    /// Leaves the walker beside the garage car, where they will step out after a drive.
    func standBesideCar() {
        walkPosition = SCNVector3(0.2, 1.65, 1.9)
        walkYaw = -1.57
        applyCamera()
    }

    /// The car that is not on the workbench waits outside on the driveway.
    func showOtherCar(profile: CarProfile, assembly: CarAssembly, catalog: PartCatalog) {
        otherCar?.removeFromParentNode()
        let rig = ProceduralCar.makeCar(profile: profile, assembly: assembly, catalog: catalog, style: .driving)
        rig.root.position = SCNVector3(8, 0, 3)
        rig.body.position.y = Float(profile.cgHeight)
        scene.rootNode.addChildNode(rig.root)
        otherCar = rig.root
    }

    private func applyCamera() {
        cameraNode.camera?.fieldOfView = orbiting ? 42 : 68
        if !orbiting {
            cameraNode.position = walkPosition
            cameraNode.look(at: SCNVector3(walkPosition.x + cos(walkYaw) * cos(walkPitch),
                                           walkPosition.y + sin(walkPitch),
                                           walkPosition.z + sin(walkYaw) * cos(walkPitch)))
            return
        }
        let cosPitch = cos(pitch)
        let position = ProceduralCar.v3(
            Double(target.x) + distance * cosPitch * sin(yaw),
            Double(target.y) + distance * sin(pitch),
            Double(target.z) + distance * cosPitch * cos(yaw)
        )
        cameraNode.position = position
        cameraNode.look(at: target)
    }

    // MARK: - Static garage set

    private func buildStaticScene() {
        scene.background.contents = UIColor(red: 0.62, green: 0.74, blue: 0.86, alpha: 1)

        let camera = SCNCamera()
        camera.fieldOfView = 42
        camera.zNear = 0.05
        camera.zFar = 80
        cameraNode.camera = camera
        RenderingPipeline.configure(camera, scene: scene)
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 420
        ambient.color = UIColor(white: 0.9, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 900
        key.color = UIColor(red: 1.0, green: 0.96, blue: 0.9, alpha: 1)
        key.castsShadow = true
        key.shadowRadius = 4
        key.shadowSampleCount = 8
        key.shadowMapSize = CGSize(width: 1024, height: 1024)
        key.orthographicScale = 6
        key.automaticallyAdjustsShadowProjection = true
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(x: -1.05, y: 0.65, z: 0)
        keyNode.position = SCNVector3(x: 2, y: 6, z: 2)
        scene.rootNode.addChildNode(keyNode)

        let fill = SCNLight()
        fill.type = .omni
        fill.intensity = 500
        fill.color = UIColor(red: 0.7, green: 0.8, blue: 1.0, alpha: 1)
        fill.attenuationStartDistance = 2
        fill.attenuationEndDistance = 14
        let fillNode = SCNNode()
        fillNode.light = fill
        fillNode.position = SCNVector3(x: -3, y: 2.6, z: 2.5)
        scene.rootNode.addChildNode(fillNode)

        scene.rootNode.addChildNode(RenderingPipeline.reflectiveFloor(width: 13, length: 11, surface: .concrete, reflectivity: 0.18))
        addGarageDetails()
        let ground = SCNBox(width: 70, height: 0.02, length: 70, chamferRadius: 0)
        let grass = SCNMaterial()
        RenderingPipeline.apply(.grass, to: grass, albedo: true, tiling: 20)
        ground.materials = [grass]
        let groundNode = SCNNode(geometry: ground)
        groundNode.position = SCNVector3(0, -0.06, 0)
        scene.rootNode.addChildNode(groundNode)
        Homestead.build(into: scene.rootNode, houseAt: SCNVector3(20, 0, -4), includeBarn: false)
        cameraNode.runAction(.repeatForever(.sequence([.wait(duration: 1.0 / 60.0), .run { [weak self] _ in self?.step() }])))

        let wallMat = ProceduralCar.material(UIColor(red: 0.12, green: 0.13, blue: 0.16, alpha: 1), metalness: 0.0, roughness: 0.95)
        let backWall = ProceduralCar.box(13, 4.2, 0.25, material: wallMat)
        backWall.position = SCNVector3(x: 0, y: 2.0, z: -5.4)
        scene.rootNode.addChildNode(backWall)

        let sideWall = ProceduralCar.box(0.25, 4.2, 11, material: wallMat)
        sideWall.position = SCNVector3(x: -6.4, y: 2.0, z: 0)
        scene.rootNode.addChildNode(sideWall)

        let lineMat = ProceduralCar.material(UIColor(red: 0.95, green: 0.75, blue: 0.1, alpha: 1), metalness: 0.0, roughness: 0.8)
        let line = ProceduralCar.box(0.12, 0.02, 6.5, material: lineMat)
        line.position = SCNVector3(x: 3.1, y: 0.01, z: 0)
        scene.rootNode.addChildNode(line)

        // Jack stands under the Project Car while it has no wheels.
        let standMat = ProceduralCar.material(UIColor(red: 0.85, green: 0.3, blue: 0.1, alpha: 1), metalness: 0.3, roughness: 0.5)
        jackStands = SCNNode()
        jackStands.name = "jackStands"
        for x in [-1.1, 1.1] {
            for z in [-0.62, 0.62] {
                let post = ProceduralCar.cylinder(radius: 0.055, height: 0.34, material: standMat)
                post.position = ProceduralCar.v3(x, 0.17, z)
                jackStands.addChildNode(post)
                let base = ProceduralCar.box(0.34, 0.04, 0.34, material: standMat)
                base.position = ProceduralCar.v3(x, 0.02, z)
                jackStands.addChildNode(base)
            }
        }
        jackStands.isHidden = true
        scene.rootNode.addChildNode(jackStands)
    }
}

/// SwiftUI wrapper that hosts the garage `SCNView` and keeps the scene in sync with `GameState`.
struct GarageSceneView: UIViewRepresentable {
    let controller: GarageSceneController
    @EnvironmentObject private var game: GameState

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = controller.scene
        view.pointOfView = controller.cameraNode
        view.backgroundColor = UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 30
        view.isPlaying = true
        view.rendersContinuously = false
        let state = game
        controller.onPick = { [weak state] part, bolt in
            state?.handleGaragePick(part: part, boltIndex: bolt)
        }
        controller.attach(to: view)
        view.isPlaying = true
        view.technique = RenderingPipeline.technique("grade_garage")
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        guard let profile = game.profile else { return }
        controller.sync(
            carID: game.selectedCar,
            profile: profile,
            assembly: game.assembly.assembly(for: game.selectedCar),
            catalog: game.catalog,
            selectedPart: game.selectedPart,
            revision: game.revision
        )
        let other: CarID = game.selectedCar == .dailyBeater ? .projectCar : .dailyBeater
        if let otherProfile = game.data.profile(for: other) {
            controller.showOtherCar(profile: otherProfile, assembly: game.assembly.assembly(for: other), catalog: game.catalog)
        }
    }
}
