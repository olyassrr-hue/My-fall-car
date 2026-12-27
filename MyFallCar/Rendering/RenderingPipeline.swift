import SceneKit
import UIKit

/// HDR camera, grading, procedural PBR maps, light shafts, particles and instanced props.
enum RenderingPipeline {
    enum Surface { case concrete, asphalt, wood, aluminum, iron, rubber, paint, grass }

    private static var cache: [Surface: (albedo: CGImage?, rough: CGImage?, metal: CGImage?, normal: CGImage?)] = [:]
    private static let size = 256

    // MARK: Camera and grading

    static func configure(_ camera: SCNCamera, scene: SCNScene) {
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.bloomThreshold = 1.0
        camera.bloomIntensity = 0.7
        camera.bloomBlurRadius = 12
        scene.lightingEnvironment.contents = gradient([UIColor(white: 0.9, alpha: 1), UIColor(red: 0.55, green: 0.6, blue: 0.7, alpha: 1), UIColor(white: 0.18, alpha: 1)])
        scene.lightingEnvironment.intensity = 0.7
    }

    static func technique(_ fragment: String) -> SCNTechnique? {
        let pass: [String: Any] = ["draw": "DRAW_QUAD", "metalVertexShader": "grade_vertex", "metalFragmentShader": fragment,
                                   "inputs": ["colorSampler": "COLOR"], "outputs": ["color": "COLOR"]]
        return SCNTechnique(dictionary: ["passes": ["grade": pass], "sequence": ["grade"]])
    }

    // MARK: PBR materials

