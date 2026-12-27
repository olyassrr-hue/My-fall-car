import Foundation

// MARK: - Identifiers and tools

public enum CarID: String, Codable, CaseIterable, Sendable {
    case dailyBeater = "daily_beater"
    case projectCar = "project_car"

    public var displayName: String {
        switch self {
        case .dailyBeater: return "Daily Beater"
        case .projectCar: return "Project Car"
        }
    }

    public var fileName: String {
        switch self {
        case .dailyBeater: return "daily_beater"
        case .projectCar: return "project_car"
        }
    }
}

public enum DrivetrainType: String, Codable, CaseIterable, Sendable {
    case fwd, rwd, awd

    public var displayName: String {
        switch self {
        case .fwd: return "FWD"
        case .rwd: return "RWD"
        case .awd: return "AWD"
        }
    }

    /// Fraction of wheel torque sent to the front axle.
    public func frontBias(awdFrontBias: Double) -> Double {
        switch self {
        case .fwd: return 1.0
        case .rwd: return 0.0
        case .awd: return clamp01(awdFrontBias)
        }
    }
}

public enum ToolSize: String, Codable, CaseIterable, Sendable {
    case mm10 = "10mm"
    case mm13 = "13mm"
    case mm14 = "14mm"
    case mm17 = "17mm"
    case mm19 = "19mm"

    public var displayName: String { rawValue }

    public var wrenchTool: GarageTool {
        switch self {
        case .mm10: return .wrench10
        case .mm13: return .wrench13
        case .mm14: return .wrench14
        case .mm17: return .wrench17
        case .mm19: return .wrench19
        }
    }
}

public enum FluidType: String, Codable, CaseIterable, Sendable {
    case oil, coolant, fuel

    public var displayName: String {
        switch self {
        case .oil: return "Oil"
        case .coolant: return "Coolant"
        case .fuel: return "Fuel"
        }
    }

    public var unit: String { "L" }

    public var tool: GarageTool {
        switch self {
        case .oil: return .oil
        case .coolant: return .coolant
        case .fuel: return .fuel
        }
    }
}

public enum GarageTool: String, Codable, CaseIterable, Sendable {
    case hand
    case wrench10
    case wrench13
    case wrench14
    case wrench17
    case wrench19
    case oil
    case coolant
    case fuel
    case charger

    public var displayName: String {
        switch self {
        case .hand: return "Hand"
        case .wrench10: return "10mm"
        case .wrench13: return "13mm"
        case .wrench14: return "14mm"
        case .wrench17: return "17mm"
        case .wrench19: return "19mm"
        case .oil: return "Oil"
        case .coolant: return "Coolant"
        case .fuel: return "Fuel"
        case .charger: return "Charger"
        }
    }

    public var systemImage: String {
        switch self {
        case .hand: return "hand.raised.fill"
        case .wrench10, .wrench13, .wrench14, .wrench17, .wrench19: return "wrench.and.screwdriver.fill"
        case .oil: return "drop.fill"
        case .coolant: return "snowflake"
        case .fuel: return "fuelpump.fill"
        case .charger: return "bolt.batteryblock.fill"
        }
    }

    public var wrenchSize: ToolSize? {
        switch self {
        case .wrench10: return .mm10
        case .wrench13: return .mm13
        case .wrench14: return .mm14
        case .wrench17: return .mm17
        case .wrench19: return .mm19
        default: return nil
        }
    }

    public var fluid: FluidType? {
        switch self {
        case .oil: return .oil
        case .coolant: return .coolant
        case .fuel: return .fuel
        default: return nil
        }
    }

    public var isWrench: Bool { wrenchSize != nil }

    public static let wrenchTools: [GarageTool] = [.wrench10, .wrench13, .wrench14, .wrench17, .wrench19]
    public static let toolbarTools: [GarageTool] = [.hand, .wrench10, .wrench13, .wrench14, .wrench17, .wrench19, .oil, .coolant, .fuel, .charger]
}

// MARK: - Part identifiers

