import Combine
import Foundation
import Observation
import SwiftUI

nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case traditionalChinese = "zh-Hant"
    case simplifiedChinese = "zh-Hans"
    case japanese = "ja"
    case korean = "ko"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english:
            return "English"
        case .traditionalChinese:
            return "繁體中文"
        case .simplifiedChinese:
            return "简体中文"
        case .japanese:
            return "日本語"
        case .korean:
            return "한국어"
        }
    }

    var isChinese: Bool {
        switch self {
        case .traditionalChinese, .simplifiedChinese:
            return true
        case .english, .japanese, .korean:
            return false
        }
    }

    var localeIdentifier: String {
        switch self {
        case .english:
            return "en_US"
        case .traditionalChinese:
            return "zh_Hant_TW"
        case .simplifiedChinese:
            return "zh_Hans_CN"
        case .japanese:
            return "ja_JP"
        case .korean:
            return "ko_KR"
        }
    }

    func localized(
        english: String,
        traditionalChinese: String,
        simplifiedChinese: String,
        japanese: String,
        korean: String
    ) -> String {
        switch self {
        case .english:
            return english
        case .traditionalChinese:
            return traditionalChinese
        case .simplifiedChinese:
            return simplifiedChinese
        case .japanese:
            return japanese
        case .korean:
            return korean
        }
    }

    var serviceOutputInstruction: String {
        switch self {
        case .english:
            return "English"
        case .traditionalChinese:
            return "Traditional Chinese (zh-Hant). Use natural Taiwanese Traditional Chinese. Keep the Savvy brand name unchanged, but translate product concepts such as Map Stamp into natural Traditional Chinese."
        case .simplifiedChinese:
            return "Simplified Chinese (zh-Hans). Use natural Mainland Simplified Chinese. Keep the Savvy brand name unchanged, but translate product concepts such as Map Stamp into natural Simplified Chinese."
        case .japanese:
            return "Japanese (ja). Use natural, polite Japanese. Keep the Savvy brand name unchanged, but translate product concepts such as Map Stamp into natural Japanese."
        case .korean:
            return "Korean (ko). Use natural, polite Korean. Keep the Savvy brand name unchanged, but translate product concepts such as Map Stamp into natural Korean."
        }
    }
}

nonisolated enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case traditionalChinese = "zh-Hant"
    case simplifiedChinese = "zh-Hans"
    case japanese = "ja"
    case korean = "ko"

    var id: String { rawValue }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .system:
            return language.localized(
                english: "Follow iOS",
                traditionalChinese: "跟隨 iOS",
                simplifiedChinese: "跟随 iOS",
                japanese: "iOS の設定に従う",
                korean: "iOS 설정 따르기"
            )
        case .english: return AppLanguage.english.displayName
        case .traditionalChinese: return AppLanguage.traditionalChinese.displayName
        case .simplifiedChinese: return AppLanguage.simplifiedChinese.displayName
        case .japanese: return AppLanguage.japanese.displayName
        case .korean: return AppLanguage.korean.displayName
        }
    }
}

@Observable
final class AppLanguageSettings: ObservableObject {
    @ObservationIgnored private let storageKey = "save.appLanguage"
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let preferredLanguages: () -> [String]
    private var systemLanguage: AppLanguage

    var preference: AppLanguagePreference {
        didSet {
            userDefaults.set(preference.rawValue, forKey: storageKey)
            refreshSystemLanguage()
        }
    }

    /// Keep existing consumers and explicit language assignments working.
    var language: AppLanguage {
        get {
            switch preference {
            case .system: return systemLanguage
            case .english: return .english
            case .traditionalChinese: return .traditionalChinese
            case .simplifiedChinese: return .simplifiedChinese
            case .japanese: return .japanese
            case .korean: return .korean
            }
        }
        set {
            switch newValue {
            case .english: preference = .english
            case .traditionalChinese: preference = .traditionalChinese
            case .simplifiedChinese: preference = .simplifiedChinese
            case .japanese: preference = .japanese
            case .korean: preference = .korean
            }
        }
    }

