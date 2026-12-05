// OCRResultView.swift
// OpenClip
//
// The panel shown after a screen-region capture: the recognized text, then Copy,
// Translate and Explain. Copy is a plain clipboard write; Translate and Explain run
// the same actions a text selection would, with the recognized text as the target.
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

/// Recognized text with the three follow-up actions. Rendered in place of the
/// action bar, in `PopupMode.ocrResult`.
struct OCRResultView: View {
    let text: String
    let scale: CGFloat
    let onCopy: @MainActor (String) -> Void
    let onRun: @MainActor (OCRResultModel.Outcome, String) -> Void
    let onClose: @MainActor () -> Void

    private var model: OCRResultModel {
        OCRResultModel(text: text,
                       onCopy: { onCopy($0) },
                       onRun: { onRun($0, $1) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.4)
            textBody
            Divider().opacity(0.4)
            actions
        }
        .frame(width: PopupMetrics.ocrCardWidth * scale)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.viewfinder")
                .imageScale(.small)
                .foregroundStyle(.secondary)
            Text(String(localized: "Recognized Text"))
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close"))
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 9 * scale)
    }

    private var textBody: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 13 * scale))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12 * scale)
                .padding(.vertical, 10 * scale)
        }
        .frame(maxHeight: PopupMetrics.ocrCardMaxTextHeight * scale)
    }

    private var actions: some View {
        HStack(spacing: 8 * scale) {
            actionButton(String(localized: "Copy"), icon: "doc.on.doc") { model.copy() }
            actionButton(String(localized: "Translate"), icon: "character.bubble") { model.translate() }
            actionButton(String(localized: "Explain"), icon: "lightbulb") { model.explain() }
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 10 * scale)
        .disabled(!model.hasUsableText)
    }

    private func actionButton(_ title: String, icon: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).imageScale(.small)
                Text(title).font(.system(size: 12 * scale))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6 * scale)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
