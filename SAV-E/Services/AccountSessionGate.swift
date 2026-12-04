import Combine
import Foundation

protocol AccountStatusProviding {
    func fetchAccountStatus(storedAccountRef: String?) async throws -> AccountStatusResponse
    func confirmAccount(expectedAccountRef: String) async throws -> AccountStatusResponse
}

protocol AccountReferenceStoring {
    func load() throws -> String?
    func save(_ accountRef: String) throws
    func clear() throws
}

protocol AccountVerifiedOwnerStoring {
    func confirmedOwner() -> String?
    func saveConfirmedOwner(_ userId: String)
    func unverifiedInteractiveOwner() -> String?
    func markUnverifiedInteractiveOwner(_ userId: String?)
    func isOfflineEligibilityRevoked() -> Bool
    func revokeOfflineEligibility()
    func restoreOfflineEligibility()
    func clear()
}

final class UserDefaultsAccountVerifiedOwnerStore: AccountVerifiedOwnerStoring {
    static let shared = UserDefaultsAccountVerifiedOwnerStore()

    private let defaults: UserDefaults
    private let confirmedOwnerKey = "save.accountGate.confirmedOwner.v1"
    private let unverifiedInteractiveOwnerKey = "save.accountGate.unverifiedInteractiveOwner.v1"
    private let offlineEligibilityRevokedKey = "save.accountGate.offlineEligibilityRevoked.v1"

    init(defaults: UserDefaults = UserDefaults(suiteName: SAVEProductionConfig.appGroupSuiteName) ?? .standard) {
        self.defaults = defaults
    }

