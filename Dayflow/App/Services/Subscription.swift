import Observation
import StoreKit

/// The one subscription that opens Dayflow. The App Store holds the record, so a purchase on iPhone also opens the Mac app.
@MainActor @Observable
final class Subscription {
    static let shared = Subscription()
    nonisolated static let productID = "com.wstncooks.dayflow.monthly"

    enum Access { case checking, open, locked }
    private(set) var access = Access.checking
    private(set) var product: Product?
    /// Length of the free trial in days. nil once this Apple Account has used it.
    private(set) var trialDays: Int?
    private(set) var isBusy = false
    var problem: String?
    @ObservationIgnored private var updates: Task<Void, Never>?

    /// The Mac build shared outside the App Store can't take App Store payments, so it stays open.
    nonisolated static var needsPurchase: Bool {
        #if DIRECT_DOWNLOAD
        return false
        #elseif DEBUG
        return !Demo.isOn || Demo.testsPurchase
        #else
        return true
        #endif
    }

    private init() {
        guard Self.needsPurchase else { access = .open; return }
        // Renewals, refunds and purchases made on another device.
        updates = Task { [weak self] in
            for await change in Transaction.updates {
                if case .verified(let t) = change { await t.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh(); await loadProduct() }
    }

    /// Works offline: StoreKit keeps the signed record on the device.
    static func isActive() async -> Bool {
        guard needsPurchase else { return true }
        for await entry in Transaction.currentEntitlements {
            if case .verified(let t) = entry, t.productID == productID, t.revocationDate == nil { return true }
        }
        return false
    }

    func refresh() async {
        access = await Self.isActive() ? .open : .locked
        // Someone whose subscription has ended has already had the trial.
        if access == .locked { await checkTrial() }
    }

    func loadProduct() async {
        guard product == nil else { return }
        product = try? await Product.products(for: [Self.productID]).first
        await checkTrial()
        problem = product == nil ? "Couldn't reach the App Store. Check your connection and try again." : nil
    }

    private func checkTrial() async {
        trialDays = nil
        guard let plan = product?.subscription, let offer = plan.introductoryOffer, offer.paymentMode == .freeTrial, await plan.isEligibleForIntroOffer else { return }
        switch offer.period.unit {
        case .day: trialDays = offer.period.value
        case .week: trialDays = offer.period.value * 7
        case .month: trialDays = offer.period.value * 30
        case .year: trialDays = offer.period.value * 365
        @unknown default: break
        }
    }

    func subscribe() async {
        await loadProduct()
        guard let product else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let t)): await t.finish(); await refresh()
            case .success(.unverified): problem = "The App Store couldn't confirm that purchase. You can try Restore purchase."
            case .pending: problem = "Waiting for approval. Dayflow opens as soon as it comes through."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { problem = error.localizedDescription }
    }

    func restore() async {
        isBusy = true
        defer { isBusy = false }
        do { try await AppStore.sync() } catch { return }
        await refresh()
        if access == .locked { problem = "No active subscription on this Apple Account." }
    }
}
