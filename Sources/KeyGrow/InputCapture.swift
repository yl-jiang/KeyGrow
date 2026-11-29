import AppKit
import SwiftUI

/// 轻量输入捕获视图：只转发 insertText / deleteBackward，不做任何文本展示。
final class KeyInputTextView: NSTextView {
    var onInsert: ((String) -> Void)?
    var onDelete: (() -> Void)?

    /// 待处理的焦点请求；只有确认成为 firstResponder 后才清除。
    /// window 为 nil 时请求会挂起，等 viewDidMoveToWindow 后异步补试。
    private(set) var pendingFocus = false

    func requestFocusNow() {
        pendingFocus = true
        attemptFocus()
    }

    /// 窗口变化后由 updateNSView 触发，补试仍挂起的焦点请求。
    func retryPendingFocusIfNeeded() {
        guard pendingFocus else { return }
        attemptFocus()
    }

    private func attemptFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingFocus else { return }
            if let window = self.window, window.firstResponder !== self {
                window.makeFirstResponder(self)
            }
            if self.window?.firstResponder === self {
                self.pendingFocus = false
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            attemptFocus()
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let text = string as? String {
            onInsert?(text)
        } else if let attributed = string as? NSAttributedString {
            onInsert?(attributed.string)
        }
        // 不调 super：击键完全由 TypingEngine 消费
    }

    override func deleteBackward(_ sender: Any?) {
        onDelete?()
    }

    override func paste(_ sender: Any?) {}
    override func pasteAsPlainText(_ sender: Any?) {}
    override func menu(for event: NSEvent) -> NSMenu? { nil }
}

struct InputCapture: NSViewRepresentable {
    @ObservedObject var controller: PracticeController

    final class Coordinator {
        var lastFocusToken: UUID?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> KeyInputTextView {
        let view = KeyInputTextView(frame: NSRect(x: 0, y: 0, width: 2, height: 2))
        view.isEditable = true
        view.isSelectable = true
        view.drawsBackground = false
        view.alphaValue = 0.02
        view.font = NSFont.systemFont(ofSize: 1)
        view.textContainerInset = .zero
        // 禁用拼写检查与自动替换/智能引号
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        return view
    }

    func updateNSView(_ view: KeyInputTextView, context: Context) {
        view.onInsert = { [controller] text in
            MainActor.assumeIsolated { controller.handleInsert(text) }
        }
        view.onDelete = { [controller] in
            MainActor.assumeIsolated { controller.handleDelete() }
        }
        if context.coordinator.lastFocusToken != controller.focusToken {
            // token 变化：发起焦点请求；window 为 nil 时由 viewDidMoveToWindow 补试
            context.coordinator.lastFocusToken = controller.focusToken
            view.requestFocusNow()
        } else {
            view.retryPendingFocusIfNeeded()
        }
    }
}
