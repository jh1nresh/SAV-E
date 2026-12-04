import XCTest
@testable import SAVE

/// The onboarding sample is demo content. It is auto-filled so the walkthrough
/// has something to show, which used to mean every completed onboarding queued
/// a Review Candidate for a cafe that does not exist — the shipped vault held
/// three "Hidden Moon Cafe" clues and four unparseable ones, 7 of its 116
/// pending clues.
final class OnboardingSampleClueTests: XCTestCase {
    @MainActor
    func testUntouchedSampleIsNotImported() {
        for language in [AppLanguage.english, .traditionalChinese] {
            let sample = OnboardingView.sampleClue(language: language)
            XCTAssertNil(
                OnboardingView.clueWorthKeeping(rawClue: sample, language: language),
                "the untouched \(language) sample must not become a Review Candidate"
            )
        }
    }

    @MainActor
    func testSampleWithSurroundingWhitespaceIsStillTheSample() {
        let sample = OnboardingView.sampleClue(language: .english)
        XCTAssertNil(OnboardingView.clueWorthKeeping(rawClue: "  \(sample)\n", language: .english))
    }

    @MainActor
    func testAnEditedSampleIsTheUsersOwnClue() {
        let edited = OnboardingView.sampleClue(language: .english) + " in Taipei"
        XCTAssertEqual(
            OnboardingView.clueWorthKeeping(rawClue: edited, language: .english),
            edited
        )
    }

    @MainActor
    func testARealClueIsKept() {
        XCTAssertEqual(
            OnboardingView.clueWorthKeeping(rawClue: " 鼎泰豐 信義店 ", language: .traditionalChinese),
            "鼎泰豐 信義店"
        )
    }

    @MainActor
    func testPendingClueIsVisibleOnlyToItsOwnerAfterClaiming() {
        XCTAssertTrue(PendingOnboardingClueAccess.isAvailable(
            text: "鼎泰豐 信義店",
            ownerUserID: "",
            currentUserID: "account-a"
        ))
        XCTAssertTrue(PendingOnboardingClueAccess.isAvailable(
            text: "鼎泰豐 信義店",
            ownerUserID: "account-a",
            currentUserID: "account-a"
        ))
        XCTAssertFalse(PendingOnboardingClueAccess.isAvailable(
            text: "鼎泰豐 信義店",
            ownerUserID: "account-a",
            currentUserID: "account-b"
        ))
    }

    @MainActor
    func testOnlyTheOwnerCanMutateAnOwnedPendingClue() {
        XCTAssertTrue(PendingOnboardingClueAccess.canMutate(
            ownerUserID: "",
            currentUserID: "account-b"
        ))
        XCTAssertTrue(PendingOnboardingClueAccess.canMutate(
            ownerUserID: "account-a",
            currentUserID: "account-a"
        ))
        XCTAssertFalse(PendingOnboardingClueAccess.canMutate(
            ownerUserID: "account-a",
            currentUserID: "account-b"
        ))
        XCTAssertEqual(PendingOnboardingClueAccess.ownerAfterMutation(
            newText: "Account A edited draft",
            ownerUserID: "",
            currentUserID: "account-a"
        ), "account-a")
    }

    @MainActor
    func testEmptyClueIsNotImported() {
        XCTAssertNil(OnboardingView.clueWorthKeeping(rawClue: "   ", language: .english))
    }

    @MainActor
    func testTheSampleInOneLanguageIsNotTreatedAsAClueInTheOther() {
        // Switching language mid-onboarding leaves the other sample in the
        // field; it is still demo content, not something the user wrote.
        let chineseSample = OnboardingView.sampleClue(language: .traditionalChinese)
        XCTAssertNil(OnboardingView.clueWorthKeeping(rawClue: chineseSample, language: .english))
    }

    @MainActor
    func testCutoutWordSwapCopyAndReduceMotionFreeze() {
        let zh = OnboardingCutoutWordSwap.pairs(language: .traditionalChinese)
        XCTAssertEqual(zh.map(\.struck), ["截圖", "連結", "貼文"])
        XCTAssertEqual(zh.map(\.replacement), ["好店", "地圖", "旅程"])

        let en = OnboardingCutoutWordSwap.pairs(language: .english)
        XCTAssertEqual(en.map(\.struck), ["screenshot", "link", "post"])
        XCTAssertEqual(en.map(\.replacement), ["spot", "café", "trip"])

        // Normal motion wraps modulo count; Reduce Motion freezes deterministically on index 0.
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 0, count: 3, reduceMotion: false), 1)
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 1, count: 3, reduceMotion: false), 2)
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 2, count: 3, reduceMotion: false), 0)
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 0, count: 3, reduceMotion: true), 0)
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 2, count: 3, reduceMotion: true), 0)
        XCTAssertEqual(OnboardingCutoutWordSwap.nextIndex(after: 0, count: 0, reduceMotion: false), 0)
    }
}
