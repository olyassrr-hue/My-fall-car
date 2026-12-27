import Foundation

public enum InventoryError: Error, LocalizedError, Equatable {
    case partNotFound
    case handFull
    case handEmpty
    case trunkFull
    case shelvesFull
    case beaterNotAtGarage
    case cannotPlaceInHand

    public var errorDescription: String? {
        switch self {
        case .partNotFound: return "That part is no longer in your inventory"
        case .handFull: return "Your hands are full. Put the held part down first."
        case .handEmpty: return "You are not holding a part"
        case .trunkFull: return "The Daily Beater trunk is full (weight or slot limit)"
        case .shelvesFull: return "The garage shelves are full"
        case .beaterNotAtGarage: return "The Daily Beater is not at the garage. Bring it back to open the trunk."
        case .cannotPlaceInHand: return "That cannot go in your hand"
        }
    }
}

/// Inventory for the garage shelves, the single-slot player hand and the Daily Beater trunk.
/// Moving parts into or out of the trunk requires the Daily Beater to be at the garage.
public final class InventoryAndTrunk {
    public let catalog: PartCatalog

    public var shelves: InventoryContainer
    public var hand: [CarPart]
    public var trunk: InventoryContainer
    public var fluidStock: [FluidType: Double]

    public static let maxHandItems = 1

    public init(catalog: PartCatalog, shelves: InventoryContainer, hand: [CarPart], trunk: InventoryContainer, fluidStock: [FluidType: Double]) {
        self.catalog = catalog
        self.shelves = shelves
        self.hand = hand
        self.trunk = trunk
        // Keep every fluid key present, even when a save file is missing one.
        var stock: [FluidType: Double] = [:]
        for fluid in FluidType.allCases {
            stock[fluid] = max(0.0, fluidStock[fluid] ?? 0.0)
        }
        self.fluidStock = stock
    }

    // MARK: Lookup

    public func location(of uid: UUID) -> ItemLocation? {
        if hand.contains(where: { $0.uid == uid }) { return .hand }
        if shelves.items.contains(where: { $0.uid == uid }) { return .shelves }
        if trunk.items.contains(where: { $0.uid == uid }) { return .trunk }
        return nil
    }

    public func item(uid: UUID) -> CarPart? {
        if let part = hand.first(where: { $0.uid == uid }) { return part }
        if let part = shelves.items.first(where: { $0.uid == uid }) { return part }
        if let part = trunk.items.first(where: { $0.uid == uid }) { return part }
        return nil
    }

    public var heldPart: CarPart? { hand.first }

    public func shelfWeightKg() -> Double { shelves.weightKg(catalog: catalog) }
    public func trunkWeightKg() -> Double { trunk.weightKg(catalog: catalog) }

    public func canAddToTrunk(_ part: CarPart) -> Bool {
        return trunk.canFit(part, catalog: catalog)
    }

    public func canAddToShelves(_ part: CarPart) -> Bool {
        return shelves.canFit(part, catalog: catalog)
    }

    /// Removes a specific part wherever it is, without any capacity checks.
    @discardableResult
    public func extract(uid: UUID) -> CarPart? {
        if let index = hand.firstIndex(where: { $0.uid == uid }) {
            return hand.remove(at: index)
        }
        if let index = shelves.items.firstIndex(where: { $0.uid == uid }) {
            return shelves.items.remove(at: index)
        }
        if let index = trunk.items.firstIndex(where: { $0.uid == uid }) {
            return trunk.items.remove(at: index)
        }
        return nil
    }

    // MARK: Moving parts

    @discardableResult
    public func move(uid: UUID, to target: ItemLocation, beaterAtGarage: Bool = true) throws -> CarPart {
        guard let part = item(uid: uid), let source = location(of: uid) else {
            throw InventoryError.partNotFound
        }
        if source == target { return part }

        let touchesTrunk = source == .trunk || target == .trunk
        if touchesTrunk && !beaterAtGarage {
            throw InventoryError.beaterNotAtGarage
        }

        switch target {
        case .hand:
            if hand.count >= InventoryAndTrunk.maxHandItems { throw InventoryError.handFull }
        case .trunk:
            if !trunk.canFit(part, catalog: catalog) { throw InventoryError.trunkFull }
        case .shelves:
            if !shelves.canFit(part, catalog: catalog) { throw InventoryError.shelvesFull }
        }

        guard let extracted = extract(uid: uid) else { throw InventoryError.partNotFound }
        switch target {
        case .hand: hand.append(extracted)
        case .shelves: shelves.items.append(extracted)
        case .trunk: trunk.items.append(extracted)
        }
        return extracted
    }

