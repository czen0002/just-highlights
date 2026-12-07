import AppKit
import Foundation

public struct PasteboardItemSnapshot: Equatable, Sendable {
    public let dataByType: [String: Data]

    public init(dataByType: [String: Data]) {
        self.dataByType = dataByType
    }
}

public protocol PasteboardClient: Sendable {
    var changeCount: Int { get }
    func snapshot() -> [PasteboardItemSnapshot]
    func readPlainText() -> String?
    func restore(_ items: [PasteboardItemSnapshot], markTransient: Bool)
}

public struct LivePasteboardClient: PasteboardClient, Sendable {
    public static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    public init() {}

    public var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    public func snapshot() -> [PasteboardItemSnapshot] {
        guard let pasteboardItems = NSPasteboard.general.pasteboardItems else {
            return []
        }

        return pasteboardItems.compactMap { item in
            var dataByType: [String: Data] = [:]
            for type in item.types {
                // Exclude prior transient marker so repeated restores do not treat metadata-only items as user content.
                if type == Self.transientType {
                    continue
                }
                if let data = item.data(forType: type) {
                    dataByType[type.rawValue] = data
                }
            }
            guard !dataByType.isEmpty else { return nil }
            return PasteboardItemSnapshot(dataByType: dataByType)
        }
    }

    public func readPlainText() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    public func restore(_ items: [PasteboardItemSnapshot], markTransient: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        var restoredItems: [NSPasteboardItem] = items.compactMap { snapshot in
            guard !snapshot.dataByType.isEmpty else { return nil }
            let pasteboardItem = NSPasteboardItem()
            for (rawType, data) in snapshot.dataByType {
                pasteboardItem.setData(data, forType: NSPasteboard.PasteboardType(rawValue: rawType))
            }
            return pasteboardItem
        }

        if markTransient {
            if let first = restoredItems.first {
                first.setData(Data(), forType: Self.transientType)
            } else {
                let transientMarkerItem = NSPasteboardItem()
                transientMarkerItem.setData(Data(), forType: Self.transientType)
                restoredItems = [transientMarkerItem]
            }
        }

        if !restoredItems.isEmpty {
            pasteboard.writeObjects(restoredItems)
        }
    }
}
