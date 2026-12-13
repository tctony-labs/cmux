import Foundation

// Receiver-natural pure transforms behind terminal path resolution: smart
// trailing-punctuation trimming, visible-line capture, shell-token unquoting
// and unescaping, and the column-to-token heuristics. The constant tables are
// private implementation details of these transforms; everything stateful
// (file-system probing) lives on `TerminalPathResolver`.

extension String {
    private static let sentencePunctuation: Set<Character> = [
        ".", ",", ";", ":", "!", "?", "。", "，", "；", "：", "！", "？"
    ]

    private static let trailingQuotes: Set<Character> = [
        "\"", "'", "”", "’", "»"
    ]

    private static let closingPairs: [Character: Character] = [
        ")": "(",
        "]": "[",
        "}": "{",
        ">": "<"
    ]

    /// Mirrors smart-link terminals by trimming only the trailing punctuation
    /// run that is clearly outside the path itself.
    ///
    /// Sentence punctuation and closing quotes always trim; a closing
    /// bracket trims only when no unmatched opening sibling remains earlier in
    /// the token, so balanced pairs inside a path survive. "Terminal" in the
    /// name is load-bearing: these are the terminal smart-link rules, not a
    /// general-purpose punctuation strip.
    ///
    /// - Returns: The token with extraneous trailing punctuation removed.
    public func trimmingTrailingTerminalPunctuation() -> String {
        let characters = Array(self)
        guard !characters.isEmpty else { return self }

        var end = characters.count
        while end > 0 {
            let trailing = characters[end - 1]
            if Self.sentencePunctuation.contains(trailing) ||
                Self.trailingQuotes.contains(trailing) {
                end -= 1
                continue
            }

            if let opener = Self.closingPairs[trailing],
               !characters[..<(end - 1)].hasUnmatchedOpeningDelimiter(
                   opener: opener,
                   closer: trailing
               ) {
                end -= 1
                continue
            }

            break
        }

        guard end < characters.count else { return self }
        return String(characters[..<end])
    }

    /// Returns the bottom `rows` lines of captured terminal text.
    ///
    /// - Parameter rows: The number of visible rows.
    /// - Returns: At most `rows` trailing lines, preserving empty lines.
    public func visibleLines(rows: Int) -> [String] {
        let lines = split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.count > rows {
            return Array(lines.suffix(rows))
        }
        return lines
    }

    /// The receiver with one layer of matching shell quotes removed, or `nil`
    /// when the receiver is not a fully quoted token.
    func unquotedShellToken() -> String? {
        guard count >= 2,
              let first, let last,
              first == last,
              first == "'" || first == "\"" else {
            return nil
        }
        return String(dropFirst().dropLast())
    }

    /// The receiver with shell backslash escapes folded into the escaped
    /// characters; a trailing lone backslash survives literally.
    func unescapingShellBackslashes() -> String {
        var output = String.UnicodeScalarView()
        output.reserveCapacity(unicodeScalars.count)
        var escaping = false

        for scalar in unicodeScalars {
            if escaping {
                output.append(scalar)
                escaping = false
                continue
            }

            if scalar == "\\" {
                escaping = true
                continue
            }

            output.append(scalar)
        }

        if escaping {
            output.append(UnicodeScalar(0x5C)!)
        }

        return String(output)
    }

    /// Candidate path spellings derived from the receiver: the raw text, its
    /// shell-unescaped and shell-unquoted variants, each with and without
    /// trailing terminal punctuation. Order is probe order; duplicates are
    /// dropped.
    func pathResolutionCandidates() -> [String] {
        var candidates: [String] = []

        func append(_ candidate: String?) {
            guard let candidate else { return }
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            func appendUnique(_ value: String) {
                guard !value.isEmpty, !candidates.contains(value) else { return }
                candidates.append(value)
            }

            appendUnique(trimmed)
            let punctuationTrimmed = trimmed.trimmingTrailingTerminalPunctuation()
            if punctuationTrimmed != trimmed {
                appendUnique(punctuationTrimmed)
            }
        }

        append(self)

        let unescaped = unescapingShellBackslashes()
        if unescaped != self {
            append(unescaped)
        }

        if let unquoted = unquotedShellToken() {
            append(unquoted)
            let unescapedUnquoted = unquoted.unescapingShellBackslashes()
            if unescapedUnquoted != unquoted {
                append(unescapedUnquoted)
            }
        }

        return candidates
    }

