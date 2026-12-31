import SwiftUI
import TackCore

extension ConfidenceLevel {
    var color: Color {
        switch self {
        case .onTrack: .green
        case .atRisk: .orange
        case .offTrack: .red
        }
    }
}

extension ObjectiveStatus {
    var color: Color {
        switch self {
        case .active: .accentColor
        case .achieved: .green
        case .paused: .orange
        case .dropped: .secondary
        }
    }
}

extension RevisionAction {
    var symbolName: String {
        switch self {
        case .created: "plus.circle"
        case .edited: "pencil.line"
        case .retargeted: "scope"
        case .statusChanged: "arrow.triangle.2.circlepath"
        case .carriedOver: "arrow.right.circle"
        case .dropped: "xmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .created: .secondary
        case .edited: .blue
        case .retargeted: .orange
        case .statusChanged: .purple
        case .carriedOver: .teal
        case .dropped: .red
        }
    }
}

enum TackFormatters {
    static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM/dd"
        return f
    }()

    static let fullDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()
}

struct ConfidenceDot: View {
    let level: ConfidenceLevel
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(level.color)
            .frame(width: size, height: size)
            .accessibilityLabel(level.displayName)
    }
}

struct CompactProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(tint)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

struct TagCapsule: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.12), in: Capsule())
    }
}
