import SwiftUI

extension Font {
    static func journalTitle(_ size: CGFloat, relativeTo style: TextStyle = .title2) -> Font {
        .custom("NewsreaderRoman-Medium", size: size, relativeTo: style)
    }

    static func journalItalic(_ size: CGFloat, relativeTo style: TextStyle = .title2) -> Font {
        .custom("NewsreaderItalic-Italic", size: size, relativeTo: style)
    }

    static let journalBody = Font.custom("Manrope-Regular", size: 16, relativeTo: .body)
    static let journalSummary = Font.custom("Manrope-Regular", size: 15, relativeTo: .subheadline)
    static let journalAction = Font.custom("Manrope-SemiBold", size: 16, relativeTo: .headline)
    static let journalLabel = Font.custom("Manrope-SemiBold", size: 13, relativeTo: .footnote)
    static let journalMeta = Font.custom("Manrope-Regular", size: 13, relativeTo: .footnote)
}

extension Color {
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.075, blue: 0.071, alpha: 1)
            : UIColor(red: 0.988, green: 0.984, blue: 0.972, alpha: 1)
    })
    static let journalMuted = Color(uiColor: UIColor { traits in
        let contrast = traits.accessibilityContrast == .high
        return UIColor(white: traits.userInterfaceStyle == .dark ? (contrast ? 0.86 : 0.68) : (contrast ? 0.22 : 0.38), alpha: 1)
    })
    static let wash = Color.primary.opacity(0.055)
}

struct AsideWordmark: View {
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            Text("Aside")
                .font(.journalTitle(31, relativeTo: .title))
                .tracking(-1)
            Image("AsideMark")
                .resizable().scaledToFit()
                .frame(width: 22, height: 22)
                .offset(y: -3)
                .accessibilityHidden(true)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(Color.primary)
        .fixedSize()
    }
}

extension View {
    func journalList() -> some View {
        self.listStyle(.plain)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Color.paper)
            .toolbarBackground(Color.paper, for: .navigationBar)
            .environment(\.defaultMinListHeaderHeight, 0)
    }
}

// Reuse the compact, high-contrast action in the journal and the recorder.
struct InkAction<Icon: View>: View {
    let title: String
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.accessibilityHidden(true)
                Text(title).font(.journalAction)
            }
            .foregroundStyle(Color.paper)
            .padding(.horizontal, 26)
            .padding(.vertical, 14)
            .frame(minHeight: 54)
            .background(Color(.label), in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        }
        .buttonStyle(PressScale())
    }
}
