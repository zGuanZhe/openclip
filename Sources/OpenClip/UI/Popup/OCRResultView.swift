// OCRResultView.swift
// OpenClip
//
// The panel shown after a screen-region capture: the recognized text, then Copy, Translate and
// Explain. Copy is a plain clipboard write; Translate and Explain run the same actions a text
// selection would, with the recognized text as the target.
import SwiftUI
import Core

/// The OCR panel's actions, separated from the view so the three outcomes can be
/// tested without rendering SwiftUI.
public struct OCRResultModel {
    public enum Outcome: Equatable {
        case translate
        case explain
    }

    public let text: String
    private let onCopy: (String) -> Void
    private let onRun: (Outcome, String) -> Void

    public init(text: String,
                onCopy: @escaping (String) -> Void,
                onRun: @escaping (Outcome, String) -> Void) {
        self.text = text
        self.onCopy = onCopy
        self.onRun = onRun
    }

    public var hasUsableText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func copy() {
        guard hasUsableText else { return }
        onCopy(text)
    }

    public func translate() {
        guard hasUsableText else { return }
        onRun(.translate, text)
    }

    public func explain() {
        guard hasUsableText else { return }
        onRun(.explain, text)
    }
}

/// Recognized text with the three follow-up actions. One card, in the same chrome as the bar: the
/// text on top, and a full-width row of actions along the bottom, each with the bar's hover pill.
/// Rendered in place of the bar, in `PopupMode.ocrResult`.
struct OCRResultView: View {
    let text: String
    let scale: CGFloat
    let effectiveTheme: String
    let colorScheme: ColorScheme
    let onCopy: @MainActor (String) -> Void
    let onRun: @MainActor (OCRResultModel.Outcome, String) -> Void
    let onClose: @MainActor () -> Void

    @Namespace private var hoverNamespace
    @State private var hoveredItem: OCRItem?

    private enum OCRItem: Hashable {
        case copy, translate, explain, close
    }

    private var model: OCRResultModel {
        OCRResultModel(text: text,
                       onCopy: { onCopy($0) },
                       onRun: { onRun($0, $1) })
    }

    private var cornerRadius: CGFloat { PopupMetrics.popupCornerRadius * scale }
    private var actionRowHeight: CGFloat { PopupMetrics.ocrActionRowHeight * scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            textBlock
            Divider()
                .opacity(0.5)
            actionRow
        }
        .frame(width: PopupMetrics.ocrCardWidth * scale)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .popupCardChrome(cornerRadius: cornerRadius, effectiveTheme: effectiveTheme, colorScheme: colorScheme)
        .environment(\.colorScheme, colorScheme)
    }

    /// The captured words, with the capture glyph on the left and a close button in the corner.
    private var textBlock: some View {
        HStack(alignment: .top, spacing: 6 * scale) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 13 * scale, weight: .regular))
                .foregroundColor(PopupThemeModel.restSecondary(for: effectiveTheme))
                .padding(.top, 2 * scale)

            ScrollView {
                Text(text)
                    .font(.system(size: 13 * scale, weight: .regular))
                    .foregroundColor(PopupThemeModel.restForeground(for: effectiveTheme))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: PopupMetrics.ocrCardMaxTextHeight * scale)
            .scrollContentBackground(.hidden)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10 * scale, weight: .bold))
                    .foregroundColor(hoveredItem == .close
                        ? .white
                        : PopupThemeModel.restForeground(for: effectiveTheme).opacity(0.6))
                    .frame(width: 20 * scale, height: 20 * scale)
                    .popupBarHighlight(
                        hoveredItem == .close ? PopupThemeModel.barHoverFill : .clear,
                        scale: scale,
                        isHovered: hoveredItem == .close,
                        namespace: hoverNamespace
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close"))
            .accessibilityLabel(String(localized: "Close"))
            .onHover { hovering in
                if hovering { hoveredItem = .close } else if hoveredItem == .close { hoveredItem = nil }
            }
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 10 * scale)
    }

    /// The three actions as one full-width row: equal columns, icon over title, bar hover pill.
    private var actionRow: some View {
        HStack(spacing: 2 * scale) {
            barButton(.copy, systemImage: "doc.on.doc", label: String(localized: "Copy")) { model.copy() }
            barButton(.translate, systemImage: "character.bubble", label: String(localized: "Translate")) { model.translate() }
            barButton(.explain, systemImage: "lightbulb", label: String(localized: "Explain")) { model.explain() }
        }
        .padding(.horizontal, 6 * scale)
        .padding(.vertical, 4 * scale)
        .disabled(!model.hasUsableText)
    }

    /// One action: icon over title, the bar's hover pill, and an equal share of the row.
    private func barButton(
        _ item: OCRItem,
        systemImage: String,
        label: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let isHovered = hoveredItem == item
        return Button(action: action) {
            VStack(spacing: 2 * scale) {
                Image(systemName: systemImage)
                    .font(.system(size: 13 * scale, weight: .regular))
                Text(label)
                    .font(.system(size: 11 * scale, weight: .regular))
                    .lineLimit(1)
            }
            .foregroundColor(isHovered ? .white : PopupThemeModel.restForeground(for: effectiveTheme))
            .frame(maxWidth: .infinity, minHeight: actionRowHeight)
            .padding(.horizontal, 4 * scale)
            .popupBarHighlight(
                isHovered ? PopupThemeModel.barHoverFill : .clear,
                scale: scale,
                isText: true,
                isHovered: isHovered,
                namespace: hoverNamespace
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { hovering in
            if hovering { hoveredItem = item } else if hoveredItem == item { hoveredItem = nil }
        }
    }
}
