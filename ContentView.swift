import SwiftUI

/// Optional standalone-app account screen. The preference pane uses AppKit.
struct ContentView: View {
    @State private var purchaseStatus = PurchaseStatusManager.shared

    var body: some View {
        NavigationStack {
            List {
                if purchaseStatus.isConfigured {
                    Section("Premium Features") {
                        Text(purchaseStatus.hasPremium ? "Premium feature unlocked" : "Premium content is locked")
                    }
                    Section("Subscription Features") {
                        Text(purchaseStatus.isSubscribed ? "Active subscription" : "No active subscription")
                    }
                    Section {
                        Button("Refresh Purchase Status") {
                            Task { await purchaseStatus.updateStatus() }
                        }
                        Button("Restore Purchases") {
                            Task { await purchaseStatus.restorePurchases() }
                        }
                        if purchaseStatus.isRefreshing {
                            ProgressView("Refreshing purchases…")
                        }
                    }
                    .disabled(purchaseStatus.isRefreshing)
                } else {
                    Text("Purchases are not configured for this build.")
                }
                if let error = purchaseStatus.lastRefreshError {
                    Text(error.localizedDescription)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Account & Purchases")
            .task {
                if purchaseStatus.isConfigured { await purchaseStatus.updateStatus() }
            }
        }
    }
}

#Preview {
    ContentView()
}