public enum PartID: String, Codable, CaseIterable, Hashable, Sendable {
    case engineBlock = "engine_block"
    case crankshaft = "crankshaft"
    case pistons = "pistons"
    case cylinderHead = "cylinder_head"
    case timingBelt = "timing_belt"
    case sparkPlugsSet = "spark_plugs_set"
    case starterMotor = "starter_motor"
    case alternator = "alternator"
    case serpentineBelt = "serpentine_belt"
    case oilPan = "oil_pan"
    case flywheel = "flywheel"
    case intakeManifold = "intake_manifold"
    case exhaustManifold = "exhaust_manifold"
    case turbocharger = "turbocharger"
    case radiator = "radiator"
    case coolingFan = "cooling_fan"
    case battery = "battery"
    case fuelPump = "fuel_pump"
    case gearbox = "gearbox"
    case clutchKit = "clutch_kit"
    case driveshaft = "driveshaft"
    case differential = "differential"
    case suspensionFL = "suspension_fl"
    case suspensionFR = "suspension_fr"
    case suspensionRL = "suspension_rl"
    case suspensionRR = "suspension_rr"
    case wheelFL = "wheel_fl"
    case wheelFR = "wheel_fr"
    case wheelRL = "wheel_rl"
    case wheelRR = "wheel_rr"
    case performanceRadiator = "performance_radiator"
    case highTorqueBattery = "high_torque_battery"
    case stage2Turbo = "stage2_turbo"

    /// Ordered corners matching VehicleRig / TireModel indices (FL, FR, RL, RR).
    public static let suspensionCorners: [PartID] = [.suspensionFL, .suspensionFR, .suspensionRL, .suspensionRR]
    public static let wheelCorners: [PartID] = [.wheelFL, .wheelFR, .wheelRL, .wheelRR]

    public var cornerIndex: Int? {
        if let index = PartID.suspensionCorners.firstIndex(of: self) { return index }
        if let index = PartID.wheelCorners.firstIndex(of: self) { return index }
        return nil
    }

    public var isSuspension: Bool { PartID.suspensionCorners.contains(self) }
    public var isWheel: Bool { PartID.wheelCorners.contains(self) }
}

public enum PartCategory: String, Codable, CaseIterable, Sendable {
    case engine, cooling, electrical, fuel, drivetrain, suspension, wheels, upgrade

    public var displayName: String {
        switch self {
        case .engine: return "Engine"
        case .cooling: return "Cooling"
        case .electrical: return "Electrical"
        case .fuel: return "Fuel"
        case .drivetrain: return "Drivetrain"
        case .suspension: return "Suspension"
        case .wheels: return "Wheels"
        case .upgrade: return "Upgrades"
        }
    }
}

// MARK: - Part catalog

public struct BoltSpec: Codable, Equatable, Sendable {
    public var tool: ToolSize
    public var offset: Vec3
    public var axis: Vec3

    public init(tool: ToolSize, offset: Vec3, axis: Vec3 = .unitY) {
        self.tool = tool
        self.offset = offset
        self.axis = axis
    }
}

public struct PartDefinition: Codable, Equatable, Sendable {
    public var id: PartID
    public var name: String
    public var category: PartCategory
    public var massKg: Double
    public var price: Int
    public var summary: String
    public var dependencies: [PartID]
    public var upgradeOf: PartID?
    public var bolts: [BoltSpec]
    public var mountPosition: Vec3
    public var faultEffects: [String]

    public init(id: PartID, name: String, category: PartCategory, massKg: Double, price: Int, summary: String, dependencies: [PartID] = [], upgradeOf: PartID? = nil, bolts: [BoltSpec] = [], mountPosition: Vec3 = .zero, faultEffects: [String] = []) {
        self.id = id
        self.name = name
        self.category = category
        self.massKg = massKg
        self.price = price
        self.summary = summary
        self.dependencies = dependencies
        self.upgradeOf = upgradeOf
        self.bolts = bolts
        self.mountPosition = mountPosition
        self.faultEffects = faultEffects
    }
}

public enum GameDataError: Error, LocalizedError {
    case missingResource(String, String)
    case unreadable(String, Error)

    public var errorDescription: String? {
        switch self {
        case .missingResource(let name, let ext): return "Missing bundled resource \(name).\(ext)"
        case .unreadable(let name, let error): return "Cannot read \(name): \(error.localizedDescription)"
        }
    }
}

public final class PartCatalog: @unchecked Sendable {
    public static let shared: PartCatalog = {
        if let catalog = try? PartCatalog.loadBundled() { return catalog }
        return PartCatalog(definitions: [])
    }()

    public let definitions: [PartID: PartDefinition]
    public let all: [PartDefinition]

    public init(definitions: [PartDefinition]) {
        self.all = definitions
        var map: [PartID: PartDefinition] = [:]
        for definition in definitions { map[definition.id] = definition }
        self.definitions = map
    }

