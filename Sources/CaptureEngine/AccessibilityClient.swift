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
    private static let firefoxMaxParentSteps = 40
    private static let firefoxMaxWalkDepth = 12
    private static let firefoxMaxVisitedNodes = 600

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
        var candidateWindows: [AXUIElement] = []

        if let focusedWindow = elementAttribute(kAXFocusedWindowAttribute, on: appElement) {
            candidateWindows.append(focusedWindow)
        }
        if let mainWindow = elementAttribute(kAXMainWindowAttribute, on: appElement),
           !candidateWindows.contains(where: { CFEqual($0, mainWindow) }) {
            candidateWindows.append(mainWindow)
        }

        for window in candidateWindows {
            if let rawDocument = urlAttribute(kAXDocumentAttribute, on: window),
               let decoded = Self.decodeDocumentPath(rawDocument) {
                return decoded
            }
        }
        return nil
    }

    public func firefoxAddressBarURL(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)

        // Path 1 (Primary): Walk up from the focused AX element to the enclosing AXWebArea and read AXURL.
        if let webAreaURL = firefoxWebAreaURLFromFocusedElement(appElement: appElement) {
            return webAreaURL
        }

        // Path 2 (Fallback): Window BFS inspecting AXToolbar/address bar and top-level AXWebArea nodes
        // without descending into web page DOM subtrees.
        return firefoxURLFromWindowBFS(appElement: appElement)
    }

    private func firefoxWebAreaURLFromFocusedElement(appElement: AXUIElement) -> String? {
        guard var current = elementAttribute(kAXFocusedUIElementAttribute, on: appElement) else {
            return nil
        }

        var seen: [AXUIElement] = []
        seen.reserveCapacity(Self.firefoxMaxParentSteps)

        for _ in 0..<Self.firefoxMaxParentSteps {
            if seen.contains(where: { CFEqual($0, current) }) {
                break
            }
            seen.append(current)

            if stringAttribute(kAXRoleAttribute, on: current) == "AXWebArea",
               let rawURL = urlAttribute(kAXURLAttribute, on: current),
               let url = Self.extractHTTPURL(from: rawURL) {
                return url
            }

            guard let parent = elementAttribute(kAXParentAttribute, on: current) else {
                break
            }
            current = parent
        }

        return nil
    }

    private func firefoxURLFromWindowBFS(appElement: AXUIElement) -> String? {
        let rootElement = elementAttribute(kAXFocusedWindowAttribute, on: appElement) ?? appElement

        typealias QueueNode = (element: AXUIElement, depth: Int, inToolbar: Bool, knownRole: String?)
        var priorityQueue: [QueueNode] = []
        var normalQueue: [QueueNode] = [(rootElement, 0, false, nil)]
        var deferredQueue: [QueueNode] = []
        var priorityCursor = 0
        var normalCursor = 0
        var deferredCursor = 0
        var visitedCount = 0
        var fallbackURL: String?

        while visitedCount < Self.firefoxMaxVisitedNodes {
            let node: QueueNode
            if priorityCursor < priorityQueue.count {
                node = priorityQueue[priorityCursor]
                priorityCursor += 1
            } else if normalCursor < normalQueue.count {
                node = normalQueue[normalCursor]
                normalCursor += 1
            } else if deferredCursor < deferredQueue.count {
                node = deferredQueue[deferredCursor]
                deferredCursor += 1
            } else {
                break
            }

            visitedCount += 1
            let role = node.knownRole ?? stringAttribute(kAXRoleAttribute, on: node.element)

            // Read AXURL directly on AXWebArea, while NEVER descending into its DOM children.
            if role == "AXWebArea" {
                if let rawURL = urlAttribute(kAXURLAttribute, on: node.element),
                   let url = Self.extractHTTPURL(from: rawURL) {
                    return url
                }
                continue
            }

            if role == kAXTextFieldRole || role == kAXComboBoxRole {
                let isURLBar = isFirefoxURLBar(node.element)
                if let value = stringAttribute(kAXValueAttribute, on: node.element),
                   let url = Self.extractBrowserURL(from: value) {
                    if isURLBar || node.inToolbar {
                        return url
                    }
                    if fallbackURL == nil {
                        fallbackURL = url
                    }
                }
            }

            guard node.depth < Self.firefoxMaxWalkDepth else { continue }
            if let role, Self.firefoxLeafRoles.contains(role) { continue }

            let nextInToolbar = node.inToolbar || role == kAXToolbarRole
            let isInTabGroup = role == kAXTabGroupRole
            for child in children(of: node.element) {
                if isInTabGroup {
                    if deferredQueue.count < Self.firefoxMaxVisitedNodes {
                        deferredQueue.append((child, node.depth + 1, false, nil))
                    }
                } else if nextInToolbar {
                    // Defer AXTabGroup so many open tabs never starve the navigation toolbar or content area.
                    let childRole = stringAttribute(kAXRoleAttribute, on: child)
                    if childRole == kAXTabGroupRole {
                        if deferredQueue.count < Self.firefoxMaxVisitedNodes {
                            deferredQueue.append((child, node.depth + 1, false, childRole))
                        }
                    } else if priorityQueue.count < Self.firefoxMaxVisitedNodes {
                        priorityQueue.append((child, node.depth + 1, true, childRole))
                    }
                } else if node.depth <= 3 {
                    let childRole = stringAttribute(kAXRoleAttribute, on: child)
                    if childRole == kAXToolbarRole || childRole == "AXWebArea" {
                        if priorityQueue.count < Self.firefoxMaxVisitedNodes {
                            priorityQueue.append((child, node.depth + 1, childRole == kAXToolbarRole, childRole))
                        }
                    } else if childRole == kAXTabGroupRole {
                        if deferredQueue.count < Self.firefoxMaxVisitedNodes {
                            deferredQueue.append((child, node.depth + 1, false, childRole))
                        }
                    } else if normalQueue.count < Self.firefoxMaxVisitedNodes {
                        normalQueue.append((child, node.depth + 1, false, childRole))
                    }
                } else if normalQueue.count < Self.firefoxMaxVisitedNodes {
                    normalQueue.append((child, node.depth + 1, false, nil))
                }
            }
        }

        return fallbackURL
    }

    private static let firefoxLeafRoles: Set<String> = [
        kAXStaticTextRole,
        kAXImageRole,
        kAXButtonRole,
        kAXRadioButtonRole,
        kAXCheckBoxRole,
        kAXMenuItemRole
    ]

    private func isFirefoxURLBar(_ element: AXUIElement) -> Bool {
        if let domID = stringAttribute("AXDOMIdentifier", on: element),
           domID == "urlbar-input" {
            return true
        }
        if let identifier = stringAttribute(kAXIdentifierAttribute, on: element),
           identifier.lowercased().contains("urlbar") {
            return true
        }
        return false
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
        guard !trimmed.isEmpty else { return nil }
        let lowered = trimmed.lowercased()
        guard lowered.hasPrefix("http://") || lowered.hasPrefix("https://") else {
            return nil
        }
        guard let components = URLComponents(string: trimmed),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        return trimmed
    }

    internal static func extractBrowserURL(from rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let direct = extractHTTPURL(from: trimmed) {
            return direct
        }

        if trimmed.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }) {
            return nil
        }

        if trimmed.contains("://") {
            return nil
        }

        let lowered = trimmed.lowercased()
        let forbiddenPrefixes = [
            "about:",
            "moz-extension:",
            "file:",
            "javascript:",
            "data:",
            "blob:",
            "view-source:",
            "chrome:",
            "resource:",
            "mailto:",
            "tel:"
        ]
        if forbiddenPrefixes.contains(where: { lowered.hasPrefix($0) }) {
            return nil
        }

        let authorityEnd = trimmed.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? trimmed.endIndex
        let authority = String(trimmed[..<authorityEnd])
        guard !authority.isEmpty, !authority.contains("@") else {
            return nil
        }

        let hostPart: String
        if let colonIndex = authority.firstIndex(of: ":") {
            guard authority.lastIndex(of: ":") == colonIndex else { return nil }
            hostPart = String(authority[..<colonIndex])
            let rawPort = String(authority[authority.index(after: colonIndex)...])
            guard !rawPort.isEmpty,
                  rawPort.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let portNumber = Int(rawPort),
                  (1...65535).contains(portNumber) else {
                return nil
            }
        } else {
            hostPart = authority
        }

        let lowerHost = hostPart.lowercased()
        guard isValidBrowserHost(lowerHost) else {
            return nil
        }

        let scheme = (lowerHost == "localhost" || lowerHost == "127.0.0.1") ? "http://" : "https://"
        let candidate = scheme + trimmed
        guard let components = URLComponents(string: candidate),
              let parsedHost = components.host, !parsedHost.isEmpty else {
            return nil
        }
        return candidate
    }

    private static func isValidBrowserHost(_ lowerHost: String) -> Bool {
        guard !lowerHost.isEmpty else { return false }
        if lowerHost == "localhost" {
            return true
        }

        guard lowerHost.contains("."),
              !lowerHost.hasPrefix("."),
              !lowerHost.hasSuffix("."),
              !lowerHost.contains("..") else {
            return false
        }

        let labels = lowerHost.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }

        if labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }) {
            guard labels.count == 4 else { return false }
            return labels.allSatisfy { label in
                guard let octet = Int(label), (0...255).contains(octet) else {
                    return false
                }
                return true
            }
        }

        for label in labels {
            guard !label.isEmpty,
                  label.count <= 63,
                  !label.hasPrefix("-"),
                  !label.hasSuffix("-") else {
                return false
            }
            let validChars = label.unicodeScalars.allSatisfy { scalar in
                if scalar.isASCII {
                    return (scalar.value >= 0x30 && scalar.value <= 0x39)
                        || (scalar.value >= 0x61 && scalar.value <= 0x7A)
                        || scalar.value == 0x2D
                }
                return CharacterSet.alphanumerics.contains(scalar)
            }
            guard validChars else { return false }
        }

        guard let tld = labels.last,
              tld.count >= 2,
              !tld.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return false
        }

        return true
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

    private func urlAttribute(_ attribute: String, on element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value else { return nil }
        if let url = value as? URL {
            return url.absoluteString
        }
        if let raw = value as? String {
            return raw
        }
        return nil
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