    var locale: Locale { Locale(identifier: language.rawValue) }

    init(
        userDefaults: UserDefaults = .standard,
        preferredLanguages: @escaping () -> [String] = { Locale.preferredLanguages }
    ) {
        self.userDefaults = userDefaults
        self.preferredLanguages = preferredLanguages
        self.systemLanguage = Self.resolveSystemLanguage(preferredLanguages())
        self.preference = AppLanguagePreference(rawValue: userDefaults.string(forKey: storageKey) ?? "") ?? .system
    }

    static func resolveSystemLanguage(_ preferences: [String]) -> AppLanguage {
        let supported = AppLanguage.allCases.map(\.rawValue)
        let resolved = Bundle.preferredLocalizations(from: supported, forPreferences: preferences).first
        return AppLanguage(rawValue: resolved ?? "") ?? .english
    }

    func refreshSystemLanguage() {
        systemLanguage = Self.resolveSystemLanguage(preferredLanguages())
    }

    func text(_ key: SaveTextKey) -> String {
        SaveText.text(key, language: language)
    }

    func localized(
        english: String,
        traditionalChinese: String,
        simplifiedChinese: String,
        japanese: String,
        korean: String
    ) -> String {
        language.localized(
            english: english,
            traditionalChinese: traditionalChinese,
            simplifiedChinese: simplifiedChinese,
            japanese: japanese,
            korean: korean
        )
    }

    func memoWaitingText(_ count: Int) -> String {
        switch language {
        case .english:
            return count == 1 ? "Savvy has 1 clue waiting" : "Savvy has \(count) clues waiting"
        case .traditionalChinese:
            return count == 1 ? "Savvy 有 1 個線索等你確認" : "Savvy 有 \(count) 個線索等你確認"
        case .simplifiedChinese:
            return count == 1 ? "Savvy 有 1 条线索等你确认" : "Savvy 有 \(count) 条线索等你确认"
        case .japanese:
            return "Savvy に確認待ちの手がかりが \(count) 件あります"
        case .korean:
            return "Savvy에 확인 대기 중인 단서가 \(count)개 있어요"
        }
    }

    func savedCountText(_ count: Int) -> String {
        switch language {
        case .english:
            return "\(count) Map Stamps"
        case .traditionalChinese:
            return "\(count) 個地圖章"
        case .simplifiedChinese:
            return "\(count) 个地图章"
        case .japanese:
            return "マップスタンプ \(count) 件"
        case .korean:
            return "맵 스탬프 \(count)개"
        }
    }

    func visitedCountText(_ count: Int) -> String {
        switch language {
        case .english:
            return count == 1 ? "1 visited place" : "\(count) visited places"
        case .traditionalChinese:
            return "\(count) 個去過地點"
        case .simplifiedChinese:
            return "\(count) 个去过地点"
        case .japanese:
            return "訪問済み \(count) 件"
        case .korean:
            return "방문한 장소 \(count)곳"
        }
    }

    func proofBackedCountText(_ count: Int) -> String {
        switch language {
        case .english:
            return count == 1 ? "1 proof-backed place" : "\(count) proof-backed places"
        case .traditionalChinese:
            return "\(count) 個有憑證地點"
        case .simplifiedChinese:
            return "\(count) 个有凭证地点"
        case .japanese:
            return "根拠あり \(count) 件"
        case .korean:
            return "근거 있는 장소 \(count)곳"
        }
    }

    func cityCountText(_ count: Int) -> String {
        switch language {
        case .english:
            return "\(count) city stamps"
        case .traditionalChinese:
            return "\(count) 個城市章"
        case .simplifiedChinese:
            return "\(count) 个城市章"
        case .japanese:
            return "都市スタンプ \(count) 件"
        case .korean:
            return "도시 스탬프 \(count)개"
        }
    }

    func waitingPlaceText(_ count: Int) -> String {
        switch language {
        case .english:
            return count == 1 ? "1 maybe place" : "\(count) maybe places"
        case .traditionalChinese:
            return count == 1 ? "1 個待確認地點" : "\(count) 個待確認地點"
        case .simplifiedChinese:
            return "\(count) 个待确认地点"
        case .japanese:
            return "確認待ち \(count) 件"
        case .korean:
            return "확인 대기 장소 \(count)곳"
        }
    }
}

