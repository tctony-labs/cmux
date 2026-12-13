import Foundation
import Testing
import CmuxTerminalCore

private func existsIn(_ existingPaths: Set<String>) -> @Sendable (String) -> Bool {
    { path in existingPaths.contains((path as NSString).standardizingPath) }
}

@Suite struct TerminalPathTrailingPunctuationTests {
    @Test func trimsTrailingPeriodAfterMarkdownFile() {
        #expect(
            "~/ClaudeCode/feature-spec-template.md.".trimmingTrailingTerminalPunctuation()
                == "~/ClaudeCode/feature-spec-template.md"
        )
    }

    @Test func trimsTrailingCommaInList() {
        #expect(
            "/tmp/fixtures/first.txt,".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/first.txt"
        )
    }

    @Test func trimsTrailingCloseParenWhenNoBalancedOpenParen() {
        #expect(
            "/tmp/fixtures/notes.txt)".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/notes.txt"
        )
    }

    @Test func preservesBalancedParensInMiddleOfPath() {
        #expect(
            "/tmp/fixtures/report (draft)/notes.txt".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/report (draft)/notes.txt"
        )
    }

    @Test func stripsMultipleTrailingPunctuationCharacters() {
        #expect(
            "/tmp/fixtures/report (draft).md).,!?\"".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/report (draft).md"
        )
    }

    @Test func trimsTrailingClosingQuote() {
        #expect(
            "/tmp/fixtures/notes.txt\"".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/notes.txt"
        )
    }

    @Test func trimsTrailingCJKSentencePunctuation() {
        #expect(
            "/tmp/fixtures/notes.txt。".trimmingTrailingTerminalPunctuation()
                == "/tmp/fixtures/notes.txt"
        )
    }
}

@Suite struct TerminalQuicklookPathResolutionTests {
    @Test(arguments: [
        ("Sources/App.swift:23", 23, nil),
        ("Sources/App.swift:23:7", 23, 7),
        ("Sources/App.swift:25-29", 25, nil),
        ("Sources/App.swift#L3", 3, nil),
        ("Sources/App.swift#L3-L8", 3, nil),
        ("Sources/App.swift#L3-8", 3, nil),
        ("Sources/App.swift#L3C2-L8C5", 3, 2),
        ("Sources/App.swift#L3:2", 3, 2),
    ])
    func resolvesFileLocationReferences(
        rawToken: String,
        expectedLine: Int,
        expectedColumn: Int?
    ) throws {
        let existingFile = "/Users/dev/project/Sources/App.swift"
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveQuicklookFileReference(
                rawToken,
                cwd: "/Users/dev/project"
            )
        )

        #expect(reference.path == existingFile)
        #expect(reference.lineNumber == expectedLine)
        #expect(reference.columnNumber == expectedColumn)
    }

    @Test func fallsBackToStrippedPathWhenLiteralPathIsMissing() {
        let strippedPath = "/tmp/cmux-cmdclick-path.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([strippedPath])).resolveQuicklookPath(
                "\(strippedPath).",
                cwd: "/tmp"
            ) == strippedPath
        )
    }

    @Test func prefersLiteralPathThatReallyEndsWithDot() {
        let literalPath = "/tmp/cmux-cmdclick-literal-dot.md."
        let strippedPath = "/tmp/cmux-cmdclick-literal-dot.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([literalPath, strippedPath])).resolveQuicklookPath(
                literalPath,
                cwd: "/tmp"
            ) == literalPath
        )
    }

    @Test func prefersLiteralPathThatReallyEndsWithParen() {
        let literalPath = "/tmp/cmux-cmdclick-literal-paren)"
        let strippedPath = "/tmp/cmux-cmdclick-literal-paren"
        #expect(
            TerminalPathResolver(fileExists: existsIn([literalPath, strippedPath])).resolveQuicklookPath(
                literalPath,
                cwd: "/tmp"
            ) == literalPath
        )
    }

    @Test func resolvesRelativeMarkdownPathWithTrailingDot() {
        let cwd = "/Users/dev/project"
        let existingFile = "/Users/dev/project/docs/specs/2026-05-22-test.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveQuicklookPath(
                "docs/specs/2026-05-22-test.md.",
                cwd: cwd
            ) == existingFile
        )
    }

    @Test func resolvesRelativePathWithTrailingComma() {
        let cwd = "/Users/dev/project"
        let existingFile = "/Users/dev/project/src/main.swift"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveQuicklookPath(
                "src/main.swift,",
                cwd: cwd
            ) == existingFile
        )
    }

    @Test func returnsNilForRelativePathThatDoesNotExist() {
        #expect(
            TerminalPathResolver(fileExists: existsIn([])).resolveQuicklookPath(
                "docs/nonexistent.md.",
                cwd: "/Users/dev/project"
            ) == nil
        )
    }

    @Test func relativeCandidateWithoutCwdIsSkipped() {
        #expect(
            TerminalPathResolver(fileExists: { _ in true }).resolveQuicklookPath(
                "src/main.swift",
                cwd: nil
            ) == nil
        )
    }

    @Test func unquotesShellQuotedToken() {
        let existingFile = "/tmp/cmux quicklook spaced.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveQuicklookPath(
                "\"\(existingFile)\"",
                cwd: "/tmp"
            ) == existingFile
        )
    }

    @Test func unescapesBackslashEscapedSpaces() {
        let existingFile = "/tmp/cmux quicklook escaped.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveQuicklookPath(
                "/tmp/cmux\\ quicklook\\ escaped.md",
                cwd: "/tmp"
            ) == existingFile
        )
    }
}

