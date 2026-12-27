import XCTest
import Foundation

#if canImport(MyFallCarCore)
@testable import MyFallCarCore
#else
@testable import MyFallCar
#endif

final class AssemblyTests: XCTestCase {
    private func loadData() throws -> GameData {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Data")
        return try GameData.load(fromDirectory: dataDir)
    }

    private func emptyManager(_ data: GameData) -> AssemblyManager {
        return AssemblyManager(catalog: data.catalog, assets: [
            .dailyBeater: CarAssembly(carID: .dailyBeater),
            .projectCar: CarAssembly(carID: .projectCar)
        ])
    }

    private func makeInventory(_ data: GameData) -> InventoryAndTrunk {
        return InventoryAndTrunk(
            catalog: data.catalog,
            shelves: InventoryContainer(capacityKg: 600, capacitySlots: 60),
            hand: [],
            trunk: InventoryContainer(capacityKg: 140, capacitySlots: 12),
            fluidStock: [.oil: 0, .coolant: 0, .fuel: 0]
        )
    }

    /// Installs every base part in dependency order and torques every bolt to 1.0.
    private func installEverything(on carID: CarID, manager: AssemblyManager, catalog: PartCatalog) throws {
        var installed: [PartID] = []
        var remaining: [PartID] = catalog.baseParts.map { $0.id }
        while !remaining.isEmpty {
            guard let index = remaining.firstIndex(where: { id in
                catalog.definition(for: id).dependencies.allSatisfy { installed.contains($0) }
            }) else {
                XCTFail("Dependency cycle in catalog")
                break
            }
            let partID = remaining.remove(at: index)
            let part = CarPart.snug(partID: partID, catalog: catalog)
            try manager.install(part, into: carID)
            installed.append(partID)
        }
        let assembly = manager.assembly(for: carID)
        for part in assembly.installed {
            let definition = catalog.definition(for: part.partID)
            for (boltIndex, bolt) in definition.bolts.enumerated() {
                var guardCount = 0
                while manager.boltTightness(carID: carID, partID: part.partID)[boltIndex] < 0.999 && guardCount < 4 {
                    try manager.turnBolt(carID: carID, partID: part.partID, boltIndex: boltIndex, tool: bolt.tool.wrenchTool, steps: 24)
                    guardCount += 1
                }
            }
        }
    }

    // MARK: Dependencies

    func testDependenciesAreStrict() throws {
        let data = try loadData()
        let catalog = data.catalog
        let manager = emptyManager(data)

        // Cannot install pistons without crankshaft (or block).
        XCTAssertThrowsError(try manager.install(CarPart.new(partID: .pistons, catalog: catalog), into: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .missingDependencies(part: .pistons, missing: [.engineBlock, .crankshaft]))
        }
        try manager.install(CarPart.snug(partID: .engineBlock, catalog: catalog), into: .projectCar)
        XCTAssertThrowsError(try manager.install(CarPart.new(partID: .pistons, catalog: catalog), into: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .missingDependencies(part: .pistons, missing: [.crankshaft]))
        }
        try manager.install(CarPart.snug(partID: .crankshaft, catalog: catalog), into: .projectCar)
        try manager.install(CarPart.snug(partID: .pistons, catalog: catalog), into: .projectCar)
        try manager.install(CarPart.snug(partID: .cylinderHead, catalog: catalog), into: .projectCar)
        try manager.install(CarPart.snug(partID: .timingBelt, catalog: catalog), into: .projectCar)

        // Cannot remove engine_block while cylinder_head (or crankshaft, timing belt...) is installed.
        XCTAssertThrowsError(try manager.remove(.engineBlock, from: .projectCar)) { error in
            guard case .blockingDependents(let part, let dependents)? = error as? AssemblyError else {
                XCTFail("Expected blockingDependents, got \(error)")
                return
            }
            XCTAssertEqual(part, .engineBlock)
            XCTAssertTrue(dependents.contains(.cylinderHead))
            XCTAssertTrue(dependents.contains(.crankshaft))
            XCTAssertTrue(dependents.contains(.timingBelt))
        }
        // Cannot remove pistons while the head sits on top.
        XCTAssertThrowsError(try manager.remove(.pistons, from: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .blockingDependents(part: .pistons, dependents: [.cylinderHead]))
        }
        // The head is still held down by the timing belt.
        XCTAssertThrowsError(try manager.remove(.cylinderHead, from: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .blockingDependents(part: .cylinderHead, dependents: [.timingBelt]))
        }
        // Remove in reverse order, then the block comes out.
        try manager.remove(.timingBelt, from: .projectCar)
        try manager.remove(.cylinderHead, from: .projectCar)
        XCTAssertThrowsError(try manager.remove(.crankshaft, from: .projectCar)) { error in
            guard case .blockingDependents(_, let dependents)? = error as? AssemblyError else {
                XCTFail("Expected blockingDependents")
                return
            }
            XCTAssertTrue(dependents.contains(.pistons))
        }
        let removedPistons = try manager.remove(.pistons, from: .projectCar)
        XCTAssertEqual(removedPistons.partID, .pistons)
        try manager.remove(.crankshaft, from: .projectCar)
        let removedBlock = try manager.remove(.engineBlock, from: .projectCar)
        XCTAssertEqual(removedBlock.partID, .engineBlock)
        XCTAssertFalse(manager.assembly(for: .projectCar).installed.contains { $0.partID == .engineBlock })
    }

