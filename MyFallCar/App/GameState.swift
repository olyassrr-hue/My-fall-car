import Foundation
import SwiftUI
import Combine
import MyFallCarCore

enum AppScreen: Equatable {
    case garage
    case driving
}

enum GarageTab: String, CaseIterable, Identifiable {
    case car = "Car"
    case bag = "Bag"
    case shop = "Shop"
    case jobs = "Jobs"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .car: return "wrench.and.screwdriver.fill"
        case .bag: return "shippingbox.fill"
        case .shop: return "cart.fill"
        case .jobs: return "list.bullet.clipboard.fill"
        }
    }
}

/// Snapshot of the driving job shown in the HUD (published about ten times per second).
struct DriveJobInfo: Equatable {
    var title: String
    var detail: String
    var progress: Double
    var target: Double
    var reward: Int
    var lapProgress: Double
    var lapsCompleted: Int
    var isAtShop: Bool
    var isAtGarage: Bool
}

/// Single source of truth for the garage and the driving runs.
/// Owns the assembly state, the shelves / hand / trunk inventory, the parts shop,
/// the job list, the save file with its 30 second auto-save, and the two SceneKit controllers.
final class GameState: ObservableObject {
    let data: GameData
    let catalog: PartCatalog
    let track: TrackLayout
    let saveManager: SaveManager
    let assembly: AssemblyManager
    let inventory: InventoryAndTrunk
    let jobs: JobSystem
    let haptics: RatchetHaptics
    let garageController: GarageSceneController

    @Published var loadError: String?
    @Published var cash: Int = 0
    @Published var selectedCar: CarID = .dailyBeater
    @Published var selectedTool: GarageTool = .hand
    @Published var screen: AppScreen = .garage
    @Published var garageTab: GarageTab = .car
    @Published var selectedPart: PartID?
    @Published var toast: String?
    @Published var revision: Int = 0
    @Published var driveTelemetry: Telemetry?
    @Published var driveJob: DriveJobInfo?
    @Published private(set) var driveController: DrivingSceneController?
    @Published private(set) var lastSavedText: String = ""
    @Published var showResetConfirm = false

    private var autoSaveTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?

    // MARK: - Setup

    init() {
        let saver = SaveManager()
        self.saveManager = saver
        self.haptics = RatchetHaptics.shared
        self.track = TrackLayout.standard
        self.garageController = GarageSceneController()

        var loaded: GameData?
        var message: String?
        do {
            loaded = try GameData.loadBundled(bundle: MyFallCarCoreBundle.bundle)
        } catch {
            message = error.localizedDescription
        }
        if loaded == nil {
            // Development fallback when the app runs straight from the source tree.
            let directory = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Data")
            if let fallback = try? GameData.load(fromDirectory: directory) {
                loaded = fallback
                message = nil
            }
        }

        let gameData = loaded ?? GameData(catalog: PartCatalog(definitions: []), cars: [:], jobs: [])
        self.data = gameData
        self.catalog = gameData.catalog
        self.loadError = loaded == nil ? "Could not load the game data files. \(message ?? "")" : nil

        var save: GameSave
        if let stored = saver.load(), stored.version == GameSave.currentVersion {
            save = stored
        } else {
            save = SaveManager.makeDefaultSave(data: gameData)
        }

        self.cash = save.cash
        self.selectedCar = save.selectedCar
        self.selectedTool = save.selectedTool
        self.assembly = AssemblyManager(catalog: gameData.catalog, assets: save.assets)
        self.inventory = InventoryAndTrunk(
            catalog: gameData.catalog,
            shelves: save.shelves,
            hand: save.hand,
            trunk: save.trunk,
            fluidStock: save.fluidStock
        )
        self.jobs = JobSystem(
            jobs: gameData.jobs,
            state: JobState(jobIndex: save.jobIndex, progress: save.jobProgress, jobsCompleted: save.jobsCompleted, totalEarned: save.totalEarned)
        )
        self.revision = 1

        haptics.prepare()
        startAutoSave()
    }

    deinit {
        autoSaveTimer?.invalidate()
    }

    // MARK: - Derived values

    var profile: CarProfile? {
        return data.profile(for: selectedCar)
    }

    var selectedAssembly: CarAssembly {
        return assembly.assembly(for: selectedCar)
    }

    var faultReport: FaultReport {
        guard let profile = profile else {
            return FaultReport(carID: selectedCar, faults: [])
        }
        return EngineStartValidator.validate(carID: selectedCar, assembly: selectedAssembly, profile: profile, catalog: catalog)
    }

