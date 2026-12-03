#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import UIKit
import XCTest
@testable import SAVE

@MainActor
final class LiveBusinessWebsitePhotoTests: XCTestCase {
    private let website = URL(string: "https://cafe.example.com/")!

    func testSocialPreviewRequiresSameCanonicalPostNotLoginOrAnotherBranch() throws {
        let post = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://www.instagram.com/reel/DL1XY90vtPU/")!))
        XCTAssertTrue(LiveSocialPreviewStore.samePost(URL(string: "https://www.instagram.com/isaacxelliot/reel/DL1XY90vtPU/"), as: post))
        for raw in ["https://www.instagram.com/accounts/login/", "https://www.instagram.com/reel/OTHER/",
                    "https://www.instagram.com.evil.test/reel/DL1XY90vtPU/", "https://user:pass@www.instagram.com/reel/DL1XY90vtPU/"] {
            XCTAssertFalse(LiveSocialPreviewStore.samePost(URL(string: raw), as: post))
        }
    }

    func testPublicPreviewRequiresExactOriginalAndProviderCDN() throws {
        let source = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://www.threads.com/@author/post/Branch1")!))
        func html(_ original: String, _ image: String) -> String {
            "<head><meta content='\(original)' property='og:url'><meta property=\"og:image\" content=\"\(image)\"></head>"
        }
        let original = "https://www.threads.com/@author/post/Branch1"
        XCTAssertEqual(LiveSocialPreviewStore.previewURL(html: html(original, "https://scontent.example.fbcdn.net/photo.jpg?a=1&amp;b=2"), source: source)?.query, "a=1&b=2")
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: html("https://www.threads.com/@author/post/Other", "https://scontent.example.fbcdn.net/photo.jpg"), source: source))
        for image in ["http://scontent.example.fbcdn.net/x", "https://fbcdn.net.evil.test/x", "https://127.0.0.1/x",
                      "https://user:secret@scontent.example.fbcdn.net/x", "https://scontent.example.fbcdn.net:443/x"] {
            XCTAssertNil(LiveSocialPreviewStore.previewURL(html: html(original, image), source: source))
        }
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: "<meta property='og:image' content='https://scontent.example.fbcdn.net/x'>", source: source))
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: String(repeating: "a", count: 1_500_001), source: source))
        let valid = html(original, "https://scontent.example.fbcdn.net/photo.jpg")
        for escaped in ["&#064;", "&#x40;"] {
            XCTAssertNotNil(LiveSocialPreviewStore.previewURL(html: valid.replacingOccurrences(of: "@", with: escaped), source: source))
        }
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: valid.replacingOccurrences(of: "@", with: "&amp;#064;"), source: source), "Decode HTML entities once, not recursively")
        let other = "<meta property='og:url' content='https://www.threads.com/@author/post/Other'>"
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: valid.replacingOccurrences(of: "<head>", with: "<head>" + other), source: source))
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: "<head><!--" + valid + "--></head>", source: source))
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: "<head><script>" + valid + "</script></head>", source: source))
        XCTAssertNil(LiveSocialPreviewStore.previewURL(html: valid.replacingOccurrences(of: "head", with: "body"), source: source))
    }

    func testSavedAndDetailReuseSameSuccessfulOriginalImage() async throws {
        let place = LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "fixture", name: "Fixture",
            address: "1 Fixture Street", latitude: 25, longitude: 121, coordinateSystem: "WGS84", category: "food")
        let candidates = try ["First", "Second", "Third", "Fourth"].map { id in
            LiveReviewedOriginal(id: "instagram:" + id,
                source: try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://www.instagram.com/p/" + id + "/")!)),
                place: place, keys: [], allowsPreview: true)
        }
        let store = LiveSocialPreviewStore()
        let expected = UIImage(data: try imageData())!
        var calls = 0
        let saved = await store.selection(for: candidates) { _ in
            calls += 1
            return calls < 4 ? nil : expected
        }
        let detail = await store.selection(for: candidates) { _ in
            XCTFail("Detail must reuse Saved's selected post without retrying a different original")
            return UIImage()
        }
        XCTAssertEqual(saved?.id, candidates[3].id)
        XCTAssertEqual(saved?.id, detail?.id)
        XCTAssertTrue(saved?.image === detail?.image)
        XCTAssertEqual(calls, 4)
    }

    func testRealIGAndThreadsPreviewImagesWithoutPaidProvider() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAVE_LIVE_SOCIAL_PREVIEW"] == "1", "Explicit public metadata probe only")
        for raw in ["https://www.instagram.com/reel/DL1XY90vtPU/",
                    "https://www.threads.com/@natalie.veg/post/DYcJeWgAVc7",
                    "https://www.instagram.com/p/DbV7rOmk2aq/",
                    "https://www.threads.com/@xiuhua1687/post/DLex7IfzpBD"] {
            let source = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: raw)!))
            let image = await LiveSocialPreviewStore.shared.image(for: source)
            XCTAssertNotNil(image, raw)
            if let image { XCTAssertLessThanOrEqual(max(image.size.width, image.size.height), 960) }
        }
    }

    func testMissingAndUnsafeWebsitesNeverStartReader() async throws {
        let reader = WebsiteFixtureReader(result: .success(nil))
        let model = model(reader)
        await model.load(website: nil, ownerSubject: "fixture", generation: 1)
        XCTAssertEqual(model.state, .missing)
        let unsafe = ["http://cafe.example.com", "https://user:password@cafe.example.com", "https://127.0.0.1",
                      "https://2130706433", "https://0x7f000001", "https://[::1]/", "https://localhost",
                      "https://cafe.local", "https://cafe.internal", "https://maps.apple.com/", "https://maps.google.com/",
                      "https://map.baidu.com", "https://amap.com", "https://www.facebook.com/cafe", "https://instagram.com/cafe",
                      "https://xiaohongshu.com", "https://xhslink.com", "https://dianping.com", "https://tripadvisor.co.uk",
                      "https://booking.com", "https://airbnb.com"]
        for value in unsafe {
            await model.load(website: try XCTUnwrap(URL(string: value)), ownerSubject: "fixture", generation: 1)
            XCTAssertEqual(model.state, .rejected, value)
        }
        XCTAssertEqual(reader.calls, 0)
        XCTAssertNil(model.image)
        XCTAssertNil(model.sourceURL)
    }

    func testImageBytesProduceBoundedThumbnailAndOriginalWebsiteAttribution() async throws {
        let reader = WebsiteFixtureReader(result: .success(try imageData(width: 1_800)))
        let model = model(reader)
        await model.load(website: website, ownerSubject: "fixture", generation: 1)
        let image = try XCTUnwrap(model.image?.cgImage)
        XCTAssertLessThanOrEqual(max(image.width, image.height), 1_600)
        XCTAssertGreaterThan(image.width, 0)
        XCTAssertEqual(model.sourceURL, website)
        XCTAssertEqual(model.state, .loaded)
        XCTAssertFalse(model.isLoading)
    }

    func testMissingMalformedAndOversizedImageDataNeverBecomePhotos() async {
        let results: [Data?] = [nil, Data("Website title is not an image".utf8),
                               Data(repeating: 0, count: LiveBusinessWebsitePhotoModel.maximumImageBytes + 1)]
        for (index, data) in results.enumerated() {
            let model = model(WebsiteFixtureReader(result: .success(data)))
            await model.load(website: website, ownerSubject: "fixture", generation: 1)
            XCTAssertEqual(model.state, index == 0 ? .missing : .failed)
            XCTAssertNil(model.image)
            XCTAssertNil(model.sourceURL)
        }
    }

    func testCancelClearsStateAndIgnoresLateImage() async throws {
        let reader = WebsiteFixtureReader(ignoresCancellation: true)
        let model = model(reader)
        let task = Task { await model.load(website: website, ownerSubject: "fixture", generation: 1) }
        await reader.waitForStart()
        model.cancel()
        XCTAssertFalse(model.isLoading)
        reader.complete(try imageData())
        await task.value
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.image)
        XCTAssertNil(model.sourceURL)
    }

    func testChangedSessionCannotPublishAwaitedImage() async throws {
        var current = true
        let reader = WebsiteFixtureReader()
        let model = LiveBusinessWebsitePhotoModel(readerFactory: { reader }, sessionIsCurrent: { _, _ in current })
        let task = Task { await model.load(website: website, ownerSubject: "fixture", generation: 1) }
        await reader.waitForStart()
        current = false
        reader.complete(try imageData())
        await task.value
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.image)
        XCTAssertNil(model.sourceURL)
    }

    func testNewWebsiteCannotBeReplacedByOldResponse() async throws {
        let stale = WebsiteFixtureReader(ignoresCancellation: true)
        let fresh = WebsiteFixtureReader(result: .success(try imageData()))
        var readers = [stale, fresh]
        let model = LiveBusinessWebsitePhotoModel(readerFactory: { readers.removeFirst() }, sessionIsCurrent: { _, _ in true })
        let oldTask = Task { await model.load(website: website, ownerSubject: "fixture", generation: 1) }
        await stale.waitForStart()
        let next = URL(string: "https://another.example.com/")!
        await model.load(website: next, ownerSubject: "fixture", generation: 1)
        stale.complete(try imageData())
        await oldTask.value
        XCTAssertEqual(model.sourceURL, next)
        XCTAssertEqual(model.state, .loaded)
        XCTAssertNotNil(model.image)
    }

    func testDeadlineCancelsReaderWithoutPublishingLateContent() async {
        let reader = WebsiteFixtureReader()
        let model = LiveBusinessWebsitePhotoModel(readerFactory: { reader }, sessionIsCurrent: { _, _ in true },
                                                 timeoutNanoseconds: 1_000_000)
        await model.load(website: website, ownerSubject: "fixture", generation: 1)
        XCTAssertEqual(reader.cancellations, 1)
        XCTAssertEqual(model.state, .failed)
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.image)
    }

    func testSocialPreviewRedirectPolicyAllowsCanonicalHTTPSAndBlocksSSRF() throws {
        let threadsSource = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://www.threads.net/@author/post/Branch1")!))
        let igSource = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://instagram.com/reel/DL1XY90vtPU/")!))

        // Safe canonical HTTPS redirects allowed for hops 0, 1, 2; blocked once hop >= maxRedirects (3).
        let canonicalThreads = try XCTUnwrap(URL(string: "https://www.threads.com/@author/post/Branch1/"))
        for hop in 0..<LiveSocialPreviewRedirectPolicy.maxRedirects {
            XCTAssertEqual(
                LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(canonicalThreads, redirectCount: hop, for: threadsSource, image: false),
                canonicalThreads
            )
        }
        XCTAssertNil(
            LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(canonicalThreads, redirectCount: LiveSocialPreviewRedirectPolicy.maxRedirects, for: threadsSource, image: false)
        )

        let canonicalIG = try XCTUnwrap(URL(string: "https://www.instagram.com/creator.name/reel/DL1XY90vtPU/"))
        XCTAssertEqual(
            LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(canonicalIG, redirectCount: 0, for: igSource, image: false),
            canonicalIG
        )

        // Safe CDN image redirects allowed up to 3 hops.
        let cdnTarget = try XCTUnwrap(URL(string: "https://scontent-tpe1-1.cdninstagram.com/v/t51.2885-15/photo.jpg"))
        XCTAssertEqual(
            LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(cdnTarget, redirectCount: 2, for: igSource, image: true),
            cdnTarget
        )
        XCTAssertNil(
            LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(cdnTarget, redirectCount: 3, for: igSource, image: true)
        )

        // Unsafe / SSRF / login / non-HTTPS / private-IP redirects strictly blocked.
        let unsafeTargets = [
            "http://www.threads.com/@author/post/Branch1",
            "https://127.0.0.1/@author/post/Branch1",
            "https://169.254.169.254/latest/meta-data/",
            "https://2130706433/@author/post/Branch1",
            "https://0x7f000001/@author/post/Branch1",
            "https://[::1]/@author/post/Branch1",
            "https://localhost/@author/post/Branch1",
            "https://threads.local/@author/post/Branch1",
            "https://user:pass@www.threads.com/@author/post/Branch1",
            "https://www.threads.com:8443/@author/post/Branch1",
            "https://www.threads.com.evil.test/@author/post/Branch1",
            "https://www.threads.com/@author/post/OTHER",
            "https://www.instagram.com/accounts/login/",
            "https://evil.example/photo.jpg",
            "https://fbcdn.net.evil.test/photo.jpg"
        ]
        for raw in unsafeTargets {
            let url = try XCTUnwrap(URL(string: raw), raw)
            XCTAssertNil(
                LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(url, redirectCount: 0, for: threadsSource, image: false),
                "HTML redirect must reject \(raw)"
            )
            XCTAssertNil(
                LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(url, redirectCount: 0, for: threadsSource, image: true),
                "Image redirect must reject \(raw)"
            )
        }
    }

    func testSocialPreviewRedirectPolicyFuzzPropertyInvariants() throws {
        var state: UInt64 = 0xBEEF_5061
        func nextInt(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state % UInt64(upper))
        }
        let source = try XCTUnwrap(LiveSourcePostURL.parse(URL(string: "https://www.threads.net/@demo/post/ABC_123")!))
        let schemes = ["https", "http", "file", "ftp"]
        let hosts = ["www.threads.com", "threads.net", "scontent.cdninstagram.com", "scontent.fbcdn.net",
                     "127.0.0.1", "169.254.169.254", "localhost", "evil.internal", "threads.com.evil.com"]
        let paths = ["/@demo/post/ABC_123", "/@demo/post/OTHER", "/accounts/login/", "/v/photo.jpg"]

        for _ in 0..<200 {
            let scheme = schemes[nextInt(schemes.count)]
            let host = hosts[nextInt(hosts.count)]
            let path = paths[nextInt(paths.count)]
            let hasCreds = nextInt(4) == 0
            let hasPort = nextInt(4) == 0
            let hop = nextInt(6)
            let isImage = nextInt(2) == 0
            let raw = "\(scheme)://\(hasCreds ? "u:p@" : "")\(host)\(hasPort ? ":8443" : "")\(path)"
            guard let url = URL(string: raw) else { continue }
            let accepted = LiveSocialPreviewRedirectPolicy.validatedRedirectTarget(url, redirectCount: hop, for: source, image: isImage)
            if let accepted {
                XCTAssertLessThan(hop, LiveSocialPreviewRedirectPolicy.maxRedirects)
                XCTAssertEqual(accepted.scheme?.lowercased(), "https")
                XCTAssertNil(accepted.user)
                XCTAssertNil(accepted.password)
                XCTAssertNil(accepted.port)
                if isImage {
                    XCTAssertTrue(LiveSocialPreviewRedirectPolicy.isAllowedCDNImageURL(accepted))
                } else {
                    XCTAssertTrue(LiveSocialPreviewStore.samePost(accepted, as: source))
                }
            }
        }
    }

    private func model(_ reader: WebsiteFixtureReader) -> LiveBusinessWebsitePhotoModel {
        LiveBusinessWebsitePhotoModel(readerFactory: { reader }, sessionIsCurrent: { _, _ in true })
    }

    private func imageData(width: Int = 80) throws -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(width), height: 100), format: format).image { context in
            UIColor.systemBlue.setFill(); context.cgContext.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: 100))
        }
        return try XCTUnwrap(image.pngData())
    }
}

@MainActor
private final class WebsiteFixtureReader: LiveBusinessWebsitePhotoReading {
    let result: Result<Data?, Error>?
    let ignoresCancellation: Bool
    private(set) var calls = 0
    private(set) var cancellations = 0
    private var pending: CheckedContinuation<Data?, Error>?
    private var started: CheckedContinuation<Void, Never>?
    init(result: Result<Data?, Error>? = nil, ignoresCancellation: Bool = false) {
        self.result = result; self.ignoresCancellation = ignoresCancellation
    }
    func imageData(for website: URL) async throws -> Data? {
        calls += 1
        started?.resume(); started = nil
        if let result { return try result.get() }
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func waitForStart() async {
        if calls > 0 { return }
        await withCheckedContinuation { started = $0 }
    }
    func complete(_ data: Data?) { let value = pending; pending = nil; value?.resume(returning: data) }
    func cancel() {
        cancellations += 1
        if !ignoresCancellation { let value = pending; pending = nil; value?.resume(throwing: CancellationError()) }
    }
}
#endif
