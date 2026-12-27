import SwiftUI
import MyFallCarCore

// MARK: - Panel shell

struct GarageOverlayView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider().overlay(Color.white.opacity(0.12))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch game.garageTab {
                    case .car: CarTabView()
                    case .bag: BagTabView()
                    case .shop: ShopView()
                    case .jobs: JobsTabView()
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(white: 0.09))
        .foregroundStyle(.white)
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(GarageTab.allCases) { tab in
                Button {
                    game.garageTab = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 15, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        game.garageTab == tab ? Color.accentColor.opacity(0.32) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .foregroundStyle(game.garageTab == tab ? Color.white : Color.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

// MARK: - Car tab

struct CarTabView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        toolPicker
        specialToolCard
        carSummary
        faultsCard
        installedParts
        selectedPartCard
    }

    // MARK: Tools

    private var toolPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "TOOLS")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], spacing: 6) {
                ForEach(GarageTool.toolbarTools, id: \.self) { tool in
                    toolButton(tool)
                }
            }
        }
    }

    private func toolButton(_ tool: GarageTool) -> some View {
        let selected = game.selectedTool == tool
        return Button {
            game.selectTool(tool)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                Text(tool.displayName)
                    .font(.system(size: 10, weight: .bold))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(selected ? Color.accentColor.opacity(0.4) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var specialToolCard: some View {
        if let fluid = game.selectedTool.fluid, let carProfile = game.profile {
            let stock = game.inventory.stock(of: fluid)
            let capacity = game.selectedAssembly.fluids.capacity(of: fluid, profile: carProfile)
            let current = game.selectedAssembly.fluids.liters(of: fluid)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(fluid.displayName) tool")
                    .font(.system(size: 12, weight: .bold))
                Text("Car: \(String(format: "%.1f", current)) / \(String(format: "%.1f", capacity)) L   ·   Stock: \(String(format: "%.1f", stock)) L")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                if stock <= 0.001 {
                    Text("No \(fluid.displayName.lowercased()) in stock. Buy some in the Shop tab.")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                Button {
                    game.useSelectedSpecialTool()
                } label: {
                    Label("Pour \(fluid.displayName.lowercased()) from stock", systemImage: fluid.tool.systemImage)
                        .font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(fluid == .oil ? .orange : (fluid == .coolant ? .cyan : .green))
                .disabled(stock <= 0.001)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if game.selectedTool == .charger {
            VStack(alignment: .leading, spacing: 6) {
                Text("Battery charger")
                    .font(.system(size: 12, weight: .bold))
                Text(game.selectedAssembly.isInstalled(.battery, catalog: game.catalog) ? "Charge: \(Int((game.selectedAssembly.fluids.batteryCharge * 100).rounded()))%" : "Battery: Not installed")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                Button {
                    game.useSelectedSpecialTool()
                } label: {
                    Label("Charge battery (+25%)", systemImage: "bolt.batteryblock.fill")
                        .font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.yellow)
                .disabled(!game.selectedAssembly.isInstalled(.battery, catalog: game.catalog))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if game.selectedTool == .hand {
            Text("Pick a wrench to tighten bolts, or a fluid / charger tool.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: Summary

    @ViewBuilder
    private var carSummary: some View {
        if let profile = game.profile {
            let assembly = game.selectedAssembly
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(profile.name)
                        .font(.system(size: 15, weight: .heavy))
                    Spacer()
                    Text("\(Int(profile.massKg)) kg · \(Int(profile.peakPowerHP.rounded())) hp · \(profile.drivetrain.displayName)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
                FluidRow(label: "Fuel", value: assembly.fluids.fuelLiters, capacity: profile.fuelCapacityL, color: .green)
                FluidRow(label: "Oil", value: assembly.fluids.oilLiters, capacity: profile.oilCapacityL, color: .orange)
                FluidRow(label: "Coolant", value: assembly.fluids.coolantLiters, capacity: profile.coolantCapacityL, color: .cyan)
                if assembly.isInstalled(.battery, catalog: game.catalog) {
                    FluidRow(label: "Battery", value: assembly.fluids.batteryCharge * 100.0, capacity: 100.0, color: .yellow, unit: "%")
                } else {
                    Text("Battery: Not installed").font(.system(size: 11)).foregroundStyle(.orange)
                }
                Text("\(assembly.installed.count) parts installed  ·  \(game.inventory.heldPart.map { "Holding: \(game.catalog.definition(for: $0.partID).name)" } ?? "Hand empty")")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: Faults

    @ViewBuilder
    private var faultsCard: some View {
        let report = game.faultReport
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: "FAULTS (\(report.faults.count))")
                Spacer()
                TagView(text: report.canDrive ? "READY TO DRIVE" : (report.canStart ? "CAN START" : "NO START"), color: report.canDrive ? .green : (report.canStart ? .yellow : .red))
            }
            if report.faults.isEmpty {
                Text("No faults. All parts are installed and torqued.")
                    .font(.system(size: 11))
                    .foregroundStyle(.green.opacity(0.85))
            } else {
                ForEach(report.faults) { fault in
                    HStack(alignment: .top, spacing: 6) {
                        Text(fault.severity.displayName)
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(severityColor(fault.severity))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(severityColor(fault.severity).opacity(0.16), in: Capsule())
                        Text(fault.message)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tightnessColor(_ tightness: Double) -> Color {
        return Color(ProceduralCar.tightnessColor(tightness))
    }

    private func severityColor(_ severity: FaultSeverity) -> Color {
        switch severity {
        case .blocksStart: return .red
        case .degradesPerformance: return .orange
        case .leaksFluid: return .cyan
        case .rattles: return .yellow
        }
    }

    // MARK: Installed parts

    private var installedParts: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "INSTALLED PARTS")
            if game.selectedAssembly.installed.isEmpty {
                Text("Nothing installed yet. Take a part from the shelves or the trunk in the Bag tab, then install it here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(game.catalog.all, id: \.id) { definition in
                if let installed = game.assembly.installedPart(definition.id, in: game.selectedCar) {
                    installedRow(definition: definition, installed: installed)
                }
            }
        }
    }

    private func installedRow(definition: PartDefinition, installed: InstalledPart) -> some View {
        let selected = game.selectedPart == definition.id
        let tightness = installed.minimumTightness
        return Button {
            game.selectPart(definition.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(definition.name)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 4)
                    TagView(text: tightness >= 0.99 ? "TORQUED" : "LOOSE", color: tightness >= 0.99 ? .green : .orange)
                }
                HStack(spacing: 6) {
                    ProgressBar(fraction: tightness, color: tightnessColor(tightness))
                        .frame(height: 5)
                    Text("\(Int((tightness * 100).rounded()))%")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 34, alignment: .trailing)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.3) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: Selected part detail

    @ViewBuilder
    private var selectedPartCard: some View {
        if let part = game.selectedPart, let installed = game.assembly.installedPart(part, in: game.selectedCar) {
            PartDetailCard(part: part, installed: installed)
        }
    }
}

// MARK: - Selected part card with bolts

struct PartDetailCard: View {
    @EnvironmentObject private var game: GameState
    let part: PartID
    let installed: InstalledPart

    private var definition: PartDefinition {
        return game.catalog.definition(for: part)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(definition.name)
                    .font(.system(size: 14, weight: .heavy))
                Spacer()
                Text(String(format: "%.1f kg", definition.massKg))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Text(definition.summary)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)

            Text("BOLTS — \(definition.bolts.count)")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white.opacity(0.55))

            ForEach(definition.bolts.indices, id: \.self) { index in
                boltRow(index: index)
            }

            HStack(spacing: 8) {
                Button {
                    game.tightenNextBolt(part: part)
                } label: {
                    Label("Tighten next (\(game.selectedTool.displayName))", systemImage: "wrench.and.screwdriver.fill")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Button(role: .destructive) {
                    game.removeSelectedPart()
                } label: {
                    Label("Remove", systemImage: "trash")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }
            Text("Tap a bolt in the 3D view with the matching wrench in hand to turn it 15°.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.accentColor.opacity(0.5), lineWidth: 1))
    }

    private func tightnessColor(_ tightness: Double) -> Color {
        return Color(ProceduralCar.tightnessColor(tightness))
    }

    private func boltRow(index: Int) -> some View {
        let bolt = definition.bolts[index]
        let tightness = index < installed.tightness.count ? installed.tightness[index] : 0.0
        let holdingRightWrench = game.selectedTool.wrenchSize == bolt.tool
        return HStack(spacing: 6) {
            Text("Bolt \(index + 1)")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 46, alignment: .leading)
            Text(bolt.tool.displayName)
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(holdingRightWrench ? Color.green : Color.white.opacity(0.7))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.08), in: Capsule())
            ProgressBar(fraction: tightness, color: tightnessColor(tightness))
                .frame(height: 5)
            Text("\(Int((tightness * 100).rounded()))%")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 34, alignment: .trailing)
            Button {
                game.tightenBolt(part: part, boltIndex: index, tighten: false, steps: 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .heavy))
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            Button {
                game.tightenBolt(part: part, boltIndex: index, tighten: true, steps: 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .heavy))
            }
            .buttonStyle(.bordered)
            .tint(.green)
            Button {
                game.tightenBolt(part: part, boltIndex: index, tighten: true, steps: 6)
            } label: {
                Text("+6")
                    .font(.system(size: 10, weight: .heavy))
            }
            .buttonStyle(.bordered)
            .tint(.teal)
        }
    }
}

// MARK: - Bag tab

struct BagTabView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        handCard
        shelvesCard
        trunkCard
    }

    private func partName(_ part: CarPart) -> String {
        return game.catalog.definition(for: part.partID).name
    }

    private func partMass(_ part: CarPart) -> Double {
        return game.catalog.definition(for: part.partID).massKg
    }

    private var handCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "IN HAND")
            if let held = game.inventory.heldPart {
                HStack(alignment: .firstTextBaseline) {
                    Text(partName(held))
                        .font(.system(size: 12, weight: .bold))
                    Spacer()
                    Text(String(format: "%.1f kg", partMass(held)))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                HStack(spacing: 6) {
                    Button {
                        game.installHeld()
                    } label: {
                        Label("Install on \(game.selectedCar.displayName)", systemImage: "plus.square.on.square")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                HStack(spacing: 6) {
                    Button("Put on shelves") { game.putHeldOnShelves() }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(.bordered)
                        .tint(.gray)
                    Button("Put in trunk") { game.putHeldInTrunk() }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(.bordered)
                        .tint(.gray)
                        .disabled(!game.beaterAtGarage)
                }
            } else {
                Text("Your hand is empty. Take a part from the shelves or the trunk.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var shelvesCard: some View {
        let shelves = game.inventory.shelves
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: "GARAGE SHELVES")
                Spacer()
                Text("\(shelves.items.count)/\(shelves.capacitySlots) slots · \(String(format: "%.0f", game.inventory.shelfWeightKg()))/\(String(format: "%.0f", shelves.capacityKg)) kg")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if shelves.items.isEmpty {
                Text("The shelves are empty.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
            ForEach(shelves.items) { part in
                inventoryRow(part: part, location: .shelves)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var trunkCard: some View {
        let trunk = game.inventory.trunk
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: "BEATER TRUNK")
                Spacer()
                Text("\(trunk.items.count)/\(trunk.capacitySlots) slots · \(String(format: "%.0f", game.inventory.trunkWeightKg()))/\(String(format: "%.0f", trunk.capacityKg)) kg")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if !game.beaterAtGarage {
                Text("Trunk locked: the Daily Beater is parked at the B&B Parts pickup zone. Drive it back to the garage pad.")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if trunk.items.isEmpty {
                Text("The trunk is empty.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
            ForEach(trunk.items) { part in
                inventoryRow(part: part, location: .trunk)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func inventoryRow(part: CarPart, location: ItemLocation) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(partName(part))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: "%.1f kg", partMass(part)))
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 4)
            if location == .trunk {
                smallButton("To shelves", tint: .gray) { game.moveToShelves(uid: part.uid) }
            } else {
                smallButton("To trunk", tint: .gray) { game.moveToTrunk(uid: part.uid) }
            }
            smallButton("To hand", tint: .accentColor) { game.takeToHand(uid: part.uid) }
        }
        .padding(.vertical, 3)
    }

    private func smallButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .controlSize(.small)
    }
}

// MARK: - Jobs tab

struct JobsTabView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "ACTIVE JOB")
            if let job = game.jobs.activeJob {
                Text(job.title)
                    .font(.system(size: 14, weight: .heavy))
                Text(job.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                ProgressBar(fraction: job.target > 0 ? game.jobs.activeProgress / job.target : 0, color: .yellow)
                    .frame(height: 6)
                HStack {
                    Text(progressText(job))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text("Reward $\(game.jobs.reward(for: job, carID: game.selectedCar))")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.green)
                }
                Text(job.kind == .completeLap || job.kind == .distanceRun ? "Job progress resets when a drive ends or the job completes." : "Drive to the yellow pickup pad and stop inside it.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "ALL JOBS")
            ForEach(Array(game.jobs.jobs.enumerated()), id: \.offset) { pair in
                let active = game.jobs.activeJob?.id == pair.element.id
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: active ? "play.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(active ? Color.yellow : Color.white.opacity(0.4))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pair.element.title)
                            .font(.system(size: 11, weight: .bold))
                        Text(pair.element.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Text("$\(pair.element.reward)")
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.green)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(text: "STATS")
            Text("Jobs completed: \(game.jobs.state.jobsCompleted)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.8))
            Text("Total earned: $\(game.jobs.state.totalEarned)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.8))
            Text("Cash in hand: $\(game.cash)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func progressText(_ job: JobDefinition) -> String {
        switch job.kind {
        case .reachShop:
            return "Stop inside the yellow pickup box"
        case .completeLap:
            return "Laps \(Int(game.jobs.activeProgress)) / \(Int(job.target))"
        case .distanceRun:
            return "\(Int(game.jobs.activeProgress)) / \(Int(job.target)) m"
        }
    }
}

// MARK: - Shared bits

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(.white.opacity(0.55))
    }
}

struct FluidRow: View {
    let label: String
    let value: Double
    let capacity: Double
    let color: Color
    var unit: String = "L"

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 54, alignment: .leading)
            ProgressBar(fraction: capacity > 0 ? value / capacity : 0, color: color)
                .frame(height: 5)
            Text(String(format: "%.1f / %.1f %@", value, capacity, unit))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 96, alignment: .trailing)
        }
    }
}
