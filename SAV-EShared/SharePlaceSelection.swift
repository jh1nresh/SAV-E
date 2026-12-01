import Foundation
import SwiftUI
import UIKit

/// One source, all extracted venues. Analysis never performs a save: the caller
/// invokes addSelected only after the user confirms this selection.
struct SharePlaceSelection {
    enum Destination: Equatable { case saved, review }
    enum Failure: Error { case invalidSource }
    struct Row: Identifiable {
        let id: Int
        let candidate: ShareAnalysisCandidate
        var destination: Destination {
            // Coordinates alone do not prove a unique branch (ambiguous results
            // also carry coordinates). Retain every unresolved constraint.
            let allowed = "User confirmation before saving as Map Stamp"
            let hasUncertainty = candidate.missingInfo.contains { $0 != allowed }
                || candidate.evidence.contains { $0.hasPrefix("Map identity:") && $0 != "Map identity: matched" }
            return candidate.isVerified && !hasUncertainty ? .saved : .review
        }
    }
    let sourceURL: String
    let rows: [Row]
    private(set) var selectedIDs: Set<Int>
    private(set) var completed: [Int: Destination] = [:]

    init(candidates: [ShareAnalysisCandidate], sourceURL: String) {
        self.sourceURL = sourceURL
        rows = Self.venues(candidates).enumerated().map { Row(id: $0.offset, candidate: $0.element) }
        selectedIDs = Set(rows.map(\.id))
    }
    /// Ambiguous map results are alternatives for one extracted venue, not
    /// separate places to save. Group only exact source evidence; never names alone.
    private static func venues(_ candidates: [ShareAnalysisCandidate]) -> [ShareAnalysisCandidate] {
        var result: [ShareAnalysisCandidate] = []
        var ambiguousIndices: [[String]: Int] = [:]
        for var candidate in candidates {
            guard candidate.evidence.contains("Map identity: ambiguous"),
                  let extracted = candidate.evidence.first(where: { $0.hasPrefix("Extracted venue: ") }) else {
                result.append(candidate)
                continue
            }
            let quotes = candidate.evidence.filter { $0.hasPrefix("Source ") }.sorted()
            guard !quotes.isEmpty else { result.append(candidate); continue }
            let key = [extracted] + quotes
            let alternative = "Map alternative: \(candidate.name) — \(candidate.address)"
            if let index = ambiguousIndices[key] {
                for evidence in candidate.evidence + [alternative] where !result[index].evidence.contains(evidence) {
                    result[index].evidence.append(evidence)
                }
            } else {
                candidate.name = String(extracted.dropFirst("Extracted venue: ".count))
                candidate.address = ""
                candidate.latitude = nil
                candidate.longitude = nil
                candidate.placeId = nil
                candidate.evidence.append(alternative)
                ambiguousIndices[key] = result.count
                result.append(candidate)
            }
        }
        return result
    }
    var pendingSelection: [Row] { rows.filter { selectedIDs.contains($0.id) && completed[$0.id] == nil } }
    var savedCount: Int { completed.values.filter { $0 == .saved }.count }
    var reviewCount: Int { completed.values.filter { $0 == .review }.count }
    mutating func toggle(_ id: Int) {
        guard rows.contains(where: { $0.id == id }), completed[id] == nil else { return }
        if !selectedIDs.insert(id).inserted { selectedIDs.remove(id) }
    }
    mutating func selectAll(_ selected: Bool) {
        selectedIDs = selected ? Set(rows.filter { completed[$0.id] == nil }.map(\.id)) : []
    }
    /// Record completion only after a durable queue write. On failure the caller
    /// keeps this mutated value, so Retry never re-enqueues completed rows.
    mutating func addSelected(write: (Row, String) throws -> Void) throws {
        guard let url = URL(string: sourceURL), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { throw Failure.invalidSource }
        for row in pendingSelection {
            try write(row, sourceURL)
            completed[row.id] = row.destination
            selectedIDs.remove(row.id)
        }
    }
}

