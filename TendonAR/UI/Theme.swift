import SwiftUI
import UIKit

/// Android 1.6 "FieldStyle" colours and fonts (Roboto Condensed / Roboto Medium), unchanged.
enum Theme {
    static let ink = UIColor(red: 24 / 255, green: 41 / 255, blue: 45 / 255, alpha: 1)
    static let paper = UIColor(red: 247 / 255, green: 248 / 255, blue: 245 / 255, alpha: 1)
    static let teal = UIColor(red: 10 / 255, green: 93 / 255, blue: 92 / 255, alpha: 1)
    static let muted = UIColor(red: 75 / 255, green: 94 / 255, blue: 96 / 255, alpha: 1)
    static let border = UIColor(red: 202 / 255, green: 214 / 255, blue: 212 / 255, alpha: 1)
    static let darkGray = UIColor(white: 68 / 255, alpha: 1)       // android.graphics.Color.DKGRAY
    static let ripple = UIColor(red: 0x7A / 255, green: 0xB6 / 255, blue: 0xAC / 255, alpha: 0.2)

    static func regular(_ size: CGFloat) -> UIFont { UIFont(name: "RobotoCondensed-Regular", size: size) ?? .systemFont(ofSize: size) }
    static func bold(_ size: CGFloat) -> UIFont { UIFont(name: "RobotoCondensed-Bold", size: size) ?? .boldSystemFont(ofSize: size) }
    static func medium(_ size: CGFloat) -> UIFont { UIFont(name: "Roboto-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium) }
    static func heading(_ size: CGFloat) -> UIFont { UIFont(name: "Roboto-Bold", size: size) ?? .boldSystemFont(ofSize: size) }
}

extension Color {
    static let taInk = Color(Theme.ink)
    static let taPaper = Color(Theme.paper)
    static let taTeal = Color(Theme.teal)
    static let taMuted = Color(Theme.muted)
    static let taBorder = Color(Theme.border)
    static let taDarkGray = Color(Theme.darkGray)
}

extension Font {
    static func taRegular(_ s: CGFloat) -> Font { .custom("RobotoCondensed-Regular", fixedSize: s) }
    static func taBold(_ s: CGFloat) -> Font { .custom("RobotoCondensed-Bold", fixedSize: s) }
    static func taMedium(_ s: CGFloat) -> Font { .custom("Roboto-Medium", fixedSize: s) }
    static func taHeading(_ s: CGFloat) -> Font { .custom("Roboto-Bold", fixedSize: s) }
}

/// FieldStyle.button(): 9 pt corners, 1 pt border, white (or teal when primary), Roboto Medium 13, 48 pt touch height.
struct FieldButtonStyle: ButtonStyle {
    var primary = false
    var fontSize: CGFloat = 13
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.taMedium(fontSize))
            .foregroundColor(primary ? .white : .taInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(primary ? Color.taTeal : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(primary ? Color.taTeal : Color.taBorder, lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(Theme.ripple))
                    .opacity(configuration.isPressed ? 1 : 0)
            )
            .padding(2)
            .contentShape(Rectangle())
    }
}

/// Field button with the same text mapping as the Android btn() helper.
struct FieldButton: View {
    let title: String
    var primary = false
    var fontSize: CGFloat = 13
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(FieldButtonStyle(primary: primary, fontSize: fontSize))
    }
}
