import AVFoundation
import Speech

enum RecordingTranscriber {
    enum Failure: LocalizedError {
        case unavailable, noSpeech, requiresModernMac

        var errorDescription: String? {
            switch self {
            case .unavailable: return "On-device transcription is unavailable for this language"
            case .noSpeech: return "No speech was recognized"
            case .requiresModernMac: return "Long recordings require macOS 26 or later"
            }
        }
    }

    static func transcribe(_ url: URL, language: String, dictionary: String) async throws -> Recognition {
        let hinglish = language == HinglishRecognition.language
        let locale = Locale(identifier: hinglish ? "en-IN" : language)
        let terms = dictionary.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0 else { throw Failure.noSpeech }

        if #available(macOS 26.0, *) {
            if SpeechTranscriber.isAvailable,
               let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
                if hinglish, let hindi = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "hi-IN")) {
                    return try await transcribeHinglish(file, english: supported, hindi: hindi, terms: terms)
                }
                return try await speechPass(file, locale: supported, terms: terms).recognition
            }
            if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
                let transcriber = DictationTranscriber(locale: supported, preset: .longDictation)
                let results = try await analyze(file, with: transcriber, terms: terms)
                return try recognition(from: results.map(\.text))
            }
        }

        guard Double(file.length) / file.fileFormat.sampleRate <= 55 else { throw Failure.requiresModernMac }
        return Recognition(text: try await transcribeLegacy(url, locale: locale, terms: terms))
    }

    @available(macOS 26.0, *)
    private static func transcribeHinglish(_ file: AVAudioFile, english: Locale, hindi: Locale, terms: [String]) async throws -> Recognition {
        let englishPass = try await speechPass(file, locale: english, terms: terms)
        // Use a fresh reader so both passes analyze the same complete recording.
        let hindiPass: SpeechPass
        do {
            hindiPass = try await speechPass(AVAudioFile(forReading: file.url), locale: hindi, terms: terms)
        } catch {
            if let recognized = try? englishPass.recognition { return recognized }
            throw error
        }
        guard let englishRecognition = try? englishPass.recognition else { return try hindiPass.recognition }
        guard let hindiRecognition = try? hindiPass.recognition else { return englishRecognition }
        let englishWords = englishPass.words
        let hindiWords = hindiPass.words
        let preferHindi = HinglishRecognition.prefersHindi(english: englishWords, hindi: hindiWords)
        var primary = preferHindi ? hindiRecognition : englishRecognition
        let primaryWords = preferHindi ? hindiWords : englishWords
        let secondary = preferHindi ? englishRecognition : hindiRecognition
        let secondaryWords = preferHindi ? englishWords : hindiWords
        if primaryWords.flatMap({ wordSequence($0.text) }) == wordSequence(primary.text),
           let merged = HinglishRecognition.fillGaps(in: primaryWords, with: secondaryWords) {
            primary = Recognition(text: merged, alternatives: primary.alternatives)
        }
        primary.alternatives += secondary.alternatives
        return primary
    }

    @available(macOS 26.0, *)
    private struct SpeechPass {
        let results: [SpeechTranscriber.Result]

        var recognition: Recognition {
            get throws {
                var recognition = try RecordingTranscriber.recognition(from: results.map(\.text))
                recognition.alternatives = RecordingTranscriber.alternatives(from: results)
                return recognition
            }
        }

        var words: [RecognizedWord] {
            results.flatMap { result in
                result.text.runs.compactMap { run -> RecognizedWord? in
                    guard let time = run.audioTimeRange, let confidence = run.transcriptionConfidence else { return nil }
                    let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard text.contains(where: { $0.isLetter || $0.isNumber }),
                          time.start.seconds.isFinite, time.end.seconds.isFinite else { return nil }
                    return RecognizedWord(text: text, start: time.start.seconds, end: time.end.seconds, confidence: confidence)
                }
            }.sorted { $0.start < $1.start }
        }
    }

    @available(macOS 26.0, *)
    private static func speechPass(_ file: AVAudioFile, locale: Locale, terms: [String]) async throws -> SpeechPass {
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
        return SpeechPass(results: try await analyze(file, with: module, terms: terms))
    }

    @available(macOS 26.0, *)
    private static func alternatives(from results: [SpeechTranscriber.Result]) -> [Recognition.Alternative] {
        let candidates = results.compactMap { result -> Recognition.Alternative? in
            let heard = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !heard.isEmpty else { return nil }
            var seen = [wordSequence(heard)]
            let options = result.alternatives.compactMap { alternative -> String? in
                let text = String(alternative.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                let words = wordSequence(text)
                guard !words.isEmpty, !seen.contains(words) else { return nil }
                seen.append(words)
                return text
            }
            guard !options.isEmpty else { return nil }
            return Recognition.Alternative(heard: heard, options: Array(options.prefix(4)))
        }
        return Array(candidates.prefix(40))
    }

    private static func wordSequence(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func recognition(from segments: [AttributedString]) throws -> Recognition {
        let text = segments.map { String($0.characters).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { throw Failure.noSpeech }
        return Recognition(text: text)
    }

    @available(macOS 26.0, *)
    private static func analyze<Module: SpeechModule>(
        _ file: AVAudioFile, with module: Module, terms: [String]
    ) async throws -> [Module.Result] {
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await installation.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        let context = AnalysisContext()
        context.contextualStrings = [.general: terms]
        try await analyzer.setContext(context)
        async let transcript = finalResults(module)
        do {
            guard let end = try await analyzer.analyzeSequence(from: file) else { throw Failure.noSpeech }
            try await analyzer.finalizeAndFinish(through: end)
            return try await transcript
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    @available(macOS 26.0, *)
    private static func finalResults<Module: SpeechModule>(_ module: Module) async throws -> [Module.Result] {
        var segments: [Module.Result] = []
        for try await result in module.results where result.isFinal {
            segments.append(result)
        }
        return segments.sorted { $0.range.start < $1.range.start }
    }

    private static func transcribeLegacy(_ url: URL, locale: Locale, terms: [String]) async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else { throw Failure.unavailable }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.contextualStrings = terms
        let (results, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result, result.isFinal {
                continuation.yield(result.bestTranscription.formattedString)
                continuation.finish()
            } else if let error {
                continuation.finish(throwing: error)
            }
        }
        defer { task.cancel() }
        for try await result in results {
            let text = result.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.contains(where: { $0.isLetter || $0.isNumber }) { return text }
        }
        throw Failure.noSpeech
    }
}
