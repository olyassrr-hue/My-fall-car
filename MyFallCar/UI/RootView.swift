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

    var body: some View {
        VStack(spacing: 0) {
            GarageTopBar()
            ZStack(alignment: .trailing) {
                GarageSceneView(controller: game.garageController)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
                    .overlay(alignment: .topLeading) {
                        Text("Drag to orbit  ·  Pinch to zoom  ·  Tap a part or bolt")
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

            ForEach(CarID.allCases, id: \.self) { car in
                carButton(car)
            }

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

            Button {
                game.startDriving()
            } label: {
                Label("Drive", systemImage: "play.fill")
                    .font(.system(size: 14, weight: .heavy))
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(game.profile == nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(white: 0.07))
    }

    private func carButton(_ car: CarID) -> some View {
        let report = game.faultReport(for: car)
        let color: Color
        if let report = report {
            color = report.canDrive ? .green : (report.canStart ? .yellow : .red)
        } else {
            color = .gray
        }
        let selected = game.selectedCar == car
        return Button {
            game.selectCar(car)
        } label: {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(car.displayName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? Color.accentColor.opacity(0.4) : Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
