import SwiftUI
import TickyCore

enum Theme {
    static let accent = Color(red: 99 / 255, green: 230 / 255, blue: 190 / 255)
    static let onAccent = Color(red: 0.015, green: 0.12, blue: 0.09)
    static let secondaryButton = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let onSecondaryButton = Color.white
    static let background = Color.black
    static let workoutTime = Color(red: 1.0, green: 0.82, blue: 0.18)
    static let phoneBackground = Color(red: 0.98, green: 0.96, blue: 0.92)
    static let phoneText = Color(red: 0.08, green: 0.12, blue: 0.10)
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
