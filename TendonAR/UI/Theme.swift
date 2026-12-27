import SwiftUI
import UIKit

/// Same look as Android 1.7 FieldStyle: warm-grey page, white cards, ink text, teal for the one main action.
/// Red, blue and grey belong to the drawing; green, orange and red to the result. Spacing is gap (8) and pad (16).
enum Theme {
    static let ink = UIColor(red: 24 / 255, green: 41 / 255, blue: 45 / 255, alpha: 1)
    static let paper = UIColor(red: 241 / 255, green: 243 / 255, blue: 240 / 255, alpha: 1)
    static let teal = UIColor(red: 10 / 255, green: 93 / 255, blue: 92 / 255, alpha: 1)
    static let muted = UIColor(red: 75 / 255, green: 94 / 255, blue: 96 / 255, alpha: 1)
    static let soft = UIColor(red: 224 / 255, green: 229 / 255, blue: 226 / 255, alpha: 1)
    static let line = UIColor(red: 230 / 255, green: 234 / 255, blue: 231 / 255, alpha: 1)

    static let gap: CGFloat = 8
    static let pad: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 10
    static let title: CGFloat = 24
    static let body: CGFloat = 16
    static let small: CGFloat = 14

    static func regular(_ size: CGFloat) -> UIFont { UIFont(name: "RobotoCondensed-Regular", size: size) ?? .systemFont(ofSize: size) }
    static func bold(_ size: CGFloat) -> UIFont { UIFont(name: "RobotoCondensed-Bold", size: size) ?? .boldSystemFont(ofSize: size) }
}

extension Color {
    static let taInk = Color(Theme.ink)
    static let taPaper = Color(Theme.paper)
    static let taTeal = Color(Theme.teal)
    static let taMuted = Color(Theme.muted)
    static let taSoft = Color(Theme.soft)
    static let taLine = Color(Theme.line)
}

extension Font {
    static func taRegular(_ s: CGFloat) -> Font { .custom("RobotoCondensed-Regular", fixedSize: s) }
    static func taBold(_ s: CGFloat) -> Font { .custom("RobotoCondensed-Bold", fixedSize: s) }
}

/// The only button shape: 48 pt tall, no outline, darker while pressed.
struct FieldButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.taBold(Theme.body))
            .foregroundColor(primary ? .white : .taInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Theme.gap / 2)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(primary ? Color.taTeal : Color.taSoft))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Color.taInk.opacity(configuration.isPressed ? 0.16 : 0)))
            .contentShape(Rectangle())
    }
}

struct FieldButton: View {
    let title: String
    var primary = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title) }.buttonStyle(FieldButtonStyle(primary: primary))
    }
}

/// A tappable row inside a card: tints while pressed.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Theme.pad).padding(.vertical, Theme.gap)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(configuration.isPressed ? Color.taSoft : Color.white)
            .contentShape(Rectangle())
    }
}

/// Heading and the one card style, with rows supplied by the caller.
struct FieldGroup<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.taBold(Theme.small)).foregroundColor(.taMuted)
                .padding(.horizontal, Theme.pad).padding(.top, Theme.pad + Theme.gap).padding(.bottom, Theme.gap)
            VStack(spacing: 0) { rows() }
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }
}

/// Hairline between rows, starting where the text starts.
struct RowLine: View {
    var body: some View { Rectangle().fill(Color.taLine).frame(height: 1).padding(.leading, Theme.pad).background(Color.white) }
}
