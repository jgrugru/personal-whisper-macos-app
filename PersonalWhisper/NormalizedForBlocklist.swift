import Foundation

func normalizedForBlocklist(_ text: String) -> String {
    // Trim only the ends, so multi-word entries like "thank you" still match.
    let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: Settings.blocklistTrimCharacters))
    return text.lowercased().trimmingCharacters(in: trim)
}
