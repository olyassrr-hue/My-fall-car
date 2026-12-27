import SwiftUI
import MyFallCarCore

struct RootView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let error = game.loadError {
                DataErrorView(message: error)
            } else if game.screen == .driving, let controller = game.driveController {
                DrivingScreen(controller: controller)
            } else {
                GarageScreen()
            }
        }
    }
}

struct DataErrorView: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.yellow)
            Text("My Fall Car cannot start")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ToastView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        if let toast = game.toast {
            Text(toast)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.82), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                .padding(.horizontal, 20)
                .transition(.opacity)
        }
    }
}

// MARK: - Garage

struct GarageScreen: View {
    @EnvironmentObject private var game: GameState
    @State private var drawerOpen = false
    @State private var nearCar = 0
    @State private var stick = CGSize.zero

    private var joystick: some View {
        Circle()
            .fill(Color.black.opacity(0.35))
            .frame(width: 120, height: 120)
            .overlay(Circle().fill(Color.white.opacity(0.6)).frame(width: 48, height: 48).offset(stick))
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = max(-40, min(40, value.location.x - 60))
                        let y = max(-40, min(40, value.location.y - 60))
                        stick = CGSize(width: x, height: y)
                        game.garageController.move = CGSize(width: x / 40, height: -y / 40)
                    }
                    .onEnded { _ in
                        stick = .zero
                        game.garageController.move = .zero
                    }
            )
            .onDisappear {
                stick = .zero
                game.garageController.move = .zero
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            GarageTopBar()
            ZStack(alignment: .trailing) {
                GarageSceneView(controller: game.garageController)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
                    .overlay(alignment: .topLeading) {
                        Text("Left stick to walk  ·  Drag to look  ·  Tap a part to work on it")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(10)
                    }
                if drawerOpen {
                    GarageOverlayView()
                        .frame(width: 340)
                        .transition(.move(edge: .trailing))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if game.selectedPart == nil {
                    joystick.padding(20)
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if game.selectedPart != nil {
                        Button("Back to walking") { game.selectedPart = nil }
                    } else if nearCar > 0 {
                        let other: CarID = game.selectedCar == .dailyBeater ? .projectCar : .dailyBeater
                        let target = nearCar == 1 ? game.selectedCar : other
                        Button("Get in the \(target.displayName)") {
                            if nearCar == 2 {
                                game.selectCar(target)
                                game.garageController.standBesideCar()
                            }
                            game.startDriving()
                        }
                        if nearCar == 2 {
                            Button("Push it into the garage") { game.selectCar(target) }
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding(12)
            }
            .onAppear {
                game.garageController.onNearCar = { nearCar = $0 }
                game.garageController.updateNearCar(force: true)
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation { drawerOpen.toggle() }
                } label: {
                    Label(drawerOpen ? "Close" : "Car · Bag · Shop · Jobs", systemImage: drawerOpen ? "xmark" : "wrench.and.screwdriver.fill")
                        .font(.system(size: 14, weight: .heavy))
                        .frame(minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .padding(12)
            }
            .onChange(of: game.selectedPart) { _, part in
                if part != nil { withAnimation { drawerOpen = true } }
            }
        }
        .background(Color.black)
        .overlay(alignment: .top) {
            ToastView().padding(.top, 46)
        }
        .confirmationDialog("Start a new game? All parts, cash and progress will be reset.", isPresented: $game.showResetConfirm, titleVisibility: .visible) {
            Button("Reset save", role: .destructive) { game.resetSave() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct GarageTopBar: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        HStack(spacing: 10) {
            Text("MY FALL CAR")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)

            Text("$\(game.cash)")
                .font(.system(size: 14, weight: .heavy, design: .monospaced))
                .foregroundStyle(.green)
                .padding(.leading, 4)

            Text(game.faultReport.statusText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(game.faultReport.canDrive ? Color.green.opacity(0.9) : Color.orange)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 6)

            Button {
                game.saveNow()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .tint(.gray)

        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(white: 0.07))
    }

}
