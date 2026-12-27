import SwiftUI
import MyFallCarCore

/// Touch controls for the driving screen: steering, shifting, clutch, brake, throttle and starter.
/// Every control writes straight into `DrivingSceneController`'s input fields.
struct DrivingControlsView: View {
    let controller: DrivingSceneController

    @State private var steerLeft = false
    @State private var steerRight = false
    @State private var gasPressed = false
    @State private var brakePressed = false
    @State private var clutchPressed = false
    @State private var startPressed = false
    @State private var ignitionOn = false
    @State private var handbrake = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    HoldButton(title: "CLUTCH", tint: .purple, width: 72, height: 60) { p in clutchPressed = p; applyControls() }
                    HoldButton(title: "H-BRAKE", tint: .orange, width: 72, height: 60) { p in handbrake = p; applyControls() }
                }
                HStack(spacing: 16) {
                    HoldButton(title: "◀", tint: .blue, width: 72, height: 84) { p in steerLeft = p; applyControls() }
                    HoldButton(title: "▶", tint: .blue, width: 72, height: 84) { p in steerRight = p; applyControls() }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 28) {
                HStack(spacing: 12) {
                    HoldButton(title: startPressed ? "CRANK" : "START", tint: ignitionOn ? .green : .orange, width: 56, height: 56) { p in
                        startPressed = p
                        if p { ignitionOn = true }
                        applyControls()
                    }
                    HoldButton(title: "N", tint: .gray, width: 56, height: 56) { p in if p { controller.requestShiftNeutral() } }
                    HoldButton(title: "SHIFT ▼", tint: .gray, width: 64, height: 56) { p in if p { controller.requestShiftDown() } }
                    HoldButton(title: "SHIFT ▲", tint: .gray, width: 64, height: 56) { p in if p { controller.requestShiftUp() } }
                }
                HStack(alignment: .bottom, spacing: 24) {
                    HoldButton(title: "BRAKE", tint: .red, width: 92, height: 100) { p in brakePressed = p; applyControls() }
                    HoldButton(title: "GAS", tint: .green, width: 100, height: 120) { p in gasPressed = p; applyControls() }
                }
            }
        }
        .onDisappear {
            // Release every input when the controls leave the screen.
            steerLeft = false
            steerRight = false
            gasPressed = false
            brakePressed = false
            clutchPressed = false
            startPressed = false
            handbrake = false
            applyControls()
        }
    }

    private func applyControls() {
        controller.steer = (steerLeft ? 1.0 : 0.0) + (steerRight ? -1.0 : 0.0)
        controller.throttle = gasPressed ? 1.0 : 0.0
        controller.brake = brakePressed ? 1.0 : 0.0
        controller.clutch = clutchPressed ? 1.0 : 0.0
        controller.starter = startPressed
        controller.handbrake = handbrake
        controller.ignitionOn = ignitionOn || startPressed
    }
}

/// A press-and-hold button. `action(true)` fires on touch down, `action(false)` on release.
/// Uses a zero-distance drag gesture so a finger can slide on and off the button with
/// multi-touch steering + pedals working at the same time.
struct HoldButton: View {
    let title: String
    var systemImage: String? = nil
    var tint: Color = .white
    var width: CGFloat = 64
    var height: CGFloat = 64
    let action: (Bool) -> Void

    @State private var pressed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tint.opacity(pressed ? 0.85 : 0.32))
            VStack(spacing: 2) {
                if let systemImage = systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 20, weight: .bold))
                }
                Text(title)
                    .font(.system(size: title.count > 5 ? 9 : 11, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
        }
        .frame(width: width, height: height)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(tint.opacity(pressed ? 1.0 : 0.8), lineWidth: pressed ? 3 : 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        action(true)
                    }
                }
                .onEnded { _ in
                    if pressed {
                        pressed = false
                        action(false)
                    }
                }
        )
    }
}
