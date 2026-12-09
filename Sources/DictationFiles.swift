import Foundation

enum DictationFiles {
    static func loadHistory() -> [DictationOutput] {
        let url = try? historyURL()
        if let url, let data = try? Data(contentsOf: url),
           let history = try? JSONDecoder().decode([DictationOutput].self, from: data) {
            return history
        }
        let defaults = UserDefaults.standard
        let previous: [DictationOutput]
        if let data = defaults.data(forKey: "dictationHistory"),
           let history = try? JSONDecoder().decode([DictationOutput].self, from: data) {
            previous = history
        } else {
            previous = (defaults.stringArray(forKey: "history") ?? []).map { DictationOutput(raw: $0, isLegacy: true) }
        }
        if let url, !previous.isEmpty, !FileManager.default.fileExists(atPath: url.path) {
            try? saveHistory(previous)
        }
        return previous
    }

    static func saveHistory(_ history: [DictationOutput]) throws {
        let data = try JSONEncoder().encode(history)
        let url = try historyURL()
        if FileManager.default.fileExists(atPath: url.path),
           (try? JSONDecoder().decode([DictationOutput].self, from: Data(contentsOf: url))) == nil {
            let backup = url.deletingLastPathComponent().appendingPathComponent("History recovery \(UUID().uuidString).json")
            try FileManager.default.copyItem(at: url, to: backup)
        }
        try data.write(to: url, options: .atomic)
    }

    static func newRecording(locale: String) throws -> URL {
        let language = Locale(identifier: locale).identifier(.bcp47)
        return try recordingsDirectory().appendingPathComponent("\(language)_\(UUID().uuidString).caf")
    }

    static func recordingLocale(_ url: URL) -> String? {
        url.deletingPathExtension().lastPathComponent.split(separator: "_", maxSplits: 1).first.map(String.init)
    }

    static func pendingRecordings() -> [URL] {
        guard let directory = try? recordingsDirectory() else { return [] }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file -> (URL, Date)? in
            guard file.pathExtension == "caf", let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { return nil }
            return (file, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private static func historyURL() throws -> URL {
        try directory().appendingPathComponent("History.json")
    }

    private static func recordingsDirectory() throws -> URL {
        let recordings = try directory().appendingPathComponent("Pending Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return recordings
    }

    private static func directory() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("VoiceFlow", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }
}
