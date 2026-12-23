import Foundation

enum PayloadLogFormatter {
    static func formatLogBody(
        _ text: String,
        headChars: Int = 180,
        tailChars: Int = 180
    ) -> String {
        let pretty = prettifyIfJSON(text)
        return headTailPreview(pretty, headChars: headChars, tailChars: tailChars)
    }

    static func prettifyIfJSON(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(jsonObject),
              let prettyData = try? JSONSerialization.data(
                  withJSONObject: jsonObject,
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let prettyString = String(data: prettyData, encoding: .utf8)
        else {
            return text
        }
        return prettyString
    }

    static func headTailPreview(
        _ text: String,
        headChars: Int = 180,
        tailChars: Int = 180
    ) -> String {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }

        let totalCount = raw.count
        guard totalCount > headChars + tailChars + 40 else {
            return raw
        }

        let headEndIndex = raw.index(raw.startIndex, offsetBy: min(headChars, totalCount))
        let headPart = cutAtBoundary(String(raw[..<headEndIndex]), fromStart: true)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let tailStartOffset = max(headPart.count, totalCount - tailChars)
        let tailStartIndex = raw.index(raw.startIndex, offsetBy: tailStartOffset)
        let tailPart = cutAtBoundary(String(raw[tailStartIndex...]), fromStart: false)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let actualTailStart = max(headPart.count, totalCount - tailPart.count)
        let omittedCount = max(0, actualTailStart - headPart.count)
        guard omittedCount > 0 else { return raw }

        let midStart = raw.index(raw.startIndex, offsetBy: min(headPart.count, totalCount))
        let midEnd = raw.index(raw.startIndex, offsetBy: min(actualTailStart, totalCount))
        let omittedLines = raw[midStart..<midEnd].filter { $0 == "\n" }.count

        return """
        \(headPart)
          ... [중간 \(omittedCount)자 / \(omittedLines)줄 생략] ...
        \(tailPart)
        """
    }

    private static func cutAtBoundary(_ snippet: String, fromStart: Bool) -> String {
        let delimiters = CharacterSet(charactersIn: ".!?。…\n")
        if fromStart {
            if let range = snippet.rangeOfCharacter(from: delimiters, options: .backwards) {
                let idx = snippet.index(after: range.lowerBound)
                if snippet.distance(from: snippet.startIndex, to: idx) >= snippet.count / 2 {
                    return String(snippet[..<idx])
                }
            }
            return snippet
        } else {
            if let range = snippet.rangeOfCharacter(from: delimiters, options: []) {
                let idx = snippet.index(after: range.lowerBound)
                if snippet.distance(from: idx, to: snippet.endIndex) >= snippet.count / 2 {
                    return String(snippet[idx...])
                }
            }
            return snippet
        }
    }
}