private struct AppLanguageSettingsKey: EnvironmentKey {
    static let defaultValue = AppLanguageSettings()
}

extension EnvironmentValues {
    var appLanguageSettings: AppLanguageSettings {
        get { self[AppLanguageSettingsKey.self] }
        set { self[AppLanguageSettingsKey.self] = newValue }
    }
}

enum SaveTextKey: CaseIterable {
    case appName
    case opening
    case openingHint
    case tripLinkReady
    case tripLinkMessage
    case ok
    case cantSignIn
    case googleNotEnabled
    case googleNotEnabledMessage
    case appNotAllowed
    case appNotAllowedMessage
    case authSetupNeeded
    case genericSignInError
    case signInOrCreateAccount
    case continueWithGoogle
    case orUseEmail
    case emailAddress
    case sendCode
    case verificationCode
    case verify
    case signInTagline
    case signInDescription
    case capture
    case captureSubtitle
    case review
    case reviewSubtitle
    case save
    case saveSubtitle
    case profileTitle
    case edit
    case editPassport
    case editPassportDescription
    case saving
    case passportName
    case name
    case accountManagedByLogin
    case localMemoHelper
    case memoHelper
    case reviewFirst
    case editPassportAccessibility
    case passportStamps
    case memoBook
    case memoryCards
    case visited
    case proofBacked
    case cities
    case waitingClues
    case memberSince
    case passportControls
    case localMemory
    case language
    case chooseLanguage
    case languageDescription
    case signOut
    case askPlaceholder
    case openReviewCandidates
    case memoSorting
    case cancel
    case back
    case tryAgain
    case backToCommands
    case closeDrawerContent
    case thinking
    case answer
    case couldntFinish
    case commands
    case loadingSubtitle
    case answerSubtitle
    case errorSubtitle
}

