import CoreLocation
import XCTest
@testable import SAVE

private final class PhotoOCREmptyGooglePlacesService: GooglePlacesServiceProtocol {
    func searchPlace(query: String, near: CLLocationCoordinate2D?) async throws -> [GooglePlaceMatch] {
        []
    }

    func getPlaceDetails(placeId: String) async throws -> GooglePlaceDetails {
        throw GooglePlacesError.noResults
    }

    func photoURL(reference: String, maxWidth: Int) -> URL? {
        nil
    }
}

private final class PhotoOCREmptyPublicSearchService: PublicSourceSearchServiceProtocol {
    func search(query: String) async throws -> [PublicSourceSearchResult] {
        []
    }
}

private final class PhotoOCRSemanticAnalyzerStub: SocialSemanticAnalyzing {
    var calls: [(caption: String, ocrText: String?)] = []
    var response: (String, String?) -> SocialSemanticResult

    init(_ response: @escaping (String, String?) -> SocialSemanticResult) {
        self.response = response
    }

    func analyze(caption: String, ocrText: String?) async -> SocialSemanticResult {
        calls.append((caption, ocrText))
        return response(caption, ocrText)
    }
}

final class PhotoOCRPlaceExtractionTests: XCTestCase {
    private let ericScreenshotText = """
    ray_eat_food 和其他人都說讚
    huhgry — Circum- —
    .
    真的是無懈可擊！
    不可能等了一年一枝封神，這是我今年三刷最愛的饗宴！

    Chef Leo把華人對味道的記憶拆解，從宋代蟹釀橙、蔥油麵
    條一路吃到夜市沙茶沙爹滷鮑魚麵，把台灣小吃昇華到下一個
    層次。

    主食是鑊氣超棒的蟹黃炊飯，龍肚還有鮑魚、和牛臉頰的宮保
    三吃，講真的每道都非常優秀，台北饗宴的全能高光。

    如果你也想要一場完美饗宴，這家是Circum-，分享給你。

    午間套餐 NT$2,880 / 套
    晚間套餐 NT$4,980 / 套
    .
    鹹檸檬 / 魚子醬 / 馬鈴薯
    海膽 / 湯葉 / 花雕酒
    鳳魚 / 薏米 / 九層塔
    魚翅 / 柴魚 / 土雞蛋
    柑橘 / 昆布 / 老母雞
    圓豬 / 黃酸菜 / 酸菜心
    龍蝦 / 瑤柱 / 蛋黃
    A4和牛 / 鮑魚 / 二荊條
    水梨 / 蜂蜜 / 羅漢果
    白鳳豆 / 丁香 / 陳皮
    黑芝麻 / 白芝麻 / 松子

    餐點：4.8/5
    環境：4.6/5
    服務：4.6/5
    整體：4.6/5
    """

    private var ericScreenshotWithSplitLineRatings: String {
        ericScreenshotText
            .replacingOccurrences(of: "餐點：4.8/5", with: "餐點：\n4.8/5")
            .replacingOccurrences(of: "環境：4.6/5", with: "環境：\n4.6/5")
    }

    @MainActor
    func testEricScreenshotCleanAndSplitRatingOCRExtractsCircumNotLunchMenuPrice() {
        let parser = SocialPlaceParser()
        let service = SocialLinkReviewCandidateService(
            googlePlacesService: PhotoOCREmptyGooglePlacesService(),
            publicSourceSearchService: PhotoOCREmptyPublicSearchService(),
            captionVenueExtractor: nil
        )

        for sample in [ericScreenshotText, ericScreenshotWithSplitLineRatings] {
            let analysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
                sourceURL: "",
                resolvedURL: "",
                sharedTitle: nil,
                sharedText: sample,
                metadataTitle: nil,
                metadataDescription: nil,
                ocrLines: []
            ))
            XCTAssertEqual(analysis.placesFound.map(\.displayName), ["Circum-"])