@Suite struct TerminalOpenURLFilePathTests {
    @Test func resolvesRelativePathWithLineFragment() throws {
        let file = "/Users/dev/project/mobile/.gitignore"
        let resolver = TerminalPathResolver(fileExists: existsIn([file]))
        let reference = try #require(
            resolver.resolveOpenURLFileReference(
                "mobile/.gitignore#L3-L8",
                cwd: "/Users/dev/project"
            )
        )
        #expect(reference.path == file)
        #expect(reference.lineNumber == 3)
    }

    @Test func prefersExistingLiteralPathWithLineFragment() throws {
        let literal = "/tmp/example.md#L3"
        let resolver = TerminalPathResolver(fileExists: existsIn([literal, "/tmp/example.md"]))
        let reference = try #require(resolver.resolveOpenURLFileReference(literal, cwd: nil))
        #expect(reference.path == literal)
        #expect(reference.lineNumber == nil)
    }

    @Test(arguments: [
        ("server/docs/deployment.md#升级与回滚", "升级与回滚"),
        ("server/docs/deployment.md#section", "section"),
        ("server/docs/deployment.md#%E5%8D%87%E7%BA%A7", "升级"),
        ("(server/docs/deployment.md#升级与回滚)。", "升级与回滚"),
    ])
    func resolvesMarkdownHeadingBeforeBrowserRouting(token: String, anchor: String) throws {
        let file = "/Users/dev/project/server/docs/deployment.md"
        let resolver = TerminalPathResolver(fileExists: existsIn([file]))
        let reference = try #require(
            resolver.resolveOpenURLFileReference(token, cwd: "/Users/dev/project")
        )
        #expect(reference.path == file)
        #expect(reference.lineNumber == nil)
        #expect(reference.columnNumber == nil)
        #expect(reference.markdownAnchor == anchor)
    }

    @Test func preservesLiteralMarkdownFilenameWithHash() throws {
        let literal = "/tmp/example.md#升级与回滚"
        let resolver = TerminalPathResolver(fileExists: existsIn([literal, "/tmp/example.md"]))
        let reference = try #require(resolver.resolveOpenURLFileReference(literal, cwd: nil))
        #expect(reference.path == literal)
        #expect(reference.markdownAnchor == nil)
    }

    @Test func leavesNonMarkdownAndWebFragmentsAlone() {
        let resolver = TerminalPathResolver(fileExists: existsIn(["/tmp/a.txt", "/tmp/a.md"]))
        #expect(resolver.resolveOpenURLFilePath("a.txt#section", cwd: "/tmp") == nil)
        #expect(resolver.resolveOpenURLFilePath("https://host/a.md#升级", cwd: "/tmp") == nil)
        #expect(resolver.resolveOpenURLFilePath("missing.md#升级", cwd: "/tmp") == nil)
    }

    @Test(arguments: ["#L0", "#L8-L3", "#L3-", "#L3C0", "#42"])
    func rejectsInvalidLineFragments(fragment: String) {
        let resolver = TerminalPathResolver(fileExists: existsIn(["/tmp/example.md"]))
        #expect(resolver.resolveOpenURLFileReference("example.md" + fragment, cwd: "/tmp") == nil)
    }

    @Test func resolvesFileLineAndColumnReference() throws {
        let existingFile =
            "/Users/changtang/Develop/XiaoWei/workspace/src/xiaowei-next/worktrees/outpost/" +
            "crates/xw-core/src/bridge/hub.rs"
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveOpenURLFileReference(
                "\(existingFile):75:13",
                cwd: "/Users/changtang/Develop/XiaoWei/workspace/src/xiaowei-next/worktrees/outpost"
            )
        )

        #expect(reference.path == existingFile)
        #expect(reference.lineNumber == 75)
        #expect(reference.columnNumber == 13)
    }

    @Test(arguments: ["a/rules/tony.md", "b/rules/tony.md"])
    func stripsGitDiffPrefixWhenLiteralOpenURLPathIsMissing(rawToken: String) throws {
        let existingFile = "/Users/dev/project/rules/tony.md"
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveOpenURLFileReference(
                rawToken,
                cwd: "/Users/dev/project"
            )
        )

        #expect(reference.path == existingFile)
    }

    @Test func prefersLiteralPathOverStrippingGitDiffPrefix() throws {
        let literalFile = "/Users/dev/project/a/rules/tony.md"
        let strippedFile = "/Users/dev/project/rules/tony.md"
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([literalFile, strippedFile])).resolveOpenURLFileReference(
                "a/rules/tony.md",
                cwd: "/Users/dev/project"
            )
        )

        #expect(reference.path == literalFile)
    }

    @Test func resolvesAbsoluteMarkdownPathWithTrailingDot() {
        let existingFile = "/Users/dev/project/skills/marketing/data/lawrencecchen-tweets.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveOpenURLFilePath(
                "\(existingFile).",
                cwd: "/Users/dev/project"
            ) == existingFile
        )
    }

    @Test func resolvesQuotedAbsoluteMarkdownPathWithTrailingDot() {
        let existingFile = "/Users/dev/project/skills/marketing/data/lawrencecchen-tweets.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveOpenURLFilePath(
                "\"\(existingFile).\"",
                cwd: "/Users/dev/project"
            ) == existingFile
        )
    }

    @Test func textWithURLSchemeIsNeverTreatedAsFilePath() {
        #expect(
            TerminalPathResolver(fileExists: { _ in true }).resolveOpenURLFilePath(
                "file:///tmp/test.md",
                cwd: "/tmp"
            ) == nil
        )
        #expect(
            TerminalPathResolver(fileExists: { _ in true }).resolveOpenURLFilePath(
                "mailto:test@example.com",
                cwd: "/tmp"
            ) == nil
        )
    }

    @Test func schemelessRelativeAndAbsoluteTextStaysEligible() {
        let relative = "/Users/dev/project/docs/specs/2026-05-22-test.md"
        #expect(
            TerminalPathResolver(fileExists: existsIn([relative])).resolveOpenURLFilePath(
                "docs/specs/2026-05-22-test.md.",
                cwd: "/Users/dev/project"
            ) == relative
        )
    }

    @Test(arguments: [
        ("file:///Users/dev/project/config/agent-shell.el#L64-L72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#L64", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#L64-72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#l64-l72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#L64C5", 64, 5),
        ("file:///Users/dev/project/config/agent-shell.el#L64C5-L72C10", 64, 5),
        ("file:///Users/dev/project/config/agent-shell.el#L64:5", 64, 5),
        ("file:///Users/dev/project/config/agent-shell.el#64", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#64-72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el#64:5", 64, 5),
        ("file://localhost/Users/dev/project/config/agent-shell.el#L64-L72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el:64-72", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el:64", 64, nil),
        ("file:///Users/dev/project/config/agent-shell.el:64:5", 64, 5),
    ])
    func resolvesLocalFileURLLocationReferences(
        rawURL: String,
        expectedLine: Int,
        expectedColumn: Int?
    ) throws {
        let existingFile = "/Users/dev/project/config/agent-shell.el"
        let url = try #require(URL(string: rawURL))
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile]))
                .resolveLocalFileURLReference(url)
        )

        #expect(reference.path == existingFile)
        #expect(reference.lineNumber == expectedLine)
        #expect(reference.columnNumber == expectedColumn)
    }

    @Test func resolvesPercentEncodedLocalFileURLLocation() throws {
        let existingFile = "/Users/dev/My Config/agent-shell.el"
        let url = try #require(URL(string: "file:///Users/dev/My%20Config/agent-shell.el#L64-L72"))
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile]))
                .resolveLocalFileURLReference(url)
        )

        #expect(reference.path == existingFile)
        #expect(reference.lineNumber == 64)
        #expect(reference.columnNumber == nil)
    }

    @Test(arguments: [
        "file:///Users/dev/project/docs/readme.md#section-heading",
        "file:///Users/dev/project/docs/readme.md#L0",
        "file:///Users/dev/project/docs/readme.md#L72-L64",
        "file:///Users/dev/project/docs/readme.md#L64C0",
        "file:///Users/dev/project/docs/readme.md#L64-",
    ])
    func ignoresNonLineLocalFileURLFragments(rawURL: String) throws {
        let existingFile = "/Users/dev/project/docs/readme.md"
        let url = try #require(URL(string: rawURL))
        let reference = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile]))
                .resolveLocalFileURLReference(url)
        )

        #expect(reference.path == existingFile)
        #expect(reference.lineNumber == nil)
        #expect(reference.columnNumber == nil)
    }

    @Test func rejectsNonLocalOrMissingFileURLs() throws {
        let existingFile = "/Users/dev/project/config/agent-shell.el"
        let resolver = TerminalPathResolver(fileExists: existsIn([existingFile]))

        let remoteURL = try #require(
            URL(string: "file://remotehost/Users/dev/project/config/agent-shell.el#L64-L72")
        )
        let missingURL = try #require(
            URL(string: "file:///Users/dev/project/config/missing.el#L64-L72")
        )
        let webURL = try #require(
            URL(string: "https://example.com/config/agent-shell.el#L64-L72")
        )

        #expect(resolver.resolveLocalFileURLReference(remoteURL) == nil)
        #expect(resolver.resolveLocalFileURLReference(missingURL) == nil)
        #expect(resolver.resolveLocalFileURLReference(webURL) == nil)
    }
}