    func confirmedOwner() -> String? {
        guard let value = defaults.string(forKey: confirmedOwnerKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    func saveConfirmedOwner(_ userId: String) {
        let trimmed = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        defaults.set(trimmed, forKey: confirmedOwnerKey)
        defaults.removeObject(forKey: unverifiedInteractiveOwnerKey)
        defaults.removeObject(forKey: offlineEligibilityRevokedKey)
    }

    func unverifiedInteractiveOwner() -> String? {
        guard let value = defaults.string(forKey: unverifiedInteractiveOwnerKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    func markUnverifiedInteractiveOwner(_ userId: String?) {
        let trimmed = userId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: unverifiedInteractiveOwnerKey)
        } else {
            defaults.set(trimmed, forKey: unverifiedInteractiveOwnerKey)
        }
    }

    func isOfflineEligibilityRevoked() -> Bool {
        defaults.bool(forKey: offlineEligibilityRevokedKey)
    }

    func revokeOfflineEligibility() {
        defaults.removeObject(forKey: confirmedOwnerKey)
        defaults.set(true, forKey: offlineEligibilityRevokedKey)
    }

    func restoreOfflineEligibility() {
        defaults.removeObject(forKey: offlineEligibilityRevokedKey)
    }

    func clear() {
        defaults.removeObject(forKey: confirmedOwnerKey)
        defaults.removeObject(forKey: unverifiedInteractiveOwnerKey)
        defaults.removeObject(forKey: offlineEligibilityRevokedKey)
    }
}

/// Preserves underlying offline/timeout `URLError`s when Privy cannot refresh an
/// expired JWT without connectivity (e.g. Mainland China without VPN), instead of
/// letting `SupabaseService` collapse token-refresh transport errors into `.notAuthenticated`.
struct OfflineAwareAccountStatusProvider: AccountStatusProviding {
    let base: SupabaseService

    init(base: SupabaseService = .shared) {
        self.base = base
    }

    func fetchAccountStatus(storedAccountRef: String?) async throws -> AccountStatusResponse {
        if base.isConfigured {
            do {
                _ = try await PrivyAuthService.shared.accessToken()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if AccountSessionGate.isOfflineOrTimeoutError(error) {
                    throw SupabaseError.networkError(error)
                }
            }
        }
        return try await base.fetchAccountStatus(storedAccountRef: storedAccountRef)
    }

    func confirmAccount(expectedAccountRef: String) async throws -> AccountStatusResponse {
        try await base.confirmAccount(expectedAccountRef: expectedAccountRef)
    }
}

enum AccountGateState: Equatable {
    case idle
    case verifying
    case verified(sessionGeneration: Int)
    case accountNeedsConfirmation(AccountConfirmationKind)
    case recoveryNeeded(AccountRecoveryReason)
    case reauthenticationRequired
    case unavailable
}

@MainActor
final class AccountSessionGate: ObservableObject {
    @Published private(set) var state: AccountGateState = .idle

    private let statusProvider: AccountStatusProviding
    private let referenceStore: AccountReferenceStoring
    private let verifiedOwnerStore: AccountVerifiedOwnerStoring
    private var verificationRevision = 0
    private var pendingConfirmation: PendingAccountConfirmation?

    private struct PendingAccountConfirmation: Equatable {
        let accountRef: String
        let sessionGeneration: Int
        let verificationRevision: Int
        let kind: AccountConfirmationKind
        let userId: String?
    }

    init(
        statusProvider: AccountStatusProviding = OfflineAwareAccountStatusProvider(),
        referenceStore: AccountReferenceStoring = KeychainAccountReferenceStore.shared,
        verifiedOwnerStore: AccountVerifiedOwnerStoring = UserDefaultsAccountVerifiedOwnerStore.shared
    ) {
        self.statusProvider = statusProvider
        self.referenceStore = referenceStore
        self.verifiedOwnerStore = verifiedOwnerStore
    }

    func verify(
        sessionGeneration: Int,
        sessionOrigin: AccountSessionOrigin,
        reviewerDemo: Bool,
        currentUserId: String? = nil
    ) async {
        verificationRevision += 1
        let revision = verificationRevision
        pendingConfirmation = nil
        state = .verifying

        if reviewerDemo {
            state = .verified(sessionGeneration: sessionGeneration)
            return
        }

        let normalizedUserId = currentUserId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if sessionOrigin == .interactive, let normalizedUserId, !normalizedUserId.isEmpty {
            if verifiedOwnerStore.confirmedOwner() != normalizedUserId {
                verifiedOwnerStore.markUnverifiedInteractiveOwner(normalizedUserId)
            }
        }

        let storedAccountRef: String?
        do {
            storedAccountRef = try referenceStore.load()
        } catch {
            pendingConfirmation = nil
            state = .unavailable
            return
        }

        do {
            let status = try await statusProvider.fetchAccountStatus(storedAccountRef: storedAccountRef)
            guard revision == verificationRevision, !Task.isCancelled else { return }
            let decision = AccountGatePolicy.decide(
                status: status,
                storedAccountRef: storedAccountRef,
                sessionOrigin: sessionOrigin
            )
            try apply(
                decision,
                sessionGeneration: sessionGeneration,
                revision: revision,
                currentUserId: currentUserId
            )
        } catch is CancellationError {
            return
        } catch {
            guard revision == verificationRevision else { return }
            pendingConfirmation = nil
            if Self.isAuthenticationError(error) {
                verifiedOwnerStore.revokeOfflineEligibility()
                state = .reauthenticationRequired
            } else if canEnterOfflineVault(
                storedAccountRef: storedAccountRef,
                sessionOrigin: sessionOrigin,
                currentUserId: currentUserId,
                error: error
            ) {
                state = .verified(sessionGeneration: sessionGeneration)
            } else {
                state = .unavailable
            }
        }
    }

    /// Escape hatch for a device whose stored reference can never verify
    /// again — the rebuild scenario, where the secret that minted it is gone
    /// and a "previous" match is permanently impossible.
    ///
    /// Only acts from the `.differentAccount` recovery state, and only
    /// forgets this device's binding record: local data is untouched. The
    /// follow-up verify always uses `.interactive` even if the Privy session
    /// was restored: the destructive re-link dialog is the user's explicit
    /// consent, and verifying as `.restored` would trap them in
    /// `.unconfirmedRestoredAccount` with no confirm button (build 109
    /// failure: wipe app data was the only way out).
    func resetDeviceBinding(
        sessionGeneration: Int,
        sessionOrigin: AccountSessionOrigin,
        reviewerDemo: Bool,
        currentUserId: String? = nil
    ) async {
        guard case .recoveryNeeded(.differentAccount) = state else { return }
        do {
            try referenceStore.clear()
            verifiedOwnerStore.clear()
        } catch {
            state = .unavailable
            return
        }
        await verify(
            sessionGeneration: sessionGeneration,
            sessionOrigin: .interactive,
            reviewerDemo: reviewerDemo,
            currentUserId: currentUserId
        )
    }

    /// Call when the user leaves the gate via "use a different sign-in".
    /// A stale `.differentAccount` Keychain ref must not survive into the
    /// next interactive login or they bounce straight back into recovery.
    func prepareAccountSwitch() {
        if case .recoveryNeeded(.differentAccount) = state {
            try? referenceStore.clear()
            verifiedOwnerStore.clear()
        }
        invalidate()
    }

    func confirmPendingAccount(sessionGeneration: Int) async {
        guard case .accountNeedsConfirmation(let kind) = state,
              let pendingConfirmation,
              pendingConfirmation.kind == kind,
              pendingConfirmation.sessionGeneration == sessionGeneration,
              pendingConfirmation.verificationRevision == verificationRevision else {
            return
        }

        let revision = verificationRevision
        state = .verifying
        do {
            let status = try await statusProvider.confirmAccount(
                expectedAccountRef: pendingConfirmation.accountRef
            )
            guard revision == verificationRevision,
                  self.pendingConfirmation == pendingConfirmation else { return }
            guard !Task.isCancelled else { return }
            guard AccountGatePolicy.isConfirmedStatus(
                status,
                expectedAccountRef: pendingConfirmation.accountRef
            ) else {
                self.pendingConfirmation = nil
                state = .unavailable
                return
            }
            try referenceStore.save(pendingConfirmation.accountRef)
            if let userId = pendingConfirmation.userId, !userId.isEmpty {
                verifiedOwnerStore.saveConfirmedOwner(userId)
            } else {
                verifiedOwnerStore.restoreOfflineEligibility()
            }
            self.pendingConfirmation = nil
            state = .verified(sessionGeneration: sessionGeneration)
        } catch is CancellationError {
            return
        } catch {
            guard revision == verificationRevision else { return }
            self.pendingConfirmation = nil
            if Self.isAuthenticationError(error) {
                verifiedOwnerStore.revokeOfflineEligibility()
                state = .reauthenticationRequired
            } else {
                state = .unavailable
            }
        }
    }

    func invalidate() {
        verificationRevision += 1
        pendingConfirmation = nil
        state = .idle
    }

    private func apply(
        _ decision: AccountGateDecision,
        sessionGeneration: Int,
        revision: Int,
        currentUserId: String?
    ) throws {
        switch decision {
        case .verified(let accountRef, let shouldStore):
            if shouldStore {
                try referenceStore.save(accountRef)
            }
            if let currentUserId, !currentUserId.isEmpty {
                verifiedOwnerStore.saveConfirmedOwner(currentUserId)
            } else {
                verifiedOwnerStore.restoreOfflineEligibility()
            }
            pendingConfirmation = nil
            state = .verified(sessionGeneration: sessionGeneration)
        case .confirmAccount(let accountRef, let kind):
            pendingConfirmation = PendingAccountConfirmation(
                accountRef: accountRef,
                sessionGeneration: sessionGeneration,
                verificationRevision: revision,
                kind: kind,
                userId: currentUserId
            )
            state = .accountNeedsConfirmation(kind)
        case .recovery(let reason):
            pendingConfirmation = nil
            state = .recoveryNeeded(reason)
        case .unavailable:
            pendingConfirmation = nil
            state = .unavailable
        }
    }

    private func canEnterOfflineVault(
        storedAccountRef: String?,
        sessionOrigin: AccountSessionOrigin,
        currentUserId: String?,
        error: Error
    ) -> Bool {
        guard !verifiedOwnerStore.isOfflineEligibilityRevoked(),
              sessionOrigin == .restored,
              let storedAccountRef,
              AccountGatePolicy.isValidAccountRef(storedAccountRef),
              Self.isOfflineOrTimeoutError(error) else {
            return false
        }
        if let normalizedUserId = currentUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !normalizedUserId.isEmpty {
            if let confirmedOwner = verifiedOwnerStore.confirmedOwner() {
                return confirmedOwner == normalizedUserId
            }
            if let unverifiedOwner = verifiedOwnerStore.unverifiedInteractiveOwner(),
               unverifiedOwner == normalizedUserId {
                return false
            }
        }
        return true
    }

    private static func isAuthenticationError(_ error: Error) -> Bool {
        guard let serviceError = error as? SupabaseError else { return false }
        switch serviceError {
        case .notAuthenticated:
            return true
        case .apiError(let statusCode, _):
            return statusCode == 401 || statusCode == 403
        default:
            return false
        }
    }

    nonisolated static func isOfflineOrTimeoutError(_ error: Error) -> Bool {
        if let serviceError = error as? SupabaseError {
            switch serviceError {
            case .networkError(let underlying):
                return isOfflineOrTimeoutError(underlying)
            case .apiError(let statusCode, _):
                return statusCode == 408 || statusCode == 502 || statusCode == 503 || statusCode == 504
            default:
                return false
            }
        }
        if let urlError = error as? URLError {
            return isTransientConnectivityCode(urlError.code)
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return isTransientConnectivityCode(URLError.Code(rawValue: nsError.code))
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return isOfflineOrTimeoutError(underlying)
        }
        return false
    }

    nonisolated private static func isTransientConnectivityCode(_ code: URLError.Code) -> Bool {
        switch code {
        case .notConnectedToInternet,
             .timedOut,
             .networkConnectionLost,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .internationalRoamingOff,
             .callIsActive,
             .dataNotAllowed,
             .cannotLoadFromNetwork,
             .secureConnectionFailed:
            return true
        default:
            return false
        }
    }
}
