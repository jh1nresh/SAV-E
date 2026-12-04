import SwiftUI

struct SaveDisplayTitle: View {
    let text: String
    var pointSize: CGFloat = 22
    var relativeTo: Font.TextStyle = .title
    var locksPointSize: Bool = false

    var body: some View {
        Text(text)
            .font(
                locksPointSize
                    ? SaveDisplayType.fixed(pointSize)
                    : SaveDisplayType.display(pointSize, relativeTo: relativeTo)
            )
            .foregroundStyle(SaveAtlasPalette.forest)
            .lineLimit(2)
            .minimumScaleFactor(locksPointSize ? 1 : 0.75)
            .fixedSize(horizontal: locksPointSize, vertical: locksPointSize)
    }
}

enum SaveDoodleOfficialSticker: String, CaseIterable {
    case duck, noodle, coffee, temple, lantern

    var title: String { rawValue.capitalized }

    func imageName(visited: Bool, pointSize: CGFloat = 64) -> String {
        if visited {
            return pointSize <= 48
                ? "DoodleSticker\(title)Color48"
                : "DoodleSticker\(title)Color"
        }
        return "DoodleSticker\(title)Outline"
    }
}

enum SavePassportCollectionMode {
    case collection
    case homeCollected
}

/// Pass `--uitest-fixed-now=yyyy-MM-dd'T'HH:mm:ss` (device-local, not UTC).
enum SaveUITestClock {
    static var now: Date {
#if DEBUG
        if let injected = injectedNow { return injected }
#endif
        return Date()
    }

    static func parseLocal(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: raw)
    }

#if DEBUG
    static var injectedNow: Date? {
        let prefix = "--uitest-fixed-now="
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) })
        else { return nil }
        return parseLocal(String(argument.dropFirst(prefix.count)))
    }
#endif
}

nonisolated enum SaveSoftPixelAccentsLock: Sendable {
    static func visibleStampText(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isDebugStampToken(trimmed) else { return nil }
        return trimmed
    }

    static func isDebugStampToken(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        if UUID(uuidString: value) != nil { return true }
        if value.range(of: #"^#?[0-9A-Fa-f]{6,8}$"#, options: .regularExpression) != nil {
            return true
        }
        let lower = value.lowercased()
        if lower.contains("analysis pipeline") || lower.contains("evidence tier") {
            return true
        }
        if lower.hasPrefix("pipeline:") || lower.hasPrefix("debug:") {
            return true
        }
        return false
    }
}