/// Shared by the actual extension and the isolated simulator interaction rail.
/// Palette mirrors SaveBrandUI because the extension cannot import SAVE.
struct SharePlaceSelectionView: View {
    @Binding var selection: SharePlaceSelection
    var error: String?
    var isSaving: Bool = false
    var onConfirm: () -> Void
    private var zh: Bool { Locale.preferredLanguages.first?.hasPrefix("zh") == true }
    private func text(_ chinese: String, _ english: String) -> String { zh ? chinese : english }
    private var ink: Color { adaptive("231835", "F1EAFD") }
    private var muted: Color { adaptive("61516E", "C8BCDB") }
    private var surface: Color { adaptive("FFFAFD", "302343") }
    private var brand: Color { adaptive("4F43B9", "8481F5") }
    static var canvas: Color { adaptive("FDEBF2", "231835") }
    nonisolated private static func adaptive(_ light: String, _ dark: String) -> Color {
        func ui(_ value: String) -> UIColor {
            let hex = UInt32(value, radix: 16)!
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
    private func adaptive(_ light: String, _ dark: String) -> Color { Self.adaptive(light, dark) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(text("找到 \(selection.rows.count) 家店", "Found \(selection.rows.count) places"))
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(text("勾選後一次加入。已核對的店加入收藏，其他留在待確認。",
                              "Select places to add together. Matched places go to Saved; the others stay in To review."))
                        .font(.subheadline).foregroundStyle(muted)
                    Button {
                        let all = selection.rows.filter { selection.completed[$0.id] == nil }
                            .allSatisfy { selection.selectedIDs.contains($0.id) }
                        selection.selectAll(!all)
                    } label: {
                        Text(text("全選／取消全選", "Select / deselect all")).frame(minHeight: 44)
                    }.accessibilityIdentifier("share.selection.all")
                    ForEach(selection.rows) { row in
                        rowButton(row)
                    }
                    if let url = URL(string: selection.sourceURL) {
                        Link(destination: url) {
                            Label(text("查看原文", "View original post"), systemImage: "arrow.up.right.square")
                                .frame(minHeight: 44)
                        }.accessibilityIdentifier("share.selection.source")
                    }
                }.padding(20)
            }
            VStack(alignment: .leading, spacing: 10) {
                if !selection.completed.isEmpty {
                    Text(text("已加入：\(selection.savedCount) 家收藏、\(selection.reviewCount) 家待確認",
                              "Added: \(selection.savedCount) saved, \(selection.reviewCount) to review"))
                        .font(.subheadline).accessibilityIdentifier("share.selection.completed")
                }
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(muted)
                        .accessibilityIdentifier("share.selection.error")
                }
                let ready = selection.pendingSelection.filter { $0.destination == .saved }.count
                let pending = selection.pendingSelection.count - ready
                Text(text("本次：\(ready) 家收藏 · \(pending) 家待確認",
                          "Selection: \(ready) saved · \(pending) to review"))
                    .font(.caption).foregroundStyle(muted)
                Button(action: onConfirm) {
                    Text(isSaving ? text("正在加入…", "Adding…")
                         : text("確認加入 \(selection.pendingSelection.count) 家", "Confirm adding \(selection.pendingSelection.count) places"))
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent).tint(brand)
                .disabled(isSaving || selection.pendingSelection.isEmpty)
                .accessibilityIdentifier("share.selection.confirm")
            }.padding(20).background(surface)
        }.foregroundStyle(ink).tint(brand).background(Self.canvas)
    }
    private func rowButton(_ row: SharePlaceSelection.Row) -> some View {
        let done = selection.completed[row.id] != nil
        return Button { selection.toggle(row.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : selection.selectedIDs.contains(row.id) ? "checkmark.square.fill" : "square")
                    .foregroundStyle(brand).font(.title3)
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.candidate.name).font(.headline).foregroundStyle(ink)
                    if !row.candidate.address.isEmpty {
                        Text(row.candidate.address).font(.subheadline).foregroundStyle(muted)
                    }
                    Text(done ? text("已加入", "Added") : row.destination == .saved
                         ? text("已核對地點 · 加入收藏", "Matched place · add to Saved")
                         : text("分店待核對 · 加入待確認", "Needs matching · add to To review"))
                        .font(.caption).foregroundStyle(muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(16).frame(minHeight: 60).background(surface, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).disabled(done || isSaving)
            .accessibilityIdentifier("share.selection.row.\(row.id)")
            .accessibilityValue(done ? "added" : selection.selectedIDs.contains(row.id) ? "selected" : "not selected")
    }
}
