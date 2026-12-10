import Foundation
import Observation

@MainActor
@Observable
final class PurchaseStatusManager {
    static let shared = PurchaseStatusManager()

    private let premiumProductID: String?
    private let subscriptionProductID: String?
    private let loadEntitlements: @MainActor () async throws -> PurchaseEntitlements
    private let restore: @MainActor () async throws -> Void

    private(set) var hasPremium = false
    private(set) var isSubscribed = false
    private(set) var isRefreshing = false
    private(set) var lastRefreshError: Error?

    var isConfigured: Bool {
        premiumProductID != nil || subscriptionProductID != nil
    }

    init(
        premiumProductID: String? = nil,
        subscriptionProductID: String? = nil,
        loadEntitlements: @escaping @MainActor () async throws -> PurchaseEntitlements = {
            try await ReceiptValidator.shared.currentEntitlements()
        },
        restore: @escaping @MainActor () async throws -> Void = {
            try await ReceiptValidator.shared.restorePurchases()
        }
    ) {
        // Product identifiers must be supplied by the standalone app's configuration.
        self.premiumProductID = Self.configuredID(premiumProductID)
        self.subscriptionProductID = Self.configuredID(subscriptionProductID)
        self.loadEntitlements = loadEntitlements
        self.restore = restore
    }

    private static func configuredID(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, !value.hasPrefix("your_") else { return nil }
        return value
    }

    func updateStatus() async {
        await refresh(restorePurchases: false)
    }

    func restorePurchases() async {
        await refresh(restorePurchases: true)
    }

    private func refresh(restorePurchases: Bool) async {
        guard !isRefreshing else { return }
        guard isConfigured else {
            hasPremium = false
            isSubscribed = false
            lastRefreshError = PurchaseStatusError.notConfigured
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try Task.checkCancellation()
            if restorePurchases { try await restore() }
            try Task.checkCancellation()
            let entitlements = try await loadEntitlements()
            try Task.checkCancellation()
            hasPremium = premiumProductID.map(entitlements.purchasedProductIDs.contains) ?? false
            isSubscribed = subscriptionProductID.map(entitlements.subscriptionProductIDs.contains) ?? false
            lastRefreshError = nil
        } catch {
            // Do not silently replace a previously verified status after a network failure.
            lastRefreshError = error
        }
    }
}