    public static func decode(_ data: Data) throws -> PartCatalog {
        let list = try JSONDecoder().decode([PartDefinition].self, from: data)
        return PartCatalog(definitions: list)
    }

    public static func load(from url: URL) throws -> PartCatalog {
        do {
            let data = try Data(contentsOf: url)
            return try decode(data)
        } catch {
            throw GameDataError.unreadable(url.lastPathComponent, error)
        }
    }

    public static func loadBundled(bundle: Bundle = .main) throws -> PartCatalog {
        guard let url = bundle.url(forResource: "parts_catalog", withExtension: "json") else {
            throw GameDataError.missingResource("parts_catalog", "json")
        }
        return try load(from: url)
    }

    public var isLoaded: Bool { !all.isEmpty }

    public var baseParts: [PartDefinition] {
        all.filter { $0.upgradeOf == nil }
    }

    public func definition(for id: PartID) -> PartDefinition {
        if let found = definitions[id] { return found }
        return PartDefinition(
            id: id,
            name: id.rawValue.replacingOccurrences(of: "_", with: " ").capitalized,
            category: .engine,
            massKg: 1.0,
            price: 0,
            summary: "Unknown part",
            dependencies: [],
            upgradeOf: nil,
            bolts: [],
            mountPosition: .zero,
            faultEffects: []
        )
    }

    /// The base slot a part fills. Upgrades fill the same slot as the base part.
    public func canonicalID(_ id: PartID) -> PartID {
        return definition(for: id).upgradeOf ?? id
    }

    /// True when the installed/owned part `candidate` satisfies a dependency on `requirement`.
    public func provides(_ candidate: PartID, requirement: PartID) -> Bool {
        if candidate == requirement { return true }
        return definition(for: candidate).upgradeOf == requirement
    }

    public func boltCount(for id: PartID) -> Int {
        return definition(for: id).bolts.count
    }
}

// MARK: - Car profile

public struct RGBColor: Codable, Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct TorquePoint: Codable, Equatable, Sendable {
    public var rpm: Double
    public var torqueNm: Double

    public init(rpm: Double, torqueNm: Double) {
        self.rpm = rpm
        self.torqueNm = torqueNm
    }
}

public struct CarProfile: Codable, Equatable, Sendable {
    public var id: CarID
    public var name: String
    public var shortName: String
    public var drivetrain: DrivetrainType
    public var awdFrontBias: Double
    public var massKg: Double
    public var wheelbase: Double
    public var trackWidth: Double
    public var frontWeightDistribution: Double
    public var cgHeight: Double
    public var dragCoefficient: Double
    public var frontalAreaM2: Double
    public var downforceArea: Double
    public var gearRatios: [Double]
    public var reverseGearRatio: Double
    public var finalDrive: Double
    public var drivetrainEfficiency: Double
    public var clutchCapacityNm: Double
    public var idleRPM: Double
    public var stallRPM: Double
    public var softLimiterRPM: Double
    public var hardLimiterRPM: Double
    public var flywheelInertia: Double
    public var starterTorque: Double
    public var displacementL: Double
    public var cylinders: Int
    public var alternatorMaxAmps: Double
    public var alternatorCutInRPM: Double
    public var batteryCapacityAh: Double
    public var maxBoostBar: Double
    public var turboGain: Double
    public var torqueCurve: [TorquePoint]
    public var fuelCapacityL: Double
    public var oilCapacityL: Double
    public var coolantCapacityL: Double
    public var staticDeflection: Double
    public var dampingRatio: Double
    public var arbRateFront: Double
    public var arbRateRear: Double
    public var restLength: Double
    public var wheelRadius: Double
    public var tireGrip: Double
    public var brakeTorqueFrontNm: Double
    public var brakeTorqueRearNm: Double
    public var rollingResistance: Double
    public var bodyColor: RGBColor
    public var accentColor: RGBColor
    public var driveRequires: [PartID]

    public var peakTorqueNm: Double {
        torqueCurve.map { $0.torqueNm }.max() ?? 0.0
    }

