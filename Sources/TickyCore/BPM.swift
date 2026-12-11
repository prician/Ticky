public struct BPM: Equatable, Codable, Sendable {
    public static let minimum = 80
    public static let maximum = 240
    public static let defaultValue = BPM(180)!

    public let value: Int

    public var secondsPerBeat: Double {
        60.0 / Double(value)
    }

    public init?(_ value: Int) {
        guard Self.minimum...Self.maximum ~= value else {
            return nil
        }
        self.value = value
    }
}
