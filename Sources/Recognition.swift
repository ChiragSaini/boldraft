import Foundation

struct Recognition: Sendable {
    let text: String
    var alternatives: [Alternative] = []

    struct Alternative: Encodable, Sendable {
        let heard: String
        let options: [String]
    }
}

struct RecognizedWord {
    let text: String
    let start: TimeInterval
    let end: TimeInterval
    let confidence: Double

    var midpoint: TimeInterval { (start + end) / 2 }
}

enum HinglishRecognition {
    static let language = "mul-IN"
    static var defaultLanguage: String {
        if #available(macOS 26.0, *) { return language }
        return "en-IN"
    }

    private static let hindiVocabulary: Set<String> = [
        "aaj", "aap", "abhi", "achha", "agar", "badhiya", "badiya", "bariya", "bas", "bata", "batao",
        "bhai", "bhej", "chahiye", "chal", "chalo", "dekhna", "dekho", "dena", "fir", "gaya", "haa", "haan",
        "haal", "hai", "hain", "ho", "hona", "jaana", "jab", "kaam", "kaise", "kal", "karna", "karo", "kya",
        "kyun", "mai", "main", "mei", "mein", "mera", "mere", "meri", "mujhe", "nahi", "phir", "raha", "rahi",
        "subah", "tab", "tera", "tere", "teri", "theek", "thik", "thoda", "tu", "tum", "wala", "wali", "yaar"
    ]

    static func prefersHindi(english: [RecognizedWord], hindi: [RecognizedWord]) -> Bool {
        guard english.count >= 5 else { return false }
        let hindiTerms = hindi.map { $0.text.lowercased().filter(\.isLetter) }.filter { hindiVocabulary.contains($0) }
        let distinctiveHindi = Set(hindiTerms)
        guard distinctiveHindi.count >= 3 else { return false }

        var hindiIndex = 0
        var overlapCount = 0
        var confidenceGain = 0.0
        for word in english {
            while hindiIndex < hindi.count && hindi[hindiIndex].end <= word.midpoint { hindiIndex += 1 }
            guard hindiIndex < hindi.count && hindi[hindiIndex].start <= word.midpoint else { continue }
            overlapCount += 1
            confidenceGain += hindi[hindiIndex].confidence - word.confidence
        }
        guard overlapCount * 5 >= english.count * 4 else { return false }
        if confidenceGain >= Double(overlapCount) * 0.18 { return true }

        // For Hindi-dominant speech, recognize colloquial vocabulary the English
        // pass missed. Confidence scores alone aren't directly comparable.
        let englishTerms = Set(english.map { $0.text.lowercased().filter(\.isLetter) })
        return hindiTerms.count * 2 >= hindi.count
            && distinctiveHindi.subtracting(englishTerms).count >= 3
            && confidenceGain >= Double(overlapCount) * -0.08
    }

    static func fillGaps(in primary: [RecognizedWord], with secondary: [RecognizedWord]) -> String? {
        guard !primary.isEmpty else { return nil }
        var additions: [RecognizedWord] = []
        var run: [RecognizedWord] = []
        var primaryIndex = 0

        for word in secondary {
            while primaryIndex < primary.count && primary[primaryIndex].end <= word.midpoint {
                primaryIndex += 1
            }
            let covered = primaryIndex < primary.count && primary[primaryIndex].start <= word.midpoint
            if covered || (run.last.map { word.start - $0.end > 0.6 } ?? false) {
                additions.append(contentsOf: supportedWords(in: run))
                run.removeAll(keepingCapacity: true)
            }
            if !covered { run.append(word) }
        }
        additions.append(contentsOf: supportedWords(in: run))
        guard !additions.isEmpty else { return nil }
        return (primary + additions).sorted { $0.start < $1.start }.map(\.text).joined(separator: " ")
    }

    private static func supportedWords(in run: [RecognizedWord]) -> [RecognizedWord] {
        let strongWords = run.filter { $0.confidence >= 0.65 }.count
        if run.count == 1 { return run[0].confidence >= 0.82 ? run : [] }
        return strongWords >= 2 && strongWords * 2 >= run.count ? run : []
    }
}