    public var peakPowerHP: Double {
        let points = torqueCurve
        guard !points.isEmpty else { return 0.0 }
        // Smoothly sample the curve to find peak power (hp = Nm * rpm / 7127).
        var xs: [Double] = []
        var ys: [Double] = []
        for point in points.sorted(by: { $0.rpm < $1.rpm }) {
            xs.append(point.rpm)
            ys.append(point.torqueNm)
        }
        var best = 0.0
        var rpm = xs[0]
        while rpm <= xs[xs.count - 1] {
            let torque = Interpolation.hermite(x: rpm, xs: xs, ys: ys)
            let hp = torque * rpm / 7127.0
            let boosted = drivetrain == .fwd ? hp : hp * (1.0 + maxBoostBar * 0.95)
            if boosted > best { best = boosted }
            rpm += 50.0
        }
        return best
    }
}

// MARK: - Fluids, installed parts, parts in inventory

public struct FluidState: Codable, Equatable, Sendable {
    public var oilLiters: Double
    public var coolantLiters: Double
    public var fuelLiters: Double
    public var batteryCharge: Double

    public init(oilLiters: Double = 0, coolantLiters: Double = 0, fuelLiters: Double = 0, batteryCharge: Double = 1.0) {
        self.oilLiters = oilLiters
        self.coolantLiters = coolantLiters
        self.fuelLiters = fuelLiters
        self.batteryCharge = batteryCharge
    }

    public func liters(of type: FluidType) -> Double {
        switch type {
        case .oil: return oilLiters
        case .coolant: return coolantLiters
        case .fuel: return fuelLiters
        }
    }

    public mutating func setLiters(_ value: Double, of type: FluidType) {
        switch type {
        case .oil: oilLiters = value
        case .coolant: coolantLiters = value
        case .fuel: fuelLiters = value
        }
    }

    public func capacity(of type: FluidType, profile: CarProfile) -> Double {
        switch type {
        case .oil: return profile.oilCapacityL
        case .coolant: return profile.coolantCapacityL
        case .fuel: return profile.fuelCapacityL
        }
    }
}

public struct InstalledPart: Codable, Equatable, Identifiable, Sendable {
    public var partID: PartID
    /// Tightness of every bolt, 0.0 (loose) ... 1.0 (torqued). Index matches PartDefinition.bolts.
    public var tightness: [Double]

    public var id: PartID { partID }

    public init(partID: PartID, tightness: [Double]) {
        self.partID = partID
        self.tightness = tightness
    }

    public var minimumTightness: Double { tightness.min() ?? 1.0 }
    public var isFullyTorqued: Bool { minimumTightness >= 0.999 }
    public var isBolted: Bool { minimumTightness >= 0.99 }
}

public struct CarPart: Codable, Equatable, Identifiable, Sendable {
    public var uid: UUID
    public var partID: PartID
    public var tightness: [Double]

    public var id: UUID { uid }

    public init(uid: UUID = UUID(), partID: PartID, tightness: [Double]) {
        self.uid = uid
        self.partID = partID
        self.tightness = tightness
    }

    private enum CodingKeys: String, CodingKey { case uid, partID, tightness }

