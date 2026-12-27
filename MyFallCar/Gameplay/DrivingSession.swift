import Foundation

public struct DrivingFrameResult: Equatable, Sendable {
    public var telemetry: Telemetry
    public var lapCompleted: Bool
    public var lapProgress: Double
    public var lapsCompleted: Int
    public var isAtShop: Bool
    public var isAtGarage: Bool
    public var jobEvent: JobEvent?
    public var activeJob: JobDefinition?
    public var jobProgress: Double
    public var jobTarget: Double
    public var jobReward: Int
    public var cashEarnedThisRun: Int
}

/// One driving run: owns the VehicleRig, lap tracker, job system and zone checks.
/// Pure Swift and testable headlessly. The SceneKit controller only reads `telemetry`.
public final class DrivingSession {
    public let carID: CarID
    public let profile: CarProfile
    public let track: TrackLayout
    public let rig: VehicleRig
    public let jobs: JobSystem

    public private(set) var lapTracker = LapTracker()
    public private(set) var telemetry: Telemetry
    public private(set) var isAtShop: Bool = false
    public private(set) var isAtGarage: Bool = false
    public private(set) var cashEarnedThisRun: Int = 0
    public private(set) var time: Double = 0.0
    public private(set) var lastLapTime: Double?
    public private(set) var currentLapTime: Double = 0.0

    private var lastPosition: Vec2

    public init(carID: CarID, profile: CarProfile, build: VehicleBuild, track: TrackLayout = .standard, jobs: JobSystem, startPosition: Vec2? = nil, startHeading: Double? = nil) {
        self.carID = carID
        self.profile = profile
        self.track = track
        self.jobs = jobs
        let start = startPosition ?? track.startPosition
        let heading = startHeading ?? track.startHeading
        self.rig = build.makeRig(
            startPosition: start,
            startHeading: heading,
            terrain: { x, y in track.terrainHeight(x: x, y: y) },
            surface: { x, y in track.surfaceMu(x: x, y: y) }
        )
        self.telemetry = rig.telemetry
        self.lastPosition = start
        self.lapTracker.reset(at: start, track: track)
        self.jobs.beginRun()
    }

    /// Shop parking: inside the yellow pickup box and almost stopped.
    private func checkAtShop(_ position: Vec2, speedMps: Double) -> Bool {
        return track.isInsideShopZone(position) && abs(speedMps) < 4.0
    }

    private func checkAtGarage(_ position: Vec2, speedMps: Double) -> Bool {
        return track.isInsideGarageZone(position) && abs(speedMps) < 4.0
    }

    public func update(dt: Double, inputs: VehicleInputs) -> DrivingFrameResult {
        let frameDt = clamp(dt, 0.0, 0.25)
        rig.update(dt: frameDt, inputs: inputs)
        telemetry = rig.telemetry
        time += frameDt
        currentLapTime += frameDt

        let position = telemetry.position
        let distanceDelta = position.distance(to: lastPosition)
        lastPosition = position

        let lapCompleted = lapTracker.update(position: position, track: track)
        if lapCompleted {
            lastLapTime = currentLapTime
            currentLapTime = 0.0
        }

        isAtShop = checkAtShop(position, speedMps: telemetry.speedMps)
        isAtGarage = checkAtGarage(position, speedMps: telemetry.speedMps)

        let jobEvent = jobs.update(dt: frameDt, distanceDelta: distanceDelta, lapCompleted: lapCompleted, isAtShop: isAtShop, carID: carID)
        if let event = jobEvent {
            cashEarnedThisRun += event.reward
        }

        let job = jobs.activeJob
        let target = job?.target ?? 1.0
        let progress = jobs.activeProgress
        let reward = job.map { jobs.reward(for: $0, carID: carID) } ?? 0

        return DrivingFrameResult(
            telemetry: telemetry,
            lapCompleted: lapCompleted,
            lapProgress: lapTracker.lapProgress,
            lapsCompleted: lapTracker.lapsCompleted,
            isAtShop: isAtShop,
            isAtGarage: isAtGarage,
            jobEvent: jobEvent,
            activeJob: job,
            jobProgress: progress,
            jobTarget: target,
            jobReward: reward,
            cashEarnedThisRun: cashEarnedThisRun
        )
    }

    /// Writes fuel, oil, coolant, battery charge and the final pose back to the garage state.
    public func persistConsumables(into manager: AssemblyManager) {
        manager.syncFluids(
            carID: carID,
            fuelLiters: telemetry.fuelLiters,
            oilLiters: telemetry.oilLiters,
            coolantLiters: telemetry.coolantLiters,
            batteryCharge: telemetry.batteryCharge,
            profile: profile
        )
        manager.updatePosition(carID: carID, position: telemetry.position, heading: telemetry.heading, parkedAtShop: isAtShop)
    }

    /// Refreshes the car assembly after driving so the next run starts from the new state.
    public func applyToAssembly(_ manager: AssemblyManager) {
        persistConsumables(into: manager)
    }

    public var currentJobToast: String? {
        guard let job = jobs.activeJob else { return nil }
        return "\(job.title): \(job.detail)"
    }
}
