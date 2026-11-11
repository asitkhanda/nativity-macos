import StoreKit
import SwiftUI

/// One way to support the app: a one-time purchase, priced by the App Store in the person's own currency.
struct SupportTip: Identifiable {
    let id: String          // the product id in App Store Connect
    let icon: KubaiIcon
    let title: String
    /// Used only to put them in order and to show a stand-in price while testing without the App Store.
    let usd: Double
}

/// Support the app: consumable in-app purchases, so a person can give again whenever they like. They unlock nothing; every
/// feature stays free. The prices shown are the App Store's `displayPrice`, which is already in the person's own currency.
@MainActor @Observable
final class SupportStore {
    static let shared = SupportStore()

    static let tips: [SupportTip] = [
        SupportTip(id: "space.asit.nativity.support.coffee", icon: .tipCoffee, title: "Buy Me a Coffee", usd: 1.99),
        SupportTip(id: "space.asit.nativity.support.biriyani", icon: .tipMeal, title: "Buy Me a Biriyani", usd: 4.99),
        SupportTip(id: "space.asit.nativity.support.ride", icon: .tipRide, title: "Buy Me a Ride", usd: 14.99),
        SupportTip(id: "space.asit.nativity.support.cellular", icon: .tipPhone, title: "Pay My Cellular Bill", usd: 24.99),
        SupportTip(id: "space.asit.nativity.support.ai", icon: .tipAI, title: "Pay My AI Bill", usd: 49.99),
        SupportTip(id: "space.asit.nativity.support.lego", icon: .tipLego, title: "Buy Me a Lego Set", usd: 99.99),
    ]

    enum Load { case loading, ready, unavailable }

    private(set) var load: Load = .loading
    private(set) var products: [String: Product] = [:]
    /// The tip being bought right now.
    private(set) var buying: String?
    /// Set after a purchase went through, to say thank you.
    var thanked = false
    /// Set when something went wrong, in words for the person.
    var problem: String?

    @ObservationIgnored private var listener: Task<Void, Never>?
    #if DEBUG
    /// `-fakestore` shows the page with stand-in prices and a pretend purchase, to look at it without the App Store.
    private let fake = CommandLine.arguments.contains("-fakestore")
    #else
    private let fake = false
    #endif

    private init() {}

    /// Finishes purchases that completed outside the page, such as one approved later by a parent.
    func startListening() {
        guard listener == nil, !fake else { return }
        listener = Task {
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
            }
        }
    }

    func loadProducts() async {
        if fake { load = .ready; return }
        load = .loading
        do {
            let found = try await Product.products(for: Self.tips.map(\.id))
            products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
            load = products.isEmpty ? .unavailable : .ready
        } catch {
            load = .unavailable
        }
    }

    /// The price in the person's own currency, or a dash when it is not known.
    func price(of tip: SupportTip) -> String {
        if fake { return String(format: "$%.2f", tip.usd) }
        return products[tip.id]?.displayPrice ?? "–"
    }

    func canBuy(_ tip: SupportTip) -> Bool { fake || products[tip.id] != nil }

    func buy(_ tip: SupportTip) async {
        guard buying == nil else { return }
        buying = tip.id
        defer { buying = nil }
        if fake { try? await Task.sleep(for: .seconds(1)); thanked = true; return }
        guard let product = products[tip.id] else { problem = "That is not available right now."; return }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    thanked = true
                case .unverified:
                    problem = "The App Store could not confirm that purchase, so nothing was charged to you here. Please try again."
                }
            case .userCancelled:
                break
            case .pending:
                problem = "Your purchase is waiting for approval. It will go through once it is approved."
            @unknown default:
                break
            }
        } catch {
            problem = "The purchase could not be completed. Please try again."
        }
    }
}
