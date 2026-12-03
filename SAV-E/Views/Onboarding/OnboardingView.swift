import SwiftUI

private enum OnboardingMonochrome {
    static let canvas = Color.white
    static let card = Color(hex: "F5F5F7")
    static let field = Color(hex: "F2F2F5")
    static let pill = Color(hex: "EBEBEF")
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "6E6E73")
    static let hairline = Color.black.opacity(0.08)
    static let blushFill = Color(hex: "FCDDEA")
    static let blushInk = Color(hex: "4F43B9")
}

/// One local example, from source to confirmed memory. Personal input takes a
/// separate route into the existing pending-clue capture flow after sign-in.
struct OnboardingView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var step: OnboardingStep = .clue
    @State private var showsLanguage = false
    @State private var showsInput = false
    @State private var showsRejection = false
    @State private var clueText = ""
    private let isReplay: Bool
    var onComplete: (String?) -> Void

    private var language: AppLanguage { languageSettings.language }

    init(isReplay: Bool = false, onComplete: @escaping (String?) -> Void) {
        self.isReplay = isReplay
        self.onComplete = onComplete
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 18 : 24) {
                        heading
                        postcard(photoHeight: step == .clue ? (compact ? 176 : 220) : (compact ? 152 : 180))
                        exampleNote
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, compact ? 14 : 22)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .background(OnboardingMonochrome.canvas)
            }
            .background(OnboardingMonochrome.canvas.ignoresSafeArea())
        }
        .preferredColorScheme(.light)
        .tint(OnboardingMonochrome.ink)
        .sheet(isPresented: $showsLanguage) { languageSheet }
        .sheet(isPresented: $showsInput) { inputSheet }
        .sheet(isPresented: $showsRejection) { rejectionSheet }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            if step != .clue {
                Button { move(to: step == .mapStamp ? .candidate : .clue) } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(text("Back", "返回"))
                .accessibilityIdentifier("onboarding.back")
            } else {
                if dynamicType.isAccessibilitySize {
                    Text("Savvy").font(.system(.title3, weight: .bold))
                } else {
                    SaveFirstRunBrandLockup(compact: true)
                }
            }
            Spacer(minLength: 8)
            Button { showsLanguage = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                    if !dynamicType.isAccessibilitySize { Text(language == .english ? "EN" : "繁中") }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OnboardingMonochrome.muted)
                .padding(.horizontal, 10)
                .frame(minWidth: 56, minHeight: 36)
                .background(OnboardingMonochrome.field, in: Capsule())
            }
            .accessibilityLabel(text("Choose language", "選擇語言"))
            .accessibilityIdentifier("onboarding.language")
            if isReplay {
                Button { onComplete(nil) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(text("Close tutorial", "關閉教學"))
                .accessibilityIdentifier("onboarding.close")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(OnboardingMonochrome.ink)
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? OnboardingMonochrome.ink : Color.black.opacity(0.12))
                        .frame(width: item == step ? 22 : 6, height: 4)
                }
                Text("0\(step.rawValue + 1) / 03")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(OnboardingMonochrome.muted)
                    .padding(.leading, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text("Step \(step.rawValue + 1) of 3", "第 \(step.rawValue + 1) 步，共 3 步"))
            Text(step.title(language: language))
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(OnboardingMonochrome.ink)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
                .accessibilityIdentifier("onboarding.title")
            Text(step.subtitle(language: language))
                .font(.system(size: 15))
                .foregroundStyle(OnboardingMonochrome.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func postcard(photoHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("OnboardingNightCafe")
                .resizable()
                .scaledToFill()
                .frame(height: photoHeight)
                .clipped()
                .overlay(alignment: .topLeading) {
                    Text(text("EXAMPLE", "示範素材"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(OnboardingMonochrome.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.92), in: Capsule())
                        .padding(12)
                }
                .accessibilityLabel(text("Illustrative cafe with a green storefront", "綠色店面的咖啡店示意照"))
            VStack(alignment: .leading, spacing: 10) {
                if step == .clue {
                    Label(text("Source Clue", "來源線索"), systemImage: "link")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OnboardingMonochrome.muted)
                    Text(text("“A little patio.\nSaving this for a slow afternoon.”", "「有小庭院的咖啡店，\n下次想在這裡待一下午。」"))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(OnboardingMonochrome.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    sourceLine
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Hidden Moon Cafe")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(OnboardingMonochrome.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 5) {
                                Image(systemName: step == .candidate ? "magnifyingglass" : "checkmark.seal.fill")
                                    .accessibilityHidden(true)
                                Text(step == .candidate ? text("Review Candidate", "待確認地點") : text("Map Stamp · Example", "地圖章・範例"))
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(step == .candidate ? OnboardingMonochrome.ink : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(step == .candidate ? OnboardingMonochrome.pill : OnboardingMonochrome.ink, in: Capsule())
                            .accessibilityElement(children: .contain)
                        }
                        Spacer(minLength: 0)
                        if step == .mapStamp {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(OnboardingMonochrome.ink)
                                .padding(.top, 2)
                                .accessibilityHidden(true)
                        }
                    }
                    Rectangle().fill(OnboardingMonochrome.hairline).frame(height: 0.5)
                    sourceLine
                    Text(step == .candidate
                        ? text("The name matches the post. You decide if it’s the right place.", "店名符合貼文線索。是不是同一間，由你確認。")
                        : text("The place and the post, kept together.", "地點和當初心動的貼文，一起留下。"))
                        .font(.system(size: 14))
                        .foregroundStyle(OnboardingMonochrome.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
        }
        .background(OnboardingMonochrome.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OnboardingMonochrome.hairline, lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.postcard.\(step)")
    }

    private var sourceLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.bubble")
            Text("@hidden.moon.cafe")
        }
        .font(.system(size: 12))
        .foregroundStyle(OnboardingMonochrome.muted)
        .accessibilityLabel(text("Example source: @hidden.moon.cafe", "範例來源：@hidden.moon.cafe"))
    }

    private var exampleNote: some View {
        Text(step == .clue
            ? text("Let’s try saving one place together.", "一起試存一個地方。")
            : step == .candidate
                ? text("Not the right place? Keep the clue and try again.", "找錯了也沒關係，線索會留下。")
                : text("Just a preview. This example won’t enter your collection.", "這次只是示範，不會加入你的收藏。"))
            .font(.system(size: 13))
            .foregroundStyle(OnboardingMonochrome.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
    }

    private var actions: some View {
        VStack(spacing: 4) {
            Button(action: advance) {
                HStack(spacing: 8) {
                    Text(step == .mapStamp && isReplay
                        ? text("Back to Passport", "返回護照")
                        : step.primaryTitle(language: language))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(OnboardingPrimaryStyle())
            .accessibilityIdentifier("onboarding.primary")
            Group {
                if dynamicType.isAccessibilitySize {
                    VStack(spacing: 0) { secondaryActions }
                } else {
                    HStack(spacing: 18) { secondaryActions }
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(OnboardingMonochrome.muted)
            .buttonStyle(OnboardingSecondaryStyle())
        }
        .padding(.bottom, 4)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var secondaryActions: some View {
        if step == .candidate {
            Button(text("Not this place", "不是這個地方")) { showsRejection = true }
                .accessibilityIdentifier("onboarding.reject")
        } else if !isReplay && step == .clue {
            Button(text("I have a post", "我有想存的貼文")) { showsInput = true }
                .accessibilityIdentifier("onboarding.ownClue")
        } else if step == .mapStamp {
            Button(text("Replay", "再看一次")) { move(to: .clue) }
                .accessibilityIdentifier("onboarding.restart")
        }
        Button(isReplay ? text("Close tutorial", "關閉教學") : text("Explore first", "先逛逛")) { onComplete(nil) }
            .accessibilityIdentifier("onboarding.skip")
    }

    private var languageSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                ForEach(AppLanguagePreference.allCases) { choice in
                    Button {
                        languageSettings.preference = choice
                        showsLanguage = false
                    } label: {
                        HStack {
                            Text(choice.displayName(language: language))
                            Spacer()
                            if languageSettings.preference == choice { Image(systemName: "checkmark") }
                        }
                        .padding(16)
                        .background(OnboardingMonochrome.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .accessibilityIdentifier("onboarding.language.\(choice.rawValue)")
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(OnboardingMonochrome.ink)
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(OnboardingMonochrome.canvas)
            .navigationTitle(text("Language", "語言"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(text("Done", "完成")) { showsLanguage = false }
            } }
        }
        .preferredColorScheme(.light)
        .tint(OnboardingMonochrome.ink)
        .presentationDetents([.medium, .large])
    }

    private var inputSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(text("What caught your eye?", "哪個地方讓你心動？"))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(OnboardingMonochrome.ink)
                    Text(text("Paste a link, a caption, or a place note. After sign-in, you can review it before anything is saved.", "貼上連結、貼文內容或地點筆記。登入後再檢查線索，由你決定是否保存。"))
                        .font(.system(size: 15))
                        .foregroundStyle(OnboardingMonochrome.muted)
                    TextEditor(text: $clueText)
                        .font(.system(size: 16))
                        .foregroundStyle(OnboardingMonochrome.ink)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .frame(minHeight: 170)
                        .background(OnboardingMonochrome.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(OnboardingMonochrome.hairline, lineWidth: 0.5))
                        .accessibilityLabel(text("Your place clue", "你的地點線索"))
                        .accessibilityIdentifier("onboarding.clueEditor")
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(OnboardingMonochrome.canvas)
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard !isReplay, let clue = Self.clueWorthKeeping(rawClue: clueText, language: language) else { return }
                    onComplete(clue)
                } label: {
                    Text(text("Continue with my clue", "帶著我的線索繼續"))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(OnboardingPrimaryStyle())
                .disabled(Self.clueWorthKeeping(rawClue: clueText, language: language) == nil)
                .accessibilityIdentifier("onboarding.continueClue")
                .padding(24)
                .background(OnboardingMonochrome.canvas)
            }
            .navigationTitle(text("Your first place", "你的第一個地點"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(text("Back", "返回")) { showsInput = false }
                    .accessibilityIdentifier("onboarding.cancelInput")
            } }
        }
        .preferredColorScheme(.light)
        .tint(OnboardingMonochrome.ink)
    }

    private var rejectionSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Label(text("Keep the clue. Try another match.", "線索留下，再找找。"), systemImage: "text.magnifyingglass")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(OnboardingMonochrome.ink)
                Text(text("In Savvy, you can add an address or choose another place. Nothing is saved until you confirm. This walkthrough uses one fictional cafe.", "在 Savvy 裡，你可以補上地址或改選其他地點；確認之前都不會保存。這段教學只用一間虛構咖啡店示範。"))
                    .font(.system(size: 15))
                    .foregroundStyle(OnboardingMonochrome.muted)
                Button(text("Back to the example", "回到範例")) { showsRejection = false }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 46)
                    .background(OnboardingMonochrome.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("onboarding.backToExample")
            }
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(OnboardingMonochrome.canvas)
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.light)
        .tint(OnboardingMonochrome.ink)
        .presentationDetents([.medium, .large])
    }

    private func advance() {
        switch step {
        case .clue: move(to: .candidate)
        case .candidate: move(to: .mapStamp)
        case .mapStamp:
            if isReplay { onComplete(nil) } else { showsInput = true }
        }
    }

    private func move(to next: OnboardingStep) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { step = next }
    }

    private func text(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }

    // Keep old sample literals excluded from the real-input handoff in either language.
    static func clueWorthKeeping(rawClue: String, language: AppLanguage) -> String? {
        let clue = rawClue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clue.isEmpty else { return nil }
        let samples = AppLanguage.allCases.map { sampleClue(language: $0) }
        return samples.contains(clue) ? nil : clue
    }

    static func sampleClue(language: AppLanguage) -> String {
        language.localized(
            english: "IG Reel: quiet cafe with a tiny patio near the station, tagged @hidden.moon.cafe",
            traditionalChinese: "IG Reels：捷運站旁有小庭院的安靜咖啡店，標記 @hidden.moon.cafe"
        )
    }
}

enum OnboardingStep: Int, CaseIterable {
    case clue, candidate, mapStamp

    func title(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "Some places deserve\na little more than a like.", traditionalChinese: "想去的地方，\n不只按個喜歡。")
        case .candidate: return language.localized(english: "A little clue.\nA place to remember.", traditionalChinese: "一點線索，\n找到心動的地方。")
        case .mapStamp: return language.localized(english: "From someday\nto your own map.", traditionalChinese: "把「下次想去」，\n留在自己的地圖。")
        }
    }

    func subtitle(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "Start with a post, a link, or a passing thought.", traditionalChinese: "從一篇貼文、一個連結，或隨手筆記開始。")
        case .candidate: return language.localized(english: "Savvy finds a match. You have the final say.", traditionalChinese: "Savvy 幫你找，你來確認是不是這裡。")
        case .mapStamp: return language.localized(english: "Confirmed places become private Map Stamps.", traditionalChinese: "確認過的地點，才會成為你的私人地圖章。")
        }
    }

    func primaryTitle(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "Try this example", traditionalChinese: "用這個範例試試")
        case .candidate: return language.localized(english: "Confirm the example", traditionalChinese: "確認範例地點")
        case .mapStamp: return language.localized(english: "Save my first place", traditionalChinese: "存我的第一個地點")
        }
    }
}

private struct OnboardingPrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.white : OnboardingMonochrome.muted)
            .padding(.horizontal, 16)
            .background(
                isEnabled ? OnboardingMonochrome.ink : OnboardingMonochrome.pill,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

private struct OnboardingSecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct SaveFirstRunBrandLockup: View {
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            ZStack {
                Circle().fill(OnboardingMonochrome.blushFill)
                Text("S")
                    .font(.system(size: compact ? 13 : 16, weight: .bold, design: .rounded))
                    .foregroundStyle(OnboardingMonochrome.blushInk)
            }
            .frame(width: compact ? 28 : 36, height: compact ? 28 : 36)
            .overlay(Circle().stroke(OnboardingMonochrome.blushInk.opacity(0.14), lineWidth: 0.75))
            .accessibilityHidden(true)

            Text("Savvy")
                .font(.system(size: compact ? 19 : 24, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(OnboardingMonochrome.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Savvy")
    }
}
