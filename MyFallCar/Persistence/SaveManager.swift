import Foundation

/// JSON save file for the garage: every installed part, bolt tightness, fluid level,
/// car position, inventory item, job progress and the cash balance.
public final class SaveManager {
    public let directoryURL: URL
    public let fileURL: URL
    public static let autoSaveInterval: TimeInterval = 30.0

    public init(directory: URL? = nil) {
        let base: URL
        if let custom = directory {
            base = custom
        } else {
            let manager = FileManager.default
            let support = (try? manager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? manager.temporaryDirectory
            base = support.appendingPathComponent("MyFallCar", isDirectory: true)
        }
        self.directoryURL = base
        self.fileURL = base.appendingPathComponent("savegame.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    public var saveExists: Bool {
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func load() -> GameSave? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(GameSave.self, from: data)
    }

    public func save(_ save: GameSave) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(save)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: [.atomic])
    }

    /// Saves without throwing. Returns true on success.
    @discardableResult
    public func saveQuietly(_ gameSave: GameSave) -> Bool {
        do {
            try save(gameSave)
            return true
        } catch {
            return false
        }
    }

    public func deleteSave() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: Fresh game

    public static let startingCash: Int = 600

    /// Builds a new save from the bundled data files: the Daily Beater is complete and
    /// full of fluids, the Project Car is stripped on jack stands and its parts are split
    /// between the garage shelves and the Daily Beater trunk.
    public static func makeDefaultSave(data: GameData, now: Date = Date()) -> GameSave {
        let catalog = data.catalog

        let beaterFile = data.cars[.dailyBeater]
        let projectFile = data.cars[.projectCar]

        let beaterSetup = beaterFile?.initial
        let projectSetup = projectFile?.initial

        var assets: [CarID: CarAssembly] = [:]
        for carID in CarID.allCases {
            guard let file = data.cars[carID] else { continue }
            let installed = file.initial.installedParts.map { part -> InstalledPart in
                let count = catalog.boltCount(for: part.partID)
                var tightness = [Double](repeating: 1.0, count: count)
                for index in 0..<min(count, part.tightness.count) {
                    tightness[index] = clamp01(part.tightness[index])
                }
                return InstalledPart(partID: part.partID, tightness: tightness)
            }
            assets[carID] = CarAssembly(
                carID: carID,
                installed: installed,
                fluids: file.initial.fluids,
                parkedAtShop: file.initial.parkedAtShop,
                lastPosition: Vec2(0, 0),
                lastHeading: 0.0
            )
        }
        if assets[.dailyBeater] == nil {
            assets[.dailyBeater] = CarAssembly(carID: .dailyBeater)
        }
        if assets[.projectCar] == nil {
            assets[.projectCar] = CarAssembly(carID: .projectCar)
        }

        let shelfCapacityKg = max(beaterSetup?.shelfCapacityKg ?? 0, projectSetup?.shelfCapacityKg ?? 600)
        let shelfCapacitySlots = max(beaterSetup?.shelfCapacitySlots ?? 0, projectSetup?.shelfCapacitySlots ?? 60)
        var shelfItems: [CarPart] = []
        shelfItems.append(contentsOf: beaterSetup?.shelfParts ?? [])
        shelfItems.append(contentsOf: projectSetup?.shelfParts ?? [])

        let trunkCapacityKg = beaterSetup?.trunkCapacityKg ?? 140
        let trunkCapacitySlots = beaterSetup?.trunkCapacitySlots ?? 12
        var trunkItems: [CarPart] = []
        trunkItems.append(contentsOf: beaterSetup?.trunkParts ?? [])
        trunkItems.append(contentsOf: projectSetup?.trunkParts ?? [])

        let hand: [CarPart] = []

        let stock: [FluidType: Double] = [.oil: 0.0, .coolant: 0.0, .fuel: 0.0]

        return GameSave(
            assets: assets,
            shelves: InventoryContainer(capacityKg: shelfCapacityKg, capacitySlots: shelfCapacitySlots, items: shelfItems),
            hand: hand,
            trunk: InventoryContainer(capacityKg: trunkCapacityKg, capacitySlots: trunkCapacitySlots, items: trunkItems),
            fluidStock: stock,
            cash: startingCash,
            selectedCar: .dailyBeater,
            selectedTool: .hand,
            jobIndex: 0,
            jobProgress: 0.0,
            jobDistance: 0.0,
            jobsCompleted: 0,
            totalEarned: 0,
            savedAt: now
        )
    }
}
