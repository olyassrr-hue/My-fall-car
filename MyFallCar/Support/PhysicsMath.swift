import Foundation

// MARK: - Scalar helpers

public let physicsPi = Double.pi
public let degToRad = Double.pi / 180.0
public let radToDeg = 180.0 / Double.pi
public let rpmToRadPerSec = 2.0 * Double.pi / 60.0
public let radPerSecToRPM = 60.0 / (2.0 * Double.pi)

@inline(__always) public func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    return min(max(value, lower), upper)
}

@inline(__always) public func clamp01(_ value: Double) -> Double {
    return min(max(value, 0.0), 1.0)
}

@inline(__always) public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    return a + (b - a) * t
}

@inline(__always) public func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    if edge1 == edge0 { return x < edge0 ? 0.0 : 1.0 }
    let t = clamp01((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)
}

@inline(__always) public func moveTowards(_ current: Double, _ target: Double, _ maxDelta: Double) -> Double {
    if abs(target - current) <= maxDelta { return target }
    return current + (target > current ? maxDelta : -maxDelta)
}

@inline(__always) public func signOf(_ value: Double) -> Double {
    if value > 0 { return 1.0 }
    if value < 0 { return -1.0 }
    return 0.0
}

// MARK: - Vec2

public struct Vec2: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double = 0.0, _ y: Double = 0.0) {
        self.x = x
        self.y = y
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        self.x = try container.decode(Double.self)
        self.y = try container.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
    }

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x + rhs.x, lhs.y + rhs.y) }
    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x - rhs.x, lhs.y - rhs.y) }
    public static func * (lhs: Vec2, rhs: Double) -> Vec2 { Vec2(lhs.x * rhs, lhs.y * rhs) }
    public static func * (lhs: Double, rhs: Vec2) -> Vec2 { Vec2(lhs * rhs.x, lhs * rhs.y) }
    public static prefix func - (v: Vec2) -> Vec2 { Vec2(-v.x, -v.y) }

    public var lengthSquared: Double { x * x + y * y }
    public var length: Double { sqrt(x * x + y * y) }
    public var normalized: Vec2 {
        let len = length
        return len > 1e-9 ? Vec2(x / len, y / len) : Vec2(1.0, 0.0)
    }
    public func rotated(by angle: Double) -> Vec2 {
        let c = cos(angle)
        let s = sin(angle)
        return Vec2(x * c - y * s, x * s + y * c)
    }
    public func distance(to other: Vec2) -> Double { (self - other).length }
    public static func dot(_ a: Vec2, _ b: Vec2) -> Double { a.x * b.x + a.y * b.y }
}

// MARK: - Vec3

/// Right-handed vector. In the garage/scene space: +x forward, +y up, +z right.
public struct Vec3: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double = 0.0, _ y: Double = 0.0, _ z: Double = 0.0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        self.x = try container.decode(Double.self)
        self.y = try container.decode(Double.self)
        self.z = try container.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(z)
    }

    public static let zero = Vec3(0, 0, 0)
    public static let unitX = Vec3(1, 0, 0)
    public static let unitY = Vec3(0, 1, 0)
    public static let unitZ = Vec3(0, 0, 1)

    public static func + (lhs: Vec3, rhs: Vec3) -> Vec3 { Vec3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z) }
    public static func - (lhs: Vec3, rhs: Vec3) -> Vec3 { Vec3(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z) }
    public static func * (lhs: Vec3, rhs: Double) -> Vec3 { Vec3(lhs.x * rhs, lhs.y * rhs, lhs.z * rhs) }
    public static func * (lhs: Double, rhs: Vec3) -> Vec3 { Vec3(lhs * rhs.x, lhs * rhs.y, lhs * rhs.z) }
    public static prefix func - (v: Vec3) -> Vec3 { Vec3(-v.x, -v.y, -v.z) }

    public var lengthSquared: Double { x * x + y * y + z * z }
    public var length: Double { sqrt(x * x + y * y + z * z) }
    public var normalized: Vec3 {
        let len = length
        return len > 1e-9 ? Vec3(x / len, y / len, z / len) : Vec3(0, 1, 0)
    }
    public static func dot(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    public static func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    public func distance(to other: Vec3) -> Double { (self - other).length }
}

// MARK: - Deterministic random

/// Small linear congruential generator. Deterministic so physics tests can assert exact behaviour.
public struct SeededRandom: Sendable {
    private var state: UInt64

    public init(seed: UInt64 = 0x9E3779B97F4A7C15) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func nextUInt64() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

    /// Uniform value in 0..<1.
    public mutating func next() -> Double {
        return Double(nextUInt64() >> 11) / Double(UInt64(1) << 53)
    }

    public mutating func nextRange(_ lower: Double, _ upper: Double) -> Double {
        return lower + (upper - lower) * next()
    }
}

// MARK: - Cubic Hermite interpolation

public enum Interpolation {
    /// Monotone-friendly cubic Hermite interpolation over sorted points.
    /// Returns the first/last value outside the point range.
    public static func hermite(x: Double, xs: [Double], ys: [Double]) -> Double {
        let count = min(xs.count, ys.count)
        guard count > 0 else { return 0.0 }
        if count == 1 { return ys[0] }
        if x <= xs[0] { return ys[0] }
        if x >= xs[count - 1] { return ys[count - 1] }

        var i = 0
        while i < count - 2 && x > xs[i + 1] { i += 1 }

        let x0 = xs[i], x1 = xs[i + 1]
        let y0 = ys[i], y1 = ys[i + 1]
        let h = x1 - x0
        if h <= 1e-12 { return y0 }

        func slope(_ index: Int) -> Double {
            if index <= 0 {
                return (ys[1] - ys[0]) / max(xs[1] - xs[0], 1e-12)
            }
            if index >= count - 1 {
                return (ys[count - 1] - ys[count - 2]) / max(xs[count - 1] - xs[count - 2], 1e-12)
            }
            return (ys[index + 1] - ys[index - 1]) / max(xs[index + 1] - xs[index - 1], 1e-12)
        }

        let m0 = slope(i)
        let m1 = slope(i + 1)
        let t = (x - x0) / h
        let t2 = t * t
        let t3 = t2 * t
        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2
        return h00 * y0 + h10 * h * m0 + h01 * y1 + h11 * h * m1
    }
}
