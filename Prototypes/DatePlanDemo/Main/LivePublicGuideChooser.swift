#if SAVVY_MAIN_APP
import SwiftUI

enum LivePublicGuideDestination: Equatable {
    case list(UUID), manageLists
}

@MainActor
struct LivePublicGuideChooser: View {
    let name: String
    let address: String
    let expiresAt: Date
    let onDestination: (LivePublicGuideDestination) -> Void
    let onClose: () -> Void
    @StateObject private var model: LivePublicGuideModel
    @State private var operation: Task<Void, Never>?
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.scenePhase) private var scenePhase

    init(venue: LivePublicDiscoveryVenue, expiresAt: Date, ownerSubject: String, sessionGeneration: Int,
         model: LivePublicGuideModel? = nil,
         onDestination: @escaping (LivePublicGuideDestination) -> Void, onClose: @escaping () -> Void) {
        name = venue.place.name; address = venue.place.address; self.expiresAt = expiresAt
        self.onDestination = onDestination; self.onClose = onClose
        _model = StateObject(wrappedValue: model ?? LivePublicGuideModel(venue: venue, expiresAt: expiresAt,
            ownerSubject: ownerSubject, sessionGeneration: sessionGeneration))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.title2).foregroundStyle(DateTheme.blue)
                            .frame(width: 48, height: 48).background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            Text(address).font(.subheadline).foregroundStyle(DateTheme.muted)
                        }
                    }
                    if model.isLoading || model.isWorking {
                        ProgressView(model.isWorking
                                     ? copy("Adding to your list…", "正在加入共同清單…", "正在加入共享清单…", "共有リストに追加中…", "공유 리스트에 추가 중…")
                                     : copy("Loading your lists…", "正在讀取共同清單…", "正在加载共享清单…", "共有リストを読み込み中…", "공유 리스트 불러오는 중…"))
                            .frame(maxWidth: .infinity, minHeight: 72)
                    }
                    content
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }.background(DateTheme.canvas).foregroundStyle(DateTheme.ink)
                .navigationTitle(copy("Plan with friends", "和朋友一起安排", "和朋友一起安排", "友だちと計画する", "친구와 함께 계획하기"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) {
                    Button(copy("Close", "關閉", "关闭", "閉じる", "닫기"), action: onClose).accessibilityIdentifier("live.publicGuide.close")
                } }
        }.tint(DateTheme.blue)
            .task { if model.state == .idle { await model.prepare() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { stop() } }
            .onDisappear { stop() }
            .accessibilityIdentifier("live.publicGuide.chooser")
    }

    @ViewBuilder private var content: some View {
        if model.state == .inactive || (model.state == .unavailable && expiresAt <= Date()) {
            Label(copy("Return to the map and reopen this place to continue.", "請回到地圖，重新打開地點後再繼續。", "请返回地图，重新打开此地点后继续。", "マップに戻ってこの場所を開き直してください。", "지도로 돌아가 이 장소를 다시 열어 계속하세요."), systemImage: "arrow.clockwise")
                .font(.subheadline).foregroundStyle(DateTheme.muted).fixedSize(horizontal: false, vertical: true)
        } else if let id = model.completedListID, model.state == .completed {
            VStack(alignment: .leading, spacing: 14) {
                Label(model.hasExistingVenue || !model.writeAcknowledged
                      ? copy("This place is in your list", "地點已在這份清單中", "该地点已在这份清单中", "この場所はリストに入っています", "이 장소는 이미 리스트에 있어요")
                      : copy("Added to your shared list", "已加入共同清單", "已加入共享清单", "共有リストに追加しました", "공유 리스트에 추가했어요"),
                      systemImage: "checkmark.circle.fill").font(.headline)
                if let title = model.lists.first(where: { $0.id == id })?.title {
                    Text(title).font(.subheadline).foregroundStyle(DateTheme.muted)
                }
                Text(copy("Open the list to choose stops and arrange your day.", "打開清單，和朋友挑選停留的地方，再交給 Guide 安排。", "打开清单，和朋友挑选停留地点，再交给 Guide 安排行程。", "リストを開いて立ち寄り先を選び、1日の予定を組み立てましょう。", "리스트를 열어 들를 곳을 고르고 하루 일정을 정리해 보세요."))
                    .font(.subheadline).foregroundStyle(DateTheme.muted)
                DemoPrimaryButton(title: copy("Open Guide", "打開 Guide", "打开 Guide", "Guide を開く", "Guide 열기"), enabled: scenePhase == .active) {
                    onDestination(.list(id))
                }.accessibilityIdentifier("live.publicGuide.open")
            }.demoCard()
        } else if model.state == .unconfirmed {
            VStack(alignment: .leading, spacing: 14) {
                Label(copy("Checking the result", "加入結果尚未確認", "加入结果尚未确认", "結果を確認しています", "결과를 확인하는 중"), systemImage: "clock.arrow.circlepath").font(.headline)
                Text(copy("Reload the list to check. This won’t submit the place again.", "重新讀取清單確認結果，不會再次提交這個地點。", "重新加载清单以确认结果，不会重复提交该地点。", "リストを再読み込みして確認します。この場所が重複送信されることはありません。", "리스트를 새로고침해 확인하세요. 이 장소가 다시 제출되지는 않아요."))
                    .font(.subheadline).foregroundStyle(DateTheme.muted)
                DemoPrimaryButton(title: copy("Check shared list", "重新確認清單", "重新确认清单", "共有リストを確認", "공유 리스트 확인"), enabled: !model.isWorking && !model.isLoading) {
                    run { await model.reconcile() }
                }.accessibilityIdentifier("live.publicGuide.reconcile")
            }.demoCard()
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(copy("Choose a shared list", "選一份共同清單", "选择一份共享清单", "共有リストを選択", "공유 리스트 선택")).font(.headline)
                Text(copy("This adds a place to plan together. It doesn’t mark it visited or publish the original post.",
                          "把地點加入一起討論，不會標記去過，也不會轉發原貼文。",
                          "将地点加入一起规划，不会标记为去过，也不会转发原帖。",
                          "一緒に計画する場所として追加します。訪問済みにしたり元投稿を再公開したりしません。",
                          "함께 계획할 장소로 추가됩니다. 방문 표시되거나 원본 게시물이 공유되지 않아요."))
                    .font(.subheadline).foregroundStyle(DateTheme.muted)
                ForEach(model.lists) { list in
                    Button {
                        run { await model.add(to: list.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.2").foregroundStyle(DateTheme.blue)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(list.title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                Text(list.role.canEdit
                                     ? copy("\(list.itemCount) places · Add here", "\(list.itemCount) 個地點 · 加入這份清單", "\(list.itemCount) 个地点 · 加入此清单", "\(list.itemCount) 件・ここに追加", "장소 \(list.itemCount)곳 · 여기에 추가")
                                     : copy("View only", "僅供查看", "仅可查看", "閲覧のみ", "보기 전용"))
                                    .font(.caption).foregroundStyle(DateTheme.muted)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: list.role.canEdit ? "plus.circle" : "lock").foregroundStyle(DateTheme.muted)
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(16).background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(.plain)
                        .disabled(!list.role.canEdit || model.isLoading || model.isWorking || model.attemptedWrite)
                        .accessibilityIdentifier("live.publicGuide.list.\(list.id.uuidString)")
                }
                if model.lists.isEmpty, model.state == .ready {
                    Text(copy("No shared lists yet.", "還沒有共同清單。", "还没有共享清单。", "共有リストはまだありません。", "아직 공유 리스트가 없어요.")).font(.subheadline).foregroundStyle(DateTheme.muted)
                }
                if model.error != nil {
                    Text(copy("Couldn’t open this shared list. Try again.", "暫時無法開啟這份共同清單，請重試。", "暂时无法打开此共享清单，请重试。", "この共有リストを開けませんでした。もう一度お試しください。", "이 공유 리스트를 열지 못했어요. 다시 시도해 주세요."))
                        .font(.subheadline).foregroundStyle(DateTheme.muted)
                    Button(copy("Reload lists", "重新讀取清單", "重新加载清单", "リストを再読み込み", "리스트 다시 불러오기")) { run { await model.prepare() } }
                        .frame(minHeight: 44).disabled(model.isLoading || model.isWorking || model.attemptedWrite)
                }
                Button { onDestination(.manageLists) } label: {
                    Label(copy("Manage shared lists", "管理共同清單", "管理共享清单", "共有リストを管理", "공유 리스트 관리"), systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.disabled(model.isLoading || model.isWorking || model.attemptedWrite)
            }
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        guard operation == nil, scenePhase == .active else { return }
        operation = Task { @MainActor in
            defer { operation = nil }
            await action()
        }
    }
    private func stop() { operation?.cancel(); operation = nil; model.deactivate() }
    private func copy(
        _ english: String,
        _ traditionalChinese: String,
        _ simplifiedChinese: String,
        _ japanese: String,
        _ korean: String
    ) -> String {
        language.localized(
            english: english,
            traditionalChinese: traditionalChinese,
            simplifiedChinese: simplifiedChinese,
            japanese: japanese,
            korean: korean
        )
    }
}
#endif
