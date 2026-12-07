import ApplicationServices
import Foundation

public protocol AccessibilityClient: Sendable {
    func isTrusted() -> Bool
    func requestTrustPrompt() -> Bool
    func focusedSelectedText(pid: pid_t) -> String?
    func focusedWindowTitle(pid: pid_t) -> String?
    func focusedWindowDocumentPath(pid: pid_t) -> String?
    func firefoxAddressBarURL(pid: pid_t) -> String?
}

public struct LiveAccessibilityClient: AccessibilityClient, Sendable {
    private static let firefoxMaxWalkDepth = 8
    private static let firefoxMaxVisitedNodes = 250

    public init() {}

    public func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func requestTrustPrompt() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue as Any] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func focusedSelectedText(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        guard let focusedElement = elementAttribute(kAXFocusedUIElementAttribute, on: appElement) else {
            return nil
        }
        return stringAttribute(kAXSelectedTextAttribute, on: focusedElement)
    }

    public func focusedWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        guard let window = elementAttribute(kAXFocusedWindowAttribute, on: appElement),
              let title = stringAttribute(kAXTitleAttribute, on: window) else {
            return nil
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func focusedWindowDocumentPath(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        guard let window = elementAttribute(kAXFocusedWindowAttribute, on: appElement),
              let rawDocument = stringAttribute(kAXDocumentAttribute, on: window) else {
            return nil
        }
        return Self.decodeDocumentPath(rawDocument)
    }

    public func firefoxAddressBarURL(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        let rootElement = elementAttribute(kAXFocusedWindowAttribute, on: appElement) ?? appElement

        var queue: [(element: AXUIElement, depth: Int)] = [(rootElement, 0)]
        var cursor = 0
        var visitedCount = 0

        while cursor < queue.count && visitedCount < Self.firefoxMaxVisitedNodes {
            let (element, depth) = queue[cursor]
            cursor += 1
            visitedCount += 1

            let role = stringAttribute(kAXRoleAttribute, on: element)

            // Skip web page DOM subtrees to avoid slow walks and false positives from page text inputs.
            if role == "AXWebArea" {
                continue
            }

            if role == kAXTextFieldRole,
               let value = stringAttribute(kAXValueAttribute, on: element),
               let url = Self.extractHTTPURL(from: value) {
                return url
            }

            guard depth < Self.firefoxMaxWalkDepth else { continue }

            for child in children(of: element) {
                if queue.count >= Self.firefoxMaxVisitedNodes {
                    break
                }
                queue.append((child, depth + 1))
            }
        }

        return nil
    }

    internal static func decodeDocumentPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("/") {
            return trimmed
        }

        if let url = URL(string: trimmed), url.isFileURL {
            let path = url.path(percentEncoded: false)
            return path.isEmpty ? nil : path
        }

        if trimmed.lowercased().hasPrefix("file://") {
            var remainder = String(trimmed.dropFirst("file://".count))
            if remainder.lowercased().hasPrefix("localhost/") {
                remainder = String(remainder.dropFirst("localhost".count))
            }
            let decoded = remainder.removingPercentEncoding ?? remainder
            return decoded.hasPrefix("/") ? decoded : nil
        }

        return nil
    }

    internal static func extractHTTPURL(from rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        guard lowered.hasPrefix("http://") || lowered.hasPrefix("https://") else {
            return nil
        }
        return trimmed
    }

    private func elementAttribute(_ attribute: String, on element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private func stringAttribute(_ attribute: String, on element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        return value as? String
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard status == .success, let rawChildren = value as? [AnyObject] else {
            return []
        }

        let axTypeID = AXUIElementGetTypeID()
        return rawChildren.compactMap { item in
            let cfItem = item as CFTypeRef
            guard CFGetTypeID(cfItem) == axTypeID else { return nil }
            return unsafeBitCast(cfItem, to: AXUIElement.self)
        }
    }
}