enum SaveText {
    static func text(_ key: SaveTextKey, language: AppLanguage) -> String {
        switch key {
        case .appName:
            return "Savvy"
        case .opening:
            return language.localized(
                english: "Opening Savvy",
                traditionalChinese: "正在打開 Savvy",
                simplifiedChinese: "正在打开 Savvy",
                japanese: "Savvy を開いています",
                korean: "Savvy 여는 중"
            )
        case .openingHint:
            return language.localized(
                english: "Waking up your place memory",
                traditionalChinese: "整理你的地點記憶",
                simplifiedChinese: "整理你的地点记忆",
                japanese: "場所の記憶を呼び起こしています",
                korean: "장소 기억을 불러오는 중"
            )
        case .tripLinkReady:
            return language.localized(
                english: "Trip Preview Parked",
                traditionalChinese: "行程預覽暫不開放",
                simplifiedChinese: "行程预览暂未开放",
                japanese: "旅行プレビューは一時停止中",
                korean: "여행 미리보기 일시 중단"
            )
        case .tripLinkMessage:
            return language.localized(
                english: "%@ has %d stops. Full trip import is outside this public test; save individual places as Map Stamps for now.",
                traditionalChinese: "「%@」有 %d 個地點。完整行程匯入不在這次 public test 內；目前請先把單一地點保存成地圖章。",
                simplifiedChinese: "“%@”包含 %d 个地点。完整行程导入暂不在本次公测范围内；目前请先将单个地点保存为地图章。",
                japanese: "「%@」には %d 件の場所があります。行程全体の一括インポートは今回の公開テスト対象外です。まずは個別の場所をマップスタンプとして保存してください。",
                korean: "‘%@’에 %d개의 장소가 있습니다. 전체 일정 가져오기는 이번 공개 테스트에 포함되지 않습니다. 당분간 개별 장소를 맵 스탬프로 저장해 주세요."
            )
        case .ok:
            return language.localized(
                english: "OK",
                traditionalChinese: "好",
                simplifiedChinese: "好",
                japanese: "OK",
                korean: "확인"
            )
        case .cantSignIn:
            return language.localized(
                english: "Can't Sign In",
                traditionalChinese: "無法登入",
                simplifiedChinese: "无法登录",
                japanese: "サインインできません",
                korean: "로그인할 수 없음"
            )
        case .googleNotEnabled:
            return language.localized(
                english: "Google Isn't Enabled",
                traditionalChinese: "Google 登入尚未啟用",
                simplifiedChinese: "Google 登录尚未启用",
                japanese: "Google サインインが無効です",
                korean: "Google 로그인이 활성화되지 않음"
            )
        case .googleNotEnabledMessage:
            return language.localized(
                english: "Turn on Google in Privy, or use email sign-in for now.",
                traditionalChinese: "請在 Privy 啟用 Google，或先用電子信箱登入。",
                simplifiedChinese: "请在 Privy 中启用 Google，或先使用电子邮箱登录。",
                japanese: "Privy で Google を有効にするか、今はメールでサインインしてください。",
                korean: "Privy에서 Google을 활성화하거나, 지금은 이메일로 로그인해 주세요."
            )
        case .appNotAllowed:
            return language.localized(
                english: "App Not Allowed",
                traditionalChinese: "App 尚未允許",
                simplifiedChinese: "App 尚未允许",
                japanese: "アプリが許可されていません",
                korean: "허용되지 않은 앱"
            )
        case .appNotAllowedMessage:
            return language.localized(
                english: "Add com.wanderly.app to the allowed app identifiers in Privy.",
                traditionalChinese: "請把 com.wanderly.app 加到 Privy 允許的 app identifiers。",
                simplifiedChinese: "请将 com.wanderly.app 添加到 Privy 允许的 app identifiers 中。",
                japanese: "Privy の許可済みアプリ識別子に com.wanderly.app を追加してください。",
                korean: "Privy의 허용된 앱 식별자에 com.wanderly.app을 추가해 주세요."
            )
        case .authSetupNeeded:
            return language.localized(
                english: "Auth Setup Needed",
                traditionalChinese: "需要設定登入",
                simplifiedChinese: "需要配置登录",
                japanese: "認証設定が必要です",
                korean: "인증 설정 필요"
            )
        case .genericSignInError:
            return language.localized(
                english: "Something went wrong. Try again in a moment.",
                traditionalChinese: "剛剛沒成功，請稍後再試一次。",
                simplifiedChinese: "刚才没有成功，请稍后再试一次。",
                japanese: "うまくいきませんでした。少ししてからもう一度お試しください。",
                korean: "문제가 발생했습니다. 잠시 후 다시 시도해 주세요."
            )
        case .signInOrCreateAccount:
            return language.localized(
                english: "Sign in or create an account",
                traditionalChinese: "登入或建立帳號",
                simplifiedChinese: "登录或创建账号",
                japanese: "サインインまたはアカウント作成",
                korean: "로그인 또는 계정 만들기"
            )
        case .continueWithGoogle:
            return language.localized(
                english: "Continue with Google",
                traditionalChinese: "使用 Google 繼續",
                simplifiedChinese: "使用 Google 继续",
                japanese: "Google で続ける",
                korean: "Google로 계속하기"
            )
        case .orUseEmail:
            return language.localized(
                english: "or use email",
                traditionalChinese: "或用電子信箱",
                simplifiedChinese: "或使用电子邮箱",
                japanese: "またはメールで続ける",
                korean: "또는 이메일 사용"
            )
        case .emailAddress:
            return language.localized(
                english: "Email address",
                traditionalChinese: "電子信箱",
                simplifiedChinese: "电子邮箱",
                japanese: "メールアドレス",
                korean: "이메일 주소"
            )
        case .sendCode:
            return language.localized(
                english: "Send Code",
                traditionalChinese: "寄出驗證碼",
                simplifiedChinese: "发送验证码",
                japanese: "認証コードを送信",
                korean: "인증 코드 보내기"
            )
        case .verificationCode:
            return language.localized(
                english: "Verification code",
                traditionalChinese: "驗證碼",
                simplifiedChinese: "验证码",
                japanese: "認証コード",
                korean: "인증 코드"
            )
        case .verify:
            return language.localized(
                english: "Verify",
                traditionalChinese: "驗證",
                simplifiedChinese: "验证",
                japanese: "確認する",
                korean: "인증하기"
            )
        case .signInTagline:
            return language.localized(
                english: "Your private place memory.",
                traditionalChinese: "你的私人地點記憶。",
                simplifiedChinese: "你的私人地点记忆。",
                japanese: "あなただけの場所の記憶。",
                korean: "나만의 프라이빗 장소 기억."
            )
        case .signInDescription:
            return language.localized(
                english: "Drop in a place clue. Savvy keeps the source, asks before saving, then helps you decide later.",
                traditionalChinese: "丟進一個地點線索。Savvy 會保留來源、先讓你確認，之後再幫你做決定。",
                simplifiedChinese: "丢进一条地点线索。Savvy 会保留来源、先让你确认，之后再帮你做决定。",
                japanese: "場所の手がかりを入れるだけ。Savvy が元情報を残し、保存前に確認してから、あとで選ぶのを手伝います。",
                korean: "장소 단서를 넣어 두세요. Savvy가 출처를 남기고, 저장 전에 확인한 뒤 나중에 선택하도록 도와줍니다."
            )
        case .capture:
            return language.localized(
                english: "Capture",
                traditionalChinese: "收進來",
                simplifiedChinese: "收进来",
                japanese: "取り込む",
                korean: "수집"
            )
        case .captureSubtitle:
            return language.localized(
                english: "link or media",
                traditionalChinese: "連結、貼文、截圖",
                simplifiedChinese: "链接、帖子、截图",
                japanese: "リンク・投稿・スクショ",
                korean: "링크·게시물·스크린샷"
            )
        case .review:
            return language.localized(
                english: "Review",
                traditionalChinese: "確認",
                simplifiedChinese: "确认",
                japanese: "確認",
                korean: "확인"
            )
        case .reviewSubtitle:
            return language.localized(
                english: "with evidence",
                traditionalChinese: "看證據再存",
                simplifiedChinese: "看证据再存",
                japanese: "根拠を見てから保存",
                korean: "근거를 보고 저장"
            )
        case .save:
            return language.localized(
                english: "Save",
                traditionalChinese: "存下",
                simplifiedChinese: "存下",
                japanese: "保存",
                korean: "저장"
            )
        case .saveSubtitle:
            return language.localized(
                english: "Map Stamps",
                traditionalChinese: "變成地圖章",
                simplifiedChinese: "变成地图章",
                japanese: "マップスタンプに",
                korean: "맵 스탬프로"
            )
        case .profileTitle:
            return language.localized(
                english: "Savvy Passport",
                traditionalChinese: "Savvy 護照",
                simplifiedChinese: "Savvy 护照",
                japanese: "Savvy パスポート",
                korean: "Savvy 패스포트"
            )
        case .edit:
            return language.localized(
                english: "Edit",
                traditionalChinese: "編輯",
                simplifiedChinese: "编辑",
                japanese: "編集",
                korean: "편집"
            )
        case .editPassport:
            return language.localized(
                english: "Edit Passport",
                traditionalChinese: "編輯護照",
                simplifiedChinese: "编辑护照",
                japanese: "パスポートを編集",
                korean: "패스포트 편집"
            )
        case .editPassportDescription:
            return language.localized(
                english: "This is how Savvy labels your memory book.",
                traditionalChinese: "這個名稱會顯示在你的 Savvy 記憶本上。",
                simplifiedChinese: "这个名称会显示在你的 Savvy 记忆本上。",
                japanese: "この名前があなたの Savvy メモ帳に表示されます。",
                korean: "이 이름이 Savvy 메모리북에 표시됩니다."
            )
        case .saving:
            return language.localized(
                english: "Saving...",
                traditionalChinese: "儲存中...",
                simplifiedChinese: "保存中...",
                japanese: "保存中...",
                korean: "저장 중..."
            )
        case .passportName:
            return language.localized(
                english: "PASSPORT NAME",
                traditionalChinese: "護照名稱",
                simplifiedChinese: "护照名称",
                japanese: "パスポート名",
                korean: "패스포트 이름"
            )
        case .name:
            return language.localized(
                english: "Name",
                traditionalChinese: "名稱",
                simplifiedChinese: "名称",
                japanese: "名前",
                korean: "이름"
            )
        case .accountManagedByLogin:
            return language.localized(
                english: "Email and sign-in provider stay managed by your login account.",
                traditionalChinese: "電子信箱與登入方式仍由你的登入帳號管理。",
                simplifiedChinese: "电子邮箱和登录方式仍由你的登录账号管理。",
                japanese: "メールアドレスとサインイン方法は、ログイン中のアカウントで管理されます。",
                korean: "이메일과 로그인 방식은 연결된 로그인 계정에서 관리됩니다."
            )
        case .localMemoHelper:
            return language.localized(
                english: "Local Savvy helper",
                traditionalChinese: "本機 Savvy 小助手",
                simplifiedChinese: "本地 Savvy 小助手",
                japanese: "ローカル Savvy ヘルパー",
                korean: "로컬 Savvy 도우미"
            )
        case .memoHelper:
            return language.localized(
                english: "MEMO HELPER",
                traditionalChinese: "MEMO 助手",
                simplifiedChinese: "MEMO 助手",
                japanese: "MEMO ヘルパー",
                korean: "MEMO 도우미"
            )
        case .reviewFirst:
            return language.localized(
                english: "REVIEW FIRST",
                traditionalChinese: "先確認",
                simplifiedChinese: "先确认",
                japanese: "まず確認",
                korean: "먼저 확인"
            )
        case .editPassportAccessibility:
            return language.localized(
                english: "Edit Passport",
                traditionalChinese: "編輯護照",
                simplifiedChinese: "编辑护照",
                japanese: "パスポートを編集",
                korean: "패스포트 편집"
            )
        case .passportStamps:
            return language.localized(
                english: "Passport Stamps",
                traditionalChinese: "護照印章",
                simplifiedChinese: "护照印章",
                japanese: "パスポートスタンプ",
                korean: "패스포트 스탬프"
            )
        case .memoBook:
            return language.localized(
                english: "MEMO BOOK",
                traditionalChinese: "MEMO 記憶本",
                simplifiedChinese: "MEMO 记忆本",
                japanese: "MEMO ブック",
                korean: "MEMO 북"
            )
        case .memoryCards:
            return language.localized(
                english: "Memory cards",
                traditionalChinese: "地點記憶",
                simplifiedChinese: "地点记忆",
                japanese: "場所メモリー",
                korean: "장소 메모리"
            )
        case .visited:
            return language.localized(
                english: "Visited",
                traditionalChinese: "去過",
                simplifiedChinese: "去过",
                japanese: "訪問済み",
                korean: "방문함"
            )
        case .proofBacked:
            return language.localized(
                english: "Proof-backed",
                traditionalChinese: "有憑證",
                simplifiedChinese: "有凭证",
                japanese: "根拠あり",
                korean: "근거 있음"
            )
        case .cities:
            return language.localized(
                english: "Cities",
                traditionalChinese: "城市",
                simplifiedChinese: "城市",
                japanese: "都市",
                korean: "도시"
            )
        case .waitingClues:
            return language.localized(
                english: "Waiting clues",
                traditionalChinese: "等你確認",
                simplifiedChinese: "等你确认",
                japanese: "確認待ち",
                korean: "확인 대기"
            )
        case .memberSince:
            return language.localized(
                english: "Member since",
                traditionalChinese: "加入時間",
                simplifiedChinese: "加入时间",
                japanese: "利用開始",
                korean: "가입일"
            )
        case .passportControls:
            return language.localized(
                english: "Passport Controls",
                traditionalChinese: "護照設定",
                simplifiedChinese: "护照设置",
                japanese: "パスポート設定",
                korean: "패스포트 설정"
            )
        case .localMemory:
            return language.localized(
                english: "Local Memory",
                traditionalChinese: "本機記憶",
                simplifiedChinese: "本地记忆",
                japanese: "ローカル記憶",
                korean: "로컬 메모리"
            )
        case .language:
            return language.localized(
                english: "Language",
                traditionalChinese: "語言",
                simplifiedChinese: "语言",
                japanese: "言語",
                korean: "언어"
            )
        case .chooseLanguage:
            return language.localized(
                english: "Choose Language",
                traditionalChinese: "選擇語言",
                simplifiedChinese: "选择语言",
                japanese: "言語を選択",
                korean: "언어 선택"
            )
        case .languageDescription:
            return language.localized(
                english: "Choose your preferred language for Savvy, or follow your iOS language settings.",
                traditionalChinese: "選擇 Savvy 的顯示語言，或跟隨 iOS 的語言設定。",
                simplifiedChinese: "选择 Savvy 的显示语言，或跟随 iOS 的语言设置。",
                japanese: "Savvy の表示言語を選ぶか、iOS の言語設定に従えます。",
                korean: "Savvy에 표시할 언어를 선택하거나 iOS 언어 설정을 따를 수 있어요."
            )
        case .signOut:
            return language.localized(
                english: "Sign Out",
                traditionalChinese: "登出",
                simplifiedChinese: "退出登录",
                japanese: "サインアウト",
                korean: "로그아웃"
            )
        case .askPlaceholder:
            return language.localized(
                english: "Paste a link or ask about saved places...",
                traditionalChinese: "貼上連結，或問你收藏的地點...",
                simplifiedChinese: "粘贴链接，或问问你收藏的地点...",
                japanese: "リンクを貼るか、保存した場所について聞く...",
                korean: "링크를 붙여넣거나 저장한 장소에 대해 물어보세요..."
            )
        case .openReviewCandidates:
            return language.localized(
                english: "Open review candidates",
                traditionalChinese: "查看待確認地點",
                simplifiedChinese: "查看待确认地点",
                japanese: "確認待ちの場所を開く",
                korean: "확인 대기 장소 열기"
            )
        case .memoSorting:
            return language.localized(
                english: "Savvy is sorting the clues...",
                traditionalChinese: "Savvy 正在整理線索...",
                simplifiedChinese: "Savvy 正在整理线索...",
                japanese: "Savvy が手がかりを整理しています...",
                korean: "Savvy가 단서를 정리하고 있어요..."
            )
        case .cancel:
            return language.localized(
                english: "Cancel",
                traditionalChinese: "取消",
                simplifiedChinese: "取消",
                japanese: "キャンセル",
                korean: "취소"
            )
        case .back:
            return language.localized(
                english: "Back",
                traditionalChinese: "返回",
                simplifiedChinese: "返回",
                japanese: "戻る",
                korean: "뒤로"
            )
        case .tryAgain:
            return language.localized(
                english: "Try again",
                traditionalChinese: "再試一次",
                simplifiedChinese: "再试一次",
                japanese: "もう一度試す",
                korean: "다시 시도"
            )
        case .backToCommands:
            return language.localized(
                english: "Back to commands",
                traditionalChinese: "回到指令",
                simplifiedChinese: "返回指令",
                japanese: "コマンドに戻る",
                korean: "명령으로 돌아가기"
            )
        case .closeDrawerContent:
            return language.localized(
                english: "Close drawer content",
                traditionalChinese: "關閉抽屜",
                simplifiedChinese: "关闭抽屉",
                japanese: "ドロワーを閉じる",
                korean: "드로어 닫기"
            )
        case .thinking:
            return language.localized(
                english: "Thinking",
                traditionalChinese: "思考中",
                simplifiedChinese: "思考中",
                japanese: "考え中",
                korean: "생각하는 중"
            )
        case .answer:
            return language.localized(
                english: "Answer",
                traditionalChinese: "回答",
                simplifiedChinese: "回答",
                japanese: "回答",
                korean: "답변"
            )
        case .couldntFinish:
            return language.localized(
                english: "Couldn’t finish",
                traditionalChinese: "剛剛沒完成",
                simplifiedChinese: "刚才未能完成",
                japanese: "完了できませんでした",
                korean: "완료하지 못했습니다"
            )
        case .commands:
            return language.localized(
                english: "Commands",
                traditionalChinese: "指令",
                simplifiedChinese: "指令",
                japanese: "コマンド",
                korean: "명령"
            )
        case .loadingSubtitle:
            return language.localized(
                english: "You can cancel and keep using Savvy.",
                traditionalChinese: "你可以取消，繼續使用 Savvy。",
                simplifiedChinese: "你可以取消，继续使用 Savvy。",
                japanese: "キャンセルして Savvy を使い続けられます。",
                korean: "취소하고 Savvy를 계속 사용할 수 있어요."
            )
        case .answerSubtitle:
            return language.localized(
                english: "Back returns to commands.",
                traditionalChinese: "返回會回到指令列表。",
                simplifiedChinese: "返回将回到指令列表。",
                japanese: "「戻る」でコマンド一覧に戻ります。",
                korean: "뒤로 가면 명령 목록으로 돌아갑니다."
            )
        case .errorSubtitle:
            return language.localized(
                english: "Try again or return to commands.",
                traditionalChinese: "你可以再試一次，或回到指令列表。",
                simplifiedChinese: "你可以再试一次，或返回指令列表。",
                japanese: "もう一度試すか、コマンド一覧に戻ってください。",
                korean: "다시 시도하거나 명령 목록으로 돌아가세요."
            )
        }
    }
}

