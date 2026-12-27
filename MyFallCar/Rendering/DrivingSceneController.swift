import Foundation
import SwiftUI
import SceneKit
import UIKit
import MyFallCarCore

/// Runs the driving scene. Every rendered frame it feeds the on-screen controls into
/// `DrivingSession` (the pure-Swift physics), then moves the car, wheels and chase
/// camera from the resulting telemetry. It never changes gameplay logic itself.
final class DrivingSceneController: NSObject, SCNSceneRendererDelegate {
    let session: DrivingSession
    let profile: CarProfile
    let track: TrackLayout
    let scene = SCNScene()
    let cameraNode = SCNNode()

    // MARK: - Inputs written by the on-screen controls (main thread)

    var throttle: Double = 0.0
    var brake: Double = 0.0
    var clutch: Double = 0.0
    var steer: Double = 0.0
    var handbrake = false
    private var lastSpeed: Double = 0.0
    var cockpitView = true
    private var cockpit: Cockpit?
    private var easedClutch: Double = 0.0
    var ignitionOn: Bool = false
    var starter: Bool = false

    // MARK: - Hooks to the UI

    /// Called about ten times per second with the latest telemetry and frame result.
    var onTelemetry: ((Telemetry, DrivingFrameResult) -> Void)?
    /// Called once for every completed job.
    var onJobEvent: ((JobEvent) -> Void)?

    private let catalog: PartCatalog
    private let assembly: CarAssembly
    private var carRig: CarNodeRig?
    private let audio = EngineAudioEngine()
    private let hasTurbo: Bool

    private var shiftUpQueued = false
    private var shiftDownQueued = false
    private var neutralQueued = false

    private var lastTime: TimeInterval = 0
    private var frameCounter = 0
    private var isStopped = false
    private var hasCamera = false
    private var camPosition = SCNVector3(x: 0, y: 3, z: -8)
    private var camLook = SCNVector3(x: 0, y: 1, z: 0)

    init(session: DrivingSession, profile: CarProfile, assembly: CarAssembly, catalog: PartCatalog, track: TrackLayout) {
        self.hasTurbo = profile.maxBoostBar > 0
        self.session = session
        self.profile = profile
        self.assembly = assembly
        self.catalog = catalog
        self.track = track
        super.init()
        buildScene()
    }

    // MARK: - Lifecycle

    func start() {
        isStopped = false
        lastTime = 0
        hasCamera = false
        audio.start()
    }

    func stop() {
        isStopped = true
        audio.stop()
    }

    // MARK: - Input requests

    func requestShiftUp() { shiftUpQueued = true }
    func requestShiftDown() { shiftDownQueued = true }
    func requestShiftNeutral() { neutralQueued = true }

    // MARK: - Render loop

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        if isStopped { return }
        if lastTime == 0.0 {
            lastTime = time
            return
        }
        let dt = min(max(time - lastTime, 0.0), 0.05)
        lastTime = time
        if dt <= 0.0 { return }

        if neutralQueued {
            neutralQueued = false
            _ = session.rig.shiftToNeutral()
        }
        if shiftUpQueued {
            shiftUpQueued = false
            _ = session.rig.shiftUp()
        }
        if shiftDownQueued {
            shiftDownQueued = false
            _ = session.rig.shiftDown()
        }

        // Touch buttons are on/off, so let the clutch out gradually to avoid instant stalls.
        easedClutch = max(clutch, easedClutch - Double(dt) / 0.8)

        // Anti-stall assist: hold the clutch in when slow and off the gas.
        if throttle < 0.06 && lastSpeed < 2.5 { easedClutch = 1.0 }

        let inputs = VehicleInputs(
            throttle: throttle,
            brake: brake,
            clutch: easedClutch,
            steer: steer,
            ignitionOn: ignitionOn || starter,
            starterEngaged: starter,
            parkingBrake: handbrake
        )
        let result = session.update(dt: dt, inputs: inputs)

        lastSpeed = abs(result.telemetry.speedMps)
        updateCar(result.telemetry)
        updateCamera(result.telemetry, dt: dt)
        updateAudio(result.telemetry)

        if let event = result.jobEvent {
            DispatchQueue.main.async { [weak self] in
                self?.onJobEvent?(event)
            }
        }

