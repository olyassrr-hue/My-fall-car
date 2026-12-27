import SwiftUI
import MyFallCarCore

// MARK: - Driving screen

struct DrivingScreen: View {
    @EnvironmentObject private var game: GameState
    let controller: DrivingSceneController
    @State private var cockpitView = true

    var body: some View {
        ZStack {
            DriveSceneView(controller: controller)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                DrivingTopBar()
                Spacer(minLength: 0)
                if let telemetry = game.driveTelemetry {
                    ZStack(alignment: .bottom) {
                        DrivingControlsView(controller: controller)
                        VStack(spacing: 6) {
                            Button(cockpitView ? "Chase view" : "Cockpit view") {
                                cockpitView.toggle()
                                controller.cockpitView = cockpitView
                            }
                            .font(.system(size: 12, weight: .bold))
                            .buttonStyle(.bordered)
                            if cockpitView {
                            Text("\(Int(abs(telemetry.speedKmh).rounded())) km/h  ·  \(Int(telemetry.rpm.rounded())) rpm  ·  \(telemetry.gearLabel)")
                                .font(.system(size: 17, weight: .heavy, design: .monospaced))
                                .foregroundStyle(.white)
                            Text(telemetry.engineRunning ? "ENGINE ON" : "ENGINE OFF")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(telemetry.engineRunning ? Color.green : Color.red)
                            } else {
                                HUDGaugeView(telemetry: telemetry)
                            }
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .overlay(alignment: .top) {
            ToastView().padding(.top, 50)
        }
        .background(Color.black)
    }
}

// MARK: - Top bar

struct DrivingTopBar: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                game.finishDriving()
            } label: {
                Label(endTitle, systemImage: "xmark.circle.fill")
                    .font(.system(size: 13, weight: .bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(game.driveJob?.isAtGarage == true ? .green : .red)

            if let job = game.driveJob {
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title)
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white)
                    ProgressBar(fraction: job.target > 0 ? job.progress / job.target : 0, color: .yellow)
                        .frame(width: 150, height: 5)
                    Text("\(job.detail)  ·  reward $\(job.reward)")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Spacer(minLength: 6)

            if game.driveJob?.isAtShop == true {
                TagView(text: "B&B PARTS PICKUP ZONE", color: .yellow)
            }
            if game.driveJob?.isAtGarage == true {
                TagView(text: "GARAGE PAD · PARK HERE", color: .green)
            }
            if let job = game.driveJob {
                Text("Laps \(job.lapsCompleted)  ·  \(Int((job.lapProgress * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.5), in: Capsule())
            }
            Text("$\(game.cash)")
                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.5), in: Capsule())
        }
    }

    private var endTitle: String {
        if game.driveJob?.isAtGarage == true { return "Park & Save" }
        return "End Drive"
    }
}

// MARK: - Gauge cluster

struct HUDGaugeView: View {
    let telemetry: Telemetry

    private var rpmFraction: Double {
        let limit = telemetry.limiterActive ? 1.0 : 7400.0
        return clamp(telemetry.rpm / max(limit, 1.0), 0.0, 1.0)
    }

    private var rpmColor: Color {
        if telemetry.limiterActive { return .red }
        if telemetry.rpm > 6000 { return .orange }
        return .cyan
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(abs(telemetry.speedKmh).rounded()))")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text("km/h")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 4)
                Text(telemetry.gearLabel)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(minWidth: 34, alignment: .trailing)
            }

            ProgressBar(fraction: rpmFraction, color: rpmColor)
                .frame(height: 7)

            HStack(spacing: 6) {
                Text("\(Int(telemetry.rpm.rounded())) rpm")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                if telemetry.limiterActive {
                    TagView(text: "LIMITER", color: .red)
                }
                if telemetry.stalled {
                    TagView(text: "STALLED", color: .red)
                } else if !telemetry.engineRunning {
                    TagView(text: "ENGINE OFF", color: .red)
                }
                if telemetry.clutchLocked && abs(telemetry.speedMps) > 0.2 {
                    Text("LOCKED")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            HStack(spacing: 8) {
                MiniBar(label: "FUEL", fraction: fraction(telemetry.fuelLiters, telemetry.fuelCapacityL), color: .green)
                MiniBar(label: "OIL", fraction: fraction(telemetry.oilLiters, telemetry.oilCapacityL), color: .orange)
                MiniBar(label: "COOLANT", fraction: fraction(telemetry.coolantLiters, telemetry.coolantCapacityL), color: .cyan)
            }

            HStack(spacing: 8) {
                Text("Coolant \(Int(telemetry.coolantTempC.rounded()))°C")
                    .foregroundStyle(telemetry.overheating ? Color.red : (telemetry.overheatWarning ? Color.orange : Color.white.opacity(0.75)))
                Text("Oil \(Int(telemetry.oilTempC.rounded()))°C")
                    .foregroundStyle(Color.white.opacity(0.75))
                Text("Batt \(Int((telemetry.batteryCharge * 100).rounded()))%")
                    .foregroundStyle(telemetry.batteryCharge < 0.2 ? Color.red : Color.white.opacity(0.75))
                if telemetry.boostBar > 0.03 {
                    Text(String(format: "%.2f bar", telemetry.boostBar))
                        .foregroundStyle(Color.pink)
                }
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))

            if !telemetry.activeFaults.isEmpty {
                Text(telemetry.activeFaults.joined(separator: " · "))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(width: 280, alignment: .leading)
        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func fraction(_ value: Double, _ capacity: Double) -> Double {
        guard capacity > 0 else { return 0 }
        return clamp(value / capacity, 0, 1)
    }
}

// MARK: - Small shared views

/// Simple capsule progress bar. Safe for any width, including zero.
struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule()
                    .fill(color)
                    .frame(width: max(0, geo.size.width * CGFloat(clamp(fraction, 0, 1))))
            }
        }
    }
}

struct MiniBar: View {
    let label: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.6))
            ProgressBar(fraction: fraction, color: color)
                .frame(width: 60, height: 5)
        }
    }
}

struct TagView: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.6), lineWidth: 1))
    }
}
