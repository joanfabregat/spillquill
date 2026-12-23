/// One piece of a word, and when it was said.
struct Token: Equatable, Sendable {
    var id: Int
    /// In frames of 80 ms. The first is where the model heard it, the second where it went on listening.
    var start: Int
    var end: Int
    var probability: Float
}

/// What the model says about one moment of the recording.
struct Decision {
    var token: Int
    var probability: Float
    /// How many frames to go on.
    var duration: Int
    /// The most likely tokens. Only asked for when there is a dictionary.
    var candidates: () -> [(token: Int, score: Float)] = { [] }
}

/// The part of the model that writes, for one piece of a recording.
protocol Writer {
    var frames: Int { get }
    /// Takes note of what was written last. Called with the blank token at the start.
    mutating func wrote(_ token: Int) throws
    mutating func decision(at frame: Int) throws -> Decision
}

/// Turns what the model hears into tokens, always taking the most likely one.
enum GreedyDecoder {
    static let blank = 8192
    /// More than this at one moment means that the model is stuck.
    private static let mostPerFrame = 10

    static func tokens(from writer: inout some Writer, bias: DictionaryBias? = nil) throws -> [Token] {
        var bias = bias
        var result: [Token] = []
        var frame = 0, written = 0
        try writer.wrote(blank)
        while frame < writer.frames {
            let decision = try writer.decision(at: frame)
            let token = bias?.choice(insteadOf: decision.token, blank: blank, among: decision.candidates()) ?? decision.token
            guard token != blank else {
                frame += max(1, decision.duration)
                written = 0
                continue
            }
            result.append(Token(id: token, start: frame, end: frame + decision.duration, probability: decision.probability))
            try writer.wrote(token)
            bias?.wrote(token)
            written = decision.duration == 0 ? written + 1 : 0
            frame += decision.duration
            if written == mostPerFrame { (frame, written) = (frame + 1, 0) }
        }
        return result
    }
}
