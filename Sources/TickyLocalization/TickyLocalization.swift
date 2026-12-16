import Foundation

public enum TickyLocalization {
    public static let bundle = Bundle.module

    public static func format(
        _ format: String,
        locale: Locale = .current,
        arguments: [CVarArg]
    ) -> String {
        String(
            format: format,
            locale: locale,
            arguments: normalizedFormatArguments(arguments)
        )
    }

    static func normalizedFormatArguments(_ arguments: [CVarArg]) -> [CVarArg] {
        arguments.map { argument in
            if let value = argument as? Int {
                return Int64(value)
            }
            if let value = argument as? Int32 {
                return Int64(value)
            }
            return argument
        }
    }
}
