import Foundation
import Testing
@testable import PurchaseLogic

@MainActor
private final class EntitlementFixture {
    var snapshot = PurchaseEntitlements(purchasedProductIDs: ["premium"], subscriptionProductIDs: ["subscription"])
    var fails = false
    var loads = 0
    var continuation: CheckedContinuation<PurchaseEntitlements, Error>?
}

@MainActor
struct PurchaseStatusTests {
    @Test func missingConfigurationDoesNotContactStoreKit() async {
        var calls = 0
        let status = PurchaseStatusManager(loadEntitlements: { calls += 1; return PurchaseEntitlements() })
        await status.updateStatus()
        #expect(!status.isConfigured)
        #expect(calls == 0)
        #expect(status.lastRefreshError != nil)
    }

    @Test func verifiedStatusUpdatesAndRevocationRemovesAccess() async {
        let fixture = EntitlementFixture()
        let status = PurchaseStatusManager(premiumProductID: "premium", subscriptionProductID: "subscription", loadEntitlements: { fixture.snapshot })
        await status.updateStatus()
        #expect(status.hasPremium && status.isSubscribed)
        fixture.snapshot = PurchaseEntitlements()
        await status.updateStatus()
        #expect(!status.hasPremium && !status.isSubscribed)
    }

    @Test func loadFailureKeepsLastVerifiedStatusAndReportsError() async {
        let fixture = EntitlementFixture()
        let status = PurchaseStatusManager(premiumProductID: "premium", subscriptionProductID: "subscription", loadEntitlements: {
            if fixture.fails { throw URLError(.notConnectedToInternet) }
            return PurchaseEntitlements(purchasedProductIDs: ["premium"])
        })
        await status.updateStatus()
        fixture.fails = true
        await status.updateStatus()
        #expect(status.hasPremium)
        #expect(status.lastRefreshError != nil)
        #expect(!status.isRefreshing)
    }

    @Test func onlyExplicitRestoreRequestsSynchronization() async {
        var restoreCalls = 0
        let status = PurchaseStatusManager(premiumProductID: "premium", subscriptionProductID: "subscription", loadEntitlements: { PurchaseEntitlements() }, restore: { restoreCalls += 1 })
        await status.updateStatus()
        #expect(restoreCalls == 0)
        await status.restorePurchases()
        #expect(restoreCalls == 1)
    }

    @Test func restoreCancellationReportsErrorWithoutLoadingNewStatus() async {
        var loads = 0
        let status = PurchaseStatusManager(premiumProductID: "premium", subscriptionProductID: "subscription", loadEntitlements: { loads += 1; return PurchaseEntitlements() }, restore: { throw CancellationError() })
        await status.restorePurchases()
        #expect(loads == 0)
        #expect(status.lastRefreshError is CancellationError)
        #expect(!status.isRefreshing)
    }

    @Test func nonAppHostCannotReadSystemSettingsPurchases() async {
        await #expect(throws: PurchaseStatusError.self) {
            try await ReceiptValidator.shared.currentEntitlements()
        }
    }
    @Test func concurrentRefreshDoesNotDuplicateStoreRequests() async {
        let fixture = EntitlementFixture()
        let status = PurchaseStatusManager(premiumProductID: "premium", subscriptionProductID: "subscription", loadEntitlements: {
            fixture.loads += 1
            return try await withCheckedThrowingContinuation { fixture.continuation = $0 }
        })
        let first = Task { await status.updateStatus() }
        while fixture.continuation == nil { await Task.yield() }
        await status.updateStatus()
        #expect(fixture.loads == 1)
        fixture.continuation?.resume(returning: PurchaseEntitlements())
        await first.value
        #expect(!status.isRefreshing)
    }

    @Test func placeholderIdentifiersAreRejected() async {
        let status = PurchaseStatusManager(premiumProductID: "your_product_id", subscriptionProductID: "your_subscription_id")
        #expect(!status.isConfigured)
        await status.updateStatus()
        #expect(status.lastRefreshError != nil)
    }

    @Test func oneProductConfigurationCanBeUsedIndependently() async {
        let premiumOnly = PurchaseStatusManager(premiumProductID: "premium", loadEntitlements: {
            PurchaseEntitlements(purchasedProductIDs: ["premium"])
        })
        await premiumOnly.updateStatus()
        #expect(premiumOnly.isConfigured && premiumOnly.hasPremium && !premiumOnly.isSubscribed)
        let subscriptionOnly = PurchaseStatusManager(subscriptionProductID: "subscription", loadEntitlements: {
            PurchaseEntitlements(subscriptionProductIDs: ["subscription"])
        })
        await subscriptionOnly.updateStatus()
        #expect(subscriptionOnly.isConfigured && subscriptionOnly.isSubscribed && !subscriptionOnly.hasPremium)
    }

    @Test func cancelledRefreshCannotPublishLateEntitlements() async {
        let fixture = EntitlementFixture()
        let status = PurchaseStatusManager(premiumProductID: "premium", loadEntitlements: {
            try await withCheckedThrowingContinuation { fixture.continuation = $0 }
        })
        let request = Task { await status.updateStatus() }
        while fixture.continuation == nil { await Task.yield() }
        request.cancel()
        fixture.continuation?.resume(returning: PurchaseEntitlements(purchasedProductIDs: ["premium"]))
        await request.value
        #expect(!status.hasPremium && !status.isRefreshing)
        #expect(status.lastRefreshError is CancellationError)
    }

}
