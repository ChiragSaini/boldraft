import AppKit

struct DictationOutput: Codable, Identifiable {
    static let rawType = NSPasteboard.PasteboardType("local.voiceflow.mac.raw-transcript")
    static let polishedType = NSPasteboard.PasteboardType("local.voiceflow.mac.polished-transcript")

    let id = UUID()
    let raw: String
    var polished: String? = nil
    var isLegacy = false
    var recordingName: String? = nil

    // The ID only matches asynchronous updates to entries in this process.
    private enum CodingKeys: String, CodingKey { case raw, polished, isLegacy, recordingName }

    @discardableResult
    func copy(to pasteboard: NSPasteboard = .general, preferPolished: Bool = false) -> Int? {
        let item = NSPasteboardItem()
        item.setString(preferPolished ? polished ?? raw : raw, forType: .string)
        item.setString(raw, forType: Self.rawType)
        if let polished { item.setString(polished, forType: Self.polishedType) }
        let changeCount = pasteboard.clearContents()
        return pasteboard.writeObjects([item]) ? changeCount : nil
    }
}
