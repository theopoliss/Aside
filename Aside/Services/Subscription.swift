import Foundation
import Observation
import StoreKit
import UIKit

/// StoreKit supplies the localized offer and signed proofs. Only the server meters AI use.
@MainActor @Observable
final class Subscription {
    nonisolated static let productID = "com.theoluo.journal.plus.monthly"

    // A transaction can arrive after the purchase sheet or Settings has closed.
    // Share entitlement changes with any open Settings view, without persisting a flag.
    @Observable fileprivate final class Access {
        var active = false
        var message: String?
    }

    private static let access = Access()
    private var product: Product?
    private(set) var isBusy = false
    var price: String? { product?.displayPrice }
    var isSubscribed: Bool { Self.access.active }
    var message: String? {
        get { Self.access.message }
        set { Self.access.message = newValue }
    }

    func load() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        message = nil
        await Self.refreshAccess()
        do {
            let products = try await Product.products(for: [Self.productID])
            // The paywall describes a monthly plan. Don't sell a misconfigured period.
            product = products.first {
                $0.id == Self.productID && $0.type == .autoRenewable &&
                $0.subscription?.subscriptionPeriod.unit == .month &&
                $0.subscription?.subscriptionPeriod.value == 1
            }
        } catch {
            product = nil
        }
        if product == nil && !isSubscribed {
            message = "The App Store couldn’t load Aside Plus. Try again later."
        }
    }

    func purchase() async {
        guard !isBusy, !isSubscribed, let product else { return }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, transaction.productID == Self.productID else {
                    message = "The purchase couldn’t be verified. Try Restore Purchases."
                    return
                }
                await Self.deliver(transaction)
                if !isSubscribed {
                    message = "The subscription isn’t active yet. Try Restore Purchases."
                }
            case .pending:
                message = "Your purchase is awaiting approval."
            case .userCancelled:
                break
            @unknown default:
                message = "The App Store couldn’t confirm this purchase. Try Restore Purchases."
            }
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = "The App Store couldn’t complete this purchase. Try again later."
        }
    }

    /// Only invoke sync in response to an explicit Restore Purchases action.
    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            try await AppStore.sync()
            await Self.refreshAccess()
            message = isSubscribed ? "Aside Plus restored." : "No active Aside Plus subscription was found."
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = "The App Store couldn’t restore your purchases. Try again later."
        }
    }

    func manage() async {
        guard !isBusy else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil }) else {
            message = "You can manage Aside Plus in your Apple Account subscriptions."
            return
        }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            if let group = product?.subscription?.subscriptionGroupID {
                try await AppStore.showManageSubscriptions(in: scene, subscriptionGroupID: group)
            } else {
                try await AppStore.showManageSubscriptions(in: scene)
            }
            await Self.refreshAccess()
        } catch {
            message = "You can manage Aside Plus in your Apple Account subscriptions."
        }
    }

    /// Run for the lifetime of the app to handle renewals, refunds and deferred approvals.
    static func listen() async {
        for await result in StoreKit.Transaction.updates {
            guard case .verified(let transaction) = result, transaction.productID == productID else { continue }
            await deliver(transaction)
        }
    }

    private static func deliver(_ transaction: StoreKit.Transaction) async {
        // A late update for a previous billing period must not overwrite a newer one.
        await refreshAccess()
        access.message = nil
        await transaction.finish()
    }

    private static func refreshAccess() async {
        access.active = await currentPlan() != nil
    }

    private nonisolated static func currentPlan() async -> (transaction: StoreKit.Transaction, proof: String)? {
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == productID, transaction.productType == .autoRenewable,
                  !transaction.isUpgraded, transaction.revocationDate == nil,
                  let expiration = transaction.expirationDate, expiration > .now else { continue }
            return (transaction, result.jwsRepresentation)
        }
        return nil
    }

    /// For requests to Aside's server only. Do not persist or log these signed values.
    nonisolated static func signedHeaders() async throws -> [String: String] {
        let result = try await AppTransaction.shared
        guard case .verified(let app) = result, !app.appTransactionID.isEmpty else {
            throw AppError(message: "The App Store couldn’t verify this app. Check your Apple Account and try again.")
        }
        var headers = ["X-Aside-App": result.jwsRepresentation]
        if let plan = await currentPlan() {
            guard plan.transaction.appTransactionID == app.appTransactionID,
                  plan.transaction.appBundleID == app.bundleID,
                  plan.transaction.environment == app.environment else {
                throw AppError(message: "Aside Plus couldn’t verify your purchase. Try Restore Purchases.")
            }
            headers["X-Aside-Subscription"] = plan.proof
        }
        return headers
    }
}
