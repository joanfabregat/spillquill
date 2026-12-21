#if FullEdition
import ApplicationServices
import Foundation
import OSLog
import Synchronization

/// Finds where typed text would appear, in whichever app is in front.
///
/// This uses the Accessibility permission. It asks for positions, and for the few characters just before the cursor,
/// never for the rest of the text.
enum TextCursor {
    /// Per question, so that an app that does not respond cannot hold things up for long.
    private static let timeout: Float = 0.1
    private static let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]

    /// The cursor, or else the text field it is in. Measured from the top left of the main screen.
    /// Nil if the app does not say. Apps built on web technology, such as Claude, Slack or VS Code, only say once
    /// asked to describe their interface, which `askToDescribe` does the first time.
    static func locate(frontApp: pid_t?) -> CGRect? {
        // macOS itself often cannot say which field is active, while the app in front can.
        let field = focusedElement(of: AXUIElementCreateSystemWide())
            ?? frontApp.flatMap { focusedElement(of: AXUIElementCreateApplication($0)) }
        if field == nil, let frontApp { askToDescribe(frontApp) }
        return field.flatMap { locate(in: $0) }
    }

    /// Up to `count` characters just before the cursor, or before the selection. Empty at the start of the field,
    /// nil if the app does not say. They stay on this Mac.
    static func textBefore(frontApp: pid_t?, count: Int) -> String? {
        guard let field = focusedElement(of: AXUIElementCreateSystemWide())
            ?? frontApp.flatMap({ focusedElement(of: AXUIElementCreateApplication($0)) }) else {
            log.debug("Context: no focused field")
            return nil
        }
        AXUIElementSetMessagingTimeout(field, timeout)
        let role = attribute(kAXRoleAttribute, of: field) as? String ?? "?"
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: field),
              CFGetTypeID(value) == AXValueGetTypeID() else {
            log.debug("Context: no selection in \(role, privacy: .public)")
            return nil
        }
        var selection = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &selection), selection.location >= 0 else { return nil }
        guard selection.location > 0 else {
            log.debug("Context: cursor at start of \(role, privacy: .public)")
            return ""
        }
        let start = max(0, selection.location - count)
        var range = CFRange(location: start, length: selection.location - start)
        if let text = string(in: range, of: field) {
            log.debug("Context: read \(text.utf16.count) characters from \(role, privacy: .public)")
            return text
        }
        // Some apps, many built on web technology, only give the whole text. Only the end before the cursor is kept.
        guard let whole = attribute(kAXValueAttribute, of: field) as? String,
              range.location + range.length <= (whole as NSString).length else {
            log.debug("Context: no text from \(role, privacy: .public)")
            return nil
        }
        log.debug("Context: read the value of \(role, privacy: .public)")
        return (whole as NSString).substring(with: NSRange(location: range.location, length: range.length))
    }

    private static let log = Logger(subsystem: "com.joanfabregat.spillquill", category: "TextCursor")

    private static func string(in range: CFRange, of field: AXUIElement) -> String? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var text: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            field, kAXStringForRangeParameterizedAttribute as CFString, parameter, &text
        ) == .success else { return nil }
        // An answer of another length means the app counts differently, so it cannot be trusted.
        guard let string = text as? String, (string as NSString).length == range.length else { return nil }
        return string
    }

    private static let asked = Mutex<Set<pid_t>>([])

    /// Electron apps keep their interface hidden from Accessibility until this is set. They take a moment to
    /// answer, so the next look finds the field. Other apps ignore it. Once per app, since it stays set.
    private static func askToDescribe(_ app: pid_t) {
        guard asked.withLock({ $0.insert(app).inserted }) else { return }
        let element = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(element, timeout)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private static func focusedElement(of owner: AXUIElement) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(owner, timeout)
        guard let value = attribute(kAXFocusedUIElementAttribute, of: owner),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func locate(in element: AXUIElement) -> CGRect? {
        AXUIElementSetMessagingTimeout(element, timeout)
        if let cursor = cursorFromRange(in: element) ?? cursorFromMarkers(in: element) { return cursor }
        // Only a small field says well enough where the cursor is.
        return fieldFrame(of: element).flatMap { isPlausible($0) ? $0 : nil }
    }

    /// Apps report a missing position as an empty rectangle or one of an absurd size.
    static func isPlausible(_ cursor: CGRect) -> Bool {
        cursor.height >= 4 && cursor.height <= 300 && cursor.minX.isFinite && cursor.minY.isFinite
    }

    private static func cursorFromRange(in element: AXUIElement) -> CGRect? {
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: element),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var selection = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &selection), selection.location >= 0 else { return nil }
        return cursor(at: selection.location + selection.length, fieldFrame: fieldFrame(of: element)) { location, length in
            bounds(of: CFRange(location: location, length: length), in: element)
        }
    }

    /// Works from the characters around the cursor. Asking for the cursor itself, an empty range, is only the
    /// last resort, because Apple's own text views then answer one line too high.
    static func cursor(
        at end: Int, fieldFrame: CGRect?, bounds: (_ location: Int, _ length: Int) -> CGRect?
    ) -> CGRect? {
        if let next = bounds(end, 1) {
            return CGRect(x: next.minX, y: next.minY, width: 0, height: next.height)
        }
        // At the end of the text. Line breaks there have no position, or reach to the edge of the page.
        for lineBreaks in 0..<min(end, 5) {
            guard let previous = bounds(end - 1 - lineBreaks, 1), previous.width < previous.height * 3 else { continue }
            let x = lineBreaks == 0 ? previous.maxX : fieldFrame?.minX ?? previous.minX
            let y = previous.minY + Double(lineBreaks) * previous.height
            return CGRect(x: x, y: y, width: 0, height: previous.height)
        }
        guard let cursor = bounds(end, 0) else { return nil }
        // Above its own field, so this is one of those wrong answers.
        let isTooHigh = fieldFrame.map { cursor.minY < $0.minY } ?? false
        return cursor.offsetBy(dx: 0, dy: isTooHigh ? cursor.height : 0)
    }

    private static func bounds(of range: CFRange, in element: AXUIElement) -> CGRect? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        return cursor(kAXBoundsForRangeParameterizedAttribute, parameter, of: element)
    }

    /// Web pages describe positions with opaque markers instead of numbers.
    private static func cursorFromMarkers(in element: AXUIElement) -> CGRect? {
        guard let markers = attribute("AXSelectedTextMarkerRange", of: element) else { return nil }
        return cursor("AXBoundsForTextMarkerRange", markers, of: element)
    }

    private static func cursor(_ name: String, _ parameter: CFTypeRef, of element: AXUIElement) -> CGRect? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &result), isPlausible(result) else { return nil }
        return result
    }

    private static func fieldFrame(of element: AXUIElement) -> CGRect? {
        guard let role = attribute(kAXRoleAttribute, of: element) as? String, textRoles.contains(role),
              let position = attribute(kAXPositionAttribute, of: element),
              let size = attribute(kAXSizeAttribute, of: element),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
#endif