    func testUpgradeFillsSameSlotAndSatisfiesDependents() throws {
        let data = try loadData()
        let catalog = data.catalog
        let manager = emptyManager(data)

        try manager.install(CarPart.snug(partID: .radiator, catalog: catalog), into: .projectCar)
        XCTAssertThrowsError(try manager.install(CarPart.new(partID: .performanceRadiator, catalog: catalog), into: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .slotOccupied(part: .performanceRadiator, existing: .radiator))
        }
        try manager.remove(.radiator, from: .projectCar)
        try manager.install(CarPart.snug(partID: .performanceRadiator, catalog: catalog), into: .projectCar)
        // The cooling fan needs a radiator; the performance radiator fills that slot.
        try manager.install(CarPart.snug(partID: .coolingFan, catalog: catalog), into: .projectCar)
        XCTAssertTrue(manager.assembly(for: .projectCar).isInstalled(.radiator, catalog: catalog))
        XCTAssertEqual(manager.assembly(for: .projectCar).partSatisfying(.radiator, catalog: catalog)?.partID, .performanceRadiator)
        // Removing the upgraded radiator is blocked by the fan.
        XCTAssertThrowsError(try manager.remove(.performanceRadiator, from: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .blockingDependents(part: .performanceRadiator, dependents: [.coolingFan]))
        }
        XCTAssertThrowsError(try manager.install(CarPart.snug(partID: .performanceRadiator, catalog: catalog), into: .projectCar)) { error in
            XCTAssertEqual(error as? AssemblyError, .alreadyInstalled(.performanceRadiator))
        }
    }

    // MARK: Bolts

