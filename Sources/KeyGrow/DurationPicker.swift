import AppKit
import SwiftUI

struct DurationPicker: View {
    @Binding var value: Int

    private var hours: Binding<Int> {
        Binding(
            get: { value / 3600 },
            set: { value = max(60, $0 * 3600 + value % 3600) }
        )
    }

    private var minutes: Binding<Int> {
        Binding(
            get: { value % 3600 / 60 },
            set: { value = max(60, value / 3600 * 3600 + $0 * 60 + value % 60) }
        )
    }

    private var seconds: Binding<Int> {
        Binding(
            get: { value % 60 },
            set: { value = max(60, value - value % 60 + $0) }
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Theme.textSecondary.opacity(0.12))
                    .frame(width: 264, height: 44)
                    .allowsHitTesting(false)
                HStack(spacing: 0) {
                    ZStack {
                        WheelPickerColumn(unit: "小时", range: 0...23, selection: hours)
                        fixedUnit("小时")
                    }
                    ZStack {
                        WheelPickerColumn(unit: "分钟", range: 0...59, selection: minutes)
                        fixedUnit("分钟")
                    }
                    ZStack {
                        WheelPickerColumn(unit: "秒", range: 0...59, selection: seconds)
                        fixedUnit("秒")
                    }
                }
            }
            .frame(width: 264, height: 180)
            Text("\(Self.title(for: value)) · 最少 60 秒")
                .font(Theme.mono(12))
                .foregroundColor(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func fixedUnit(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Theme.textSecondary)
            .padding(.trailing, 6)
            .frame(width: 88, alignment: .trailing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    static func title(for seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let seconds = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

private struct WheelPickerColumn: NSViewRepresentable {
    let unit: String
    let range: ClosedRange<Int>
    @Binding var selection: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WheelScrollView {
        let controller = WheelColumnController(unit: unit, range: range, value: $selection)
        context.coordinator.controller = controller
        return controller.scrollView
    }

    func updateNSView(_ scrollView: WheelScrollView, context: Context) {
        context.coordinator.controller?.sync(value: selection)
    }

    @MainActor
    final class Coordinator {
        var controller: WheelColumnController?
    }
}

@MainActor
private final class WheelColumnController: NSObject {
    let scrollView: WheelScrollView
    private let unit: String
    private let range: ClosedRange<Int>
    private let value: Binding<Int>
    private let documentView = FlippedView()
    private let rowHeight: CGFloat = 36
    private let viewportHeight: CGFloat = 180
    private var buttons: [NSButton] = []
    private var selectedValue: Int?
    private var observers: [NSObjectProtocol] = []
    private var snapWorkItem: DispatchWorkItem?

    init(unit: String, range: ClosedRange<Int>, value: Binding<Int>) {
        self.unit = unit
        self.range = range
        self.value = value
        self.scrollView = WheelScrollView(frame: NSRect(x: 0, y: 0, width: 88, height: 180))
        super.init()
        configureScrollView()
        buildButtons()
        scrollView.onActivity = { [weak self] in self?.scheduleSnap() }
        scrollView.onDragStarted = { [weak self] in self?.snapWorkItem?.cancel() }
        scrollView.onDragEnded = { [weak self] in self?.snapToNearest() }
        scrollView.onSelect = { [weak self] value in self?.select(value, animated: true) }
        scrollView.onStep = { [weak self] delta in self?.stepSelection(delta: delta) }
        sync(value: value.wrappedValue)
    }

    isolated deinit {
        snapWorkItem?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func configureScrollView() {
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = documentView

        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.updateRows() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSScrollView.didEndLiveScrollNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.snapToNearest() }
        })
    }

    private func buildButtons() {
        for value in range {
            let button = NSButton()
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            button.tag = value
            button.target = self
            button.action = #selector(selectRow(_:))
            button.cell?.alignment = .center
            documentView.addSubview(button)
            buttons.append(button)
        }
        layoutRows()
    }

    private func layoutRows() {
        let padding = (viewportHeight - rowHeight) / 2
        for button in buttons {
            let index = CGFloat(button.tag - range.lowerBound)
            button.frame = NSRect(
                x: 0,
                y: padding + index * rowHeight,
                width: 88,
                height: rowHeight
            )
        }
        documentView.frame = NSRect(
            x: 0,
            y: 0,
            width: 88,
            height: CGFloat(range.count) * rowHeight + padding * 2
        )
    }

    @objc private func selectRow(_ sender: NSButton) {
        select(sender.tag, animated: true)
    }

    private func stepSelection(delta: Int) {
        guard let selectedValue else { return }
        let next = min(max(selectedValue + delta, range.lowerBound), range.upperBound)
        select(next, animated: true)
    }

    private func select(_ newValue: Int, animated: Bool) {
        value.wrappedValue = newValue
        selectedValue = value.wrappedValue
        updateRows()
        scrollToSelected(animated: animated)
    }

    func sync(value: Int) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        guard selectedValue != clamped else { return }
        selectedValue = clamped
        updateRows()
        scrollToSelected(animated: false)
    }

    private func updateRows() {
        let center = scrollView.contentView.bounds.origin.y + viewportHeight / 2
        for button in buttons {
            let value = button.tag
            let isSelected = value == selectedValue
            let rowCenter = (viewportHeight - rowHeight) / 2 + CGFloat(value - range.lowerBound) * rowHeight + rowHeight / 2
            let distance = abs(center - rowCenter) / rowHeight
            let opacity = max(0.12, 1 - distance * 0.28)
            let font = NSFont.monospacedDigitSystemFont(
                ofSize: 20,
                weight: isSelected ? .semibold : .regular
            )
            button.attributedTitle = NSAttributedString(
                string: "\(value)",
                attributes: [
                    .font: font,
                    .foregroundColor: isSelected ? Theme.nsTextPrimary : Theme.nsTextSecondary,
                ]
            )
            button.alphaValue = opacity
            button.setAccessibilityLabel(isSelected ? "已选中 \(value) \(unit)" : "\(value) \(unit)")
        }
    }

    private func scrollToSelected(animated: Bool) {
        guard let selectedValue else { return }
        let offset = NSPoint(x: 0, y: CGFloat(selectedValue - range.lowerBound) * rowHeight)
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                scrollView.contentView.animator().scroll(to: offset)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        } else {
            scrollView.contentView.scroll(to: offset)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        updateRows()
    }

    private func scheduleSnap() {
        snapWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.snapToNearest()
        }
        snapWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func snapToNearest() {
        snapWorkItem?.cancel()
        let offset = scrollView.contentView.bounds.origin.y
        let index = min(max(Int((offset / rowHeight).rounded()), 0), range.count - 1)
        select(range.lowerBound + index, animated: true)
    }
}

private final class WheelScrollView: NSScrollView {
    var onActivity: (() -> Void)?
    var onDragStarted: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onSelect: ((Int) -> Void)?
    var onStep: ((Int) -> Void)?
    private var dragStartY: CGFloat = 0
    private var dragOriginY: CGFloat = 0
    private var didDrag = false
    private var pressedValue: Int?

