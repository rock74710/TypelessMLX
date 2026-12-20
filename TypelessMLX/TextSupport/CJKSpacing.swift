import Foundation

/// Inserts one space where CJK text meets Latin letters or digits.
///
/// Only spaces are added; no character of the input is removed or changed, so
/// deleting the inserted spaces returns the original text.  Punctuation and
/// existing whitespace end a boundary, so `"他說:Swift"` and `"我用 Swift"` are
/// both left alone.  The function is idempotent.
public func insertingCJKLatinSpaces(_ text: String) -> String {
    guard !text.isEmpty else { return text }
    var result = String()
    result.reserveCapacity(text.count + 8)
    var previous: Character?
    for character in text {
        if let previous, needsSpace(previous, character) {
            result.append(" ")
        }
        result.append(character)
        previous = character
    }
    return result
}

private func needsSpace(_ left: Character, _ right: Character) -> Bool {
    (isCJK(left) && isLatinAlphanumeric(right)) || (isLatinAlphanumeric(left) && isCJK(right))
}

private func isLatinAlphanumeric(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
    if scalar.isASCII {
        return ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }
    // Accented Latin letters are Latin text too (café, naïve).
    switch scalar.value {
    case 0x00C0...0x00FF where scalar.value != 0x00D7 && scalar.value != 0x00F7,
         0x0100...0x024F:
        return true
    default:
        return false
    }
}

/// Han, kana and Hangul.  Full-width punctuation is deliberately excluded: it
/// already carries its own spacing.
private func isCJK(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
    // The katakana middle dot and the double hyphen are punctuation.
    if scalar.value == 0x30FB || scalar.value == 0x30A0 { return false }
    switch scalar.value {
    case 0x3040...0x30FF,          // Hiragana, Katakana
         0x3400...0x4DBF,          // CJK Extension A
         0x4E00...0x9FFF,          // CJK Unified Ideographs
         0xF900...0xFAFF,          // CJK Compatibility Ideographs
         0xAC00...0xD7AF,          // Hangul syllables
         0x20000...0x2FA1F:        // CJK Extensions B and later
        return true
    default:
        return false
    }
}
