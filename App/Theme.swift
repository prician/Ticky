import SwiftUI
import TickyCore

enum Theme {
    static let accent = Color(red: 99 / 255, green: 230 / 255, blue: 190 / 255)
    static let onAccent = Color(red: 0.015, green: 0.12, blue: 0.09)
    static let secondaryButton = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let onSecondaryButton = Color.white
    static let background = Color.black
    static let workoutTime = Color(red: 1.0, green: 0.82, blue: 0.18)
    static let phoneBackground = Color(red: 247 / 255, green: 250 / 255, blue: 252 / 255)
    static let phoneText = Color(red: 23 / 255, green: 42 / 255, blue: 49 / 255)
    static let phoneSecondaryText = Color(red: 122 / 255, green: 138 / 255, blue: 144 / 255)
    static let phoneSurface = Color(red: 243 / 255, green: 247 / 255, blue: 248 / 255)
    static let phoneSurfaceRaised = Color.white
    static let phoneBorder = Color(red: 217 / 255, green: 228 / 255, blue: 231 / 255)
    static let phoneCoral = Color(red: 255 / 255, green: 136 / 255, blue: 120 / 255)
    static let phoneCoralInk = Color(red: 211 / 255, green: 91 / 255, blue: 82 / 255)
    static let phoneSky = Color(red: 115 / 255, green: 183 / 255, blue: 255 / 255)
    static let phoneSkyInk = Color(red: 53 / 255, green: 127 / 255, blue: 204 / 255)
    static let phoneLavender = Color(red: 183 / 255, green: 166 / 255, blue: 255 / 255)
    static let phoneLavenderInk = Color(red: 125 / 255, green: 99 / 255, blue: 208 / 255)
    static let phoneMintInk = Color(red: 25 / 255, green: 139 / 255, blue: 105 / 255)
}

struct AdaptiveLayout {
    private let scale: AdaptiveScale

    init(screenWidth: CGFloat, referenceWidth: CGFloat) {
        scale = AdaptiveScale(
            screenWidth: Double(screenWidth),
            referenceWidth: Double(referenceWidth)
        )
    }

    func callAsFunction(_ value: CGFloat) -> CGFloat {
        CGFloat(scale.adapt(Double(value)))
    }
}

struct AdaptiveLayoutReader<Content: View>: View {
    let referenceWidth: CGFloat
    let content: (AdaptiveLayout) -> Content

    init(
        referenceWidth: CGFloat,
        @ViewBuilder content: @escaping (AdaptiveLayout) -> Content
    ) {
        self.referenceWidth = referenceWidth
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            content(AdaptiveLayout(
                screenWidth: proxy.size.width,
                referenceWidth: referenceWidth
            ))
        }
    }
}

struct PhoneHomeBackground: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 250 / 255, green: 253 / 255, blue: 251 / 255), location: 0),
                        .init(color: Color(red: 245 / 255, green: 251 / 255, blue: 248 / 255), location: 0.55),
                        .init(color: Color(red: 250 / 255, green: 253 / 255, blue: 251 / 255), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [Theme.workoutTime.opacity(0.07), Theme.workoutTime.opacity(0)],
                    center: UnitPoint(x: 0.14, y: 0.67),
                    startRadius: 0,
                    endRadius: proxy.size.width * 0.39
                )

                RadialGradient(
                    colors: [Theme.accent.opacity(0.16), Theme.accent.opacity(0)],
                    center: UnitPoint(x: 0.78, y: 0.25),
                    startRadius: 0,
                    endRadius: proxy.size.width * 0.32
                )
            }
        }
    }
}

struct PhoneRecordsBackground: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 243 / 255, green: 250 / 255, blue: 248 / 255), location: 0),
                .init(color: Color(red: 250 / 255, green: 252 / 255, blue: 252 / 255), location: 0.58),
                .init(color: Color(red: 247 / 255, green: 249 / 255, blue: 251 / 255), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct PhoneWorkoutBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 247 / 255, green: 251 / 255, blue: 249 / 255),
                Color(red: 250 / 255, green: 252 / 255, blue: 253 / 255),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
