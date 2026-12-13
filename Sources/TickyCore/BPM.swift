public struct BPM: Equatable, Codable, Sendable {
    public static let minimum = 60
    public static let fixedCadenceMinimum = 80
    public static let maximum = 240
    public static let defaultValue = BPM(180)!

    public let value: Int

    public var secondsPerBeat: Double {
        60.0 / Double(value)
    }

    public var isValidFixedCadence: Bool {
        Self.fixedCadenceMinimum...Self.maximum ~= value
    }

    public init?(_ value: Int) {
        guard Self.minimum...Self.maximum ~= value else {
            return nil
        }
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = try container.decode(Int.self, forKey: .value)
        guard let bpm = BPM(value) else {
            throw DecodingError.dataCorruptedError(
                forKey: .value,
                in: container,
                debugDescription: "BPM must be between 60 and 240"
            )
        }
        self = bpm
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(value, forKey: .value)
    }

    private enum CodingKeys: String, CodingKey {
        case value
    }
}
