import AppKit
import Foundation

@MainActor
public final class HotCornerManager {
    public static let shared = HotCornerManager()

    private var timer: Timer?
    private var corner: HotCornerOption = .none
    private var onTrigger: (@MainActor () -> Void)?
    private var enteredCornerAt: Date?
    private var isArmed: Bool = true

    public init() {}

    public static func isPoint(
        _ point: CGPoint,
        in corner: HotCornerOption,
        of rect: CGRect,
        threshold: CGFloat = 6
    ) -> Bool {
        switch corner {
        case .none:
            return false
        case .topLeft:
            return point.x <= rect.minX + threshold && point.y >= rect.maxY - threshold
        case .topRight:
            return point.x >= rect.maxX - threshold && point.y >= rect.maxY - threshold
        case .bottomLeft:
            return point.x <= rect.minX + threshold && point.y <= rect.minY + threshold
        case .bottomRight:
            return point.x >= rect.maxX - threshold && point.y <= rect.minY + threshold
        }
    }

    public func start(corner: HotCornerOption, onTrigger: @escaping @MainActor () -> Void) {
        stop()
        self.corner = corner
        self.onTrigger = onTrigger
        self.enteredCornerAt = nil
        self.isArmed = true

        guard corner != .none else { return }

        let timer = Timer.scheduledTimer(withTimeInterval: 0.025, repeats: true) { _ in
            Task { @MainActor in
                HotCornerManager.shared.pollMouseLocation()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        enteredCornerAt = nil
        isArmed = true
    }

    private func pollMouseLocation() {
        guard corner != .none else { return }
        let loc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(loc, $0.frame, false) }) ?? NSScreen.main else {
            return
        }

        let inResetZone = Self.isPoint(loc, in: corner, of: screen.frame, threshold: 36)
        if !inResetZone {
            isArmed = true
            enteredCornerAt = nil
            return
        }

        guard isArmed else { return }

        if Self.isPoint(loc, in: corner, of: screen.frame, threshold: 6) {
            if let entered = enteredCornerAt {
                if Date().timeIntervalSince(entered) >= 0.035 {
                    isArmed = false
                    enteredCornerAt = nil
                    onTrigger?()
                }
            } else {
                enteredCornerAt = Date()
            }
        } else {
            enteredCornerAt = nil
        }
    }
}
