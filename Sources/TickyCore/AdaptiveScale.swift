public struct AdaptiveScale: Equatable, Sendable {
    public static let minimumScale = 0.85
    public static let maximumScale = 1.15

    private let screenWidth: Double
    private let referenceWidth: Double

    public init(screenWidth: Double, referenceWidth: Double) {
        self.screenWidth = screenWidth
        self.referenceWidth = referenceWidth
    }

    public func adapt(_ value: Double) -> Double {
        guard referenceWidth > 0 else { return value }

        let scale = min(
            max(screenWidth / referenceWidth, Self.minimumScale),
            Self.maximumScale
        )
        return value * scale
    }
}
