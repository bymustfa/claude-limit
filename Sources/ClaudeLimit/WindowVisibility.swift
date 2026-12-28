import SwiftUI
import AppKit

extension View {
    /// Reports when the window hosting this view is shown or hidden.
    ///
    /// Closing a `MenuBarExtra` panel only hides its window: the views stay alive and
    /// `onDisappear` never fires, so anything that must stop with the panel needs this instead.
    func onWindowVisibilityChange(_ action: @escaping (Bool) -> Void) -> some View {
        background(WindowVisibilityReader(action: action))
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView() }
    func updateNSView(_ view: ObserverView, context: Context) { view.action = action }

    final class ObserverView: NSView {
        var action: ((Bool) -> Void)?
        private var wasVisible = false

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            if let newWindow {
                center.addObserver(self, selector: #selector(visibilityChanged),
                                   name: NSWindow.didChangeOcclusionStateNotification, object: newWindow)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibilityChanged()
        }

        @objc private func visibilityChanged() {
            // Deferred: SwiftUI state must not change while the view tree is being updated.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let isVisible = window?.occlusionState.contains(.visible) ?? false
                guard isVisible != wasVisible else { return }
                wasVisible = isVisible
                action?(isVisible)
            }
        }
    }
}
