import Foundation

/// Shared constants for the headless vehicle physics. Pure Swift: no UIKit, SceneKit or Metal.
public enum PhysicsConstants {
    /// Fixed physics rate. VehicleRig uses a 120 Hz accumulator.
    public static let stepRateHz: Double = 120.0
    public static let fixedTimeStep: Double = 1.0 / stepRateHz
    public static let maxStepsPerFrame: Int = 8
    public static let gravity: Double = 9.81
    public static let airDensity: Double = 1.225
    public static let ambientTempC: Double = 20.0
    public static let minOilFractionForPressure: Double = 0.16
    /// Reference speed used to keep the slip-ratio denominator stable at low speed.
    public static let slipReferenceSpeed: Double = 2.5
    public static let wheelBaseUpdateRateHz: Double = 120.0
}
