import XCTest
@testable import SAVE

@MainActor
final class AccountSessionGateTests: XCTestCase {
    private let firstRef = "save_account_" + String(repeating: "A", count: 43)
    private let secondRef = "save_account_" + String(repeating: "B", count: 43)

    func testRestoredReadyUpgradeRequiresInteractiveConfirmation() async {
        let store = InMemoryAccountReferenceStore()
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(response: response(.ready, ref: firstRef)),
            referenceStore: store
        )

        await gate.verify(sessionGeneration: 7, sessionOrigin: .restored, reviewerDemo: false)

        XCTAssertEqual(gate.state, .recoveryNeeded(.unconfirmedRestoredAccount))
        XCTAssertNil(store.value)
    }

    func testInteractiveReadyAccountIsConfirmedServerSideBeforeItIsRemembered() async {
        let store = InMemoryAccountReferenceStore()
        let provider = StubAccountStatusProvider(
            response: response(.ready, ref: firstRef, stamps: 70, reviewItems: 188),
            confirmationResponse: response(.ready, ref: firstRef, stamps: 70, reviewItems: 188)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 8, sessionOrigin: .interactive, reviewerDemo: false)
        XCTAssertEqual(
            gate.state,
            .accountNeedsConfirmation(.existingAccount(stamps: 70, reviewItems: 188))
        )
        XCTAssertNil(store.value)

        await gate.confirmPendingAccount(sessionGeneration: 8)
        XCTAssertEqual(gate.state, .verified(sessionGeneration: 8))
        XCTAssertEqual(store.value, firstRef)
        XCTAssertEqual(provider.confirmedRefs, [firstRef])
    }

    func testSameConfirmedAccountOpensWithoutRewritingReference() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(response: response(.ready, ref: firstRef)),
            referenceStore: store
        )

        await gate.verify(sessionGeneration: 2, sessionOrigin: .restored, reviewerDemo: false)

        XCTAssertEqual(gate.state, .verified(sessionGeneration: 2))
        XCTAssertEqual(store.saveCount, 0)
    }

    func testBackendVerifiedPreviousReferenceMigratesWithoutOpeningAnotherAccount() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let provider = StubAccountStatusProvider(
            response: response(.ready, ref: secondRef, accountRefMatch: .previous)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 17, sessionOrigin: .restored, reviewerDemo: false)

        XCTAssertEqual(gate.state, .verified(sessionGeneration: 17))
        XCTAssertEqual(store.value, secondRef)
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(provider.presentedRefs, [firstRef])
    }

    func testDifferentAccountNeverOverwritesConfirmedReference() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: secondRef, accountRefMatch: .none)
            ),
            referenceStore: store
        )

        await gate.verify(sessionGeneration: 3, sessionOrigin: .interactive, reviewerDemo: false)

        XCTAssertEqual(gate.state, .recoveryNeeded(.differentAccount))
        XCTAssertEqual(store.value, firstRef)
        XCTAssertEqual(store.saveCount, 0)
    }

    func testFreshInteractiveAccountCreatesProfileBeforeOpeningContent() async {
        let store = InMemoryAccountReferenceStore()
        let provider = StubAccountStatusProvider(
            response: response(.new, ref: firstRef),
            confirmationResponse: response(.empty, ref: firstRef)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 4, sessionOrigin: .interactive, reviewerDemo: false)
        XCTAssertEqual(gate.state, .accountNeedsConfirmation(.newAccount))
        XCTAssertNil(store.value)

        await gate.confirmPendingAccount(sessionGeneration: 4)
        XCTAssertEqual(gate.state, .verified(sessionGeneration: 4))
        XCTAssertEqual(store.value, firstRef)
        XCTAssertEqual(provider.confirmedRefs, [firstRef])
    }

    func testInteractiveEmptyAccountHasAnExplicitExitFromRecoveryLoop() async {
        let store = InMemoryAccountReferenceStore()
        let provider = StubAccountStatusProvider(
            response: response(.empty, ref: firstRef),
            confirmationResponse: response(.empty, ref: firstRef)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 5, sessionOrigin: .interactive, reviewerDemo: false)
        XCTAssertEqual(gate.state, .accountNeedsConfirmation(.emptyAccount))

        await gate.confirmPendingAccount(sessionGeneration: 5)
        XCTAssertEqual(gate.state, .verified(sessionGeneration: 5))
        XCTAssertEqual(store.value, firstRef)
    }

    func testRestoredNewOrEmptyAccountRequiresRecovery() async {
        for statusState in [AccountStatusState.new, .empty] {
            let gate = AccountSessionGate(
                statusProvider: StubAccountStatusProvider(response: response(statusState, ref: firstRef)),
                referenceStore: InMemoryAccountReferenceStore()
            )

            await gate.verify(sessionGeneration: 6, sessionOrigin: .restored, reviewerDemo: false)
            XCTAssertEqual(gate.state, .recoveryNeeded(.emptyRestoredAccount))
        }
    }

    func testStaleConfirmationCannotApproveAnotherSessionGeneration() async {
        let store = InMemoryAccountReferenceStore()
        let provider = StubAccountStatusProvider(
            response: response(.new, ref: firstRef),
            confirmationResponse: response(.empty, ref: firstRef)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 10, sessionOrigin: .interactive, reviewerDemo: false)
        await gate.confirmPendingAccount(sessionGeneration: 11)

        XCTAssertEqual(gate.state, .accountNeedsConfirmation(.newAccount))
        XCTAssertTrue(provider.confirmedRefs.isEmpty)
        XCTAssertNil(store.value)
    }

    func testFailedServerConfirmationNeverWritesKeychain() async {
        let store = InMemoryAccountReferenceStore()
        let provider = StubAccountStatusProvider(
            response: response(.new, ref: firstRef),
            confirmationError: URLError(.cannotConnectToHost)
        )
        let gate = AccountSessionGate(statusProvider: provider, referenceStore: store)

        await gate.verify(sessionGeneration: 12, sessionOrigin: .interactive, reviewerDemo: false)
        await gate.confirmPendingAccount(sessionGeneration: 12)

        XCTAssertEqual(gate.state, .unavailable)
        XCTAssertNil(store.value)
    }

    func testAuthFailureAndNetworkFailureNeverBecomeVerifiedEmptyData() async {
        let authGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: SupabaseError.notAuthenticated),
            referenceStore: InMemoryAccountReferenceStore()
        )
        await authGate.verify(sessionGeneration: 13, sessionOrigin: .restored, reviewerDemo: false)
        XCTAssertEqual(authGate.state, .reauthenticationRequired)

        let networkGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: InMemoryAccountReferenceStore()
        )
        await networkGate.verify(sessionGeneration: 13, sessionOrigin: .restored, reviewerDemo: false)
        XCTAssertEqual(networkGate.state, .unavailable)
    }

    func testConflictingBindingsAndReviewerDemoStayContained() async {
        for reason in ["split_profile_binding", "conflicting_profile_binding"] {
            let expected: AccountRecoveryReason = reason == "split_profile_binding"
                ? .splitProfileBinding
                : .conflictingProfileBinding
            let gate = AccountSessionGate(
                statusProvider: StubAccountStatusProvider(
                    response: response(.recoveryRequired, ref: nil, recoveryReason: reason)
                ),
                referenceStore: InMemoryAccountReferenceStore()
            )
            await gate.verify(sessionGeneration: 14, sessionOrigin: .restored, reviewerDemo: false)
            XCTAssertEqual(gate.state, .recoveryNeeded(expected))
        }

        let demoGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: SupabaseError.notAuthenticated),
            referenceStore: InMemoryAccountReferenceStore()
        )
        await demoGate.verify(sessionGeneration: 15, sessionOrigin: .interactive, reviewerDemo: true)
        XCTAssertEqual(demoGate.state, .verified(sessionGeneration: 15))
    }

    func testRebindClearsStoredReferenceAndLandsInExplicitConfirmation() async {
        // The rebuild scenario: device holds a ref minted with a secret that no
        // longer exists anywhere, so the match can never be "previous".
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: secondRef, stamps: 70, reviewItems: 12, accountRefMatch: .none)
            ),
            referenceStore: store
        )
        await gate.verify(sessionGeneration: 3, sessionOrigin: .interactive, reviewerDemo: false)
        XCTAssertEqual(gate.state, .recoveryNeeded(.differentAccount))

        await gate.resetDeviceBinding(sessionGeneration: 3, sessionOrigin: .interactive, reviewerDemo: false)

        // The device forgot its binding and re-entered the normal first-time
        // path: contents shown, nothing stored until the user confirms.
        XCTAssertNil(store.value)
        XCTAssertEqual(
            gate.state,
            .accountNeedsConfirmation(.existingAccount(stamps: 70, reviewItems: 12))
        )
    }

    func testRebindFromRestoredSessionStillLandsInExplicitConfirmation() async {
        // Production trap on build 109: Privy session restores on launch
        // (origin == .restored), stale Keychain ref → differentAccount, user
        // taps re-link, but re-verify kept .restored and landed in
        // unconfirmedRestoredAccount with no confirm button — wipe was the
        // only escape. Re-link consent must force .interactive verify.
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: secondRef, stamps: 70, reviewItems: 12, accountRefMatch: .none)
            ),
            referenceStore: store
        )
        await gate.verify(sessionGeneration: 9, sessionOrigin: .restored, reviewerDemo: false)
        XCTAssertEqual(gate.state, .recoveryNeeded(.differentAccount))

        await gate.resetDeviceBinding(sessionGeneration: 9, sessionOrigin: .restored, reviewerDemo: false)

        XCTAssertNil(store.value)
        XCTAssertEqual(
            gate.state,
            .accountNeedsConfirmation(.existingAccount(stamps: 70, reviewItems: 12))
        )
        XCTAssertNotEqual(gate.state, .recoveryNeeded(.unconfirmedRestoredAccount))
    }

    func testPrepareAccountSwitchClearsStaleDifferentAccountReference() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: secondRef, accountRefMatch: .none)
            ),
            referenceStore: store
        )
        await gate.verify(sessionGeneration: 11, sessionOrigin: .restored, reviewerDemo: false)
        XCTAssertEqual(gate.state, .recoveryNeeded(.differentAccount))

        gate.prepareAccountSwitch()

        XCTAssertNil(store.value)
        XCTAssertEqual(store.clearCount, 1)
        XCTAssertEqual(gate.state, .idle)
    }

    func testRebindIsANoOpOutsideTheDifferentAccountRecoveryState() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(response: response(.ready, ref: firstRef)),
            referenceStore: store
        )
        await gate.verify(sessionGeneration: 4, sessionOrigin: .restored, reviewerDemo: false)
        XCTAssertEqual(gate.state, .verified(sessionGeneration: 4))

        await gate.resetDeviceBinding(sessionGeneration: 4, sessionOrigin: .restored, reviewerDemo: false)

        // A verified session must not be able to wipe its own binding.
        XCTAssertEqual(store.value, firstRef)
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertEqual(gate.state, .verified(sessionGeneration: 4))
    }

    func testRebindKeychainFailureSurfacesUnavailableInsteadOfRetryLoop() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        store.clearError = AccountReferenceStoreError.keychain(-25300)
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: secondRef, accountRefMatch: .none)
            ),
            referenceStore: store
        )
        await gate.verify(sessionGeneration: 5, sessionOrigin: .interactive, reviewerDemo: false)
        XCTAssertEqual(gate.state, .recoveryNeeded(.differentAccount))

        await gate.resetDeviceBinding(sessionGeneration: 5, sessionOrigin: .interactive, reviewerDemo: false)

        XCTAssertEqual(gate.state, .unavailable)
        XCTAssertEqual(store.value, firstRef)
    }

    func testPublishedStateNeverContainsOpaqueReference() async {
        let gate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(response: response(.new, ref: firstRef)),
            referenceStore: InMemoryAccountReferenceStore()
        )

        await gate.verify(sessionGeneration: 16, sessionOrigin: .interactive, reviewerDemo: false)

        XCTAssertFalse(String(describing: gate.state).contains(firstRef))
    }

    private func response(
        _ state: AccountStatusState,
        ref: String?,
        stamps: Int = 0,
        reviewItems: Int = 0,
        recoveryReason: String? = nil,
        accountRefMatch: AccountReferenceMatch? = nil
    ) -> AccountStatusResponse {
        AccountStatusResponse(
            version: "v0",
            state: state,
            accountRef: ref,
            profile: AccountStatusProfile(exists: state != .new, customized: state == .ready),
            counts: state == .recoveryRequired
                ? nil
                : AccountStatusCounts(stamps: stamps, reviewItems: reviewItems),
            recoveryReason: state == .recoveryRequired
                ? (recoveryReason ?? "split_profile_binding")
                : nil,
            accountRefMatch: accountRefMatch
        )
    }

    func testRestoredConfirmedAccountEntersOfflineVaultOnNetworkOrTimeoutErrors() async {
        let offlineErrors: [Error] = [
            URLError(.notConnectedToInternet),
            URLError(.timedOut),
            SupabaseError.networkError(URLError(.cannotConnectToHost)),
            SupabaseError.apiError(504, "Gateway timeout"),
        ]
        for (index, offlineError) in offlineErrors.enumerated() {
            let store = InMemoryAccountReferenceStore(value: firstRef)
            let ownerStore = InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:shanghai-traveler")
            let gate = AccountSessionGate(
                statusProvider: StubAccountStatusProvider(error: offlineError),
                referenceStore: store,
                verifiedOwnerStore: ownerStore
            )
            let generation = 30 + index
            await gate.verify(
                sessionGeneration: generation,
                sessionOrigin: .restored,
                reviewerDemo: false,
                currentUserId: "did:privy:shanghai-traveler"
            )
            XCTAssertEqual(gate.state, .verified(sessionGeneration: generation))
            XCTAssertEqual(store.saveCount, 0)
            XCTAssertEqual(store.value, firstRef)
        }
    }

    func testExplicitAuthRejectionInteractiveOrDifferentOwnerNeverEntersOfflineVault() async {
        for authError in [
            SupabaseError.notAuthenticated,
            SupabaseError.apiError(401, "Token revoked"),
            SupabaseError.apiError(403, "Account deleted"),
        ] {
            let gate = AccountSessionGate(
                statusProvider: StubAccountStatusProvider(error: authError),
                referenceStore: InMemoryAccountReferenceStore(value: firstRef),
                verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:user-a")
            )
            await gate.verify(
                sessionGeneration: 40,
                sessionOrigin: .restored,
                reviewerDemo: false,
                currentUserId: "did:privy:user-a"
            )
            XCTAssertEqual(gate.state, .reauthenticationRequired)
        }

        let interactiveOfflineGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: InMemoryAccountReferenceStore(value: firstRef),
            verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:user-a")
        )
        await interactiveOfflineGate.verify(
            sessionGeneration: 41,
            sessionOrigin: .interactive,
            reviewerDemo: false,
            currentUserId: "did:privy:user-a"
        )
        XCTAssertEqual(interactiveOfflineGate.state, .unavailable)

        let differentUserOfflineGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: InMemoryAccountReferenceStore(value: firstRef),
            verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:user-a")
        )
        await differentUserOfflineGate.verify(
            sessionGeneration: 42,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:user-b"
        )
        XCTAssertEqual(differentUserOfflineGate.state, .unavailable)
    }

    func testExplicitAuthRejectionRevokesOfflineEligibilityOnSubsequentOfflineRetry() async {
        let store = InMemoryAccountReferenceStore(value: firstRef)
        let ownerStore = InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:user-a")
        let revokedGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: SupabaseError.apiError(401, "Token revoked")),
            referenceStore: store,
            verifiedOwnerStore: ownerStore
        )
        await revokedGate.verify(
            sessionGeneration: 50,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:user-a"
        )
        XCTAssertEqual(revokedGate.state, .reauthenticationRequired)
        XCTAssertTrue(ownerStore.isOfflineEligibilityRevoked())

        // Retrying while offline after an explicit 401/403 must NOT enter the offline vault.
        let offlineRetryGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: store,
            verifiedOwnerStore: ownerStore
        )
        await offlineRetryGate.verify(
            sessionGeneration: 50,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:user-a"
        )
        XCTAssertEqual(offlineRetryGate.state, .unavailable)

        // Online verification restores offline eligibility.
        let onlineRecoveryGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(
                response: response(.ready, ref: firstRef, stamps: 3, accountRefMatch: .current)
            ),
            referenceStore: store,
            verifiedOwnerStore: ownerStore
        )
        await onlineRecoveryGate.verify(
            sessionGeneration: 51,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:user-a"
        )
        XCTAssertEqual(onlineRecoveryGate.state, .verified(sessionGeneration: 51))
        XCTAssertFalse(ownerStore.isOfflineEligibilityRevoked())
    }

    func testRestoredOfflineFailsClosedWhenConfirmedOwnerMissingOrUserIdOmitted() async {
        // INV-02: Missing confirmedOwner on a restored offline launch must NEVER fall through to `.verified`.
        let unconfirmedGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: InMemoryAccountReferenceStore(value: firstRef),
            verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(confirmed: nil, unverifiedInteractive: nil)
        )
        await unconfirmedGate.verify(
            sessionGeneration: 60,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:unconfirmed-user"
        )
        XCTAssertEqual(unconfirmedGate.state, .unavailable)

        // INV-02: Different unverifiedInteractiveOwner with nil confirmedOwner must still fail closed.
        let mismatchedUnverifiedGate = AccountSessionGate(
            statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
            referenceStore: InMemoryAccountReferenceStore(value: firstRef),
            verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(
                confirmed: nil,
                unverifiedInteractive: "did:privy:user-a"
            )
        )
        await mismatchedUnverifiedGate.verify(
            sessionGeneration: 61,
            sessionOrigin: .restored,
            reviewerDemo: false,
            currentUserId: "did:privy:user-b"
        )
        XCTAssertEqual(mismatchedUnverifiedGate.state, .unavailable)

        // INV-02: Omitted / blank currentUserId must fail closed even when a confirmedOwner exists.
        for omittedUserId in [nil, "", "   "] as [String?] {
            let omittedGate = AccountSessionGate(
                statusProvider: StubAccountStatusProvider(error: URLError(.notConnectedToInternet)),
                referenceStore: InMemoryAccountReferenceStore(value: firstRef),
                verifiedOwnerStore: InMemoryAccountVerifiedOwnerStore(confirmed: "did:privy:user-a")
            )
            await omittedGate.verify(
                sessionGeneration: 62,
                sessionOrigin: .restored,
                reviewerDemo: false,
                currentUserId: omittedUserId
            )
            XCTAssertEqual(omittedGate.state, .unavailable, "Omitted/blank userId must not enter offline vault")
        }
    }
}