    static func classify(_ material: SCNMaterial, color: UIColor, metalness: CGFloat, roughness: CGFloat) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let white = 0.3 * red + 0.6 * green + 0.1 * blue
        if metalness >= 0.75 { apply(.aluminum, to: material) }
        else if metalness == 0.55 { apply(.iron, to: material) }
        else if roughness >= 0.9 && white < 0.08 { apply(.rubber, to: material) }
        else if metalness == 0.5 && roughness == 0.35 {
            apply(.paint, to: material)
            material.clearCoat.contents = 1.0
            material.clearCoatRoughness.contents = 0.05
        }
    }

    /// Ground surfaces also take the generated albedo; car parts keep their own colour.
    static func apply(_ surface: Surface, to material: SCNMaterial, albedo: Bool = false, tiling: Float = 1) {
        let maps = textures(surface)
        material.lightingModel = .physicallyBased
        if albedo { material.diffuse.contents = maps.albedo }
        material.roughness.contents = maps.rough
        material.metalness.contents = maps.metal
        material.normal.contents = maps.normal
        for property in [material.diffuse, material.roughness, material.metalness, material.normal] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.mipFilter = .linear
            property.contentsTransform = SCNMatrix4MakeScale(tiling, tiling, 1)
        }
    }

    private static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xFFFF) / 65535.0
    }

    /// Seamlessly tiling value noise.
    private static func noise(_ x: Int, _ y: Int, cell: Int) -> Double {
        let n = size / cell
        let gx = x / cell, gy = y / cell
        let fx = Double(x % cell) / Double(cell), fy = Double(y % cell) / Double(cell)
        let a = hash(gx % n, gy % n), b = hash((gx + 1) % n, gy % n)
        let c = hash(gx % n, (gy + 1) % n), d = hash((gx + 1) % n, (gy + 1) % n)
        return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
    }

    private static func textures(_ surface: Surface) -> (albedo: CGImage?, rough: CGImage?, metal: CGImage?, normal: CGImage?) {
        if let cached = cache[surface] { return cached }
        let count = size * size
        var height = [Double](repeating: 0, count: count)
        var albedo = [UInt8](repeating: 255, count: count * 4)
        var rough = albedo, metal = albedo, normal = albedo

        func put(_ buffer: inout [UInt8], _ i: Int, _ r: Double, _ g: Double, _ b: Double) {
            buffer[i * 4] = UInt8(max(0, min(255, r * 255)))
            buffer[i * 4 + 1] = UInt8(max(0, min(255, g * 255)))
            buffer[i * 4 + 2] = UInt8(max(0, min(255, b * 255)))
        }

        for y in 0..<size {
            for x in 0..<size {
                let i = y * size + x
                let fine = noise(x, y, cell: 2), broad = noise(x, y, cell: 32)
                var color = (0.5, 0.5, 0.5)
                var r = 0.6, m = 0.0, h = fine * 0.3
                switch surface {
                case .concrete:
                    let v = 0.38 + broad * 0.12 + fine * 0.06
                    let stain = max(0, noise(x, y, cell: 64) - 0.62) * 3
                    let k = v * (1 - min(stain, 0.8))
                    color = (k, k, k * 1.02); r = 0.75 - min(stain, 0.6)
                case .asphalt:
                    let v = 0.12 + fine * 0.12 + broad * 0.04
                    color = (v, v, v); r = 0.9; h = fine
                case .wood:
                    let grain = noise(x, (y * 8) % size, cell: 16)
                    let seam = x % 64 < 3
                    let v = seam ? 0.18 : 0.38 + grain * 0.2
                    color = (v, v * 0.72, v * 0.48); r = 0.8; h = seam ? 0 : 0.6 + grain * 0.2
                case .aluminum:
                    let brush = hash(0, y)
                    r = 0.25 + brush * 0.2; m = 0.95; h = brush * 0.15
                case .iron:
                    r = 0.6 + fine * 0.25; m = 0.75; h = fine * 0.6
                case .rubber:
                    r = 0.92; h = (x + y) % 32 < 6 ? 0 : 0.5 + fine * 0.15
                case .paint:
                    // Metallic flake: tiny random changes in gloss and metalness.
                    let flake = hash(x, y)
                    r = 0.3 + flake * 0.12; m = 0.45 + flake * 0.35; h = flake * 0.04
                case .grass:
                    let v = 0.25 + fine * 0.2 + broad * 0.12
                    color = (v * 0.65, v, v * 0.4); r = 0.95; h = fine
                }
                height[i] = h
                put(&albedo, i, color.0, color.1, color.2)
                put(&rough, i, r, r, r)
                put(&metal, i, m, m, m)
            }
        }
        for y in 0..<size {
            for x in 0..<size {
                let dx = height[y * size + (x + 1) % size] - height[y * size + (x + size - 1) % size]
                let dy = height[((y + 1) % size) * size + x] - height[((y + size - 1) % size) * size + x]
                let length = (dx * dx + dy * dy + 1).squareRoot()
                put(&normal, y * size + x, 0.5 - dx / length * 0.5, 0.5 - dy / length * 0.5, 0.5 + 0.5 / length)
            }
        }
        let maps = (albedo: image(albedo), rough: image(rough), metal: image(metal), normal: image(normal))
        cache[surface] = maps
        return maps
    }

    private static func image(_ bytes: [UInt8]) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func gradient(_ colors: [UIColor]) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: 64, height: 128)
        return UIGraphicsImageRenderer(size: bounds.size).image { context in
            for row in 0..<128 {
                let t = CGFloat(row) / 127 * CGFloat(colors.count - 1)
                let index = min(Int(t), colors.count - 2)
                var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), b = a
                colors[index].getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
                colors[index + 1].getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
                let f = t - CGFloat(index)
                UIColor(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: row, width: 64, height: 1))
            }
        }
    }

    // MARK: Light, reflections, particles

    static func reflectiveFloor(width: CGFloat, length: CGFloat, surface: Surface, reflectivity: CGFloat) -> SCNNode {
        let floor = SCNFloor()
        floor.width = width
        floor.length = length
        floor.reflectivity = reflectivity
        floor.reflectionFalloffEnd = 2.5
        floor.reflectionResolutionScaleFactor = 0.5
        if let material = floor.firstMaterial { apply(surface, to: material, albedo: true, tiling: 0.25) }
        return SCNNode(geometry: floor)
    }

    static func glow(_ color: UIColor, width: CGFloat, height: CGFloat, length: CGFloat, intensity: CGFloat) -> SCNNode {
        let box = SCNBox(width: width, height: height, length: length, chamferRadius: 0.02)
        box.firstMaterial?.diffuse.contents = UIColor.black
        box.firstMaterial?.emission.contents = color
        box.firstMaterial?.emission.intensity = intensity
        return SCNNode(geometry: box)
    }

    static func lightShaft(width: CGFloat, height: CGFloat) -> SCNNode {
        let plane = SCNPlane(width: width, height: height)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = gradient([UIColor(red: 0.22, green: 0.2, blue: 0.15, alpha: 1), .black])
        material.blendMode = .add
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        // Fade the side edges so the shaft has no hard outline.
        material.shaderModifiers = [.fragment: "_output.color.rgb *= sin(_surface.diffuseTexcoord.x * 3.14159);"]
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.castsShadow = false
        return node
    }

    static func particles(spark: Bool) -> SCNParticleSystem {
        let system = SCNParticleSystem()
        system.birthRate = spark ? 12 : 25
        system.particleLifeSpan = spark ? 0.4 : 8
        system.particleSize = spark ? 0.012 : 0.008
        system.particleColor = spark ? .orange : UIColor(white: 1, alpha: 0.35)
        system.particleVelocity = spark ? 1.5 : 0.04
        system.spreadingAngle = spark ? 60 : 180
        system.isAffectedByGravity = spark
        system.blendMode = .additive
        system.emitterShape = spark ? nil : SCNBox(width: 6, height: 3, length: 5, chamferRadius: 0)
        system.birthLocation = .volume
        return system
    }

    // MARK: Instanced props (flattened so repeats share draw calls)

    static func repeated(_ geometry: SCNGeometry, surface: Surface?, color: UIColor, at positions: [SCNVector3]) -> SCNNode {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        if let surface = surface { apply(surface, to: material) }
        geometry.materials = [material]
        let parent = SCNNode()
        for position in positions {
            let node = SCNNode(geometry: geometry)
            node.position = position
            parent.addChildNode(node)
        }
        return parent.flattenedClone()
    }
}
