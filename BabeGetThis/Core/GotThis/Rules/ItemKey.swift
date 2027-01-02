import Foundation

/// Turns an item's name into the key that recognises repeat purchases.
enum ItemKey {
    /// Raise when the rules below change, so stored keys are rebuilt (`GotThisBackfill`).
    static let version = 1

    private static let shortestKeyWithTypos = 5
    private static let units: Set = [
        "x", "g", "kg", "ml", "l", "pack", "packs", "bag", "bags", "bottle", "bottles",
        "can", "cans", "box", "boxes", "dozen",
    ]
    private static let ignoredWords: Set = ["fresh", "organic", "large", "small", "big", "medium"]

    static func of(_ name: String) -> String {
        let key = withoutQuantity(words(of: name))
            .filter { !ignoredWords.contains($0) }
            .map(singular)
            .joined(separator: " ")
        return key.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() : key
    }

    /// Equal, or one typo apart in a name long enough for that to be a typo.
    static func matches(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let first = Array(a.utf16), second = Array(b.utf16)
        guard min(first.count, second.count) >= shortestKeyWithTypos,
              abs(first.count - second.count) <= 1,
              spaceCount(first) == spaceCount(second)
        else { return false }
        return isOneEditApart(first, second)
    }

    // MARK: - Words

    /// Letters, digits and the combining marks of every script survive; Latin accents do not.
    private static func words(of name: String) -> [String] {
        var text = String.UnicodeScalarView()
        for scalar in name.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars
        where !isLatinAccent(scalar) {
            text.append(isPartOfWord(scalar) ? scalar : " ")
        }
        return String(text).split(separator: " ").map(String.init)
    }

    private static func isLatinAccent(_ scalar: Unicode.Scalar) -> Bool {
        (0x0300...0x036F).contains(scalar.value)
    }

    private static func isPartOfWord(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark: true
        default: isDigit(scalar)
        }
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    // MARK: - Quantities

    private static func isNumber(_ word: String) -> Bool {
        word.unicodeScalars.allSatisfy(isDigit)
    }

    /// "2" or "2l".
    private static func isQuantity(_ word: String) -> Bool {
        let afterDigits = String(String.UnicodeScalarView(word.unicodeScalars.drop(while: isDigit)))
        return afterDigits.isEmpty || (afterDigits != word && units.contains(afterDigits))
    }

    /// A unit is only part of a quantity next to a number: "2 bags of rice", but "dozen eggs".
    private static func withoutQuantity(_ words: [String]) -> [String] {
        var rest = words[...]
        var droppedNumber = false
        while let first = rest.first {
            let isUnitAfterNumber = droppedNumber && (units.contains(first) || first == "of")
            guard isQuantity(first) || isUnitAfterNumber else { break }
            droppedNumber = true
            rest.removeFirst()
        }
        while let last = rest.last {
            let isUnitAfterNumber = units.contains(last) && rest.dropLast().last.map(isNumber) == true
            guard isQuantity(last) || isUnitAfterNumber else { break }
            rest.removeLast()
        }
        return Array(rest)
    }

    // MARK: - Plurals

    private static func singular(_ word: String) -> String {
        func ends(with endings: String...) -> Bool { endings.contains { word.hasSuffix($0) } }
        if ends(with: "ies"), word.count > 3 { return word.dropLast(3) + "y" }
        if ends(with: "oes", "ses", "xes", "ches", "shes") { return String(word.dropLast(2)) }
        if ends(with: "s"), !ends(with: "ss", "us", "is") { return String(word.dropLast()) }
        return word
    }

    // MARK: - Typos

    private static func spaceCount(_ key: [UInt16]) -> Int {
        key.count { $0 == UInt16(ascii: " ") }
    }

    /// One letter added, dropped or changed, or two neighbours swapped.
    private static func isOneEditApart(_ a: [UInt16], _ b: [UInt16]) -> Bool {
        let shared = zip(a, b).prefix { $0 == $1 }.count
        let restOfA = a[shared...], restOfB = b[shared...]
        if restOfA.count > restOfB.count { return restOfA.dropFirst().elementsEqual(restOfB) }
        if restOfA.count < restOfB.count { return restOfB.dropFirst().elementsEqual(restOfA) }
        return restOfA.dropFirst().elementsEqual(restOfB.dropFirst()) || isSwap(restOfA, restOfB)
    }

    private static func isSwap(_ a: ArraySlice<UInt16>, _ b: ArraySlice<UInt16>) -> Bool {
        a.count >= 2 && a.prefix(2).elementsEqual(b.prefix(2).reversed()) && a.dropFirst(2).elementsEqual(b.dropFirst(2))
    }
}

private extension UInt16 {
    init(ascii scalar: Unicode.Scalar) {
        self = UInt16(UInt8(ascii: scalar))
    }
}
