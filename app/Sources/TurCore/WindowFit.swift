import CoreGraphics
import Foundation

/// Where a window may be. Every window tur opens is whole inside the part of its screen that is free of the menu bar and the Dock.
public enum WindowFit {
    /// A window of `size` inside `visible`: no larger than it; centred when it has no place yet (`origin` nil),
    /// otherwise moved just far enough that no edge is outside. A saved place that no longer fits goes through here too.
    public static func fit(size: CGSize, at origin: CGPoint? = nil, in visible: CGRect) -> CGRect {
        let width = min(size.width, visible.width), height = min(size.height, visible.height)
        let x = origin?.x ?? visible.midX - width / 2, y = origin?.y ?? visible.midY - height / 2
        return CGRect(x: min(max(x, visible.minX), visible.maxX - width), y: min(max(y, visible.minY), visible.maxY - height),
                      width: width, height: height)
    }
}

/// The small clock that floats over everything, a full-screen app too, while a block runs.
public enum FloatingClock {
    /// On the screen only while a block runs and the user left it switched on. Never with a shield: the shield has the clock.
    public static func shows(block: Bool, shield: Bool, switchedOn: Bool) -> Bool { block && !shield && switchedOn }

    /// Where it sits: the place it was dragged to, moved back in if that is no longer whole on the screen; with no
    /// place yet, the top corner, 24 points in.
    public static func frame(size: CGSize, saved: CGPoint?, in visible: CGRect) -> CGRect {
        WindowFit.fit(size: size, at: saved ?? CGPoint(x: visible.minX + 24, y: visible.maxY - size.height - 24), in: visible)
    }
}
