import Foundation
import Testing
@testable import ParakeetCore

struct RecognizerTests {
    private func token(_ id: Int, _ start: Int, _ probability: Float = 0.9) -> Token {
        Token(id: id, start: start, end: start + 2, probability: probability)
    }

    @Test func writesText() {
        #expect(words.text([1, 3, 4, 5, 0]) == "hello goodbye.")
    }

    @Test func readsTheWordList() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        // As published: a space starts a word.
        try Data(#"{"0": "<unk>", "1": " good", "2": "bye"}"#.utf8).write(to: file)
        let list = try Vocabulary(contentsOf: file)
        #expect(list.startsWord(1))
        #expect(!list.startsWord(2))
        #expect(!list.startsWord(0))
        #expect(list.text([0, 1, 2, 1]) == "goodbye good")
        #expect(DictionaryBias(["goodbye"], vocabulary: list)?.choice(insteadOf: 2, blank: 9, among: [(2, 3), (1, 0)]) == 1)
    }

    // MARK: - Cutting

    @Test func leavesAShortRecordingWhole() {
        let samples = sound(30)
        #expect(Cutter.pieces(of: samples, limit: 30 * Audio.rate) == [.init(heard: 0..<samples.count, kept: 0..<samples.count)])
    }

    @Test func cutsInAPause() {
        let samples = sound(50, silent: [12...13, 24...24.5])
        let pieces = Cutter.pieces(of: samples, limit: 30 * Audio.rate)
        #expect(pieces.count == 2)
        #expect((24 * Audio.rate...Audio.rate * 49 / 2).contains(pieces[0].heard.upperBound))
        #expect(pieces[0].heard == pieces[0].kept)
        #expect(pieces[1].heard == pieces[0].heard.upperBound..<samples.count)
    }

    @Test func overlapsWithoutAPause() {
        let samples = sound(100), limit = 30 * Audio.rate
        let pieces = Cutter.pieces(of: samples, limit: limit)
        #expect(pieces.allSatisfy { $0.heard.count <= limit })
        #expect(pieces.first?.kept.lowerBound == 0)
        #expect(pieces.last?.kept.upperBound == samples.count)
        for (one, next) in zip(pieces, pieces.dropFirst()) {
            #expect(one.kept.upperBound == next.kept.lowerBound)
            #expect(one.heard.upperBound == one.kept.upperBound + Audio.rate)
            #expect(next.heard.lowerBound == next.kept.lowerBound - Audio.rate)
        }
    }

    /// A sentence on its own would be written as a short message.
    @Test(arguments: [30.1, 33, 39.9, 61, 100])
    func leavesEnoughForTheLastPiece(length: Double) {
        let samples = sound(length, silent: [length - 2.5...length - 2]), limit = 30 * Audio.rate
        let pieces = Cutter.pieces(of: samples, limit: limit)
        #expect(pieces.last!.kept.count >= limit / 3)
        #expect(pieces.allSatisfy { $0.heard.count <= limit })
    }

    @Test func getsThroughSilence() {
        let pieces = Cutter.pieces(of: [Float](repeating: 0, count: 100 * Audio.rate), limit: 30 * Audio.rate)
        #expect(pieces.last?.heard.upperBound == 100 * Audio.rate)
    }

    @Test func joinsPiecesInOrder() async throws {
        let samples = sound(70, silent: [25...25.5, 50...50.5])
        // Slower for the first piece, so that the others are done before it.
        let model = FakeListener { piece in
            if piece.startIndex == 0 { Thread.sleep(forTimeInterval: 0.05) }
            let id = piece.startIndex == 0 ? 1 : piece.endIndex == samples.count ? 3 : 2
            return stride(from: 0, to: piece.count / Recognizer<FakeListener>.frame, by: 10).map { Token(id: $0 == 0 ? id : 5, start: $0, end: $0 + 10, probability: 1) }
        }
        let text = try await Recognizer(model: model).text(of: samples).filter { $0 != "." }
        #expect(text == "hello world good")
    }

    @Test func saysAWordAtTheCutOnce() async throws {
        let samples = sound(40)
        let cut = Cutter.pieces(of: samples, limit: 30 * Audio.rate)[0].kept.upperBound / Recognizer<FakeListener>.frame
        // Both pieces hear "world" at the cut, a frame apart, each on its own side of it.
        let model = FakeListener { piece in
            let from = piece.startIndex / Recognizer<FakeListener>.frame, to = piece.endIndex / Recognizer<FakeListener>.frame
            return from == 0
                ? [Token(id: 1, start: 0, end: cut - 1, probability: 1), Token(id: 2, start: cut - 1, end: to, probability: 1)]
                : [Token(id: 2, start: cut + 1 - from, end: cut + 3 - from, probability: 1), Token(id: 3, start: cut + 3 - from, end: to - from, probability: 1)]
        }
        #expect(try await Recognizer(model: model).text(of: samples) == "hello world good")
    }

    // MARK: - Listening again

    /// Hears "hello" at 0 s and "world" at 8 s, and what is between them only when it hears that part on its own.
    private func forgetful(_ probability: Float) -> FakeListener {
        FakeListener { piece in
            if piece.startIndex == 0, piece.count > 9 * Audio.rate { return [token(1, 0), token(2, 100)] }
            let from = piece.startIndex / Recognizer<FakeListener>.frame
            return [token(1, 1), token(3, 50 - from, probability), token(4, 52 - from, probability), token(2, 101 - from)].filter { $0.start >= 0 }
        }
    }

    @Test func listensAgainWhereWordsAreMissing() async throws {
        #expect(try await Recognizer(model: forgetful(0.9)).text(of: sound(10, silent: [8.5...10])) == "hello goodbye world")
    }

    @Test func doesNotBelieveNoise() async throws {
        #expect(try await Recognizer(model: forgetful(0.3)).text(of: sound(10, silent: [8.5...10])) == "hello world")
    }

    @Test func leavesPausesAlone() {
        let recognizer = Recognizer(model: forgetful(0.9))
        let samples = sound(10, silent: [0.3...7.9, 8.5...10])
        #expect(recognizer.gaps(in: [token(1, 0), token(2, 100)], of: 0..<samples.count, samples: samples, level: 0.008).isEmpty)
    }

    @Test func hearsNothingInNothing() async throws {
        let recognizer = Recognizer(model: FakeListener { _ in [] })
        #expect(try await recognizer.text(of: []) == "")
        #expect(try await recognizer.text(of: [Float](repeating: 0.1, count: 100)) == "")
        #expect(try await recognizer.text(of: [Float](repeating: 0, count: 5 * Audio.rate)) == "")
    }

    @Test func putsSilenceAroundAShortRecording() async throws {
        let model = FakeListener { piece in
            let isQuiet = piece.prefix(Audio.rate / 2).allSatisfy { $0 == 0 } && piece.suffix(Audio.rate / 2).allSatisfy { $0 == 0 }
            return [token(isQuiet ? 1 : 2, 0)]
        }
        #expect(try await Recognizer(model: model).text(of: sound(2)) == "hello")
        #expect(try await Recognizer(model: model).text(of: sound(6)) == "world")
    }

    @Test func stopsWhenCancelled() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Recognizer(model: FakeListener { _ in [] }).text(of: sound(5))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
