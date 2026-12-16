#if targetEnvironment(simulator)
import Foundation
import StoreKitTest
import Testing
@testable import Aside

@MainActor
struct SubscriptionTests {
    @Test func monthlyPurchaseAndExpiry() async throws {
        // Use the checked-in local catalog only. SKTestSession must initialize
        // before any purchase is attempted and simulator proofs never authorize AI.
        let catalog = URL(filePath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "store/Aside.storekit")
        let session = try SKTestSession(contentsOf: catalog)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions() }
        let plan = Subscription()
        await plan.load()
        try #require(plan.price != nil)
        #expect(!plan.isSubscribed)
        await plan.purchase()
        #expect(plan.isSubscribed)
        try session.expireSubscription(productIdentifier: Subscription.productID)
        // StoreKit broadcasts entitlement changes asynchronously.
        for _ in 0..<12 where plan.isSubscribed {
            try await Task.sleep(for: .milliseconds(350))
            await plan.load()
        }
        #expect(!plan.isSubscribed)
    }
}
#endif
