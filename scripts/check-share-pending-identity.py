#!/usr/bin/env python3
"""Run the actual extension Codable models and queue append functions on macOS.

Usage: python3 scripts/check-share-pending-identity.py
No simulator, application build, network, or copied model implementation is used.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "SAV-EShareExtension/ShareViewController.swift"
CLIENT_SOURCE = ROOT / "SAV-EShared/ShareAnalysisClient.swift"
POLICY_SOURCE = ROOT / "SAV-EShared/SAVEProAccessPolicy.swift"


def between(source: str, start: str, end: str) -> str:
    return source.split(start, 1)[1].split(end, 1)[0]


def extract_brace_block(source: str, start: str) -> str:
    """Extract a single Swift declaration from `start` through its matching closing `}`."""
    begin = source.index(start)
    brace_open = source.index("{", begin)
    depth = 0
    in_string = False
    in_line_comment = False
    escaped = False
    for idx in range(brace_open, len(source)):
        ch = source[idx]
        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
            continue
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            continue
        if ch == "/" and idx + 1 < len(source) and source[idx + 1] == "/":
            in_line_comment = True
            continue
        if ch == '"':
            in_string = True
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return source[begin : idx + 1]
    raise ValueError(f"Unbalanced braces for declaration starting with: {start!r}")


def shared_session_support(source: str, client_source: str, policy_source: str) -> tuple[str, str]:
    active_owner = "enum SaveActiveOwnerError: Error, Equatable {" + between(
        policy_source,
        "nonisolated enum SaveActiveOwnerError: Error, Equatable {",
        "nonisolated enum SaveActiveOwnerResolver {",
    ).replace("\nnonisolated struct SaveActiveOwnerSnapshot:", "\nstruct SaveActiveOwnerSnapshot:")
    owner_snapshot = "struct ShareAnalysisCredential: Codable, Equatable, Sendable {" + between(
        client_source,
        "struct ShareAnalysisCredential: Codable, Equatable, Sendable {",
        "enum ShareAnalysisKeychain {",
    )
    session_guard = "\n\n".join(
        [
            extract_brace_block(source, "    private var shareOwnerSubject: String? {"),
            extract_brace_block(source, "    private func bindShareSessionOwnerIfNeeded() {"),
            extract_brace_block(source, "    private func shareSessionStillMatches("),
        ]
    )
    stubs = r'''
private enum SavePlaceLimitHandoff {
    static var activeOwner: String? = "fixture-owner"
    static func cachedActiveOwner() -> String? { activeOwner }
}
private enum ShareAnalysisKeychain {
    static var current: ShareAnalysisCredential? = ShareAnalysisCredential(
        token: "fixture-token",
        ownerSubject: "fixture-owner",
        expiresAt: Date(timeIntervalSinceNow: 3600),
        apiBaseURL: "https://save-backend-production.up.railway.app"
    )
    static func read() -> ShareAnalysisCredential? { current }
}
private enum ShareAnalysisError: Error {
    case sessionChanged
    case sessionUnavailable
    var errorDescription: String? {
        switch self {
        case .sessionChanged: return "Session changed"
        case .sessionUnavailable: return "Session unavailable"
        }
    }
}
'''
    return active_owner + "\n" + owner_snapshot + "\n" + stubs, session_guard


def production_fixture(source: str, client_source: str, policy_source: str) -> str:
    # Compile declarations verbatim, plus the exact coordinated decode/append/encode path.
    models = "private struct SocialPlaceEvidenceDiagnostic: Codable {" + between(
        source, "private struct SocialPlaceEvidenceDiagnostic: Codable {", "private struct ShareMemoryRecord: Codable {"
    )
    support, session_guard = shared_session_support(source, client_source, policy_source)
    methods = "    private func appendPendingItems<Element: Codable>" + between(
        source, "    private func appendPendingItems<Element: Codable>", "    // MARK: - Helpers"
    )
    return (
        "import Foundation\n"
        + support
        + "\n"
        + models
        + "\nprivate final class QueueHarness {\n"
        + "    var parseError: String?\n"
        + "    var isSocialAnalysis = false\n"
        + "    var analysisCredential = ShareAnalysisKeychain.current\n"
        + "    var shareOwnerSnapshot: ShareOwnerSnapshot? = ShareOwnerSnapshot(cachedActiveOwner: SavePlaceLimitHandoff.cachedActiveOwner())\n"
        + session_guard
        + "\n"
        + methods
        + r'''
    private func expect(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "SharePendingIdentityFixture", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    func run(at url: URL) throws {
        let id = UUID(uuidString: "AC53BFB7-C6D5-4DAC-9C3C-900D25D6870D")!
        let existing: [String: Any] = [
            "localVaultRecordID": id.uuidString,
            "candidateName": "Refined original", "address": "1 North Street", "category": "food",
            "latitude": 25.051, "longitude": 121.519,
            "sourceURL": "https://example.com/original", "sourceText": "Original caption",
            "evidence": ["Original refined location evidence"], "confidence": 0.8,
            "missingInfo": [], "savedAt": 1234, "isSourceOnly": false
        ]
        let legacy: [String: Any] = [
            "candidateName": "Legacy clue", "address": "", "category": "food",
            "sourceURL": "https://example.com/legacy", "evidence": [], "confidence": 0,
            "missingInfo": ["Exact place"], "savedAt": 1000, "isSourceOnly": true
        ]
        try JSONSerialization.data(withJSONObject: [existing, legacy]).write(to: url)
        let newShare = try JSONDecoder().decode(PendingReviewCandidate.self,
            from: JSONSerialization.data(withJSONObject: legacy))
        for expectedCount in [3, 4] {
            try expect(appendPendingItems([newShare], to: url, as: PendingReviewCandidate.self), parseError ?? "Append failed")
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
            try expect(rows.count == expectedCount, "New shares must append without dropping old rows")
            try expect(rows[0]["localVaultRecordID"] as? String == id.uuidString, "Extension stripped pending retry identity")
            try expect(rows[0]["latitude"] as? Double == 25.051, "Existing coordinates changed")
            try expect(rows[0]["longitude"] as? Double == 121.519, "Existing coordinates changed")
            try expect(rows[0]["evidence"] as? [String] == ["Original refined location evidence"], "Existing evidence changed")
            try expect(rows.dropFirst().allSatisfy { $0["localVaultRecordID"] == nil }, "Legacy/new shares must not receive another candidate's identity")
        }
        SavePlaceLimitHandoff.activeOwner = "other-owner"
        try expect(!appendPendingItems([newShare], to: url, as: PendingReviewCandidate.self), "Owner change must block queue append")
        let unchangedRows = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        try expect(unchangedRows.count == 4, "Blocked session-changed append must not mutate queue")
    }
}

let path = URL(fileURLWithPath: CommandLine.arguments[1])
do {
    try QueueHarness().run(at: path)
    print("PASS: extension queue append retains retry UUID, coordinates, evidence, legacy compatibility, and session-owner guard")
} catch {
    print("FAIL: \(error.localizedDescription)")
    exit(1)
}
'''
    )


def handoff_fixture(source: str, client_source: str, policy_source: str) -> str:
    models = "private struct SocialPlaceEvidenceDiagnostic: Codable {" + between(
        source, "private struct SocialPlaceEvidenceDiagnostic: Codable {", "private struct ShareMemoryRecord: Codable {"
    )
    support, session_guard = shared_session_support(source, client_source, policy_source)
    keep = extract_brace_block(source, "    private func keepSocialSource() {")
    return (
        "import Foundation\n"
        + support
        + "\n"
        + models
        + r'''
private final class HandoffHarness {
    var isSaved = false
    var isParsing = true
    var isSocialAnalysis = true
    var parseError: String?
    var analysisCredential = ShareAnalysisKeychain.current
    var shareOwnerSnapshot: ShareOwnerSnapshot? = ShareOwnerSnapshot(cachedActiveOwner: SavePlaceLimitHandoff.cachedActiveOwner())
    var sharedURL = "https://example.com/source"
    var socialCaption = "Fixture caption"
    var reviewCandidates: [PendingReviewCandidate] = []
    var analysisAttempt = 0
    var saved: [PendingReviewCandidate] = []
    var writeSucceeds = true
    func saveReviewCandidates(_ candidates: [PendingReviewCandidate], sourceFallback: Bool) {
        guard !isSaved else { return }
        if writeSucceeds { saved += candidates; isSaved = true }
        else { parseError = "Disk unavailable" }
    }
'''
        + session_guard
        + "\n"
        + keep
        + r'''
    static func run() {
        let successful = HandoffHarness()
        successful.keepSocialSource()
        precondition(successful.isSaved && !successful.isParsing)
        precondition(successful.analysisAttempt == 1)
        precondition(successful.saved.count == 1)
        precondition(successful.saved[0].ownerSubject == "fixture-owner")
        precondition(successful.saved[0].isSourceOnly == true)
        precondition(successful.saved[0].reviewState == "analysis_pending")
        precondition(successful.saved[0].latitude == nil)
        successful.keepSocialSource()
        precondition(successful.saved.count == 1 && successful.analysisAttempt == 1)
        let failed = HandoffHarness(); failed.writeSucceeds = false
        failed.keepSocialSource()
        precondition(!failed.isSaved && !failed.isParsing && failed.parseError != nil)
        precondition(failed.analysisAttempt == 0, "Failed persistence must not cancel the live request")
        let changed = HandoffHarness()
        ShareAnalysisKeychain.current = ShareAnalysisCredential(
            token: "other-token",
            ownerSubject: "other-owner",
            expiresAt: Date(timeIntervalSinceNow: 3600),
            apiBaseURL: "https://save-backend-production.up.railway.app"
        )
        changed.keepSocialSource()
        precondition(!changed.isSaved && changed.saved.isEmpty && changed.parseError != nil)
        print("PASS: save-during-analysis preserves owner/source state; duplicate taps and failed writes stay safe")
    }
}
HandoffHarness.run()
'''
    )


def main() -> None:
    source = SOURCE.read_text()
    client_source = CLIENT_SOURCE.read_text()
    policy_source = POLICY_SOURCE.read_text()
    with tempfile.TemporaryDirectory(prefix="save-share-pending-") as directory:
        root = Path(directory)
        swift = root / "fixture.swift"
        swift.write_text(production_fixture(source, client_source, policy_source))
        subprocess.run(["swift", str(swift), str(root / "pending.json")], check=True, cwd=ROOT)
        swift.write_text(handoff_fixture(source, client_source, policy_source))
        subprocess.run(["swift", str(swift)], check=True, cwd=ROOT)


if __name__ == "__main__":
    main()
