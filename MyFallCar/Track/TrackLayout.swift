import Foundation

// MARK: - Track layout

public struct TrackSample: Equatable, Sendable {
    public var position: Vec2
    public var tangent: Vec2
    public var distance: Double
}

/// Closed test circuit: a start straight, sweeping bends, gentle hills on the far side
/// and flat pads for the garage entrance and the parts shop pickup zone.
/// Shared by the physics (terrain height, surface grip), the driving scene mesh and jobs.
public struct TrackLayout: Sendable {
    public let controlPoints: [Vec2]
    public let samples: [TrackSample]
    public let totalLength: Double
    public let roadHalfWidth: Double
    public let shopZoneCenter: Vec2
    public let shopZoneRadius: Double
    public let garageZoneCenter: Vec2
    public let garageZoneRadius: Double
    public let hillHeight: Double

    public init(controlPoints: [Vec2], roadHalfWidth: Double = 6.0, shopZoneCenter: Vec2 = Vec2(140, -15), shopZoneRadius: Double = 11.0, garageZoneCenter: Vec2 = Vec2(-14, -14), garageZoneRadius: Double = 12.0, hillHeight: Double = 2.2, segmentsPerSpan: Int = 8) {
        self.controlPoints = controlPoints
        self.roadHalfWidth = roadHalfWidth
        self.shopZoneCenter = shopZoneCenter
        self.shopZoneRadius = shopZoneRadius
        self.garageZoneCenter = garageZoneCenter
        self.garageZoneRadius = garageZoneRadius
        self.hillHeight = hillHeight

        // Closed Catmull-Rom spline through the control points.
        var points: [Vec2] = []
        let count = controlPoints.count
        if count >= 3 {
            let perSpan = max(2, segmentsPerSpan)
            for index in 0..<count {
                let p0 = controlPoints[(index - 1 + count) % count]
                let p1 = controlPoints[index]
                let p2 = controlPoints[(index + 1) % count]
                let p3 = controlPoints[(index + 2) % count]
                for step in 0..<perSpan {
                    let t = Double(step) / Double(perSpan)
                    let t2 = t * t
                    let t3 = t2 * t
                    let x = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3)
                    let y = 0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * t + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3)
                    points.append(Vec2(x, y))
                }
            }
        } else {
            points = controlPoints
        }

        // Arc-length samples with tangents.
        var built: [TrackSample] = []
        var cumulative = 0.0
        let sampleCount = points.count
        if sampleCount >= 2 {
            for index in 0..<sampleCount {
                let previous = points[(index - 1 + sampleCount) % sampleCount]
                let current = points[index]
                let next = points[(index + 1) % sampleCount]
                if index > 0 {
                    cumulative += current.distance(to: previous)
                }
                let tangent = (next - previous).normalized
                built.append(TrackSample(position: current, tangent: tangent, distance: cumulative))
            }
            let closing = points[0].distance(to: points[sampleCount - 1])
            self.totalLength = max(cumulative + closing, 1.0)
        } else {
            self.totalLength = 1.0
        }
        self.samples = built
    }

    public static let standard: TrackLayout = {
        let points: [Vec2] = [
            Vec2(0, 0), Vec2(40, 0), Vec2(80, 0), Vec2(120, 0), Vec2(162, 0),
            Vec2(192, 14), Vec2(216, 48), Vec2(224, 90), Vec2(212, 132), Vec2(186, 170),
            Vec2(150, 200), Vec2(110, 218), Vec2(68, 222), Vec2(28, 210), Vec2(-6, 186),
            Vec2(-28, 150), Vec2(-38, 110), Vec2(-34, 70), Vec2(-20, 36), Vec2(-8, 14)
        ]
        return TrackLayout(controlPoints: points)
    }()

    public var startPosition: Vec2 {
        return samples.first?.position ?? Vec2(0, 0)
    }

    public var startHeading: Double {
        let tangent = samples.first?.tangent ?? Vec2(1, 0)
        return atan2(tangent.y, tangent.x)
    }

    public func sample(at index: Int) -> TrackSample? {
        guard !samples.isEmpty else { return nil }
        let wrapped = ((index % samples.count) + samples.count) % samples.count
        return samples[wrapped]
    }

    /// Gentle hills on the far side of the circuit. The start straight, garage pad and
    /// shop pad stay flat.
    public func terrainHeight(x: Double, y: Double) -> Double {
        if y <= 45.0 { return 0.0 }
        let t = clamp01((y - 45.0) / 180.0)
        var height = hillHeight * sin(Double.pi * t)
        // Flatten the garage and shop pads.
        let shopDist = Vec2(x, y).distance(to: shopZoneCenter)
        let garageDist = Vec2(x, y).distance(to: garageZoneCenter)
        if shopDist < shopZoneRadius + 2.0 { height = 0.0 }
        if garageDist < garageZoneRadius + 2.0 { height = 0.0 }
        return height
    }

    private static func pointToSegmentDistance(_ point: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let ab = b - a
        let lengthSquared = ab.lengthSquared
        if lengthSquared < 1e-9 { return point.distance(to: a) }
        let t = clamp01(Vec2.dot(point - a, ab) / lengthSquared)
        let closest = Vec2(a.x + ab.x * t, a.y + ab.y * t)
        return point.distance(to: closest)
    }

    /// Shortest distance from a world point to the road centreline.
    public func distanceToRoadCenterline(x: Double, y: Double) -> Double {
        guard samples.count >= 2 else { return .greatestFiniteMagnitude }
        let point = Vec2(x, y)
        var best = Double.greatestFiniteMagnitude
        let count = samples.count
        for index in 0..<count {
            let a = samples[index].position
            let b = samples[(index + 1) % count].position
            let distance = TrackLayout.pointToSegmentDistance(point, a, b)
            if distance < best { best = distance }
        }
        return best
    }

    public func isOnRoad(x: Double, y: Double) -> Bool {
        return distanceToRoadCenterline(x: x, y: y) <= roadHalfWidth
    }

    /// Grip multiplier: asphalt 1.0, pads 0.95, gravel 0.62, grass 0.55.
    public func surfaceMu(x: Double, y: Double) -> Double {
        if isOnRoad(x: x, y: y) { return 1.0 }
        let point = Vec2(x, y)
        if point.distance(to: shopZoneCenter) <= shopZoneRadius + 2.0 { return 0.95 }
        if point.distance(to: garageZoneCenter) <= garageZoneRadius + 2.0 { return 0.95 }
        let distance = distanceToRoadCenterline(x: x, y: y)
        if distance <= roadHalfWidth + 8.0 { return 0.62 }
        return 0.55
    }

    public func isInsideShopZone(_ position: Vec2) -> Bool {
        return position.distance(to: shopZoneCenter) <= shopZoneRadius
    }

    public func isInsideGarageZone(_ position: Vec2) -> Bool {
        return position.distance(to: garageZoneCenter) <= garageZoneRadius
    }

    public struct NearestInfo: Equatable, Sendable {
        public var sampleIndex: Int
        public var lateralOffset: Double
        public var distanceToCenterline: Double
        public var progress: Double
        public var samplePosition: Vec2
        public var tangent: Vec2
    }

    public func nearestInfo(to position: Vec2) -> NearestInfo {
        guard !samples.isEmpty else {
            return NearestInfo(sampleIndex: 0, lateralOffset: 0, distanceToCenterline: 0, progress: 0, samplePosition: position, tangent: Vec2(1, 0))
        }
        var bestIndex = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (index, sample) in samples.enumerated() {
            let distance = position.distance(to: sample.position)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        let sample = samples[bestIndex]
        let offsetVector = position - sample.position
        // Positive lateral offset = left of the road direction.
        let lateral = sample.tangent.x * offsetVector.y - sample.tangent.y * offsetVector.x
        let progress = Double(bestIndex) / Double(samples.count)
        return NearestInfo(sampleIndex: bestIndex, lateralOffset: lateral, distanceToCenterline: bestDistance, progress: progress, samplePosition: sample.position, tangent: sample.tangent)
    }
}

// MARK: - Lap tracker

/// Tracks progress around the closed circuit and reports completed laps.
public struct LapTracker: Sendable {
    public private(set) var lapProgress: Double = 0.0
    public private(set) var lapsCompleted: Int = 0
    public private(set) var distanceSinceLapStart: Double = 0.0
    private var lastPosition: Vec2?

    public init() {}

    public mutating func reset(at position: Vec2, track: TrackLayout) {
        lapProgress = track.nearestInfo(to: position).progress
        distanceSinceLapStart = 0.0
        lastPosition = position
        lapsCompleted = 0
    }

    /// Advances the tracker. Returns true on the frame a full lap completes.
    @discardableResult
    public mutating func update(position: Vec2, track: TrackLayout) -> Bool {
        let info = track.nearestInfo(to: position)
        let newProgress = info.progress
        if let last = lastPosition {
            distanceSinceLapStart += position.distance(to: last)
        }
        lastPosition = position

        var completed = false
        if lapProgress > 0.80 && newProgress < 0.20 && distanceSinceLapStart > track.totalLength * 0.60 {
            completed = true
            lapsCompleted += 1
            distanceSinceLapStart = 0.0
        }
        lapProgress = newProgress
        return completed
    }
}
