import SwiftUI

enum Palette {
    static let bg = Color(red: 0.96, green: 0.965, blue: 0.99)
    static let ink = Color(red: 0.08, green: 0.085, blue: 0.14)
    static let sub = Color(red: 0.47, green: 0.49, blue: 0.58)
    static let indigo = Color(red: 0.36, green: 0.31, blue: 0.95)
    static let violet = Color(red: 0.60, green: 0.33, blue: 0.97)
    static let pink = Color(red: 0.95, green: 0.32, blue: 0.62)
    static let grad = LinearGradient(colors: [indigo, violet, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.06), radius: 16, x: 0, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.black.opacity(0.03), lineWidth: 1)
            )
    }
}

extension View {
    func card(_ padding: CGFloat = 16) -> some View {
        modifier(CardStyle(padding: padding))
    }
}

struct GradButton: ButtonStyle {
    var dimmed = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.grad))
            .opacity(dimmed ? 0.4 : (configuration.isPressed ? 0.82 : 1))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SoftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(Palette.indigo)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.indigo.opacity(0.10)))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Palette.bg
            Circle()
                .fill(Palette.violet.opacity(0.16))
                .frame(width: 320, height: 320)
                .blur(radius: 80)
                .offset(x: -120, y: -270)
            Circle()
                .fill(Palette.pink.opacity(0.12))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 150, y: -210)
        }
        .ignoresSafeArea()
    }
}

struct PageHeader: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.grad)
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundColor(Palette.ink)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(Palette.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}