private final class StubAccountStatusProvider: AccountStatusProviding {
    private let response: AccountStatusResponse?
    private let confirmationResponse: AccountStatusResponse?
    private let error: Error?
    private let confirmationError: Error?
    private(set) var confirmedRefs: [String] = []
    private(set) var presentedRefs: [String?] = []

    init(
        response: AccountStatusResponse,
        confirmationResponse: AccountStatusResponse? = nil,
        confirmationError: Error? = nil
    ) {
        self.response = response
        self.confirmationResponse = confirmationResponse
        self.error = nil
        self.confirmationError = confirmationError
    }

    init(error: Error) {
        self.response = nil
        self.confirmationResponse = nil
        self.error = error
        self.confirmationError = error
    }

    func fetchAccountStatus(storedAccountRef: String?) async throws -> AccountStatusResponse {
        presentedRefs.append(storedAccountRef)
        if let error { throw error }
        return try XCTUnwrap(response)
    }

    func confirmAccount(expectedAccountRef: String) async throws -> AccountStatusResponse {
        confirmedRefs.append(expectedAccountRef)
        if let confirmationError { throw confirmationError }
        return try XCTUnwrap(confirmationResponse ?? response)
    }
}

final class InMemoryAccountReferenceStore: AccountReferenceStoring {
    var value: String?
    var clearError: Error?
    private(set) var saveCount = 0
    private(set) var clearCount = 0

