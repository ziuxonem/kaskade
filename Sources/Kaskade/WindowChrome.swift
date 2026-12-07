import AppKit
import SwiftUI

/// Removes the title bar strip so content reaches the top edge.
struct WindowConfigurator: NSViewRepresentable {
    final class ConfigView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.styleMask.insert(.fullSizeContentView)
            w.titlebarSeparatorStyle = .none
            w.toolbar = nil
        }
    }

    func makeNSView(context: Context) -> NSView { ConfigView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Lets the user drag the window from an otherwise empty header area.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Small icon button with a hover highlight, for the sidebar header.
struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// 1pt divider with a wider invisible grab area; width persists via the binding.
struct DragDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// For a pane on the right: dragging left makes it wider.
    var inverted = false
    @State private var startWidth: Double?

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                let delta = inverted ? -value.translation.width : value.translation.width
                                width = min(max(start + delta, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }
}

/// In a full-size-content window, AppKit's title bar handling swallows mouse-downs on a
/// table header that sits under the (invisible) title bar, so columns can't be resized
/// or sorted there. This hands such clicks straight to the header.
enum TitlebarHeaderFix {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handle)
    }

    /// Returns nil when the click was delivered to a header, otherwise the event unchanged.
    static func handle(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window, let frame = window.contentView?.superview else { return event }
        guard event.locationInWindow.y >= window.contentLayoutRect.maxY, // inside the title bar zone
              let hit = frame.hitTest(frame.convert(event.locationInWindow, from: nil)) else { return event }
        var view: NSView? = hit
        while let v = view, !(v is NSTableHeaderView) { view = v.superview }
        guard let header = view else { return event }
        if event.type == .rightMouseDown {
            header.rightMouseDown(with: event) // column show/hide menu
        } else {
            header.mouseDown(with: event) // runs the header's own tracking loop (resize, sort, reorder)
        }
        return nil
    }
}
