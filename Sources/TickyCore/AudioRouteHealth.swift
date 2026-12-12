public struct AudioRouteHealth: Equatable, Sendable {
    public let engineIsRunning: Bool
    public let reportedOutputCount: Int

    public var isUsable: Bool {
        engineIsRunning
    }

    public init(
        engineIsRunning: Bool,
        reportedOutputCount: Int
    ) {
        self.engineIsRunning = engineIsRunning
        self.reportedOutputCount = reportedOutputCount
    }
}