    init(value: String? = nil) {
        self.value = value
    }

    func load() throws -> String? {
        value
    }

    func save(_ accountRef: String) throws {
        value = accountRef
        saveCount += 1
    }

    func clear() throws {
        if let clearError { throw clearError }
        value = nil
        clearCount += 1
    }
}

private final class InMemoryAccountVerifiedOwnerStore: AccountVerifiedOwnerStoring {
    var confirmed: String?
    var unverifiedInteractive: String?
    var offlineRevoked = false

    init(confirmed: String? = nil, unverifiedInteractive: String? = nil, offlineRevoked: Bool = false) {
        self.confirmed = confirmed
        self.unverifiedInteractive = unverifiedInteractive
        self.offlineRevoked = offlineRevoked
    }

    func confirmedOwner() -> String? { confirmed }

    func saveConfirmedOwner(_ userId: String) {
        confirmed = userId
        unverifiedInteractive = nil
        offlineRevoked = false
    }

    func unverifiedInteractiveOwner() -> String? { unverifiedInteractive }

    func markUnverifiedInteractiveOwner(_ userId: String?) {
        unverifiedInteractive = userId
    }

    func isOfflineEligibilityRevoked() -> Bool { offlineRevoked }

    func revokeOfflineEligibility() {
        confirmed = nil
        offlineRevoked = true
    }

    func restoreOfflineEligibility() {
        offlineRevoked = false
    }

    func clear() {
        confirmed = nil
        unverifiedInteractive = nil
        offlineRevoked = false
    }
}
