import Foundation

/// Parts shop catalogue and purchase logic. Bought parts go straight into the Daily Beater
/// trunk when it is parked at the shop pickup zone, otherwise they are delivered to the
/// garage shelves.
public enum ShopService {
    public static let oilCanLiters: Double = 1.0
    public static let coolantJugLiters: Double = 1.0
    public static let fuelJerrycanLiters: Double = 5.0

    public static func catalogItems(catalog: PartCatalog) -> [ShopItem] {
        var items: [ShopItem] = []

        let fluids: [ShopItem] = [
            ShopItem(id: "fluid:oil", name: "Oil Can (1 L)", detail: "Pours 1 L of engine oil from the garage stock.", price: 12, kind: .fluid(.oil, liters: oilCanLiters), category: "Fluids"),
            ShopItem(id: "fluid:coolant", name: "Coolant Jug (1 L)", detail: "Pours 1 L of coolant from the garage stock.", price: 10, kind: .fluid(.coolant, liters: coolantJugLiters), category: "Fluids"),
            ShopItem(id: "fluid:fuel", name: "Fuel Jerrycan (5 L)", detail: "Pours 5 L of fuel from the garage stock.", price: 18, kind: .fluid(.fuel, liters: fuelJerrycanLiters), category: "Fluids")
        ]
        items.append(contentsOf: fluids)

        let categoryOrder: [PartCategory] = [.engine, .cooling, .electrical, .fuel, .drivetrain, .suspension, .wheels, .upgrade]
        for category in categoryOrder {
            let parts = catalog.all
                .filter { $0.category == category }
                .sorted { $0.name < $1.name }
            for definition in parts {
                let upgradeTag = definition.upgradeOf == nil ? "" : " Upgrade. Fits the \(catalog.canonicalID(definition.id).rawValue.replacingOccurrences(of: "_", with: " ")) slot."
                items.append(ShopItem(
                    id: "part:\(definition.id.rawValue)",
                    name: definition.name,
                    detail: "\(definition.summary)\(upgradeTag) \(String(format: "%.1f", definition.massKg)) kg.",
                    price: definition.price,
                    kind: .part(definition.id),
                    category: category.displayName
                ))
            }
        }
        return items
    }

    public static func item(id: String, catalog: PartCatalog) -> ShopItem? {
        return catalogItems(catalog: catalog).first { $0.id == id }
    }

    /// Attempts to buy an item. Cash is only spent when the purchase succeeds.
    @discardableResult
    public static func purchase(item: ShopItem, cash: inout Int, inventory: InventoryAndTrunk, deliverToTrunk: Bool) -> PurchaseOutcome {
        guard item.price >= 0 else { return .unknownItem }
        guard cash >= item.price else { return .insufficientCash }

        switch item.kind {
        case .fluid(let fluid, let liters):
            inventory.addFluidStock(fluid, liters: liters)
            cash -= item.price
            return .boughtFluid(fluid, liters: liters)

        case .part(let partID):
            let part = CarPart.new(partID: partID, catalog: inventory.catalog)
            if deliverToTrunk {
                guard inventory.canAddToTrunk(part) else { return .trunkFull }
                do {
                    try inventory.addToTrunk(part)
                    cash -= item.price
                    return .boughtPartToTrunk(part)
                } catch {
                    return .trunkFull
                }
            } else {
                guard inventory.canAddToShelves(part) else { return .shelvesFull }
                do {
                    try inventory.addToShelves(part)
                    cash -= item.price
                    return .boughtPartToShelves(part)
                } catch {
                    return .shelvesFull
                }
            }
        }
    }
}
