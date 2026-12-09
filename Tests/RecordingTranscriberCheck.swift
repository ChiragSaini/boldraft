import AVFoundation
import Foundation

@main struct RecordingTranscriberCheck {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let speech = directory.appendingPathComponent("Dictation.aiff")
        let recording = directory.appendingPathComponent("Dictation.caf")
        let sentences = [
            "The first sentence is about the blue notebook on the table.",
            "After this pause, the meeting notes begin with three separate agenda items.",
            "We agreed to review the budget on Monday and to share the results on Thursday.",
            "The second speaker asked for a summary of the accessibility issues in the editor.",
            "The middle of this recording includes the orange umbrella and the library reservation.",
            "Please keep the notes about the microphone, the keyboard, and the backup procedure.",
            "The next paragraph discusses a train journey and a phone call from the front desk.",
            "The final action is to save the draft before closing the window.",
            "The last sentence is about the silver compass beside the window."
        ]
        try run("/usr/bin/say", ["-v", "Samantha", "-r", "135", "-o", speech.path, sentences.joined(separator: " [[slnc 4400]] ")])
        try run("/usr/bin/afconvert", ["-f", "caff", "-d", "LEI16@16000", "-c", "1", speech.path, recording.path])

        let file = try AVAudioFile(forReading: recording)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        precondition(duration > 65, "The test needs a longer recording with pauses")

        let transcript = try await RecordingTranscriber.transcribe(recording, language: "en-IN", dictionary: "").text
        for phrase in ["blue notebook", "orange umbrella", "silver compass"] {
            precondition(transcript.localizedCaseInsensitiveContains(phrase), "Missed ‘\(phrase)’ in the recording")
        }
        print("Recovered the beginning, middle, and end of a \(Int(duration.rounded()))-second recording with pauses")
        try await checkHinglish(in: directory)
        try await checkConversationalHindi(in: directory)
        try await checkFastSpeech(in: directory)
    }

    private static func checkHinglish(in directory: URL) async throws {
        let lines = [
            ("Aman", "I pushed the fix for the clipboard race condition."),
            ("Lekha", "कल सुबह नौ बजे तक ये काम हो जाना चाहिए।"),
            ("Aman", "Please ping me before you merge the pull request."),
            ("Lekha", "अगर देर हो जाए तो मुझे एक बार बता देना।")
        ]
        let segments = try lines.enumerated().map { index, line in
            try makeRecording(in: directory, name: "Mixed \(index)", voice: line.0, rate: "225", text: line.1)
        }
        let mixedURL = directory.appendingPathComponent("Hinglish.caf")
        try concatenate(segments, into: mixedURL)
        let text = try await RecordingTranscriber.transcribe(mixedURL, language: HinglishRecognition.language, dictionary: "").text
        for phrase in ["pushed the fix", "kal subah nau baje", "before you merge", "mujhe ek baar bata dena"] {
            precondition(text.localizedCaseInsensitiveContains(phrase), "Hinglish missed ‘\(phrase)’")
        }
        let switchedURL = try makeRecording(in: directory, name: "Mid-sentence switch", voice: "Lekha", rate: "215", text: "कल सुबह office में ये clipboard वाला fix देखना, फिर मुझे एक message भेज देना कि build ठीक है।")
        let switched = try await RecordingTranscriber.transcribe(switchedURL, language: HinglishRecognition.language, dictionary: "clipboard\nbuild").text
        for phrase in ["kal subah office", "mujhe ek message bhej dena"] {
            precondition(switched.localizedCaseInsensitiveContains(phrase), "Mid-sentence switching missed ‘\(phrase)’")
        }
        print("Hinglish preserved English and recovered Hindi in separate phrases and within a sentence")
    }

    private static func checkConversationalHindi(in directory: URL) async throws {
        let text = "हाँ भाई, क्या हाल है तेरे? मैं तो बढ़िया, तू बता।"
        for rate in ["175", "230", "290"] {
            let url = try makeRecording(in: directory, name: "Conversational Hindi \(rate)", voice: "Lekha", rate: rate, text: text)
            let raw = try await RecordingTranscriber.transcribe(url, language: HinglishRecognition.language, dictionary: "").text.lowercased()
            for phrase in ["bhai kya haal hai", "tu bata"] {
                precondition(raw.contains(phrase), "Hindi at rate \(rate) lost ‘\(phrase)’: \(raw)")
            }
            let words = raw.split { !$0.isLetter }
            precondition(words.contains(where: { ["badhiya", "badiya", "bariya"].contains($0) }), "Hindi dropped the reply: \(raw)")
        }
        print("Conversational Hindi retained the greeting and reply at all three rates")
    }

    private static func checkFastSpeech(in directory: URL) async throws {
        let text = "When the build finishes, check that the clipboard contains the polished version and that the selected textbox receives the raw draft. The quarterly reconciliation notes should still contain the last sentence, including the blue notebook and the orange umbrella."
        let fastURL = try makeRecording(in: directory, name: "Fast", voice: "Aman", rate: "310", text: text)
        let result = try await RecordingTranscriber.transcribe(fastURL, language: HinglishRecognition.language, dictionary: "")
        let readings = [result.text] + result.alternatives.flatMap(\.options)
        precondition(readings.contains { $0.localizedCaseInsensitiveContains("raw draft") }, "Fast speech lost an intended phrase from every reading")
        precondition(result.text.localizedCaseInsensitiveContains("orange umbrella"), "Fast speech dropped the end")
        print("Fast speech retained the ending and surfaced the intended phrase in Apple's readings")
    }

    private static func makeRecording(in directory: URL, name: String, voice: String, rate: String, text: String) throws -> URL {
        let source = directory.appendingPathComponent("\(name).aiff")
        let recording = directory.appendingPathComponent("\(name).caf")
        try run("/usr/bin/say", ["-v", voice, "-r", rate, "-o", source.path, text])
        try run("/usr/bin/afconvert", ["-f", "caff", "-d", "LEI16@16000", "-c", "1", source.path, recording.path])
        return recording
    }

    private static func concatenate(_ segments: [URL], into url: URL) throws {
        let first = try AVAudioFile(forReading: segments[0])
        let output = try AVAudioFile(forWriting: url, settings: first.fileFormat.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: first.processingFormat, frameCapacity: 4096)!
        for segment in segments {
            let audio = try AVAudioFile(forReading: segment)
            while audio.framePosition < audio.length {
                try audio.read(into: buffer)
                try output.write(from: buffer)
            }
        }
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, "\(path) could not create the test audio")
    }
}