@Suite struct TerminalVisibleLineResolutionTests {
    @Test func resolvesMarkdownHeadingAcrossPathAndWideCells() throws {
        let file = "/Users/dev/project/server/docs/deployment.md"
        let resolver = TerminalPathResolver(fileExists: existsIn([file]))
        let line = "在「升级与回滚」 (server/docs/deployment.md#升级与回滚)。"
        // The prefix occupies 18 cells, the path and hash 26, and the heading 10.
        for column in 18..<54 {
            let result = try #require(
                resolver.resolveVisibleLinePath(line, column: column, cwd: "/Users/dev/project")
            )
            #expect(result.path == file)
            #expect(result.lineNumber == nil)
            #expect(result.markdownAnchor == "升级与回滚")
        }
    }

    @Test(arguments: [
        "articles/Context Spanning - arXiv 2609.33443.pdf",
        "articles/Context Spanning (draft 2).pdf",
    ])
    func resolvesParenthesizedPathAcrossEveryCell(path: String) throws {
        let cwd = "/Users/dev/project"
        let file = "\(cwd)/\(path)"
        let resolver = TerminalPathResolver(fileExists: existsIn([file, "\(cwd)/Spanning"]))
        let line = "本地 PDF (\(path)) · arXiv"
        let start = 10 // The two Chinese characters each occupy two terminal cells.

        for column in start..<(start + path.count) {
            let result = try #require(
                resolver.resolveVisibleLinesPath([line], row: 0, column: column, cwd: cwd)
            )
            #expect(result.path == file)
            #expect(result.rawToken == path)
        }
        for column in [start - 2, start - 1, start + path.count, start + path.count + 4] {
            #expect(
                resolver.resolveVisibleLinesPath([line], row: 0, column: column, cwd: cwd) == nil
            )
        }
    }

    @Test func selectsOnlyTheParenthesizedPathAtThePointer() {
        let cwd = "/Users/dev/project"
        let file = "\(cwd)/a b.pdf"
        let resolver = TerminalPathResolver(fileExists: existsIn([file]))
        let line = "(a b.pdf) (missing file.pdf) (a b.pdf"
        #expect(resolver.resolveVisibleLinePath(line, column: 2, cwd: cwd)?.path == file)
        #expect(resolver.resolveVisibleLinePath(line, column: 13, cwd: cwd) == nil)
        #expect(resolver.resolveVisibleLinePath(line, column: 31, cwd: cwd) == nil)
    }

    @Test(arguments: [28, 45])
    func resolvesParenthesizedLineReference(column: Int) throws {
        let file = "/Users/dev/project/mobile/.gitignore"
        let resolver = TerminalPathResolver(fileExists: existsIn([file]))
        let line = "mobile/.gitignore 第 3 行 (mobile/.gitignore#L3) 已明确忽略该文件"
        let reference = try #require(
            resolver.resolveVisibleLinesPath(
                [line],
                row: 0,
                column: column,
                cwd: "/Users/dev/project"
            )
        )
        #expect(reference.path == file)
        #expect(reference.lineNumber == 3)
    }

    @Test func visibleLinesKeepsTrailingRowsOnly() {
        let text = "one\ntwo\nthree\nfour"
        #expect(text.visibleLines(rows: 2) == ["three", "four"])
        #expect(text.visibleLines(rows: 10) == ["one", "two", "three", "four"])
    }

    @Test func visibleLinesPreservesEmptyLines() {
        #expect("a\n\nb".visibleLines(rows: 3) == ["a", "", "b"])
    }

    @Test func resolvesRawSegmentUnderColumn() throws {
        let existingFile = "/tmp/cmux-visible-line.md"
        let line = "open /tmp/cmux-visible-line.md now"
        let resolution = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveVisibleLinePath(
                line,
                column: 8,
                cwd: "/tmp"
            )
        )
        #expect(resolution.path == existingFile)
        #expect(resolution.rawToken == "/tmp/cmux-visible-line.md")
    }

    @Test func resolvesShellEscapedTokenSpanningSpaces() throws {
        let existingFile = "/tmp/cmux visible escaped.md"
        let line = "cat /tmp/cmux\\ visible\\ escaped.md"
        let resolution = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveVisibleLinePath(
                line,
                column: 6,
                cwd: "/tmp"
            )
        )
        #expect(resolution.path == existingFile)
    }

    @Test func returnsNilWhenColumnSitsOnHardDelimiter() {
        #expect(
            TerminalPathResolver(fileExists: { _ in true }).resolveVisibleLinePath(
                "a\tb",
                column: 1,
                cwd: "/tmp"
            ) == nil
        )
    }

    @Test(arguments: [
        ("--- a/rules/tony.md", 8),
        ("+++ b/rules/tony.md", 8),
    ])
    func stripsGitDiffHeaderPrefix(line: String, column: Int) throws {
        let existingFile = "/Users/dev/project/rules/tony.md"
        let resolution = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveVisibleLinePath(
                line,
                column: column,
                cwd: "/Users/dev/project"
            )
        )

        #expect(resolution.path == existingFile)
        #expect(resolution.rawToken == "rules/tony.md")
    }

    @Test(arguments: [
        (0, 40),
        (1, 4),
    ])
    func resolvesTUIHardWrappedPathFromEitherRow(row: Int, column: Int) throws {
        let cwd = "/Users/dev/project"
        let relativePath =
            ".agents/notes/implemented/architecture/" +
            "2026-07-10-single-file-executable-sdk-runtime-distribution.md"
        let existingFile = "\(cwd)/\(relativePath)"
        let lines = [
            "完整的设计取舍记录在 .agents/notes/implemented/architecture/" +
                "2026-07-10-single-file-executable-sdk-runtime-",
            "distribution.md。",
        ]
        let resolution = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveVisibleLinesPath(
                lines,
                row: row,
                column: column,
                cwd: cwd
            )
        )

        #expect(resolution.path == existingFile)
        #expect(resolution.rawToken == relativePath + "。")
    }

    @Test func resolvesHardWrappedPathAtCellColumnBeyondCharacterCount() throws {
        let cwd = "/Users/dev/project"
        let relativePath =
            ".agents/notes/implemented/architecture/" +
            "2026-07-10-single-file-executable-sdk-runtime-distribution.md"
        let existingFile = "\(cwd)/\(relativePath)"
        let firstLine =
            "完整的设计取舍记录在 .agents/notes/implemented/architecture/" +
            "2026-07-10-single-file-executable-sdk-runtime-"
        let lines = [firstLine, "distribution.md。"]
        let resolution = try #require(
            TerminalPathResolver(fileExists: existsIn([existingFile])).resolveVisibleLinesPath(
                lines,
                row: 0,
                column: firstLine.count + 5,
                cwd: cwd
            )
        )

        #expect(resolution.path == existingFile)
    }
}