        frameCounter += 1
        if frameCounter % 6 == 0 {
            let telemetry = result.telemetry
            DispatchQueue.main.async { [weak self] in
                self?.onTelemetry?(telemetry, result)
            }
        }
    }

    // MARK: - Scene updates

    private func updateAudio(_ telemetry: Telemetry) {
        audio.update(
            rpm: telemetry.rpm,
            throttle: telemetry.throttle,
            limiter: telemetry.limiterActive,
            squeal: telemetry.tireSqueal,
            running: telemetry.engineRunning
        )
    }

    private lazy var heatGlows: [SCNNode] = {
        let spots = [SCNVector3(-1.95, -0.2, 0.4), SCNVector3(1.35, 0.15, -0.35)]
        return spots.prefix(hasTurbo ? 2 : 1).map { spot in
            let node = RenderingPipeline.glow(UIColor(red: 1.0, green: 0.3, blue: 0.05, alpha: 1), width: 0.14, height: 0.09, length: 0.09, intensity: 0)
            node.position = spot
            carRig?.body.addChildNode(node)
            return node
        }
    }()

    /// Shows the interior and seats the camera, or returns false for the chase view.
    private func applyCockpit(_ telemetry: Telemetry) -> Bool {
        guard let rig = carRig, let cockpit = cockpit else { return false }
        for child in rig.body.childNodes {
            child.isHidden = (child === cockpit.node) != cockpitView
        }
        cameraNode.camera?.fieldOfView = cockpitView ? 74 : 62
        guard cockpitView else { return false }
        let shake: Float = telemetry.engineRunning ? Float(sin(Double(frameCounter) * 1.7)) * 0.002 : 0
        cockpit.update(steer: steer, shake: shake)
        let eye = cockpit.eye
        cameraNode.position = rig.body.convertPosition(eye, to: nil)
        let ahead = SCNVector3(eye.x + 3, eye.y - 0.6, eye.z)
        cameraNode.look(at: rig.body.convertPosition(ahead, to: nil))
        return true
    }

    private func updateCar(_ telemetry: Telemetry) {
        guard let rig = carRig else { return }
        let heat = telemetry.engineRunning ? clamp01((telemetry.coolantTempC - 50.0) / 60.0) : 0.0
        for node in heatGlows {
            node.geometry?.firstMaterial?.emission.intensity = CGFloat(heat * 2.5)
            node.isHidden = heat <= 0
        }
        let groundY = track.terrainHeight(x: telemetry.position.x, y: telemetry.position.y)

        rig.root.position = ProceduralCar.v3(telemetry.position.x, groundY, telemetry.position.y)
        rig.root.eulerAngles = ProceduralCar.v3(0, -telemetry.heading, 0)

        rig.body.position = ProceduralCar.v3(0, rig.cgHeight + telemetry.heave, 0)
        rig.body.eulerAngles = ProceduralCar.v3(-telemetry.bodyRoll, 0, telemetry.bodyPitch)

        for index in 0..<min(4, rig.wheels.count) {
            let pivot = rig.wheelPivots[index]
            if index < 2 && index < telemetry.wheelSteerAngles.count {
                pivot.eulerAngles = ProceduralCar.v3(0, -telemetry.wheelSteerAngles[index], 0)
            }
            if index < telemetry.wheelSpinAngles.count {
                rig.wheels[index].eulerAngles = ProceduralCar.v3(0, 0, -telemetry.wheelSpinAngles[index])
            }
            // Keep each wheel on the ground when the car crosses a crest or a dip.
            var cornerY = rig.wheelRadius
            if index < telemetry.wheelWorldPositions.count {
                let wheel = telemetry.wheelWorldPositions[index]
                let wheelGround = track.terrainHeight(x: wheel.x, y: wheel.y)
                cornerY += wheelGround - groundY
            }
            pivot.position.y = Float(cornerY)
        }
    }

    private func updateCamera(_ telemetry: Telemetry, dt: Double) {
        if applyCockpit(telemetry) { return }
        let groundY = track.terrainHeight(x: telemetry.position.x, y: telemetry.position.y)
        let fx = cos(telemetry.heading)
        let fy = sin(telemetry.heading)

        let desiredPosition = ProceduralCar.v3(
            telemetry.position.x - fx * 6.8,
            groundY + 2.7,
            telemetry.position.y - fy * 6.8
        )
        let desiredLook = ProceduralCar.v3(
            telemetry.position.x + fx * 3.0,
            groundY + 1.0,
            telemetry.position.y + fy * 3.0
        )

        if !hasCamera {
            camPosition = desiredPosition
            camLook = desiredLook
            hasCamera = true
        } else {
            let alpha = Float(1.0 - exp(-dt * 5.0))
            camPosition = SCNVector3(
                x: camPosition.x + (desiredPosition.x - camPosition.x) * alpha,
                y: camPosition.y + (desiredPosition.y - camPosition.y) * alpha,
                z: camPosition.z + (desiredPosition.z - camPosition.z) * alpha
            )
            camLook = SCNVector3(
                x: camLook.x + (desiredLook.x - camLook.x) * alpha,
                y: camLook.y + (desiredLook.y - camLook.y) * alpha,
                z: camLook.z + (desiredLook.z - camLook.z) * alpha
            )
        }
        cameraNode.position = camPosition
        cameraNode.look(at: camLook)
    }

    // MARK: - Scene construction

    private func buildScene() {
        scene.background.contents = UIColor(red: 0.45, green: 0.62, blue: 0.82, alpha: 1)
        scene.fogStartDistance = 130
        scene.fogEndDistance = 330
        scene.fogColor = UIColor(red: 0.62, green: 0.74, blue: 0.86, alpha: 1)

        let camera = SCNCamera()
        camera.fieldOfView = 62
        camera.zNear = 0.08
        camera.zFar = 600
        cameraNode.camera = camera
        RenderingPipeline.configure(camera, scene: scene)
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 520
        ambient.color = UIColor(red: 0.85, green: 0.9, blue: 1.0, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 900
        sun.color = UIColor(red: 1.0, green: 0.96, blue: 0.88, alpha: 1)
        sun.castsShadow = true
        sun.shadowRadius = 3
        sun.shadowSampleCount = 4
        sun.shadowMapSize = CGSize(width: 1024, height: 1024)
        sun.orthographicScale = 22
        sun.automaticallyAdjustsShadowProjection = true
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(x: -0.95, y: 0.7, z: 0)
        sunNode.position = SCNVector3(x: 0, y: 60, z: 0)
        scene.rootNode.addChildNode(sunNode)

        scene.rootNode.addChildNode(buildTerrainNode())
        addYardDetails()
        Homestead.build(into: scene.rootNode)
        scene.rootNode.addChildNode(buildRoadNode())

        // Pickup pads and simple landmarks for the shop and the garage.
        let pads = SCNNode()
        pads.addChildNode(buildPad(center: track.shopZoneCenter, radius: track.shopZoneRadius, color: UIColor(red: 0.95, green: 0.78, blue: 0.12, alpha: 1)))
        pads.addChildNode(buildPad(center: track.garageZoneCenter, radius: track.garageZoneRadius, color: UIColor(red: 0.35, green: 0.5, blue: 0.75, alpha: 1)))
        pads.addChildNode(buildBuilding(center: track.shopZoneCenter, offsetX: 0, offsetY: -track.shopZoneRadius - 7.0, size: (10, 3.4, 5), color: UIColor(red: 0.92, green: 0.76, blue: 0.15, alpha: 1)))
        pads.addChildNode(buildBuilding(center: track.garageZoneCenter, offsetX: 0, offsetY: -track.garageZoneRadius - 7.0, size: (10, 3.4, 5), color: UIColor(red: 0.32, green: 0.35, blue: 0.4, alpha: 1)))
        scene.rootNode.addChildNode(pads)
        Homestead.landscape(into: scene.rootNode)
        Homestead.dressShop(into: scene.rootNode, at: ProceduralCar.v3(track.shopZoneCenter.x, 0, track.shopZoneCenter.y - track.shopZoneRadius - 7.0))

        // Start / finish posts.
        let postMat = ProceduralCar.material(UIColor(white: 0.95, alpha: 1), metalness: 0.1, roughness: 0.6)
        let startSample = track.samples.first
        let startX = startSample?.position.x ?? 0.0
        let startY = startSample?.position.y ?? 0.0
        let startTangent = startSample?.tangent ?? Vec2(1, 0)
        let startLeft = Vec2(-startTangent.y, startTangent.x)
        for side in [-1.0, 1.0] {
            let post = ProceduralCar.box(0.25, 3.2, 0.25, material: postMat)
            let px = startX + startLeft.x * (track.roadHalfWidth + 0.8) * side
            let py = startY + startLeft.y * (track.roadHalfWidth + 0.8) * side
            post.position = ProceduralCar.v3(px, track.terrainHeight(x: px, y: py) + 1.6, py)
            scene.rootNode.addChildNode(post)
        }

        let rig = ProceduralCar.makeCar(profile: profile, assembly: assembly, catalog: catalog, style: .driving)
        carRig = rig
        let interior = Cockpit(paint: ProceduralCar.uiColor(profile.bodyColor))
        rig.body.addChildNode(interior.node)
        cockpit = interior
        scene.rootNode.addChildNode(rig.root)
        updateCar(session.telemetry)
    }

    private func addYardDetails() {
        let root = scene.rootNode
        let cx = Float(track.garageZoneCenter.x), cz = Float(track.garageZoneCenter.y)
        var posts: [SCNVector3] = []
        for i in 0..<30 {
            let x: Float = cx - 15 + Float(i)
            let z: Float = cz - 14
            posts.append(SCNVector3(x, 0.55, z))
        }
        root.addChildNode(RenderingPipeline.repeated(SCNBox(width: 0.14, height: 1.1, length: 0.08, chamferRadius: 0.01), surface: .wood, color: .brown, at: posts))
        var tufts: [SCNVector3] = []
        for i in 0..<160 {
            let x: Float = cx - 16 + Float(i % 32)
            let row: Float = Float(i / 32) * 0.7
            let jitter: Float = Float(i % 3) * 0.2
            let z: Float = cz - 17 - row + jitter
            tufts.append(SCNVector3(x, 0.08, z))
        }
        root.addChildNode(RenderingPipeline.repeated(SCNCone(topRadius: 0, bottomRadius: 0.12, height: 0.25), surface: nil, color: UIColor(red: 0.3, green: 0.5, blue: 0.2, alpha: 1), at: tufts))
        var trunks: [SCNVector3] = []
        for i in 0..<9 {
            let x: Float = cx - 18 + Float(i) * 4.5
            let z: Float = cz - 20 - Float(i % 2) * 3
            trunks.append(SCNVector3(x, 1.0, z))
        }
        root.addChildNode(RenderingPipeline.repeated(SCNCylinder(radius: 0.2, height: 2), surface: .wood, color: .brown, at: trunks))
        root.addChildNode(RenderingPipeline.repeated(SCNCone(topRadius: 0, bottomRadius: 1.4, height: 3.2), surface: nil, color: UIColor(red: 0.16, green: 0.33, blue: 0.16, alpha: 1), at: trunks.map { SCNVector3($0.x, 3.4, $0.z) }))
        var markers: [SCNVector3] = []
        for index in stride(from: 0, to: track.samples.count, by: 3) {
            let sample = track.samples[index]
            let offset = track.roadHalfWidth + 0.7
            let x = sample.position.x - sample.tangent.y * offset
            let y = sample.position.y + sample.tangent.x * offset
            markers.append(ProceduralCar.v3(x, track.terrainHeight(x: x, y: y) + 0.3, y))
        }
        root.addChildNode(RenderingPipeline.repeated(SCNBox(width: 0.1, height: 0.6, length: 0.1, chamferRadius: 0.02), surface: nil, color: .white, at: markers))
        // Calm wet patch on the driveway pad.
        let puddle = RenderingPipeline.reflectiveFloor(width: 3.5, length: 2.2, surface: .asphalt, reflectivity: 0.5)
        puddle.position = SCNVector3(cx + 4, 0.075, cz + 3)
        puddle.opacity = 0.7
        root.addChildNode(puddle)
    }

    private func buildTerrainNode() -> SCNNode {
        let minX = -90.0, maxX = 300.0, minY = -80.0, maxY = 300.0
        let step = 10.0
        let countX = Int((maxX - minX) / step)
        let countY = Int((maxY - minY) / step)
        var vertices: [SCNVector3] = []
        var indices: [Int32] = []
        for j in 0...countY {
            for i in 0...countX {
                let x = minX + Double(i) * step
                let y = minY + Double(j) * step
                vertices.append(ProceduralCar.v3(x, track.terrainHeight(x: x, y: y) - 0.06, y))
            }
        }
        let row = countX + 1
        for j in 0..<countY {
            for i in 0..<countX {
                let a = Int32(j * row + i)
                let b = Int32(j * row + i + 1)
                let c = Int32((j + 1) * row + i)
                let d = Int32((j + 1) * row + i + 1)
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        let material = ProceduralCar.material(UIColor(red: 0.24, green: 0.42, blue: 0.2, alpha: 1), metalness: 0.0, roughness: 0.95)
        material.isDoubleSided = true
        RenderingPipeline.apply(.grass, to: material, albedo: true)
        let uvs = SCNGeometrySource(textureCoordinates: vertices.map { CGPoint(x: CGFloat($0.x) * 0.25, y: CGFloat($0.z) * 0.25) })
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), uvs],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.name = "terrain"
        return node
    }

    private func buildRoadNode() -> SCNNode {
        let samples = track.samples
        guard samples.count >= 3 else { return SCNNode() }
        let half = track.roadHalfWidth
        var vertices: [SCNVector3] = []
        var indices: [Int32] = []
        for (index, sample) in samples.enumerated() {
            let tangent = sample.tangent
            let left = Vec2(-tangent.y, tangent.x)
            let leftX = sample.position.x + left.x * half
            let leftY = sample.position.y + left.y * half
            let rightX = sample.position.x - left.x * half
            let rightY = sample.position.y - left.y * half
            let leftHeight = track.terrainHeight(x: leftX, y: leftY) + 0.06
            let rightHeight = track.terrainHeight(x: rightX, y: rightY) + 0.06
            vertices.append(ProceduralCar.v3(leftX, leftHeight, leftY))
            vertices.append(ProceduralCar.v3(rightX, rightHeight, rightY))

            let next = (index + 1) % samples.count
            let a = Int32(index * 2)
            let b = Int32(index * 2 + 1)
            let c = Int32(next * 2)
            let d = Int32(next * 2 + 1)
            indices.append(contentsOf: [a, c, b, b, c, d])
        }
        let material = ProceduralCar.material(UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1), metalness: 0.0, roughness: 0.95)
        material.isDoubleSided = true
        RenderingPipeline.apply(.asphalt, to: material, albedo: true)
        let uvs = SCNGeometrySource(textureCoordinates: vertices.map { CGPoint(x: CGFloat($0.x) * 0.25, y: CGFloat($0.z) * 0.25) })
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), uvs],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.name = "road"
        return node
    }

    private func buildPad(center: Vec2, radius: Double, color: UIColor) -> SCNNode {
        let geometry = SCNCylinder(radius: CGFloat(radius), height: 0.07)
        geometry.radialSegmentCount = 44
        geometry.materials = [ProceduralCar.material(color, metalness: 0.0, roughness: 0.8)]
        let node = SCNNode(geometry: geometry)
        node.position = ProceduralCar.v3(center.x, track.terrainHeight(x: center.x, y: center.y) + 0.035, center.y)
        return node
    }

    private func buildBuilding(center: Vec2, offsetX: Double, offsetY: Double, size: (Double, Double, Double), color: UIColor) -> SCNNode {
        let node = ProceduralCar.box(size.0, size.1, size.2, material: ProceduralCar.material(color, metalness: 0.1, roughness: 0.8))
        let x = center.x + offsetX
        let y = center.y + offsetY
        node.position = ProceduralCar.v3(x, track.terrainHeight(x: x, y: y) + size.1 * 0.5, y)
        return node
    }
}

/// SwiftUI wrapper that hosts the driving `SCNView`.
struct DriveSceneView: UIViewRepresentable {
    let controller: DrivingSceneController

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = controller.scene
        view.pointOfView = controller.cameraNode
        view.delegate = controller
        view.backgroundColor = .black
        view.technique = RenderingPipeline.technique("grade_outdoor")
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        view.rendersContinuously = true
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    static func dismantleUIView(_ uiView: SCNView, coordinator: ()) {
        uiView.delegate = nil
        uiView.isPlaying = false
    }
}