enum SaveMVPDrawerEntryCopy {
    static func suggestions(language: AppLanguage) -> [String] {
        switch language {
        case .english:
            return [
                "Paste a place link",
                "Search saved places",
                "Find boba from my saved places",
                "Review clues",
                "Open my map",
                "Share a place"
            ]
        case .traditionalChinese:
            return [
                "貼上地點連結",
                "搜尋已保存地點",
                "從已保存地點找珍奶",
                "確認線索",
                "打開我的地圖",
                "分享一個地點"
            ]
        case .simplifiedChinese:
            return [
                "粘贴地点链接",
                "搜索已保存地点",
                "从已保存地点找奶茶",
                "确认线索",
                "打开我的地图",
                "分享一个地点"
            ]
        case .japanese:
            return [
                "場所のリンクを貼る",
                "保存した場所を検索",
                "保存した場所からタピオカを探す",
                "手がかりを確認",
                "マイマップを開く",
                "場所をシェア"
            ]
        case .korean:
            return [
                "장소 링크 붙여넣기",
                "저장한 장소 검색",
                "저장한 장소에서 버블티 찾기",
                "단서 확인하기",
                "내 지도 열기",
                "장소 공유하기"
            ]
        }
    }

    static func focusNote(language: AppLanguage) -> String {
        language.localized(
            english: "MVP focus: capture place clues, review evidence, save Map Stamps, then search, recommend, open, or share from your saved memory. Full itinerary planning stays in the background until the place-memory loop is reliable.",
            traditionalChinese: "MVP 主線：收進地點線索、檢查證據、保存成地圖章，再從已保存記憶搜尋、推薦、開地圖或分享。完整行程規劃先退到背景，等地點記憶流程穩定後再推。",
            simplifiedChinese: "MVP 主线：收进地点线索、核对证据、保存为地图章，再从已保存记忆中搜索、推荐、打开地图或分享。完整行程规划先放在后台，等地点记忆流程稳定后再推出。",
            japanese: "MVP の重点：場所の手がかりを取り込み、根拠を確認してマップスタンプに保存し、保存した記憶から検索・おすすめ・地図表示・シェアまでを完結させます。本格的な行程プランニングは、場所メモリーの体験が安定するまで裏側に置いておきます。",
            korean: "MVP 핵심: 장소 단서를 수집하고 근거를 확인해 맵 스탬프로 저장한 뒤, 저장된 기억에서 검색·추천·지도 열기·공유까지 이어집니다. 전체 일정 계획은 장소 메모리 루프가 안정될 때까지 뒤로 미뤄 둡니다."
        )
    }
}