    /// `uid` is optional in data files so hand-written JSON stays short. A stable
    /// identifier is derived from the part and its bolt state when it is missing.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.partID = try container.decode(PartID.self, forKey: .partID)
        self.tightness = try container.decode([Double].self, forKey: .tightness)
        if let decodedUID = try container.decodeIfPresent(UUID.self, forKey: .uid) {
            self.uid = decodedUID
        } else {
            self.uid = CarPart.stableUID(seed: partID.rawValue + tightness.map { String(format: "%.3f", $0) }.joined(separator: ","))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uid, forKey: .uid)
        try container.encode(partID, forKey: .partID)
        try container.encode(tightness, forKey: .tightness)
    }

    private static func stableUID(seed: String) -> UUID {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let second = hash &* 0x9E3779B97F4A7C15 &+ 0xBF58476D1CE4E5B9
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0..<8 {
            bytes[index] = UInt8((hash >> UInt64(8 * (7 - index))) & 0xFF)
            bytes[8 + index] = UInt8((second >> UInt64(8 * (7 - index))) & 0xFF)
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// A brand new part from the shop: every bolt starts loose.
    public static func new(partID: PartID, catalog: PartCatalog = .shared, uid: UUID = UUID()) -> CarPart {
        let count = catalog.boltCount(for: partID)
        return CarPart(uid: uid, partID: partID, tightness: Array(repeating: 0.0, count: count))
    }

    /// A part already in the garage: bolts are hand-snug (0.5) and need a wrench.
    public static func snug(partID: PartID, catalog: PartCatalog = .shared, uid: UUID = UUID()) -> CarPart {
        let count = catalog.boltCount(for: partID)
        return CarPart(uid: uid, partID: partID, tightness: Array(repeating: 0.5, count: count))
    }

    public var minimumTightness: Double { tightness.min() ?? 1.0 }
}

// MARK: - Inventory containers

public enum ItemLocation: String, Codable, CaseIterable, Sendable {
    case shelves, hand, trunk

    public var displayName: String {
        switch self {
        case .shelves: return "Shelves"
        case .hand: return "In Hand"
        case .trunk: return "Beater Trunk"
        }
    }
}

public struct InventoryContainer: Codable, Equatable, Sendable {
    public var capacityKg: Double
    public var capacitySlots: Int
    public var items: [CarPart]

    public init(capacityKg: Double, capacitySlots: Int, items: [CarPart] = []) {
        self.capacityKg = capacityKg
        self.capacitySlots = capacitySlots
        self.items = items
    }

    public func weightKg(catalog: PartCatalog) -> Double {
        items.reduce(0.0) { $0 + catalog.definition(for: $1.partID).massKg }
    }

    public var slotCount: Int { items.count }

    public func canFit(_ part: CarPart, catalog: PartCatalog) -> Bool {
        if items.count >= capacitySlots { return false }
        let mass = catalog.definition(for: part.partID).massKg
        return weightKg(catalog: catalog) + mass <= capacityKg + 0.0001
    }
}

// MARK: - Car assembly state

public struct CarAssembly: Codable, Equatable, Sendable {
    public var carID: CarID
    public var installed: [InstalledPart]
    public var fluids: FluidState
    public var parkedAtShop: Bool
    public var lastPosition: Vec2
    public var lastHeading: Double

    public init(carID: CarID, installed: [InstalledPart] = [], fluids: FluidState = FluidState(), parkedAtShop: Bool = false, lastPosition: Vec2 = Vec2(0, 0), lastHeading: Double = 0) {
        self.carID = carID
        self.installed = installed
        self.fluids = fluids
        self.parkedAtShop = parkedAtShop
        self.lastPosition = lastPosition
        self.lastHeading = lastHeading
    }

    public func installedPart(_ id: PartID) -> InstalledPart? {
        return installed.first { $0.partID == id }
    }

    /// Finds the installed part that fills the slot for `requirement` (base part or its upgrade).
    public func partSatisfying(_ requirement: PartID, catalog: PartCatalog = .shared) -> InstalledPart? {
        return installed.first { catalog.provides($0.partID, requirement: requirement) }
    }

    public func isInstalled(_ requirement: PartID, catalog: PartCatalog = .shared) -> Bool {
        return partSatisfying(requirement, catalog: catalog) != nil
    }

    public func minimumTightness(of requirement: PartID, catalog: PartCatalog = .shared) -> Double {
        return partSatisfying(requirement, catalog: catalog)?.minimumTightness ?? 0.0
    }
}

// MARK: - Initial setup / game data files

public struct CarSetup: Codable, Equatable, Sendable {
    public var fluids: FluidState
    public var installedParts: [InstalledPart]
    public var shelfParts: [CarPart]
    public var trunkParts: [CarPart]
    public var shelfCapacityKg: Double
    public var shelfCapacitySlots: Int
    public var trunkCapacityKg: Double
    public var trunkCapacitySlots: Int
    public var parkedAtShop: Bool
}

public struct CarFile: Codable, Equatable, Sendable {
    public var profile: CarProfile
    public var initial: CarSetup
}

public enum JobKind: String, Codable, Sendable {
    case reachShop = "reach_shop"
    case completeLap = "complete_lap"
    case distanceRun = "distance_run"
}

public struct JobDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var kind: JobKind
    public var target: Double
    public var reward: Int
    public var bonusForProjectCar: Int
}

public struct GameData: Sendable {
    public let catalog: PartCatalog
    public let cars: [CarID: CarFile]
    public let jobs: [JobDefinition]

    public init(catalog: PartCatalog, cars: [CarID: CarFile], jobs: [JobDefinition]) {
        self.catalog = catalog
        self.cars = cars
        self.jobs = jobs
    }

    public func profile(for carID: CarID) -> CarProfile? {
        return cars[carID]?.profile
    }

