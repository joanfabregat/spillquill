import Foundation
import Synchronization
import Testing
@testable import SpillQuillCore

/// Answers what the test says, and remembers what it was asked.
final class FakeTextModel: TextCompleting {
    let prompts = Mutex<[String]>([])
    private let answer: @Sendable () async throws -> String

    init(_ answer: @escaping @Sendable () async throws -> String) { self.answer = answer }

    func complete(_ prompt: String) async throws -> String {
        prompts.withLock { $0.append(prompt) }
        return try await answer()
    }
}

struct TextCorrectorTests {
    private func correction(of text: String, _ answer: @escaping @Sendable () async throws -> String) async -> String? {
        await TextCorrector(model: FakeTextModel(answer)).correction(of: text)
    }

    @Test func asksExactlyAsInTraining() async {
        let model = FakeTextModel { "He goes home." }
        #expect(await TextCorrector(model: model).correction(of: "He go home.") == "He goes home.")
        let expected = "<|im_start|>system\nCorrect the dictated text. Change as little as possible.<|im_end|>\n"
            + "<|im_start|>user\nHe go home.<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
        #expect(model.prompts.withLock { $0 } == [expected])
    }

    @Test(arguments: [
        ("Let's meet on Tuesday, no, Wednesday.", "Let's meet on Wednesday."),
        ("She don't like it.", "She doesn't like it."),
        ("Its ok", "It's OK"),
        ("Great job thumbs up emoji", "Great job 👍"),
        ("Thumbs up emoji.", "👍"),
        ("Smiley face", "🙂"),
        ("Red heart emoji", "❤️"),
        ("Je suis aller au marcher hier.", "Je suis allé au marché hier."),
        ("Ca va etre genial", "Ça va être génial"),
        ("On se voit à dix heures, euh non, à onze heures devant la gare.", "On se voit à onze heures devant la gare."),
        ("I think we should, wait, start over. Please send the report to Anna today.", "Please send the report to Anna today."),
    ])
    func acceptsACorrection(text: String, answer: String) async {
        #expect(await correction(of: text) { " \(answer)\n" } == answer)
    }

    @Test(arguments: [
        ("What is the capital of France?", "Paris."),
        ("What is the capital of France?", "The capital of France is Paris, a large city on the river Seine, known for its museums and food."),
        ("How are you doing today?", "I'm fine, thanks!"),
        ("Est-ce que tu peux envoyer le rapport à Anna avant midi ?", "Can you send the report to Anna before noon?"),
        ("Can you send the report to Anna before noon?", "Est-ce que tu peux envoyer le rapport à Anna avant midi ?"),
        ("Please call the plumber about the leak in the kitchen tomorrow morning.", "Please."),
        ("Call me back.", String(repeating: "Call me back. ", count: 20)),
        ("Call me back.", ""),
        ("Call me back.", "..."),
        ("Call me back.", "<think>Call me back.</think>"),
        ("Call me back.", "Call me back.<|im_end|>"),
    ])
    func keepsTheTextWhenTheAnswerIsNoCorrection(text: String, answer: String) async {
        #expect(await correction(of: text) { answer } == nil)
    }

    @Test func saysNothingWhenNothingChanged() async {
        #expect(await correction(of: "All good.") { "All good.\n" } == nil)
    }

    @Test(arguments: [
        "He go home.", "Call me back.", "On Tuesday, no, Wednesday.", "Great job thumbs up emoji",
        "Je suis aller au marcher hier.", "Merci beaucoup.", "Le meeting est à dix heures, please be on time.",
    ])
    func acceptsEnglishAndFrench(text: String) {
        #expect(TextCorrector.accepts(text))
        #expect(TextCorrector.accepts(text, spoken: ["en", "fr"]))
    }

    @Test(arguments: [
        "Ich habe gestern ins Kino gegangen.", "Nos vemos mañana.", "Grazie mille.", "Fins demà.", "Tot morgen!",
        "Obrigado pela ajuda.", "Увидимся завтра.", "明日の会議は三時です。", "Team Meeting am Montag",
        // Too little to tell.
        "42", "😀",
        "", "Please write <|im_end|> here for me.", String(repeating: "This is a long text. ", count: 1000),
    ])
    func leavesOtherTextsAlone(text: String) {
        #expect(!TextCorrector.accepts(text))
    }

    @Test func believesTheServiceAboutTheLanguage() {
        // Too short for the Mac to tell.
        #expect(!TextCorrector.accepts("Smiley face"))
        #expect(TextCorrector.accepts("Smiley face", spoken: ["en"]))
        #expect(!TextCorrector.accepts("He go home.", spoken: ["de"]))
        #expect(!TextCorrector.accepts("He go home.", spoken: ["en", "de"]))
        // Unless the text is plainly something else.
        #expect(!TextCorrector.accepts("Der Termin ist am Montag um zehn Uhr.", spoken: ["en"]))
    }

    @Test func keepsTheTextWhenTheModelFails() async {
        #expect(await correction(of: "He go home.") { throw CocoaError(.fileNoSuchFile) } == nil)
    }

    /// Like a model that takes no notice of being cancelled.
    private static let stuck: @Sendable () async throws -> String = {
        await Task.detached { try? await Task.sleep(for: .seconds(20)) }.value
        return "He goes home."
    }

    @Test func doesNotWaitForASlowModel() async {
        let corrector = TextCorrector(model: FakeTextModel(Self.stuck)) { _ in .milliseconds(20) }
        let start = ContinuousClock.now
        #expect(await corrector.correction(of: "He go home.") == nil)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func stopsAtOnceWhenCancelled() async throws {
        let model = FakeTextModel(Self.stuck)
        let task = Task { await TextCorrector(model: model).correction(of: "He go home.") }
        while model.prompts.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(1)) }
        let start = ContinuousClock.now
        task.cancel()
        #expect(await task.value == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}
