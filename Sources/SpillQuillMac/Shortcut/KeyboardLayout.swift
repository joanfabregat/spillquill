import Carbon.HIToolbox
import Foundation

/// Looks up keys in the layout the user types with, such as AZERTY or Dvorak.
@MainActor
enum KeyboardLayout {
    /// The key that means Command-V. Some layouts only have a Latin "v" while Command is held, so ask for that.
    static func pasteKeyCode() -> UInt16 {
        (0..<128).first { character(for: $0, carbonModifiers: cmdKey) == "v" } ?? UInt16(kVK_ANSI_V)
    }

    static func character(for keyCode: UInt16, carbonModifiers: Int = 0) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layout.withUnsafeBytes { bytes in
            var deadKeys: UInt32 = 0
            return UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress,
                keyCode, UInt16(kUCKeyActionDisplay), UInt32(carbonModifiers >> 8) & 0xFF,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeys, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.unicodeScalars.allSatisfy { $0.properties.isWhitespace || $0.value < 0x20 } ? nil : text
    }
}