    /// Splits a terminal file reference such as `Sources/App.swift:23`,
    /// `Sources/App.swift:23:7`, or `Sources/App.swift:25-29` into its path and
    /// source location.
    func terminalFileLocationReference() -> (pathToken: String, lineNumber: Int, columnNumber: Int?)? {
        guard let colon = lastIndex(of: ":") else { return nil }

        let pathToken = String(self[..<colon])
        let trailingLocation = self[index(after: colon)...]
        if let columnNumber = trailingLocation.positiveDecimalInteger,
           let lineColon = pathToken.lastIndex(of: ":"),
           let lineNumber = pathToken[pathToken.index(after: lineColon)...].positiveDecimalInteger {
            let pathBeforeLocation = String(pathToken[..<lineColon])
            guard !pathBeforeLocation.isEmpty else { return nil }
            return (pathBeforeLocation, lineNumber, columnNumber)
        }

        let location = trailingLocation.split(
            separator: "-",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        guard !pathToken.isEmpty,
              let first = location.first,
              !first.isEmpty,
              first.allSatisfy(\.isNumber),
              let lineNumber = Int(first),
              lineNumber > 0 else {
            return nil
        }

        if location.count == 2 {
            let last = location[1]
            guard !last.isEmpty,
                  last.allSatisfy(\.isNumber),
                  let endLineNumber = Int(last),
                  endLineNumber >= lineNumber else {
                return nil
            }
        }

        return (pathToken, lineNumber, nil)
    }

    /// Interpret a fragment only after the literal filename has been tried.
    func terminalFileFragment() -> TerminalPathResolver.FileReference? {
        guard let hash = lastIndex(of: "#") else { return nil }
        var path = self[..<hash]
        var fragment = self[index(after: hash)...]
        if path.first == "(", fragment.last == ")" {
            path = path.dropFirst()
            fragment = fragment.dropLast()
        }
        guard !path.isEmpty, !fragment.isEmpty else { return nil }

        let pathToken = String(path)
        let rawFragment = String(fragment)
        if fragment.first == "L" || fragment.first == "l",
           let location = rawFragment.terminalFileURLFragmentLocation() {
            return (pathToken, location.lineNumber, location.columnNumber, nil)
        }

        // Keep numeric suffixes and malformed line references literal.
        let ext = (pathToken as NSString).pathExtension.lowercased()
        guard ["md", "markdown", "mkd", "mdx"].contains(ext),
              let anchor = rawFragment.removingPercentEncoding,
              anchor.wholeMatch(of: #/[\p{L}\p{M}\p{N}\p{S}_-]+/#) != nil,
              !anchor.allSatisfy(\.isNumber),
              anchor.prefixMatch(of: #/[Ll][0-9]/#) == nil else {
            return nil
        }
        return (pathToken, nil, nil, anchor)
    }

    /// Parses a file-URL fragment such as `L64`, `L64-L72`, `L64C5`, `L64:5`,
    /// or `64-72` into a one-based line number and optional column number.
    func terminalFileURLFragmentLocation() -> (lineNumber: Int, columnNumber: Int?)? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(
            separator: "-",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        guard let first = parts.first,
              let start = first.fileURLFragmentEndpoint() else {
            return nil
        }

        if parts.count == 2 {
            guard let end = parts[1].fileURLFragmentEndpoint(),
                  end.lineNumber >= start.lineNumber else {
                return nil
            }
        }

        return start
    }

    /// Path-token candidates around a column of a visible terminal line: the
    /// raw segment first, then a parenthesized path, then the shell token.
    func pathTokenCandidates(containingColumn column: Int) -> [String] {
        guard let characterColumn = characterIndex(containingTerminalColumn: column) else { return [] }
        var candidates: [String] = []

        func append(_ candidate: String?) {
            guard let candidate else { return }
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !candidates.contains(trimmed) else { return }
            candidates.append(trimmed)
        }

        append(rawPathSegment(containingColumn: characterColumn))
        append(parenthesizedPath(containingColumn: characterColumn))
        append(shellEscapedToken(containingColumn: characterColumn))

        return candidates
    }

    /// Path-token candidates that begin at the first terminal character.
    func leadingPathTokenCandidates() -> [String] {
        guard let firstNonWhitespace = firstIndex(where: { !$0.isWhitespace }) else { return [] }
        guard firstNonWhitespace == startIndex else { return [] }
        return pathTokenCandidates(containingColumn: terminalColumn(at: firstNonWhitespace))
    }

    /// Path-token candidates that end at the final terminal character.
    func trailingPathTokenCandidates() -> [String] {
        guard let lastNonWhitespace = lastIndex(where: { !$0.isWhitespace }) else { return [] }
        guard index(after: lastNonWhitespace) == endIndex else { return [] }
        return pathTokenCandidates(containingColumn: terminalColumn(at: lastNonWhitespace))
    }

    /// Returns the repository-relative path under a git diff file header.
    /// The `a/` or `b/` marker is metadata and is intentionally excluded.
    func gitDiffPathToken(containingColumn column: Int) -> String? {
        let marker: String
        if hasPrefix("--- a/") {
            marker = "--- a/"
        } else if hasPrefix("+++ b/") {
            marker = "+++ b/"
        } else {
            return nil
        }

        guard let characterColumn = characterIndex(containingTerminalColumn: column) else { return nil }
        let characters = Array(self)
        let tokenStart = marker.count - 2
        guard characterColumn >= tokenStart, characterColumn < characters.count else { return nil }

        let pathStart = marker.count
        let pathEnd = characters[pathStart...].firstIndex(of: "\t") ?? characters.endIndex
        guard characterColumn < pathEnd, pathStart < pathEnd else { return nil }

        let path = String(characters[pathStart..<pathEnd])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    private func characterIndex(containingTerminalColumn column: Int) -> Int? {
        guard column >= 0 else { return nil }

        var terminalColumn = 0
        for (characterIndex, character) in enumerated() {
            let nextColumn = terminalColumn + character.terminalCellWidth
            if column < nextColumn {
                return characterIndex
            }
            terminalColumn = nextColumn
        }
        return nil
    }

    private func terminalColumn(at index: String.Index) -> Int {
        self[..<index].reduce(into: 0) { column, character in
            column += character.terminalCellWidth
        }
    }

    private func rawPathSegment(containingColumn column: Int) -> String? {
        let characters = Array(self)
        guard !characters.isEmpty, column >= 0, column < characters.count else { return nil }
        guard !characters.isHardPathDelimiter(at: column) else { return nil }

        var start = column
        while start > 0, !characters.isHardPathDelimiter(at: start - 1) {
            start -= 1
        }

        var end = column
        while (end + 1) < characters.count, !characters.isHardPathDelimiter(at: end + 1) {
            end += 1
        }

        let candidate = String(characters[start...end]).trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? nil : candidate
    }

    /// Keep nested parentheses in filenames such as "report (draft).pdf".
    private func parenthesizedPath(containingColumn column: Int) -> String? {
        guard contains("(") else { return nil }

        var depth = 0
        var start = 0
        for (index, character) in enumerated() {
            if character == "(" {
                if depth == 0 { start = index + 1 }
                depth += 1
            } else if character == ")", depth > 0 {
                depth -= 1
                if depth == 0, start <= column, column < index {
                    return String(dropFirst(start).prefix(index - start))
                }
            }
        }
        return nil
    }

    private func shellEscapedToken(containingColumn column: Int) -> String? {
        let characters = Array(self)
        guard !characters.isEmpty, column >= 0, column < characters.count else { return nil }

        var index = 0
        while index < characters.count {
            while index < characters.count, characters[index].isWhitespace {
                index += 1
            }
            let start = index

            while index < characters.count {
                let character = characters[index]
                guard character.isWhitespace else {
                    index += 1
                    continue
                }

                var backslashCount = 0
                var lookbehind = index - 1
                while lookbehind >= start, characters[lookbehind] == "\\" {
                    backslashCount += 1
                    lookbehind -= 1
                }

                if backslashCount % 2 == 1 {
                    index += 1
                    continue
                }

                break
            }

            if start < index, column >= start, column < index {
                return String(characters[start..<index])
            }
        }

        return nil
    }
}

extension Character {
    /// Terminal cell width for mapping a viewport column back to the visible
    /// grapheme. A grapheme containing a wide scalar occupies two cells;
    /// joined and combining scalars do not add another cell.
    fileprivate var terminalCellWidth: Int {
        unicodeScalars.contains(where: \.isWideTerminalScalar) ? 2 : 1
    }
}

extension Unicode.Scalar {
    /// Unicode ranges conventionally rendered as two terminal cells.
    fileprivate var isWideTerminalScalar: Bool {
        switch value {
        case 0x1100...0x115F,
             0x2329...0x232A,
             0x2E80...0x303E,
             0x3040...0xA4CF,
             0xAC00...0xD7A3,
             0xF900...0xFAFF,
             0xFE10...0xFE19,
             0xFE30...0xFE6F,
             0xFF00...0xFF60,
             0xFFE0...0xFFE6,
             0x1F300...0x1FAFF,
             0x20000...0x3FFFD:
            return true
        default:
            return false
        }
    }
}

extension Substring {
    /// The receiver parsed as a positive decimal integer.
    fileprivate var positiveDecimalInteger: Int? {
        guard !isEmpty,
              allSatisfy(\.isNumber),
              let value = Int(self),
              value > 0 else {
            return nil
        }
        return value
    }

    /// Parses one endpoint of a file-URL line fragment (e.g. `L64`, `L64C5`,
    /// `L64:5`, `64`, or `64:5`).
    fileprivate func fileURLFragmentEndpoint() -> (lineNumber: Int, columnNumber: Int?)? {
        guard !isEmpty else { return nil }

        let body: Substring
        if first == "L" || first == "l" {
            body = dropFirst()
        } else {
            body = self
        }
        guard !body.isEmpty else { return nil }

        if let separator = body.firstIndex(where: { $0 == "C" || $0 == "c" || $0 == ":" }) {
            let linePart = body[..<separator]
            let columnPart = body[body.index(after: separator)...]
            guard let lineNumber = linePart.positiveDecimalInteger,
                  let columnNumber = columnPart.positiveDecimalInteger else {
                return nil
            }
            return (lineNumber, columnNumber)
        }

        guard let lineNumber = body.positiveDecimalInteger else {
            return nil
        }
        return (lineNumber, nil)
    }
}

extension ArraySlice<Character> {
    /// Whether an opening `opener` earlier in the slice is still unmatched by
    /// a `closer`, meaning a trailing `closer` belongs to the path.
    fileprivate func hasUnmatchedOpeningDelimiter(
        opener: Character,
        closer: Character
    ) -> Bool {
        var balance = 0
        for character in self {
            if character == opener {
                balance += 1
            } else if character == closer, balance > 0 {
                balance -= 1
            }
        }
        return balance > 0
    }
}

extension [Character] {
    /// Whether the character at `index` hard-delimits a path token: tabs and
    /// newlines always, spaces only when doubled (cell-grid padding).
    fileprivate func isHardPathDelimiter(at index: Int) -> Bool {
        let character = self[index]
        if character == "\t" || character == "\n" || character == "\r" {
            return true
        }

        guard character.isWhitespace else { return false }
        let previousIsWhitespace = index > 0 && self[index - 1].isWhitespace
        let nextIsWhitespace = (index + 1) < count && self[index + 1].isWhitespace
        return previousIsWhitespace || nextIsWhitespace
    }
}