    @discardableResult
    public func takeToHand(uid: UUID, beaterAtGarage: Bool = true) throws -> CarPart {
        return try move(uid: uid, to: .hand, beaterAtGarage: beaterAtGarage)
    }

    @discardableResult
    public func putHeldOnShelves() throws -> CarPart {
        guard let held = heldPart else { throw InventoryError.handEmpty }
        return try move(uid: held.uid, to: .shelves)
    }

    @discardableResult
    public func putHeldInTrunk(beaterAtGarage: Bool = true) throws -> CarPart {
        guard let held = heldPart else { throw InventoryError.handEmpty }
        return try move(uid: held.uid, to: .trunk, beaterAtGarage: beaterAtGarage)
    }

    /// Unloads a part from the Daily Beater trunk at the garage, either into the player's
    /// hand (to install straight onto the Project Car) or onto the shelves.
    @discardableResult
    public func unloadFromTrunk(uid: UUID, to target: ItemLocation, beaterAtGarage: Bool = true) throws -> CarPart {
        guard location(of: uid) == .trunk else { throw InventoryError.partNotFound }
        if target == .trunk { throw InventoryError.cannotPlaceInHand }
        return try move(uid: uid, to: target, beaterAtGarage: beaterAtGarage)
    }

    /// Empties the trunk onto the shelves as far as they have room.
    @discardableResult
    public func unloadAllFromTrunkToShelves(beaterAtGarage: Bool = true) throws -> [CarPart] {
        guard beaterAtGarage else { throw InventoryError.beaterNotAtGarage }
        var moved: [CarPart] = []
        let uids = trunk.items.map { $0.uid }
        for uid in uids {
            guard let part = trunk.items.first(where: { $0.uid == uid }) else { continue }
            guard shelves.canFit(part, catalog: catalog) else { throw InventoryError.shelvesFull }
            if let extracted = extract(uid: uid) {
                shelves.items.append(extracted)
                moved.append(extracted)
            }
        }
        return moved
    }

    // MARK: Adding parts (shop, starter parts)

    public func addToShelves(_ part: CarPart) throws {
        guard shelves.canFit(part, catalog: catalog) else { throw InventoryError.shelvesFull }
        shelves.items.append(part)
    }

    /// Shop delivery into the Daily Beater trunk. Does not require the beater at the garage,
    /// because the shop loads the part while the beater is parked at the pickup zone.
    public func addToTrunk(_ part: CarPart) throws {
        guard trunk.canFit(part, catalog: catalog) else { throw InventoryError.trunkFull }
        trunk.items.append(part)
    }

    /// Removes a part from the hand after it has been installed on a car.
    @discardableResult
    public func removeFromHand(uid: UUID) -> CarPart? {
        guard let index = hand.firstIndex(where: { $0.uid == uid }) else { return nil }
        return hand.remove(at: index)
    }

    // MARK: Fluid stock

    public func addFluidStock(_ fluid: FluidType, liters: Double) {
        fluidStock[fluid] = max(0.0, (fluidStock[fluid] ?? 0.0) + max(0.0, liters))
    }

    public func stock(of fluid: FluidType) -> Double {
        return fluidStock[fluid] ?? 0.0
    }

    /// Takes up to `liters` from stock. Returns how many liters were available and taken.
    @discardableResult
    public func consumeFluidStock(_ fluid: FluidType, upTo liters: Double) -> Double {
        let available = max(0.0, fluidStock[fluid] ?? 0.0)
        let taken = min(available, max(0.0, liters))
        fluidStock[fluid] = available - taken
        return taken
    }
}
