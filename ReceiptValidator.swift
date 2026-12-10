import Foundation
import StoreKit

struct PurchaseEntitlements: Sendable, Equatable {
    var purchasedProductIDs: Set<String> = []
    var subscriptionProductIDs: Set<String> = []
}

enum PurchaseStatusError: LocalizedError {
    case notConfigured
    case unsupportedHost

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Purchases are not configured for this build."
        case .unsupportedHost:
            return "App Store purchases require a standalone app, rather than a System Settings plug-in."
        }
    }
}

/// Reads StoreKit-verified entitlements for a standalone app. Never reads the
/// System Settings host's receipt when this code is loaded in a plug-in.
@MainActor
final class ReceiptValidator {
    static let shared = ReceiptValidator()

    private func validateHost() throws {
        guard Bundle(for: ReceiptValidator.self).bundleURL == Bundle.main.bundleURL,
              Bundle.main.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL" else {
            throw PurchaseStatusError.unsupportedHost
        }
    }

    func currentEntitlements() async throws -> PurchaseEntitlements {
        try validateHost()
        var entitlements = PurchaseEntitlements()
        for await result in Transaction.currentEntitlements {
            // Unverified, refunded and revoked transactions never unlock features.
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil else { continue }
            switch transaction.productType {
            case .nonConsumable:
                entitlements.purchasedProductIDs.insert(transaction.productID)
            case .autoRenewable:
                // currentEntitlements also includes subscriptions in their grace period.
                entitlements.subscriptionProductIDs.insert(transaction.productID)
            default:
                // Non-renewing subscriptions require a product-specific duration policy.
                // Do not accidentally grant permanent access to a finished subscription.
                continue
            }
        }
        return entitlements
    }

    /// Call only from an explicit Restore Purchases action; StoreKit may authenticate.
    func restorePurchases() async throws {
        try validateHost()
        try await AppStore.sync()
    }
}
