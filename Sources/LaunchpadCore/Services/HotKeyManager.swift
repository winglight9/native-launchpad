import Carbon
import Foundation

@MainActor
public final class HotKeyManager {
    public static let shared = HotKeyManager()

    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (@MainActor () -> Void)?

    private static let hotKeySignature: OSType = 0x4C504431 // 'LPD1'
    private static let launchpadHardwareKeyCode: UInt32 = 131

    public init() {}

    public func register(
        option: HotKeyOption,
        enableF4: Bool = true,
        onTrigger: @escaping @MainActor () -> Void
    ) {
        unregister()
        self.onTrigger = onTrigger

        var registrations: [(id: UInt32, keyCode: UInt32, modifiers: UInt32)] = []
        if let mapping = keyMapping(for: option) {
            registrations.append((1, mapping.keyCode, mapping.modifiers))
        }
        if enableF4 && option != .f4 {
            registrations.append((2, UInt32(kVK_F4), 0))
        }
        if enableF4 || option == .f4 {
            registrations.append((3, Self.launchpadHardwareKeyCode, 0))
        }

        guard !registrations.isEmpty else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if status == noErr && hkID.signature == HotKeyManager.hotKeySignature && (1...3).contains(hkID.id) {
                MainActor.assumeIsolated {
                    HotKeyManager.shared.onTrigger?()
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        for item in registrations {
            var ref: EventHotKeyRef?
            let hotKeyIDStruct = EventHotKeyID(signature: Self.hotKeySignature, id: item.id)
            let status = RegisterEventHotKey(
                item.keyCode,
                item.modifiers,
                hotKeyIDStruct,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    public func unregister() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func keyMapping(for option: HotKeyOption) -> (keyCode: UInt32, modifiers: UInt32)? {
        switch option {
        case .optionSpace:
            return (UInt32(kVK_Space), UInt32(optionKey))
        case .controlOptionL:
            return (UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey))
        case .commandShiftL:
            return (UInt32(kVK_ANSI_L), UInt32(cmdKey | shiftKey))
        case .f4:
            return (UInt32(kVK_F4), 0)
        case .none:
            return nil
        }
    }
}