    /// Loads all JSON data from a directory that contains the four data files.
    public static func load(fromDirectory directory: URL) throws -> GameData {
        let catalog = try PartCatalog.load(from: directory.appendingPathComponent("parts_catalog.json"))
        var cars: [CarID: CarFile] = [:]
        let decoder = JSONDecoder()
        for carID in CarID.allCases {
            let url = directory.appendingPathComponent("\(carID.fileName).json")
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw GameDataError.missingResource(carID.fileName, "json")
            }
            do {
                let data = try Data(contentsOf: url)
                cars[carID] = try decoder.decode(CarFile.self, from: data)
            } catch {
                throw GameDataError.unreadable(url.lastPathComponent, error)
            }
        }
        var jobs: [JobDefinition] = []
        let jobsURL = directory.appendingPathComponent("jobs.json")
        if FileManager.default.fileExists(atPath: jobsURL.path) {
            do {
                let data = try Data(contentsOf: jobsURL)
                jobs = try decoder.decode([JobDefinition].self, from: data)
            } catch {
                throw GameDataError.unreadable("jobs.json", error)
            }
        }
        return GameData(catalog: catalog, cars: cars, jobs: jobs)
    }

    /// Loads the data files copied into the app bundle as resources.
    public static func loadBundled(bundle: Bundle = .main) throws -> GameData {
        func url(_ name: String) throws -> URL {
            guard let found = bundle.url(forResource: name, withExtension: "json") else {
                throw GameDataError.missingResource(name, "json")
            }
            return found
        }
        let catalog = try PartCatalog.load(from: try url("parts_catalog"))
        let decoder = JSONDecoder()
        var cars: [CarID: CarFile] = [:]
        for carID in CarID.allCases {
            let fileURL = try url(carID.fileName)
            do {
                let data = try Data(contentsOf: fileURL)
                cars[carID] = try decoder.decode(CarFile.self, from: data)
            } catch {
                throw GameDataError.unreadable(fileURL.lastPathComponent, error)
            }
        }
        var jobs: [JobDefinition] = []
        if let jobsURL = bundle.url(forResource: "jobs", withExtension: "json") {
            do {
                let data = try Data(contentsOf: jobsURL)
                jobs = try decoder.decode([JobDefinition].self, from: data)
            } catch {
                throw GameDataError.unreadable("jobs.json", error)
            }
        }
        return GameData(catalog: catalog, cars: cars, jobs: jobs)
    }
}

// MARK: - Save data

public struct GameSave: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var assets: [CarID: CarAssembly]
    public var shelves: InventoryContainer
    public var hand: [CarPart]
    public var trunk: InventoryContainer
    public var fluidStock: [FluidType: Double]
    public var cash: Int
    public var selectedCar: CarID
    public var selectedTool: GarageTool
    public var jobIndex: Int
    public var jobProgress: Double
    public var jobDistance: Double
    public var jobsCompleted: Int
    public var totalEarned: Int
    public var savedAt: Date

    public init(version: Int = GameSave.currentVersion, assets: [CarID: CarAssembly], shelves: InventoryContainer, hand: [CarPart], trunk: InventoryContainer, fluidStock: [FluidType: Double], cash: Int, selectedCar: CarID, selectedTool: GarageTool, jobIndex: Int, jobProgress: Double, jobDistance: Double, jobsCompleted: Int, totalEarned: Int, savedAt: Date = Date()) {
        self.version = version
        self.assets = assets
        self.shelves = shelves
        self.hand = hand
        self.trunk = trunk
        self.fluidStock = fluidStock
        self.cash = cash
        self.selectedCar = selectedCar
        self.selectedTool = selectedTool
        self.jobIndex = jobIndex
        self.jobProgress = jobProgress
        self.jobDistance = jobDistance
        self.jobsCompleted = jobsCompleted
        self.totalEarned = totalEarned
        self.savedAt = savedAt
    }
}

// MARK: - Shop

public enum ShopItemKind: Equatable, Sendable {
    case part(PartID)
    case fluid(FluidType, liters: Double)
}

public struct ShopItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var detail: String
    public var price: Int
    public var kind: ShopItemKind
    public var category: String

    public init(id: String, name: String, detail: String, price: Int, kind: ShopItemKind, category: String) {
        self.id = id
        self.name = name
        self.detail = detail
        self.price = price
        self.kind = kind
        self.category = category
    }

    public var partID: PartID? {
        if case .part(let id) = kind { return id }
        return nil
    }
}

public enum PurchaseOutcome: Equatable, Sendable {
    case boughtPartToTrunk(CarPart)
    case boughtPartToShelves(CarPart)
    case boughtFluid(FluidType, liters: Double)
    case trunkFull
    case shelvesFull
    case insufficientCash
    case unknownItem
}
