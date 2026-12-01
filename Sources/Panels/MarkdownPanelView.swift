import AppKit
import CmuxFoundation
import OSLog
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// SwiftUI view that renders a MarkdownPanel's content in a WKWebView using
/// marked.js + github-markdown-css + highlight.js.
///
/// We render through a web view (rather than the previous MarkdownUI path)
/// so that:
///   - Native browser text selection works across the entire document
///     (Cmd+A / drag-select span paragraphs, headings, code blocks, etc.).
///     MarkdownUI rendered each block as an isolated SwiftUI `Text`, which
///     made it impossible to select more than one block at a time.
///   - Rendering uses GitHub's actual markdown CSS, so tables, task lists,
///     nested lists, blockquotes, and code blocks look identical to what
///     users see on github.com.
///   - The rendered document can be exported as a standalone HTML file.
struct MarkdownPanelView: View {
    private static let logger = Logger(subsystem: "com.cmuxterm.app", category: "Markdown")

    @ObservedObject var panel: MarkdownPanel
    let isFocused: Bool
    let isVisibleInUI: Bool
    let portalPriority: Int
    let appearance: PanelAppearance
    let onRequestPanelFocus: () -> Void

    @State private var focusFlashOpacity: Double = 0.0
    @State private var focusFlashAnimationGeneration: Int = 0
    @State private var toolbarConfirmation: ToolbarConfirmation? = nil
    @State private var toolbarConfirmationGeneration: Int = 0
    @State private var isExportingHTML = false
    @AppStorage(FilePreviewWordWrapSettings.key) private var fileEditorWordWrap = FilePreviewWordWrapSettings.defaultEnabled

    private enum ToolbarConfirmation {
        case path
        case markdown
        case htmlExport

        var label: String {
            switch self {
            case .path:
                return String(localized: "markdown.copyConfirm.path", defaultValue: "Path copied")
            case .markdown:
                return String(localized: "markdown.copyConfirm.markdown", defaultValue: "Copied as Markdown")
            case .htmlExport:
                return String(
                    localized: "markdown.exportConfirm.html",
                    defaultValue: "HTML exported"
                )
            }
        }
    }

