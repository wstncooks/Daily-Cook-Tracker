import StoreKit
import SwiftUI

/// Shows the app once there is an active subscription, and the offer until then.
struct Gate<Content: View>: View {
    @ViewBuilder var content: Content
    private var subscription = Subscription.shared
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        switch subscription.access {
        case .open: content
        case .locked: PaywallView().modifier(AppLook())
        case .checking: Rectangle().fill(.page).ignoresSafeArea().modifier(AppLook())
        }
    }
}

enum Links {
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://github.com/wstncooks/daily-cook-tracker/blob/claude/gracious-darwin-39d6y5/Dayflow/PRIVACY.md")!
    static let manage = URL(string: "https://apps.apple.com/account/subscriptions")!
}

struct PaywallView: View {
    private var store = Subscription.shared
    private let features = [("calendar", "Your calendars and tasks on one timeline"), ("sparkles", "Plan my day, focus sessions, quests and badges"),
                            ("creditcard", "Spending, budgets and Back Tap logging"), ("macbook.and.iphone", "iPhone and Mac, synced through iCloud")]
    private var title: String {
        if let days = store.trialDays { return "Start \(days)-day free trial" }
        return store.product.map { "Subscribe for \($0.displayPrice) a month" } ?? "Subscribe"
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dayflow").font(.largeTitle.weight(.bold))
                    Text("Plan the day, finish it, and know what it cost.").font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(features, id: \.1) { f in
                        HStack(spacing: 14) { Image(systemName: f.0).font(.title3).frame(width: 30); Text(f.1).fixedSize(horizontal: false, vertical: true) }
                    }
                }
                VStack(spacing: 12) {
                    if let days = store.trialDays, let price = store.product?.displayPrice {
                        Text("\(days) days free, then \(price) a month").font(.title3.weight(.semibold)).multilineTextAlignment(.center).accessibilityIdentifier("trial-terms")
                    }
                    Button { Task { await store.subscribe() } } label: {
                        ZStack {
                            if store.isBusy { ProgressView().tint(Theme.onAccent) }
                            Text(title).opacity(store.isBusy ? 0 : 1)
                        }
                        .font(.headline).foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity).frame(height: 52)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain).disabled(store.isBusy).accessibilityIdentifier("subscribe")
                    Button("Restore purchase") { Task { await store.restore() } }.buttonStyle(.plain).font(.subheadline.weight(.medium)).disabled(store.isBusy)
                    if let problem = store.problem { Text(problem).font(.footnote).multilineTextAlignment(.center) }
                    Text(store.trialDays == nil ? "Renews every month until you cancel. Cancel any time in your App Store account, at least a day before it renews."
                         : "You pay nothing today. When the trial ends, it renews every month until you cancel. Cancel in your App Store account at least a day before the trial ends and you won't be charged.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 20) { Link("Terms", destination: Links.terms); Link("Privacy", destination: Links.privacy) }.font(.caption.weight(.medium)).tint(Theme.accent)
                }
            }
            .padding(28).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .background(.page)
        .task { await store.loadProduct() }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}