    func testBoltRatchetRequiresToolAndReachesFullTorque() throws {
        let data = try loadData()
        let catalog = data.catalog
        let manager = emptyManager(data)
        try manager.install(CarPart.new(partID: .battery, catalog: catalog), into: .projectCar)

        // Battery bolts are 10mm. A 13mm wrench is rejected.
        XCTAssertThrowsError(try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 0, tool: .wrench13)) { error in
            XCTAssertEqual(error as? AssemblyError, .wrongTool(required: .mm10, held: .wrench13))
        }
        XCTAssertThrowsError(try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 0, tool: .hand)) { error in
            XCTAssertEqual(error as? AssemblyError, .wrongTool(required: .mm10, held: .hand))
        }
        XCTAssertThrowsError(try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 7, tool: .wrench10)) { error in
            XCTAssertEqual(error as? AssemblyError, .invalidBoltIndex(part: .battery, index: 7))
        }
        XCTAssertThrowsError(try manager.turnBolt(carID: .projectCar, partID: .gearbox, boltIndex: 0, tool: .wrench17)) { error in
            XCTAssertEqual(error as? AssemblyError, .notInstalled(.gearbox))
        }

        // 24 clicks of 15 degrees reach 1.0; the double-thump fires only on the last click.
        var fullTorqueHits = 0
        for click in 1...24 {
            let result = try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 0, tool: .wrench10)
            XCTAssertEqual(result.angleDegrees, 15, accuracy: 0.001)
            XCTAssertEqual(result.tightness, Double(click) / 24.0, accuracy: 0.0001)
            if result.reachedFullTorque { fullTorqueHits += 1 }
            if click < 24 { XCTAssertFalse(result.reachedFullTorque) }
        }
        XCTAssertEqual(fullTorqueHits, 1)
        let overTorque = try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 0, tool: .wrench10)
        XCTAssertEqual(overTorque.tightness, 1.0, accuracy: 0.0001)
        XCTAssertFalse(overTorque.changed)
        XCTAssertFalse(overTorque.reachedFullTorque)

        // Loosening turns the other way.
        let loose = try manager.turnBolt(carID: .projectCar, partID: .battery, boltIndex: 0, tool: .wrench10, tighten: false)
        XCTAssertEqual(loose.angleDegrees, -15, accuracy: 0.001)
        XCTAssertLessThan(loose.tightness, 1.0)
        XCTAssertTrue(manager.installedPart(.battery, in: .projectCar)?.isFullyTorqued == false)

        // The other battery bolt is still at zero.
        XCTAssertEqual(manager.boltTightness(carID: .projectCar, partID: .battery)[1], 0.0, accuracy: 0.0001)
    }

    // MARK: Validator

    func testValidatorOnCompleteDailyBeaterHasNoFaults() throws {
        let data = try loadData()
        let file = try XCTUnwrap(data.cars[.dailyBeater])
        let assembly = CarAssembly(carID: .dailyBeater, installed: file.initial.installedParts, fluids: file.initial.fluids)
        let report = EngineStartValidator.validate(carID: .dailyBeater, assembly: assembly, profile: file.profile, catalog: data.catalog)
        XCTAssertTrue(report.freeOfFaults, "Unexpected faults: \(report.summary)")
        XCTAssertTrue(report.canStart)
        XCTAssertTrue(report.canDrive)
        XCTAssertEqual(report.statusText, "Ready")
    }

    func testValidatorOnStrippedProjectCarBlocksStart() throws {
        let data = try loadData()
        let file = try XCTUnwrap(data.cars[.projectCar])
        let assembly = CarAssembly(carID: .projectCar, installed: file.initial.installedParts, fluids: file.initial.fluids)
        let report = EngineStartValidator.validate(carID: .projectCar, assembly: assembly, profile: file.profile, catalog: data.catalog)
        XCTAssertFalse(report.canStart)
        XCTAssertFalse(report.canDrive)
        let blockingText = report.blockingFaults.map { $0.message }.joined(separator: " | ")
        XCTAssertTrue(blockingText.contains("Battery missing"))
        XCTAssertTrue(blockingText.contains("Starter motor missing"))
        XCTAssertTrue(blockingText.contains("Spark plugs missing"))
        XCTAssertTrue(blockingText.contains("Crankshaft missing"))
        XCTAssertTrue(blockingText.contains("Pistons & Rods missing"))
        XCTAssertTrue(blockingText.contains("Cylinder Head missing"))
        XCTAssertTrue(blockingText.contains("Timing Belt missing"))
        XCTAssertTrue(blockingText.contains("No fuel"))
        XCTAssertTrue(report.drivingBlockers.count > 0, "Wheels, coilovers and driveline are missing")
        // Every severity value used by the validator is one of the four documented ones.
        let allowed: Set<FaultSeverity> = [.blocksStart, .degradesPerformance, .leaksFluid, .rattles]
        XCTAssertTrue(Set(report.faults.map { $0.severity }).isSubset(of: allowed))
    }

    func testValidatorFaultSeverities() throws {
        let data = try loadData()
        let file = try XCTUnwrap(data.cars[.dailyBeater])
        let catalog = data.catalog

        func report(configure: (inout CarAssembly) -> Void) -> FaultReport {
            var assembly = CarAssembly(carID: .dailyBeater, installed: file.initial.installedParts, fluids: file.initial.fluids)
            configure(&assembly)
            return EngineStartValidator.validate(carID: .dailyBeater, assembly: assembly, profile: file.profile, catalog: catalog)
        }
        func setTightness(_ assembly: inout CarAssembly, _ part: PartID, _ value: Double) {
            if let index = assembly.installed.firstIndex(where: { $0.partID == part }) {
                assembly.installed[index].tightness = assembly.installed[index].tightness.map { _ in value }
            }
        }

        // Low battery: blocks start.
        let lowBattery = report { $0.fluids.batteryCharge = 0.10 }
        XCTAssertFalse(lowBattery.canStart)
        XCTAssertTrue(lowBattery.faults.contains { $0.severity == .blocksStart && $0.partID == .battery })

        // Unbolted starter: blocks start.
        let looseStarter = report { setTightness(&$0, .starterMotor, 0.7) }
        XCTAssertFalse(looseStarter.canStart)
        XCTAssertTrue(looseStarter.faults.contains { $0.severity == .blocksStart && $0.partID == .starterMotor })

        // Loose spark plugs: degrades performance (misfire).
        let loosePlugs = report { setTightness(&$0, .sparkPlugsSet, 0.6) }
        XCTAssertTrue(loosePlugs.canStart)
        XCTAssertTrue(loosePlugs.faults.contains { $0.severity == .degradesPerformance && $0.partID == .sparkPlugsSet })

        // Loose oil pan and radiator bolts: leaks fluid.
        let leaks = report {
            setTightness(&$0, .oilPan, 0.7)
            setTightness(&$0, .radiator, 0.6)
        }
        XCTAssertTrue(leaks.canStart)
        XCTAssertTrue(leaks.faults.contains { $0.severity == .leaksFluid && $0.partID == .oilPan })
        XCTAssertTrue(leaks.faults.contains { $0.severity == .leaksFluid && $0.partID == .radiator })

        // Loose inner bolts: rattles.
        let rattles = report { setTightness(&$0, .gearbox, 0.3) }
        XCTAssertTrue(rattles.canStart)
        XCTAssertTrue(rattles.faults.contains { $0.severity == .rattles && $0.partID == .gearbox })

        // Low fluids and missing cooling/charging parts degrade performance without blocking.
        let degraded = report {
            $0.fluids.oilLiters = 0.5
            $0.fluids.coolantLiters = 0.8
            $0.fluids.fuelLiters = 2.0
        }
        XCTAssertTrue(degraded.canStart)
        XCTAssertGreaterThanOrEqual(degraded.faults(with: .degradesPerformance).count, 3)

        // No oil at all blocks start.
        let noOil = report { $0.fluids.oilLiters = 0.05 }
        XCTAssertFalse(noOil.canStart)

        // Removing a coilover or wheel blocks driving but not starting.
        let noWheel = report { $0.installed.removeAll { $0.partID == .wheelRR } }
        XCTAssertTrue(noWheel.canStart)
        XCTAssertFalse(noWheel.canDrive)
        XCTAssertTrue(noWheel.drivingBlockers.contains { $0.partID == .wheelRR })

        // Missing serpentine belt degrades charging.
        let noBelt = report { $0.installed.removeAll { $0.partID == .serpentineBelt } }
        XCTAssertTrue(noBelt.canStart)
        XCTAssertTrue(noBelt.faults.contains { $0.partID == .serpentineBelt && $0.severity == .degradesPerformance })
    }

    // MARK: Fluids and battery

    func testFluidFillRulesAndStock() throws {
        let data = try loadData()
        let catalog = data.catalog
        let manager = emptyManager(data)
        let projectProfile = try XCTUnwrap(data.cars[.projectCar]).profile

        // Nothing installed: oil and coolant are blocked, fuel is allowed.
        XCTAssertThrowsError(try manager.fillFluid(carID: .projectCar, fluid: .oil, availableLiters: 5, profile: projectProfile)) { error in
            XCTAssertEqual(error as? AssemblyError, .fluidBlocked(.oil, reason: "install the oil pan first"))
        }
        XCTAssertThrowsError(try manager.fillFluid(carID: .projectCar, fluid: .coolant, availableLiters: 6, profile: projectProfile)) { error in
            XCTAssertEqual(error as? AssemblyError, .fluidBlocked(.coolant, reason: "install the radiator first"))
        }
        let pouredFuel = try manager.fillFluid(carID: .projectCar, fluid: .fuel, availableLiters: 12, profile: projectProfile)
        XCTAssertEqual(pouredFuel, 12, accuracy: 0.001)
        XCTAssertEqual(manager.assembly(for: .projectCar).fluids.fuelLiters, 12, accuracy: 0.001)

        try manager.install(CarPart.snug(partID: .engineBlock, catalog: catalog), into: .projectCar)
        try manager.install(CarPart.snug(partID: .oilPan, catalog: catalog), into: .projectCar)
        try manager.install(CarPart.snug(partID: .radiator, catalog: catalog), into: .projectCar)

        // Fill caps at tank capacity and only takes what is available.
        let firstPour = try manager.fillFluid(carID: .projectCar, fluid: .oil, availableLiters: 3.0, profile: projectProfile)
        XCTAssertEqual(firstPour, 3.0, accuracy: 0.001)
        let secondPour = try manager.fillFluid(carID: .projectCar, fluid: .oil, availableLiters: 10.0, profile: projectProfile)
        XCTAssertEqual(secondPour, projectProfile.oilCapacityL - 3.0, accuracy: 0.001)
        XCTAssertEqual(manager.assembly(for: .projectCar).fluids.oilLiters, projectProfile.oilCapacityL, accuracy: 0.001)
        XCTAssertThrowsError(try manager.fillFluid(carID: .projectCar, fluid: .oil, availableLiters: 1.0, profile: projectProfile)) { error in
            XCTAssertEqual(error as? AssemblyError, .tankFull(.oil))
        }
        XCTAssertThrowsError(try manager.fillFluid(carID: .projectCar, fluid: .fuel, availableLiters: 0.0, profile: projectProfile)) { error in
            XCTAssertEqual(error as? AssemblyError, .noFluidStock(.fuel))
        }

        var partial = manager.assembly(for: .projectCar)
        partial.fluids.batteryCharge = 0.35
        manager.setAssembly(partial, for: .projectCar)

        // Battery charge needs the charger and an installed battery.
        XCTAssertThrowsError(try manager.chargeBattery(carID: .projectCar, hasCharger: false)) { error in
            XCTAssertEqual(error as? AssemblyError, .chargerUnavailable)
        }
        XCTAssertThrowsError(try manager.chargeBattery(carID: .projectCar, hasCharger: true)) { error in
            XCTAssertEqual(error as? AssemblyError, .batteryMissing)
        }
        try manager.install(CarPart.snug(partID: .battery, catalog: catalog), into: .projectCar)
        let charge1 = try manager.chargeBattery(carID: .projectCar, amount: 0.4, hasCharger: true)
        XCTAssertEqual(charge1, 0.75, accuracy: 0.001)
        let charge2 = try manager.chargeBattery(carID: .projectCar, amount: 0.4, hasCharger: true)
        XCTAssertEqual(charge2, 1.0, accuracy: 0.001)
        XCTAssertThrowsError(try manager.chargeBattery(carID: .projectCar, hasCharger: true)) { error in
            XCTAssertEqual(error as? AssemblyError, .batteryFull)
        }
    }

    // MARK: Full build

    func testAssembledProjectCarStartsDrivesAndBuildsRig() throws {
        let data = try loadData()
        let file = try XCTUnwrap(data.cars[.projectCar])
        let catalog = data.catalog
        let manager = AssemblyManager(catalog: catalog, assets: [.projectCar: CarAssembly(carID: .projectCar, fluids: file.initial.fluids)])

        try installEverything(on: .projectCar, manager: manager, catalog: catalog)
        XCTAssertEqual(manager.assembly(for: .projectCar).installed.count, catalog.baseParts.count)

        // Before fluids, the validator blocks with low oil / coolant.
        var report = EngineStartValidator.validate(carID: .projectCar, assembly: manager.assembly(for: .projectCar), profile: file.profile, catalog: catalog)
        XCTAssertFalse(report.canStart)

        let oil = try manager.fillFluid(carID: .projectCar, fluid: .oil, availableLiters: 20, profile: file.profile)
        let coolant = try manager.fillFluid(carID: .projectCar, fluid: .coolant, availableLiters: 20, profile: file.profile)
        let fuel = try manager.fillFluid(carID: .projectCar, fluid: .fuel, availableLiters: 20, profile: file.profile)
        XCTAssertEqual(oil, file.profile.oilCapacityL, accuracy: 0.001)
        XCTAssertEqual(coolant, file.profile.coolantCapacityL, accuracy: 0.001)
        XCTAssertEqual(fuel, 20, accuracy: 0.001)

        report = EngineStartValidator.validate(carID: .projectCar, assembly: manager.assembly(for: .projectCar), profile: file.profile, catalog: catalog)
        XCTAssertTrue(report.freeOfFaults, "Unexpected faults after full build: \(report.summary)")
        XCTAssertTrue(report.canStart)
        XCTAssertTrue(report.canDrive)

        let build = VehicleBuild(profile: file.profile, assembly: manager.assembly(for: .projectCar), catalog: catalog)
        XCTAssertTrue(build.condition.coreAssembled)
        XCTAssertTrue(build.condition.boostUsable)
        XCTAssertEqual(build.condition.effectiveMaxBoostBar, file.profile.maxBoostBar, accuracy: 0.0001)
        XCTAssertTrue(build.condition.hasTurbo)
        XCTAssertEqual(build.config.transmissionConfig.frontShare, 0, accuracy: 0.0001, "Project car is RWD")
        XCTAssertEqual(build.config.transmissionConfig.rearShare, 1, accuracy: 0.0001)

        // Start the Project Car and launch it.
        let rig = VehicleRig(config: build.config, condition: build.condition, startPosition: Vec2(0, 0), startHeading: 0)
        var caught = false
        for _ in 0..<400 {
            rig.stepFixed(inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true, starterEngaged: true))
            if rig.engine.running { caught = true; break }
        }
        XCTAssertTrue(caught)
        for _ in 0..<48 { rig.stepFixed(inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true)) }
        rig.shiftUp()
        for _ in 0..<36 { rig.stepFixed(inputs: VehicleInputs(throttle: 0, clutch: 1, ignitionOn: true)) }
        XCTAssertEqual(rig.transmission.gear, 1)
        let totalSteps = Int(4.0 / PhysicsConstants.fixedTimeStep)
        let releaseSteps = Int(1.8 / PhysicsConstants.fixedTimeStep)
        var maxBoost = 0.0
        for step in 0..<totalSteps {
            let clutch = step < releaseSteps ? 1.0 - Double(step) / Double(releaseSteps) : 0.0
            rig.stepFixed(inputs: VehicleInputs(throttle: 0.8, clutch: clutch, ignitionOn: true))
            maxBoost = max(maxBoost, rig.telemetry.boostBar)
        }
        XCTAssertTrue(rig.engine.running)
        XCTAssertGreaterThan(rig.telemetry.speedMps, 4.0)
        XCTAssertGreaterThan(maxBoost, 0.05, "Turbo should build boost under load")

        // Upgraded radiator + battery + stage 2 turbo reflected in the build.
        let upgrades: [PartID] = [.performanceRadiator, .highTorqueBattery, .stage2Turbo]
        func torque(_ partID: PartID) throws {
            let definition = catalog.definition(for: partID)
            for (index, bolt) in definition.bolts.enumerated() {
                try manager.turnBolt(carID: .projectCar, partID: partID, boltIndex: index, tool: bolt.tool.wrenchTool, steps: 24)
            }
        }
        for upgrade in upgrades {
            let slot = catalog.canonicalID(upgrade)
            if upgrade == .performanceRadiator {
                _ = try manager.remove(.coolingFan, from: .projectCar)
            }
            let existing = manager.assembly(for: .projectCar).installed.first { $0.partID == slot }
            if let existing { _ = try manager.remove(existing.partID, from: .projectCar) }
            try manager.install(CarPart.snug(partID: upgrade, catalog: catalog), into: .projectCar)
            try torque(upgrade)
            if upgrade == .performanceRadiator {
                try manager.install(CarPart.snug(partID: .coolingFan, catalog: catalog), into: .projectCar)
                try torque(.coolingFan)
            }
        }
        let upgraded = VehicleBuild(profile: file.profile, assembly: manager.assembly(for: .projectCar), catalog: catalog)
        XCTAssertEqual(upgraded.condition.effectiveMaxBoostBar, file.profile.maxBoostBar * 1.30, accuracy: 0.0001)
        XCTAssertEqual(upgraded.condition.radiatorCoolingFactor, 1.30, accuracy: 0.0001)
        XCTAssertEqual(upgraded.condition.batteryCapacityAh, file.profile.batteryCapacityAh * 1.35, accuracy: 0.0001)
    }

    // MARK: Inventory and trunk

    func testTrunkCapacityAndHaulingRules() throws {
        let data = try loadData()
        let catalog = data.catalog
        let inventory = makeInventory(data)

        // Trunk fits 140 kg / 12 slots.
        let gearbox = CarPart.snug(partID: .gearbox, catalog: catalog)
        let driveshaft = CarPart.snug(partID: .driveshaft, catalog: catalog)
        let differential = CarPart.snug(partID: .differential, catalog: catalog)
        let alternator = CarPart.snug(partID: .alternator, catalog: catalog)
        let battery = CarPart.snug(partID: .battery, catalog: catalog)
        let block = CarPart.snug(partID: .engineBlock, catalog: catalog)
        let wheelA = CarPart.snug(partID: .wheelFL, catalog: catalog)
        let wheelB = CarPart.snug(partID: .wheelFR, catalog: catalog)

        for part in [gearbox, driveshaft, differential, alternator, battery, block] {
            try inventory.addToTrunk(part)
        }
        XCTAssertEqual(inventory.trunkWeightKg(), 120.5, accuracy: 0.01)
        XCTAssertEqual(inventory.trunk.slotCount, 6)
        try inventory.addToTrunk(wheelA) // 138.5 kg
        XCTAssertEqual(inventory.trunkWeightKg(), 138.5, accuracy: 0.01)
        XCTAssertThrowsError(try inventory.addToTrunk(wheelB)) { error in
            XCTAssertEqual(error as? InventoryError, .trunkFull)
        }
        XCTAssertEqual(inventory.trunk.slotCount, 7)

        // Trunk access needs the Daily Beater at the garage.
        XCTAssertThrowsError(try inventory.move(uid: gearbox.uid, to: .hand, beaterAtGarage: false)) { error in
            XCTAssertEqual(error as? InventoryError, .beaterNotAtGarage)
        }
        let held = try inventory.unloadFromTrunk(uid: gearbox.uid, to: .hand, beaterAtGarage: true)
        XCTAssertEqual(held.partID, .gearbox)
        XCTAssertEqual(inventory.heldPart?.uid, gearbox.uid)
        XCTAssertEqual(inventory.location(of: gearbox.uid), .hand)

        // Hand holds one part: taking another from the trunk or shelves fails.
        XCTAssertThrowsError(try inventory.unloadFromTrunk(uid: block.uid, to: .hand, beaterAtGarage: true)) { error in
            XCTAssertEqual(error as? InventoryError, .handFull)
        }
        XCTAssertEqual(inventory.location(of: block.uid), .trunk, "Failed move must not remove the part")

        // Put the held part on the shelves, then take it back and into the trunk.
        try inventory.putHeldOnShelves()
        XCTAssertEqual(inventory.location(of: gearbox.uid), .shelves)
        try inventory.takeToHand(uid: gearbox.uid, beaterAtGarage: true)
        XCTAssertThrowsError(try inventory.putHeldInTrunk(beaterAtGarage: false)) { error in
            XCTAssertEqual(error as? InventoryError, .beaterNotAtGarage)
        }
        try inventory.putHeldInTrunk(beaterAtGarage: true)
        XCTAssertEqual(inventory.location(of: gearbox.uid), .trunk)

        // Unloading the trunk onto the shelves works and respects shelf capacity.
        let unloaded = try inventory.unloadFromTrunk(uid: alternator.uid, to: .shelves, beaterAtGarage: true)
        XCTAssertEqual(unloaded.partID, .alternator)
        XCTAssertEqual(inventory.location(of: alternator.uid), .shelves)
        XCTAssertThrowsError(try inventory.unloadFromTrunk(uid: alternator.uid, to: .shelves, beaterAtGarage: true)) { error in
            XCTAssertEqual(error as? InventoryError, .partNotFound)
        }
    }

    func testUnloadTrunkPartAndInstallOnProjectCar() throws {
        let data = try loadData()
        let catalog = data.catalog
        let manager = emptyManager(data)
        let inventory = makeInventory(data)

        let block = CarPart.snug(partID: .engineBlock, catalog: catalog)
        try inventory.addToTrunk(block)

        // Unload at the garage into the hand, then mount straight onto the Project Car.
        let held = try inventory.unloadFromTrunk(uid: block.uid, to: .hand, beaterAtGarage: true)
        let installed = try manager.install(held, into: .projectCar)
        inventory.removeFromHand(uid: held.uid)
        XCTAssertEqual(installed.partID, .engineBlock)
        XCTAssertTrue(inventory.hand.isEmpty)
        XCTAssertTrue(inventory.trunk.items.isEmpty)
        XCTAssertTrue(manager.assembly(for: .projectCar).isInstalled(.engineBlock, catalog: catalog))
        // Snug bolts come across with the part (0.5 each).
        XCTAssertEqual(manager.boltTightness(carID: .projectCar, partID: .engineBlock).first ?? -1, 0.5, accuracy: 0.001)
    }

    // MARK: Shop

    func testShopPurchasesAndDeliveryDestinations() throws {
        let data = try loadData()
        let catalog = data.catalog
        let items = ShopService.catalogItems(catalog: catalog)
        XCTAssertEqual(items.filter { $0.id.hasPrefix("part:") }.count, 33)
        XCTAssertEqual(items.filter { $0.id.hasPrefix("fluid:") }.count, 3)

        let inventory = makeInventory(data)
        var cash = 100

        // Insufficient cash: nothing happens.
        let turboItem = try XCTUnwrap(items.first { $0.id == "part:turbocharger" })
        let poor = ShopService.purchase(item: turboItem, cash: &cash, inventory: inventory, deliverToTrunk: true)
        XCTAssertEqual(poor, .insufficientCash)
        XCTAssertEqual(cash, 100)
        XCTAssertTrue(inventory.trunk.items.isEmpty)

        // Buy oil: added to garage stock.
        let oilItem = try XCTUnwrap(items.first { $0.id == "fluid:oil" })
        let oilResult = ShopService.purchase(item: oilItem, cash: &cash, inventory: inventory, deliverToTrunk: false)
        XCTAssertEqual(oilResult, .boughtFluid(.oil, liters: 1.0))
        XCTAssertEqual(cash, 88)
        XCTAssertEqual(inventory.stock(of: .oil), 1.0, accuracy: 0.001)

        // Fuel jerrycan adds 5 L.
        let fuelItem = try XCTUnwrap(items.first { $0.id == "fluid:fuel" })
        _ = ShopService.purchase(item: fuelItem, cash: &cash, inventory: inventory, deliverToTrunk: false)
        XCTAssertEqual(inventory.stock(of: .fuel), 5.0, accuracy: 0.001)
        XCTAssertEqual(cash, 70)

        // Part bought while parked at the shop goes straight into the Daily Beater trunk, new bolts loose.
        let blockItem = try XCTUnwrap(items.first { $0.id == "part:engine_block" })
        cash = 1000
        let toTrunk = ShopService.purchase(item: blockItem, cash: &cash, inventory: inventory, deliverToTrunk: true)
        guard case .boughtPartToTrunk(let boughtBlock) = toTrunk else {
            XCTFail("Expected trunk delivery, got \(toTrunk)")
            return
        }
        XCTAssertEqual(boughtBlock.partID, .engineBlock)
        XCTAssertEqual(boughtBlock.tightness, [0, 0, 0, 0])
        XCTAssertEqual(inventory.trunk.items.count, 1)
        XCTAssertEqual(cash, 1000 - blockItem.price)

        // Part bought away from the shop is delivered to the shelves.
        let toShelves = ShopService.purchase(item: blockItem, cash: &cash, inventory: inventory, deliverToTrunk: false)
        guard case .boughtPartToShelves(let shelvedBlock) = toShelves else {
            XCTFail("Expected shelf delivery, got \(toShelves)")
            return
        }
        XCTAssertEqual(shelvedBlock.partID, .engineBlock)
        XCTAssertEqual(inventory.shelves.items.count, 1)

        // Full trunk rejects the purchase without taking cash.
        cash = 1000
        let cashBefore = cash
        let tinyTrunk = InventoryAndTrunk(catalog: catalog, shelves: InventoryContainer(capacityKg: 600, capacitySlots: 60), hand: [], trunk: InventoryContainer(capacityKg: 10, capacitySlots: 1), fluidStock: [:])
        let fullResult = ShopService.purchase(item: blockItem, cash: &cash, inventory: tinyTrunk, deliverToTrunk: true)
        XCTAssertEqual(fullResult, .trunkFull)
        XCTAssertEqual(cash, cashBefore)
        XCTAssertTrue(tinyTrunk.trunk.items.isEmpty)
    }

    // MARK: Jobs

    func testJobSystemPaysAndAdvances() throws {
        let data = try loadData()
        let jobs = JobSystem(jobs: data.jobs)
        let first = try XCTUnwrap(jobs.activeJob)
        XCTAssertEqual(first.kind, .reachShop)

        // Shop job does not complete away from the shop.
        XCTAssertNil(jobs.update(dt: 0.1, distanceDelta: 5, lapCompleted: false, isAtShop: false, carID: .dailyBeater))
        let shopEvent = jobs.update(dt: 0.1, distanceDelta: 0, lapCompleted: false, isAtShop: true, carID: .projectCar)
        XCTAssertNotNil(shopEvent)
        XCTAssertEqual(shopEvent?.completedJob.id, first.id)
        XCTAssertEqual(shopEvent?.reward, first.reward + first.bonusForProjectCar)
        XCTAssertEqual(jobs.state.jobsCompleted, 1)
        XCTAssertEqual(jobs.state.totalEarned, first.reward + first.bonusForProjectCar)
        XCTAssertEqual(jobs.activeJob?.kind, .completeLap)

        // Lap job completes on a lap.
        let lapEvent = jobs.update(dt: 0.1, distanceDelta: 10, lapCompleted: true, isAtShop: false, carID: .dailyBeater)
        XCTAssertEqual(lapEvent?.completedJob.kind, .completeLap)
        XCTAssertEqual(lapEvent?.reward, jobs.jobs[1].reward)

        // Distance job accumulates distance and completes at its target.
        let distanceJob = try XCTUnwrap(jobs.activeJob)
        XCTAssertEqual(distanceJob.kind, .distanceRun)
        var completed: JobEvent?
        var guardCount = 0
        while completed == nil && guardCount < 1000 {
            completed = jobs.update(dt: 0.1, distanceDelta: 10, lapCompleted: false, isAtShop: false, carID: .dailyBeater)
            guardCount += 1
        }
        XCTAssertEqual(Int(distanceJob.target / 10), guardCount)
        XCTAssertEqual(completed?.reward, distanceJob.reward)
    }

    // MARK: Save

    func testDefaultSaveAndRoundTripThroughDisk() throws {
        let data = try loadData()
        let catalog = data.catalog
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        var save = SaveManager.makeDefaultSave(data: data, now: fixedDate)
        XCTAssertEqual(save.cash, SaveManager.startingCash)
        XCTAssertEqual(save.selectedCar, .dailyBeater)
        XCTAssertEqual(save.assets[.dailyBeater]?.installed.count, 29)
        XCTAssertEqual(save.assets[.projectCar]?.installed.count, 0)
        XCTAssertTrue(save.assets[.projectCar]?.isInstalled(.radiator, catalog: catalog) == false)
        XCTAssertEqual(save.assets[.dailyBeater]?.fluids.fuelLiters ?? 0, 40.0, accuracy: 0.001)
        XCTAssertEqual(save.shelves.items.count, 25)
        XCTAssertEqual(save.trunk.items.count, 5)
        XCTAssertEqual(Set(save.shelves.items.map { $0.partID }).count, 25, "Initial shelf parts must have unique UIDs")
        XCTAssertEqual(Set(save.trunk.items.map { $0.partID }).count, 5, "Initial trunk parts must have unique UIDs")

        // Mutate everything that must persist.
        save.cash = 1234
        save.selectedCar = .projectCar
        save.selectedTool = .wrench17
        save.jobIndex = 2
        save.jobProgress = 42
        save.jobsCompleted = 3
        save.totalEarned = 555
        if var block = save.assets[.projectCar] {
            block.installed.append(InstalledPart(partID: .engineBlock, tightness: [1.0, 0.75, 0.5, 0.25]))
            block.fluids.oilLiters = 3.2
            block.fluids.coolantLiters = 4.1
            block.fluids.fuelLiters = 18.5
            block.fluids.batteryCharge = 0.62
            block.parkedAtShop = true
            block.lastPosition = Vec2(12.5, -44.25)
            block.lastHeading = 0.75
            save.assets[.projectCar] = block
        }
        if let first = save.shelves.items.first {
            save.hand = [first]
            save.shelves.items.removeFirst()
        }
        save.fluidStock[.oil] = 3.0

        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("myfallcar-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let manager = SaveManager(directory: tempDir)
        XCTAssertFalse(manager.saveExists)
        try manager.save(save)
        XCTAssertTrue(manager.saveExists)

        let loaded = try XCTUnwrap(manager.load())
        XCTAssertEqual(loaded, save)
        XCTAssertEqual(loaded.assets[.projectCar]?.installedPart(.engineBlock)?.tightness, [1.0, 0.75, 0.5, 0.25])
        XCTAssertEqual(loaded.assets[.projectCar]?.lastPosition, Vec2(12.5, -44.25))
        XCTAssertEqual(loaded.cash, 1234)
        XCTAssertEqual(loaded.selectedTool, .wrench17)
        XCTAssertEqual(loaded.jobIndex, 2)
        XCTAssertEqual(loaded.jobProgress, 42)
        XCTAssertEqual(loaded.fluidStock[.oil] ?? 0, 3.0, accuracy: 0.001)
        XCTAssertEqual(loaded.hand.count, 1)
        XCTAssertEqual(loaded.trunk.items.count, 5)

        // saveQuietly also works and reports success.
        XCTAssertTrue(manager.saveQuietly(loaded))
        manager.deleteSave()
        XCTAssertFalse(manager.saveExists)
        XCTAssertNil(manager.load())
    }

    func testVehicleBuildAndFluidSync() throws {
        let data = try loadData()
        let file = try XCTUnwrap(data.cars[.dailyBeater])
        let catalog = data.catalog
        let manager = AssemblyManager(catalog: catalog, assets: [.dailyBeater: CarAssembly(carID: .dailyBeater, installed: file.initial.installedParts, fluids: file.initial.fluids)])

        manager.syncFluids(carID: .dailyBeater, fuelLiters: 10, oilLiters: 2, coolantLiters: 3, batteryCharge: 0.4, profile: file.profile)
        let assembly = manager.assembly(for: .dailyBeater)
        XCTAssertEqual(assembly.fluids.fuelLiters, 10, accuracy: 0.001)
        XCTAssertEqual(assembly.fluids.oilLiters, 2, accuracy: 0.001)
        XCTAssertEqual(assembly.fluids.coolantLiters, 3, accuracy: 0.001)
        XCTAssertEqual(assembly.fluids.batteryCharge, 0.4, accuracy: 0.001)

        manager.syncFluids(carID: .dailyBeater, fuelLiters: 9999, oilLiters: 9999, coolantLiters: 9999, batteryCharge: 4.0, profile: file.profile)
        let capped = manager.assembly(for: .dailyBeater)
        XCTAssertEqual(capped.fluids.fuelLiters, file.profile.fuelCapacityL, accuracy: 0.001)
        XCTAssertEqual(capped.fluids.oilLiters, file.profile.oilCapacityL, accuracy: 0.001)
        XCTAssertEqual(capped.fluids.coolantLiters, file.profile.coolantCapacityL, accuracy: 0.001)
        XCTAssertEqual(capped.fluids.batteryCharge, 1.0, accuracy: 0.001)

        manager.updatePosition(carID: .dailyBeater, position: Vec2(50, 10), heading: 1.2, parkedAtShop: true)
        XCTAssertEqual(manager.assembly(for: .dailyBeater).lastPosition, Vec2(50, 10))
        XCTAssertTrue(manager.assembly(for: .dailyBeater).parkedAtShop)

        let build = VehicleBuild(profile: file.profile, assembly: manager.assembly(for: .dailyBeater), catalog: catalog)
        XCTAssertTrue(build.condition.hasEngineBlock)
        XCTAssertTrue(build.condition.starterUsable)
        XCTAssertTrue(build.condition.alternatorUsable)
        XCTAssertFalse(build.condition.hasTurbo)
        XCTAssertEqual(build.condition.effectiveMaxBoostBar, 0)
        XCTAssertEqual(build.config.transmissionConfig.gearRatios.count, 4)
        XCTAssertEqual(build.config.transmissionConfig.frontShare, 1.0, accuracy: 0.0001, "Daily beater is FWD")
        XCTAssertEqual(build.config.suspensionConfig.corners.count, 4)
        XCTAssertEqual(build.config.engineConfig.hardLimiterRPM, file.profile.hardLimiterRPM, accuracy: 0.001)
    }
}
