import Foundation
import NaturalLanguage

/// Runs a language model on this device.
public protocol TextCompleting: Sendable {
    /// Goes on writing after `prompt`, until the model ends its answer or it gets longer than the prompt. Always picks
    /// the most likely token, and stops soon after the task is cancelled.
    func complete(_ prompt: String) async throws -> String
}

/// Corrects a transcript with a small language model: mistakes, "Tuesday, no, Wednesday", and emojis said out loud.
public struct TextCorrector: Sendable {
    /// What the model was trained with. It damages texts in other languages.
    public static let languages = ["en", "fr"]

    /// A longer text is left as it is. The model was made for dictations, not for pages.
    static let longest = 4000

    private let model: any TextCompleting
    private let patience: @Sendable (_ words: Int) -> Duration

    public init(model: any TextCompleting) {
        self.init(model: model) { .seconds(3) + .milliseconds(50) * $0 }
    }

    init(model: any TextCompleting, patience: @escaping @Sendable (_ words: Int) -> Duration) {
        self.model = model
        self.patience = patience
    }

    /// Whether the text is one that the model can correct.
    /// - Parameter spoken: the languages, from the service that transcribed it. Empty when it does not say.
    public static func accepts(_ text: String, spoken: [String] = []) -> Bool {
        // "<|" would be read as an instruction to the model.
        guard !text.isEmpty, text.count <= longest, !text.contains("<|") else { return false }
        // The word "emoji" is the same in most languages, so it hides the language of a short text.
        let words = text.replacingOccurrences(of: "emoji", with: "", options: .caseInsensitive)
        if spoken.isEmpty {
            // English or French, no matter which. In our test, texts in other languages stayed under 0.1.
            return hypotheses(words).reduce(0) { $0 + (languages.contains($1.key.rawValue) ? $1.value : 0) } >= 0.5
        }
        guard spoken.allSatisfy(languages.contains) else { return false }
        return language(of: words).map { languages.contains($0.rawValue) } ?? true
    }

    /// Nil when there is nothing to change, or when the answer came too late or cannot be a correction of the text.
    /// Also nil as soon as the task is cancelled. Only ask for texts that `accepts` lets through.
    public func correction(of text: String) async -> String? {
        let model = model, patience = patience(UsageStore.words(in: text))
        // A stream, because it does not wait for a model that ignores being cancelled.
        let (answers, continuation) = AsyncStream.makeStream(of: String?.self)
        let work = Task {
            continuation.yield(try? await model.complete(Self.prompt(for: text)))
        }
        let clock = Task {
            try? await Task.sleep(for: patience)
            continuation.yield(nil)
        }
        defer {
            work.cancel()
            clock.cancel()
        }
        var first: String?
        for await answer in answers {
            first = answer
            break
        }
        guard !Task.isCancelled,
              let answer = first?.trimmingCharacters(in: .whitespacesAndNewlines),
              answer != text, Self.isPlausible(answer, for: text) else { return nil }
        return answer
    }

    /// Exactly what the model was trained with. Any other wording makes it worse.
    static func prompt(for text: String) -> String {
        """
        <|im_start|>system
        Correct the dictated text. Change as little as possible.<|im_end|>
        <|im_start|>user
        \(text)<|im_end|>
        <|im_start|>assistant
        <think>

        </think>


        """
    }

    /// Whether the answer can be a correction, and not a reply to the text, a translation, or a model that got stuck.
    static func isPlausible(_ answer: String, for text: String) -> Bool {
        guard !answer.contains("<|"), !answer.contains("<think>"), !answer.contains("</think>") else { return false }
        let old = words(in: text), new = words(in: answer)
        // "Thumbs up emoji"
        guard !new.isEmpty else { return old.count <= 8 && answer.contains(where: \.isEmoji) }
        guard new.count * 10 <= old.count * 13 + 30 else { return false }
        // Much may go when someone starts again, but not nearly everything.
        guard old.count < 8 || new.count * 4 >= old.count else { return false }

        let known = Set(old)
        let kept = new.count { word in
            known.contains(word) || word.count >= 4 && known.contains { $0.hasPrefix(word.prefix(4)) }
        }
        guard kept * 2 >= new.count else { return false }

        if old.count >= 6, new.count >= 6, let before = language(of: text), let after = language(of: answer) {
            return before == after
        }
        return true
    }

    /// Without capitals, accents and apostrophes, which are often what was wrong.
    private static func words(in text: String) -> [String] {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
            guard let word else { return }
            words.append(
                word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    .filter { $0 != "'" && $0 != "’" }
            )
        }
        return words
    }

    /// Nil unless it is all but certain.
    private static func language(of text: String) -> NLLanguage? {
        hypotheses(text).first { $0.value > 0.95 }?.key
    }

    private static func hypotheses(_ text: String) -> [NLLanguage: Double] {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: 5)
    }
}

private extension Character {
    /// Digits count as emojis for Unicode, unless they are drawn as one.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first?.properties, first.isEmoji else { return false }
        return first.isEmojiPresentation || unicodeScalars.count > 1
    }
}
