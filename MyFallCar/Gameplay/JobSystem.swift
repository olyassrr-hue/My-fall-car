import Foundation

// MARK: - Jobs

public struct JobState: Codable, Equatable, Sendable {
    /// Index into the job list of the active job.
    public var jobIndex: Int
    public var progress: Double
    public var jobsCompleted: Int
    public var totalEarned: Int

    public init(jobIndex: Int = 0, progress: Double = 0, jobsCompleted: Int = 0, totalEarned: Int = 0) {
        self.jobIndex = jobIndex
        self.progress = progress
        self.jobsCompleted = jobsCompleted
        self.totalEarned = totalEarned
    }
}

public struct JobEvent: Equatable, Sendable {
    public var completedJob: JobDefinition
    public var reward: Int
    public var newJob: JobDefinition?
    public var toast: String
}

/// Driving jobs that pay cash. The active job advances when its goal is met.
public final class JobSystem {
    public let jobs: [JobDefinition]
    public private(set) var state: JobState
    public private(set) var distanceThisRun: Double = 0.0

    public init(jobs: [JobDefinition], state: JobState = JobState()) {
        self.jobs = jobs
        var start = state
        if jobs.isEmpty {
            start.jobIndex = 0
        } else {
            start.jobIndex = ((state.jobIndex % jobs.count) + jobs.count) % jobs.count
        }
        start.progress = 0.0
        self.state = start
    }

    public var activeJob: JobDefinition? {
        guard !jobs.isEmpty else { return nil }
        let index = ((state.jobIndex % jobs.count) + jobs.count) % jobs.count
        return jobs[index]
    }

    public var activeProgress: Double {
        guard let job = activeJob else { return 0.0 }
        switch job.kind {
        case .reachShop:
            return 0.0
        case .completeLap:
            return state.progress
        case .distanceRun:
            return min(distanceThisRun, job.target)
        }
    }

    public func reward(for job: JobDefinition, carID: CarID) -> Int {
        return job.reward + (carID == .projectCar ? job.bonusForProjectCar : 0)
    }

    /// Starts a fresh driving run: distance resets, lap progress for "test lap" jobs resets.
    public func beginRun() {
        distanceThisRun = 0.0
        state.progress = 0.0
    }

    /// Advances the active job. Returns an event when the job is completed and the next
    /// job becomes active.
    @discardableResult
    public func update(dt: Double, distanceDelta: Double, lapCompleted: Bool, isAtShop: Bool, carID: CarID) -> JobEvent? {
        let delta = max(0.0, distanceDelta)
        distanceThisRun += delta
        guard let job = activeJob else { return nil }

        switch job.kind {
        case .reachShop:
            state.progress = isAtShop ? job.target : 0.0
        case .completeLap:
            if lapCompleted { state.progress += 1.0 }
        case .distanceRun:
            state.progress = min(distanceThisRun, job.target)
        }

        guard state.progress >= job.target, job.target > 0 else { return nil }

        let paid = reward(for: job, carID: carID)
        state.jobsCompleted += 1
        state.totalEarned += paid
        state.jobIndex = jobs.isEmpty ? 0 : (state.jobIndex + 1) % jobs.count
        state.progress = 0.0
        distanceThisRun = 0.0

        let next = activeJob
        return JobEvent(completedJob: job, reward: paid, newJob: next, toast: "Job complete: \(job.title)  +$\(paid)")
    }
}