    func faultReport(for carID: CarID) -> FaultReport? {
        guard let carProfile = data.profile(for: carID) else { return nil }
        return EngineStartValidator.validate(carID: carID, assembly: assembly.assembly(for: carID), profile: carProfile, catalog: catalog)
    }

    /// The beater trunk is reachable unless the beater is parked at the shop pickup zone.
    var beaterAtGarage: Bool {
        return !assembly.assembly(for: .dailyBeater).parkedAtShop
    }

    var beaterParkedAtShop: Bool {
        return assembly.assembly(for: .dailyBeater).parkedAtShop
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        toast = message
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            if self?.toast == message {
                self?.toast = nil
            }
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: item)
    }

    // MARK: - Saving

    func makeSave() -> GameSave {
        return GameSave(
            assets: assembly.assets,
            shelves: inventory.shelves,
            hand: inventory.hand,
            trunk: inventory.trunk,
            fluidStock: inventory.fluidStock,
            cash: cash,
            selectedCar: selectedCar,
            selectedTool: selectedTool,
            jobIndex: jobs.state.jobIndex,
            jobProgress: jobs.state.progress,
            jobDistance: jobs.distanceThisRun,
            jobsCompleted: jobs.state.jobsCompleted,
            totalEarned: jobs.state.totalEarned
        )
    }

    private static let saveTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    /// Writes the save file. Skipped while driving so a half-finished run is never stored.
    func saveNow(withToast: Bool = true) {
        guard loadError == nil else { return }
        guard screen == .garage else { return }
        let ok = saveManager.saveQuietly(makeSave())
        if ok {
            lastSavedText = "Saved " + GameState.saveTimeFormatter.string(from: Date())
        }
        if withToast {
            showToast(ok ? "Game saved" : "Could not write the save file")
        }
    }

    private func startAutoSave() {
        autoSaveTimer?.invalidate()
        autoSaveTimer = Timer.scheduledTimer(withTimeInterval: SaveManager.autoSaveInterval, repeats: true) { [weak self] _ in
            self?.autoSave()
        }
    }

    /// Called by the 30 second timer.
    func autoSave() {
        guard screen == .garage, loadError == nil else { return }
        if saveManager.saveQuietly(makeSave()) {
            lastSavedText = "Auto-saved " + GameState.saveTimeFormatter.string(from: Date())
        }
    }

    func resetSave() {
        saveManager.deleteSave()
        let fresh = SaveManager.makeDefaultSave(data: data)
        for carID in CarID.allCases {
            assembly.setAssembly(CarAssembly(carID: carID), for: carID)
        }
        for (carID, car) in fresh.assets {
            assembly.setAssembly(car, for: carID)
        }
        inventory.shelves = fresh.shelves
        inventory.hand = fresh.hand
        inventory.trunk = fresh.trunk
        inventory.fluidStock = fresh.fluidStock
        cash = fresh.cash
        selectedCar = fresh.selectedCar
        selectedTool = fresh.selectedTool
        selectedPart = nil
        showToast("New game started")
        revision += 1
        saveNow(withToast: false)
    }

    // MARK: - Car and tool selection

    func selectCar(_ car: CarID) {
        guard data.cars[car] != nil else { return }
        selectedCar = car
        selectedPart = nil
        selectedTool = .hand
        revision += 1
    }

    func selectTool(_ tool: GarageTool) {
        selectedTool = tool
        haptics.thud()
    }

    func selectPart(_ part: PartID?) {
        selectedPart = part
        revision += 1
    }

    /// Handles a tap in the 3D garage. Tapping a bolt with a wrench in hand turns it one click.
    func handleGaragePick(part: PartID?, boltIndex: Int?) {
        if let part = part, let bolt = boltIndex {
            selectedPart = part
            if selectedTool.wrenchSize != nil {
                _ = tightenBolt(part: part, boltIndex: bolt, tighten: true, steps: 1)
            } else {
                showToast("Hold a wrench to turn bolt \(bolt + 1) on \(catalog.definition(for: part).name).")
                revision += 1
            }
            return
        }
        selectedPart = part
        revision += 1
    }

    // MARK: - Assembly actions

    func installHeld() {
        guard selectedAssembly.carID == selectedCar else { return }
        guard let held = inventory.heldPart else {
            showToast("Pick up a part first: take it from the shelves or the trunk in the Bag tab.")
            return
        }
        let name = catalog.definition(for: held.partID).name
        do {
            let installed = try assembly.install(held, into: selectedCar)
            inventory.removeFromHand(uid: held.uid)
            selectedPart = installed.partID
            showToast("Installed \(name). Tighten every bolt with the correct wrench.")
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    func removeSelectedPart() {
        guard let part = selectedPart else { return }
        guard inventory.hand.isEmpty else {
            showToast("Your hands are full. Put the held part down first.")
            return
        }
        let name = catalog.definition(for: part).name
        do {
            let removed = try assembly.remove(part, from: selectedCar)
            inventory.hand = [removed]
            showToast("Removed \(name). It is in your hand.")
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    /// Turns one bolt by `steps` ratchet clicks (1 click = 15 degrees = 1/24 tightness).
    @discardableResult
    func tightenBolt(part: PartID, boltIndex: Int, tighten: Bool, steps: Int = 1) -> BoltTurnResult? {
        guard let wrenchTool = selectedTool.wrenchSize?.wrenchTool else {
            showToast("Hold a wrench (10, 13, 14, 17 or 19 mm) to turn a bolt.")
            return nil
        }
        let name = catalog.definition(for: part).name
        do {
            let result = try assembly.turnBolt(carID: selectedCar, partID: part, boltIndex: boltIndex, tool: wrenchTool, tighten: tighten, steps: steps)
            if result.changed {
                if result.reachedFullTorque {
                    haptics.fullTorque()
                    showToast("\(name): bolt \(boltIndex + 1) at full torque")
                } else if steps > 1 {
                    haptics.click(intensity: 0.8)
                } else {
                    haptics.click()
                }
            } else if tighten {
                showToast("\(name): bolt \(boltIndex + 1) is already at full torque")
            } else {
                showToast("\(name): bolt \(boltIndex + 1) is already loose")
            }
            revision += 1
            return result
        } catch {
            showToast(error.localizedDescription)
            return nil
        }
    }

    /// Turns the first bolt that still needs the wrench in hand.
    func tightenNextBolt(part: PartID) {
        guard let wrenchSize = selectedTool.wrenchSize else {
            showToast("Select a wrench first.")
            return
        }
        guard let installed = assembly.installedPart(part, in: selectedCar) else { return }
        let definition = catalog.definition(for: part)
        let candidate = definition.bolts.indices.first { index in
            definition.bolts[index].tool == wrenchSize && index < installed.tightness.count && installed.tightness[index] < 0.999
        }
        guard let index = candidate else {
            showToast("No \(wrenchSize.displayName) bolt on \(definition.name) still needs tightening.")
            return
        }
        _ = tightenBolt(part: part, boltIndex: index, tighten: true, steps: 1)
    }

    /// Uses the held fluid or charger tool on the selected car.
    func useSelectedSpecialTool() {
        guard let carProfile = profile else { return }
        switch selectedTool {
        case .oil, .coolant, .fuel:
            guard let fluid = selectedTool.fluid else { return }
            let available = inventory.stock(of: fluid)
            do {
                let poured = try assembly.fillFluid(carID: selectedCar, fluid: fluid, availableLiters: available, profile: carProfile)
                inventory.consumeFluidStock(fluid, upTo: poured)
                showToast("Poured \(String(format: "%.1f", poured)) L of \(fluid.displayName.lowercased())")
            } catch {
                showToast(error.localizedDescription)
            }
        case .charger:
            do {
                let charge = try assembly.chargeBattery(carID: selectedCar, amount: 0.25, hasCharger: true)
                haptics.thud()
                showToast("Battery charged to \(Int((charge * 100).rounded()))%")
            } catch {
                showToast(error.localizedDescription)
            }
        default:
            break
        }
        revision += 1
    }

    // MARK: - Inventory actions

    func takeToHand(uid: UUID) {
        do {
            _ = try inventory.takeToHand(uid: uid, beaterAtGarage: beaterAtGarage)
            haptics.thud()
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    func putHeldOnShelves() {
        do {
            _ = try inventory.putHeldOnShelves()
            haptics.thud()
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    func putHeldInTrunk() {
        do {
            _ = try inventory.putHeldInTrunk(beaterAtGarage: beaterAtGarage)
            haptics.thud()
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    func moveToShelves(uid: UUID) {
        do {
            _ = try inventory.move(uid: uid, to: .shelves, beaterAtGarage: beaterAtGarage)
            haptics.thud()
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    func moveToTrunk(uid: UUID) {
        do {
            _ = try inventory.move(uid: uid, to: .trunk, beaterAtGarage: beaterAtGarage)
            haptics.thud()
        } catch {
            showToast(error.localizedDescription)
        }
        revision += 1
    }

    // MARK: - Shop

    func buy(_ item: ShopItem) {
        let deliverToTrunk = beaterParkedAtShop
        var updatedCash = cash
        let outcome = ShopService.purchase(item: item, cash: &updatedCash, inventory: inventory, deliverToTrunk: deliverToTrunk)
        switch outcome {
        case .boughtPartToTrunk(let part):
            cash = updatedCash
            showToast("Bought \(catalog.definition(for: part.partID).name): loaded into the beater trunk")
            haptics.thud()
            revision += 1
        case .boughtPartToShelves(let part):
            cash = updatedCash
            showToast("Bought \(catalog.definition(for: part.partID).name): delivered to the garage shelves")
            haptics.thud()
            revision += 1
        case .boughtFluid(let fluid, let liters):
            cash = updatedCash
            showToast("Bought \(String(format: "%.0f", liters)) L of \(fluid.displayName.lowercased()) stock")
            haptics.thud()
            revision += 1
        case .trunkFull:
            showToast("The beater trunk is full (weight or slot limit)")
        case .shelvesFull:
            showToast("The garage shelves are full")
        case .insufficientCash:
            showToast("Not enough cash for \(item.name)")
        case .unknownItem:
            showToast("That item is not available")
        }
    }

    // MARK: - Driving

    func startDriving() {
        guard screen == .garage else { return }
        guard let carProfile = profile else {
            showToast("No car selected")
            return
        }
        let report = faultReport
        guard report.canDrive else {
            showToast(report.statusText)
            return
        }

        let carAssembly = selectedAssembly
        let build = VehicleBuild(profile: carProfile, assembly: carAssembly, catalog: catalog)

        // Continue from where the car was parked, or from the start line on a fresh car.
        let startPosition: Vec2
        let startHeading: Double
        // Never resume on a grade: a car saved on a hill restarts on the flat start line.
        let saved = carAssembly.lastPosition
        let onFlat = track.terrainHeight(x: saved.x, y: saved.y) < 0.01
        if onFlat && (saved.lengthSquared > 1.0 || carAssembly.lastHeading != 0.0) {
            startPosition = carAssembly.lastPosition
            startHeading = carAssembly.lastHeading
        } else {
            startPosition = track.startPosition
            startHeading = track.startHeading
        }

        let session = DrivingSession(
            carID: selectedCar,
            profile: carProfile,
            build: build,
            track: track,
            jobs: jobs,
            startPosition: startPosition,
            startHeading: startHeading
        )
        let controller = DrivingSceneController(
            session: session,
            profile: carProfile,
            assembly: carAssembly,
            catalog: catalog,
            track: track
        )
        controller.onTelemetry = { [weak self] telemetry, frame in
            guard let self = self else { return }
            self.driveTelemetry = telemetry
            self.driveJob = DriveJobInfo(
                title: frame.activeJob?.title ?? "Free drive",
                detail: frame.activeJob?.detail ?? "",
                progress: frame.jobProgress,
                target: frame.jobTarget,
                reward: frame.jobReward,
                lapProgress: frame.lapProgress,
                lapsCompleted: frame.lapsCompleted,
                isAtShop: frame.isAtShop,
                isAtGarage: frame.isAtGarage
            )
        }
        controller.onJobEvent = { [weak self] event in
            guard let self = self else { return }
            self.cash += event.reward
            self.haptics.thud()
            self.showToast(event.toast)
        }

        driveTelemetry = session.telemetry
        driveJob = nil
        driveController = controller
        screen = .driving
        selectedPart = nil
        controller.start()
    }

    /// Ends the run, writes fuel / oil / coolant / battery / position back into the garage
    /// state, saves the game and returns to the garage.
    func finishDriving(save: Bool = true) {
        guard let controller = driveController else {
            screen = .garage
            return
        }
        controller.stop()
        let session = controller.session
        session.persistConsumables(into: assembly)

        driveController = nil
        driveTelemetry = nil
        driveJob = nil
        screen = .garage
        selectedCar = session.carID
        revision += 1

        if save {
            saveNow(withToast: false)
        }

        let parked = assembly.assembly(for: session.carID)
        if parked.parkedAtShop {
            showToast("Parked at B&B Parts pickup zone. Progress saved.")
        } else if track.isInsideGarageZone(parked.lastPosition) {
            showToast("Parked at the garage. Progress saved.")
        } else {
            showToast("Drive ended. Progress saved.")
        }
    }
}
