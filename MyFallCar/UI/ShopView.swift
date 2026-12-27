import SwiftUI
import MyFallCarCore

/// Parts shop. Bought parts go to the Daily Beater trunk when the beater is parked at the
/// shop pickup zone; otherwise they are delivered to the garage shelves. Fluids add to
/// the garage fluid stock.
struct ShopView: View {
    @EnvironmentObject private var game: GameState
    @State private var selectedCategory: String = "All"

    private var allItems: [ShopItem] {
        return ShopService.catalogItems(catalog: game.catalog)
    }

    private var categories: [String] {
        var seen: [String] = ["All"]
        for item in allItems where !seen.contains(item.category) {
            seen.append(item.category)
        }
        return seen
    }

    private var visibleItems: [ShopItem] {
        if selectedCategory == "All" { return allItems }
        return allItems.filter { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "B&B PARTS SHOP")
            Text("Cash: $\(game.cash)")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundStyle(.green)
            deliveryNote
            categoryChips
        }

        ForEach(visibleItems) { item in
            itemRow(item)
        }
    }

    private var deliveryNote: some View {
        let text: String
        let color: Color
        if game.beaterParkedAtShop {
            text = "Delivery: the Daily Beater is at the pickup zone, so parts go into its trunk. Drive back to the garage to open the trunk."
            color = .yellow
        } else {
            text = "Delivery: parts go to the garage shelves. Park the beater at the yellow pickup pad to load parts into its trunk instead."
            color = .white.opacity(0.6)
        }
        return Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(selectedCategory == category ? Color.white : Color.white.opacity(0.65))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(selectedCategory == category ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func itemRow(_ item: ShopItem) -> some View {
        let affordable = game.cash >= item.price
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                Text("$\(item.price)")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(affordable ? Color.green : Color.red.opacity(0.85))
            }
            Text(item.detail)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(item.category)
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button {
                    game.buy(item)
                } label: {
                    Label("Buy", systemImage: "cart.badge.plus")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(affordable ? .green : .gray)
                .controlSize(.small)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
