import Foundation

/// Strict numeric-input parsing for the data-entry sheets (audit P0-4).
/// Accepts a locale decimal comma ("12,5" -> 12.5); returns nil for anything
/// invalid instead of silently persisting 0.
enum NumberParsing {
    static func positiveDouble(_ text: String) -> Double? {
        guard let value = parse(text), value > 0 else { return nil }
        return value
    }

    static func nonNegativeDouble(_ text: String) -> Double? {
        guard let value = parse(text), value >= 0 else { return nil }
        return value
    }

    private static func parse(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "₹", with: "")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}