    override var acceptsFirstResponder: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onDragStarted?()
        dragStartY = convert(event.locationInWindow, from: nil).y
        dragOriginY = contentView.bounds.origin.y
        didDrag = false
        pressedValue = value(at: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        let delta = convert(event.locationInWindow, from: nil).y - dragStartY
        if !didDrag {
            guard abs(delta) > 2 else { return }
            didDrag = true
        }
        let maximumY = max(0, (documentView?.frame.height ?? 0) - contentView.bounds.height)
        let y = min(max(dragOriginY - delta, 0), maximumY)
        contentView.scroll(to: NSPoint(x: 0, y: y))
        reflectScrolledClipView(contentView)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            didDrag = false
            pressedValue = nil
        }
        if didDrag {
            onDragEnded?()
        } else if let pressedValue, pressedValue == value(at: event.locationInWindow) {
            onSelect?(pressedValue)
        }
    }

    private func value(at locationInWindow: NSPoint) -> Int? {
        guard let documentView else { return nil }
        let point = documentView.convert(locationInWindow, from: nil)
        return documentView.subviews
            .compactMap { $0 as? NSButton }
            .first { $0.frame.contains(point) }?
            .tag
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        onActivity?()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126:
            onStep?(-1)
        case 125:
            onStep?(1)
        default:
            super.keyDown(with: event)
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