            let candidates = service.reviewCandidatesOrSourceOnly(fromEvidenceText: sample, sourceURL: "")
            XCTAssertEqual(candidates.map(\.candidateName), ["Circum-"])
            for candidate in candidates {
                XCTAssertFalse(candidate.candidateName.contains("午間套餐"))
                XCTAssertFalse(candidate.candidateName.contains("2,880"))
                XCTAssertFalse(candidate.candidateName.contains("鹹檸檬"))
                XCTAssertFalse(candidate.candidateName.contains("8/5"))
                XCTAssertFalse(candidate.candidateName.contains("6/5"))
            }
        }
    }

    /// Parameterized matrix invariant: every combination of currency symbol/code,
    /// ASCII/fullwidth comma & digits, decimal, or per-unit suffix must be
    /// classified as menu/price and rejected as a venue name.
    @MainActor
    func testPriceAndMenuRejectionMatrixInvariant() {
        let currencies = ["$", "＄", "NT$", "NT＄", "NTD ", "TWD ", "¥", "￥", "€", "£", "USD ", "JPY ", "KRW ", "HKD "]
        let amounts = ["85", "350", "1,200", "2,880", "2，880", "12,000", "２，８８０", "18.50"]
        for currency in currencies {
            for amount in amounts {
                let sample = "\(currency)\(amount)"
                XCTAssertTrue(
                    SocialPlaceEvidenceScorer.looksLikeMenuOrPriceLine(sample),
                    "Price sample must be flagged: \(sample)"
                )
                XCTAssertFalse(
                    SocialPlaceEvidenceScorer.isUsableCandidateName(sample),
                    "Price sample must not be usable venue name: \(sample)"
                )
            }
        }

        let suffixes = ["/ 套", "／套", "/ 人", "／人", "/ 份", "/ 位", "/ set", "/ person", "/ pax"]
        for suffix in suffixes {
            let sample = "1,500 \(suffix)"
            XCTAssertTrue(
                SocialPlaceEvidenceScorer.looksLikeMenuOrPriceLine(sample),
                "Per-unit suffix must be flagged: \(sample)"
            )
            XCTAssertFalse(
                SocialPlaceEvidenceScorer.isUsableCandidateName(sample),
                "Per-unit suffix must not be usable venue name: \(sample)"
            )
        }

        let namedOffers = [
            "午間套餐 NT$2,880",
            "午間套餐 NT＄2，880",
            "午間套餐 NT$2,880 / 套",
            "晚間套餐 NT$4,980 / 套",
            "2,880元",
            "2，880元",
            "12,000円",
            "雙人套餐",
            "低消 $300",
            "商業午餐 480",
            "Tasting menu $185",
            "Set menu NT$1,680 / set",
            "價位menu"
        ]
        for line in namedOffers {
            XCTAssertTrue(SocialPlaceEvidenceScorer.looksLikeMenuOrPriceLine(line), "Expected menu/price rejection: \(line)")
            XCTAssertFalse(SocialPlaceEvidenceScorer.isUsableCandidateName(line), "Expected unusable name: \(line)")
        }
    }

    /// Real-world Taiwan & global venues containing numbers, colons, hyphens,
    /// decimals, or substrings like "NT" / "Menu" must remain valid candidates.
    @MainActor
    func testRealWorldNumericAndPunctuatedVenuesAreNeverFalselyRejected() {
        let validVenues = [
            "Circum-",
            "50嵐",
            "85度C",
            "1010湘",
            "22:02 火鍋。樂活",
            "Studio 4.5",
            "A5和牛燒肉",
            "Bar Nine",
            "MINT 20",
            "Menuet Cafe",
            "八和和牛燒肉專門店",
            "Simple Kaffa",
            "Café de Flore",
            "牛喜壽喜燒",
            "初泰 Pikul"
        ]
        for venue in validVenues {
            XCTAssertFalse(
                SocialPlaceEvidenceScorer.looksLikeMenuOrPriceLine(venue),
                "Valid venue must not be flagged as menu/price: \(venue)"
            )
            XCTAssertFalse(
                SocialPlaceEvidenceScorer.looksLikeReviewMetricLine(venue),
                "Valid venue must not be flagged as review metric: \(venue)"
            )
            XCTAssertTrue(
                SocialPlaceEvidenceScorer.isUsableCandidateName(venue),
                "Valid venue must remain usable: \(venue)"
            )
        }
    }

    /// Parameterized matrix invariant: decimal/star/fraction ratings never pass
    /// `isUsableCandidateName` or trigger `numberedCandidates`, while genuine
    /// numbered venue lists remain intact.
    @MainActor
    func testReviewMetricsAndDecimalRatingsMatrixInvariant() {
        let metricLines = [
            "餐點：4.8/5",
            "餐點：4.8 / 5.0",
            "環境：4.6/5",
            "服務：4.6/5",
            "整體：4.6/5",
            "4.8/5",
            "4.8 / 5",
            "4.8 / 5.0",
            "4.8★",
            "⭐4.8",
            "4.8分",
            "9.5/10"
        ]
        for metric in metricLines {
            XCTAssertTrue(
                SocialPlaceEvidenceScorer.looksLikeReviewMetricLine(metric),
                "Review metric must be flagged: \(metric)"
            )
            XCTAssertFalse(
                SocialPlaceEvidenceScorer.isUsableCandidateName(metric),
                "Review metric must not be usable candidate name: \(metric)"
            )
        }

        for nonLetter in ["8/5", "6/5", "1234", "4.8", "---"] {
            XCTAssertFalse(
                SocialPlaceEvidenceScorer.isUsableCandidateName(nonLetter),
                "Non-letter token must not be usable candidate name: \(nonLetter)"
            )
        }

        let parser = SocialPlaceParser()
        let decimalOnly = "4.8/5\n4.6 / 5.0\n9.5/10\n4.8分\n⭐4.8"
        let decimalAnalysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
            sourceURL: "",
            resolvedURL: "",
            sharedTitle: nil,
            sharedText: decimalOnly,
            metadataTitle: nil,
            metadataDescription: nil,
            ocrLines: []
        ))
        XCTAssertTrue(decimalAnalysis.placesFound.isEmpty)

        let numberedList = """
        1. Simple Kaffa
        2. 興波咖啡
        3) Studio 4.5
        """
        let listAnalysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
            sourceURL: "",
            resolvedURL: "",
            sharedTitle: nil,
            sharedText: numberedList,
            metadataTitle: nil,
            metadataDescription: nil,
            ocrLines: []
        ))
        XCTAssertEqual(listAnalysis.placesFound.map(\.displayName), ["Simple Kaffa", "興波咖啡", "Studio 4.5"])
    }

    @MainActor
    func testSlashPrefixSkipsPricesUnitsAndMultiSlashIngredientsBeforeAddress() {
        let cases: [(caption: String, expected: String)] = [
            (
                """
                午間套餐 NT$2,880 / 套
                鹹檸檬 / 魚子醬 / 馬鈴薯
                Circum- / 台北晶華
                台北市中山區中山北路二段39巷3號
                """,
                "Circum-"
            ),
            (
                """
                午間套餐 NT＄2，880／套
                鹹檸檬／魚子醬／馬鈴薯
                Bar Nine / Taipei
                台北市大安區仁愛路四段100號
                """,
                "Bar Nine"
            ),
            (
                """
                牛寓 / 以下餐點及價位
                台北市大安區仁愛路四段100號
                """,
                "牛寓"
            ),
            (
                """
                YAKINIKU 37west NY / 吟コース / ¥24000(税込)
                東京都港区六本木1-2-3號
                """,
                "YAKINIKU 37west NY"
            )
        ]
        let parser = SocialPlaceParser()
        for entry in cases {
            let analysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
                sourceURL: "",
                resolvedURL: "",
                sharedTitle: nil,
                sharedText: entry.caption,
                metadataTitle: nil,
                metadataDescription: nil,
                ocrLines: []
            ))
            XCTAssertEqual(analysis.placesFound.first?.displayName, entry.expected)
        }
    }

    @MainActor
    func testChineseIntroAndDashHeaderBoundaryCasesAndFalsePositiveGuards() {
        let parser = SocialPlaceParser()

        let nonVenueProse = """
        foodie — Taipei —
        這家是我今年最愛的餐廳，超級推薦！
        這家是預約制無菜單料理。
        午間套餐 NT$2,880 / 套
        鹹檸檬 / 魚子醬 / 馬鈴薯
        """
        let proseAnalysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
            sourceURL: "",
            resolvedURL: "",
            sharedTitle: nil,
            sharedText: nonVenueProse,
            metadataTitle: nil,
            metadataDescription: nil,
            ocrLines: []
        ))
        XCTAssertTrue(proseAnalysis.placesFound.isEmpty, "Unexpected candidates: \(proseAnalysis.placesFound.map(\.displayName))")

        let introMatrix: [(text: String, expected: [String])] = [
            ("這家是Circum-、那家是Logy，分享給你。", ["Circum-", "Logy"]),
            ("這家是Circum-✨\n午間套餐 NT$2,880 / 套", ["Circum-"]),
            ("這家是Circum-（台北晶華）", ["Circum-"]),
            ("huhgry — Circum- —\n午間套餐 NT$2,880 / 套", ["Circum-"]),
            ("huhgry – Circum- –", ["Circum-"]),
            ("huhgry - Circum- -", ["Circum-"]),
            ("@huhgry — Circum- —", ["Circum-"])
        ]
        for item in introMatrix {
            let analysis = parser.analyze(evidence: SocialPlaceSourceEvidence(
                sourceURL: "",
                resolvedURL: "",
                sharedTitle: nil,
                sharedText: item.text,
                metadataTitle: nil,
                metadataDescription: nil,
                ocrLines: []
            ))
            XCTAssertEqual(
                analysis.placesFound.map(\.displayName),
                item.expected,
                "Unexpected extraction for: \(item.text)"
            )
        }
    }

    @MainActor
    func testPhotoOCRSharedTextRoutesThroughSemanticAnalyzerWithOfflineFallback() async {
        let semanticStub = PhotoOCRSemanticAnalyzerStub { caption, _ in
            guard caption.contains("Circum-") else {
                return SocialSemanticResult(status: "no_place_evidence", venues: [], reason: nil)
            }
            return SocialSemanticResult(
                status: "ready",
                venues: [
                    SocialSemanticVenue(
                        name: SocialSemanticField(value: "Circum-", quote: "這家是Circum-", source: "caption"),
                        branch: nil,
                        address: nil,
                        transport: nil,
                        mapStatus: "unverified",
                        matches: []
                    )
                ],
                reason: nil
            )
        }
        let service = SocialLinkReviewCandidateService(
            googlePlacesService: PhotoOCREmptyGooglePlacesService(),
            publicSourceSearchService: PhotoOCREmptyPublicSearchService(),
            captionVenueExtractor: nil,
            socialSemanticAnalyzer: semanticStub
        )

        let semanticCandidates = await service.reviewCandidates(fromSharedText: ericScreenshotWithSplitLineRatings)
        XCTAssertEqual(semanticStub.calls.count, 1)
        XCTAssertEqual(semanticCandidates.map(\.candidateName), ["Circum-"])
        XCTAssertFalse(semanticCandidates.first?.evidence.contains("Source URL: ") ?? true)

        // Short single-line place name queries skip the LLM round-trip.
        let shortQuery = await service.reviewCandidates(fromSharedText: "八和和牛")
        XCTAssertEqual(semanticStub.calls.count, 1)
        XCTAssertEqual(shortQuery.first?.candidateName, "八和和牛")

        // Offline / analysis_pending falls back cleanly to the hardened deterministic parser.
        let offlineStub = PhotoOCRSemanticAnalyzerStub { _, _ in .pending }
        let offlineService = SocialLinkReviewCandidateService(
            googlePlacesService: PhotoOCREmptyGooglePlacesService(),
            publicSourceSearchService: PhotoOCREmptyPublicSearchService(),
            captionVenueExtractor: nil,
            socialSemanticAnalyzer: offlineStub
        )
        let fallbackCandidates = await offlineService.reviewCandidates(fromSharedText: ericScreenshotWithSplitLineRatings)
        XCTAssertEqual(offlineStub.calls.count, 1)
        XCTAssertEqual(fallbackCandidates.map(\.candidateName), ["Circum-"])
    }
}
