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

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 8) {
                HoldButton(title: "LEFT", systemImage: "arrow.left", tint: .blue, width: 62, height: 58) { pressed in
                    steerLeft = pressed
                    applyControls()
                }
                HoldButton(title: "RIGHT", systemImage: "arrow.right", tint: .blue, width: 62, height: 58) { pressed in
                    steerRight = pressed
                    applyControls()
                }
                HoldButton(title: "SHIFT ▲", tint: .gray, width: 58, height: 58) { pressed in
                    if pressed { controller.requestShiftUp() }
                }
                HoldButton(title: "N", tint: .gray, width: 42, height: 58) { pressed in
                    if pressed { controller.requestShiftNeutral() }
                }
                HoldButton(title: "SHIFT ▼", tint: .gray, width: 58, height: 58) { pressed in
                    if pressed { controller.requestShiftDown() }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                HoldButton(title: "CLUTCH", systemImage: "circle.dashed", tint: .purple, width: 66, height: 66) { pressed in
                    clutchPressed = pressed
                    applyControls()
                }
                HoldButton(title: "BRAKE", systemImage: "hand.raised.fill", tint: .red, width: 78, height: 78) { pressed in
                    brakePressed = pressed
                    applyControls()
                }
                HoldButton(title: "GAS", systemImage: "arrow.up.circle.fill", tint: .green, width: 96, height: 96) { pressed in
                    gasPressed = pressed
                    applyControls()
                }
                VStack(spacing: 4) {
                    HoldButton(title: startPressed ? "CRANK" : "START", systemImage: "key.fill", tint: .orange, width: 68, height: 62) { pressed in
                        startPressed = pressed
                        if pressed { ignitionOn = true }
                        applyControls()
                    }
                    Text(ignitionOn ? "IGN ON" : "IGN OFF")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(ignitionOn ? Color.green : Color.white.opacity(0.5))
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
            applyControls()
        }
    }

    private func applyControls() {
        controller.steer = (steerLeft ? 1.0 : 0.0) + (steerRight ? -1.0 : 0.0)
        controller.throttle = gasPressed ? 1.0 : 0.0
        controller.brake = brakePressed ? 1.0 : 0.0
        controller.clutch = clutchPressed ? 1.0 : 0.0
        controller.starter = startPressed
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