    var body: some View {
        Group {
            if panel.isFileUnavailable {
                fileUnavailableView
            } else {
                markdownContentView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(contentBackgroundColor)
        .overlay {
            WorkspaceAttentionFlashRingView(opacity: focusFlashOpacity)
        }
        .onChange(of: panel.focusFlashToken) {
            triggerFocusFlashAnimation()
        }
        .environment(\.colorScheme, themeColorScheme)
    }

    // MARK: - Content

    private var markdownContentView: some View {
        VStack(alignment: .leading, spacing: 0) {
            filePathHeader

            Divider()

            markdownBody
        }
    }

    @ViewBuilder
    private var markdownBody: some View {
        ZStack {
            MarkdownWebRenderer(
                markdown: panel.content,
                theme: MarkdownWebTheme.resolve(backgroundColor: themeBackgroundColor),
                backgroundColor: appearance.contentBackgroundColor,
                panelId: panel.id,
                workspaceId: panel.workspaceId,
                filePath: panel.filePath,
                fontSize: panel.fontSize,
                fontFamily: panel.fontFamily,
                maxContentWidth: panel.maxContentWidth,
                session: panel.rendererSession,
                onRequestPanelFocus: onRequestPanelFocus
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(panel.displayMode == .preview ? 1 : 0)
            .allowsHitTesting(panel.displayMode == .preview)
            .accessibilityHidden(panel.displayMode != .preview)

            if panel.displayMode == .text {
                FilePreviewTextEditor(
                    panel: panel,
                    isVisibleInUI: isVisibleInUI,
                    themeBackgroundColor: appearance.contentBackgroundColor,
                    themeForegroundColor: themeForegroundColor,
                    drawsBackground: appearance.drawsContentBackground,
                    wordWrap: fileEditorWordWrap
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var filePathHeader: some View {
        PanelFilePathHeader(
            iconSystemName: panel.displayIcon ?? "doc.richtext",
            filePath: panel.filePath,
            foregroundColor: themeForegroundColor
        ) {
            if panel.displayMode == .text {
                PanelHeaderIconButton(
                    systemName: "arrow.counterclockwise",
                    label: String(localized: "markdown.toolbar.revert", defaultValue: "Revert"),
                    isDisabled: !panel.isDirty,
                    action: { panel.loadTextContent() }
                )

                PanelHeaderIconButton(
                    systemName: "square.and.arrow.down",
                    label: String(localized: "markdown.toolbar.save", defaultValue: "Save"),
                    isDisabled: !panel.isDirty || panel.isSaving,
                    action: { panel.saveTextContent() }
                )
            }
            if panel.displayMode == .preview {
                MarkdownTypographyControl(panel: panel)
            }
            markdownModeButton
            MarkdownPanelToolbar(
                confirmation: toolbarConfirmation?.label,
                isExportingHTML: isExportingHTML,
                onCopyPath: { copyFilePath() },
                onCopyMarkdown: { copyAsMarkdown() },
                onExportHTML: { exportHTML() }
            )
            FileExternalOpenMenu(
                fileURL: URL(fileURLWithPath: panel.filePath),
                isDisabled: panel.isFileUnavailable
            )
        }
    }

    private var markdownModeButton: some View {
        switch panel.displayMode {
        case .preview:
            PanelHeaderIconButton(
                systemName: "square.and.pencil",
                label: String(localized: "markdown.mode.showTextEdit", defaultValue: "Show TextEdit"),
                action: { panel.setDisplayMode(.text) }
            )
        case .text:
            PanelHeaderIconButton(
                systemName: "eye",
                label: String(localized: "markdown.mode.showPreview", defaultValue: "Show Preview"),
                action: { panel.setDisplayMode(.preview) }
            )
        }
    }

    private var fileUnavailableView: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            Text(String(localized: "markdown.fileUnavailable.title", defaultValue: "File unavailable"))
                .font(.headline)
                .foregroundColor(.primary)
            Text(panel.filePath)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
            Text(String(localized: "markdown.fileUnavailable.message", defaultValue: "The file may have been moved or deleted."))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Theme

    private var contentBackgroundColor: Color {
        Color(nsColor: appearance.contentBackgroundColor)
    }

    private var themeBackgroundColor: NSColor {
        appearance.backgroundColor
    }

    private var themeForegroundColor: NSColor {
        appearance.foregroundColor
    }

    private var themeColorScheme: ColorScheme {
        themeBackgroundColor.isLightColor ? .light : .dark
    }

    // MARK: - Toolbar actions

    private func copyFilePath() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(panel.filePath, forType: .string)
        flashToolbarConfirmation(.path)
    }

    private func copyAsMarkdown() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(panel.content, forType: .string)
        flashToolbarConfirmation(.markdown)
    }

    private func exportHTML() {
        let sourceURL = URL(fileURLWithPath: panel.filePath)
        let documentName = sourceURL.deletingPathExtension().lastPathComponent
        let window = NSApp.keyWindow
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.html]
        savePanel.nameFieldStringValue = documentName + ".html"
        savePanel.directoryURL = FileManager.default.urls(
            for: .downloadsDirectory,
            in: .userDomainMask
        ).first
        savePanel.canCreateDirectories = true

        isExportingHTML = true
        Task { @MainActor in
            defer { isExportingHTML = false }
            let response = if let window {
                await savePanel.beginSheetModal(for: window)
            } else {
                await savePanel.begin()
            }
            guard response == .OK, let destination = savePanel.url else { return }

            do {
                let html = try await panel.rendererSession.exportHTML(
                    markdown: panel.content,
                    title: documentName
                )
                try await Task.detached(priority: .utility) {
                    try html.write(to: destination, atomically: true, encoding: .utf8)
                }.value
                Self.logger.debug("Markdown HTML exported")
                flashToolbarConfirmation(.htmlExport)
            } catch {
                let failure = error as NSError
                let domain = failure.domain
                Self.logger.error(
                    "Markdown HTML export failed (\(domain, privacy: .public) \(failure.code))"
                )
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(
                    localized: "markdown.exportError.html",
                    defaultValue: "Couldn't export HTML"
                )
                if domain == NSCocoaErrorDomain {
                    alert.informativeText = failure.localizedDescription
                }
                if let window {
                    _ = await alert.beginSheetModal(for: window)
                } else {
                    alert.runModal()
                }
            }
        }
    }

    private func flashToolbarConfirmation(_ kind: ToolbarConfirmation) {
        toolbarConfirmationGeneration &+= 1
        let generation = toolbarConfirmationGeneration
        toolbarConfirmation = kind
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toolbarConfirmationGeneration == generation {
                toolbarConfirmation = nil
            }
        }
    }

    // MARK: - Focus Flash

    private func triggerFocusFlashAnimation() {
        focusFlashAnimationGeneration &+= 1
        let generation = focusFlashAnimationGeneration
        focusFlashOpacity = FocusFlashPattern.values.first ?? 0

        for segment in FocusFlashPattern.segments {
            DispatchQueue.main.asyncAfter(deadline: .now() + segment.delay) {
                guard focusFlashAnimationGeneration == generation else { return }
                withAnimation(focusFlashAnimation(for: segment.curve, duration: segment.duration)) {
                    focusFlashOpacity = segment.targetOpacity
                }
            }
        }
    }

    private func focusFlashAnimation(for curve: FocusFlashCurve, duration: TimeInterval) -> Animation {
        switch curve {
        case .easeIn:
            return .easeIn(duration: duration)
        case .easeOut:
            return .easeOut(duration: duration)
        }
    }
}

// MARK: - Toolbar

private struct MarkdownPanelToolbar: View {
    let confirmation: String?
    let isExportingHTML: Bool
    let onCopyPath: () -> Void
    let onCopyMarkdown: () -> Void
    let onExportHTML: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let confirmation {
                Text(confirmation)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Menu {
                Button(action: onCopyPath) {
                    Text(String(
                        localized: "fileExplorer.contextMenu.copyPath",
                        defaultValue: "Copy Path"
                    ))
                }
                Button(action: onCopyMarkdown) {
                    Text(String(
                        localized: "markdown.toolbar.copyMarkdown",
                        defaultValue: "Copy as Markdown"
                    ))
                }
                Button(action: onExportHTML) {
                    Text(String(
                        localized: "markdown.toolbar.exportHTML",
                        defaultValue: "Export HTML"
                    ))
                }
                .disabled(isExportingHTML)
            } label: {
                PanelHeaderIconGlyph(systemName: "doc.on.doc")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .foregroundColor(.secondary)
            .frame(width: 20, height: 20)
            .help(menuLabel)
            .accessibilityLabel(menuLabel)
        }
        .animation(.easeOut(duration: 0.15), value: confirmation)
    }

    private var menuLabel: String {
        String(localized: "markdown.toolbar.copyOrExport", defaultValue: "Copy or Export")
    }
}
