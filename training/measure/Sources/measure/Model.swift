import CoreML

/// The preprocessor and the encoder for one length.
struct Window {
    let seconds: Int
    let preprocessor: MLModel
    let encoder: MLModel
}

struct Timings {
    var preprocessor = Duration.zero, encoder = Duration.zero, decoding = Duration.zero
}

final class Parakeet {
    static let blank = 8192
    let windows: [Window]
    let decoder: MLModel
    let joint: MLModel
    let vocabulary: [Int: String]
    var timings = Timings()
    let clock = ContinuousClock()

    init(windows: [Window], decoder: MLModel, joint: MLModel, vocabulary: [Int: String]) {
        self.windows = windows.sorted { $0.seconds < $1.seconds }
        (self.decoder, self.joint, self.vocabulary) = (decoder, joint, vocabulary)
    }

    func transcribe(_ audio: [Float]) throws -> String {
        try pieces(of: audio, limit: windows.last!.seconds * sampleRate)
            .map { text(of: try tokens(in: $0)) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    func text(of tokens: [Int]) -> String {
        tokens.compactMap { vocabulary[$0] }.filter { !$0.hasPrefix("<") }.joined()
            .replacingOccurrences(of: "\u{2581}", with: " ").trimmingCharacters(in: .whitespaces)
    }

    func encode(_ audio: ArraySlice<Float>, window: Window) throws -> (MLMultiArray, Int) {
        let input = try MLMultiArray(shape: [1, NSNumber(value: window.seconds * sampleRate)], dataType: .float32)
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
            buffer.update(repeating: 0)
            for (index, sample) in audio.enumerated() { buffer[index] = sample }
        }
        var start = clock.now
        let mel = try window.preprocessor.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "audio_signal": input, "audio_length": try array([audio.count]),
        ]))
        timings.preprocessor += clock.now - start
        start = clock.now
        let encoded = try window.encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "mel": mel.featureValue(for: "mel")!, "mel_length": mel.featureValue(for: "mel_length")!,
        ]))
        timings.encoder += clock.now - start
        return (encoded.featureValue(for: "encoder")!.multiArrayValue!,
                encoded.featureValue(for: "encoder_length")!.multiArrayValue![0].intValue)
    }

    /// Greedy decoding, as NVIDIA describes it: the most likely token, then a jump of the most likely duration.
    func tokens(in audio: ArraySlice<Float>) throws -> [Int] {
        guard audio.count >= sampleRate / 10 else { return [] }
        let window = windows.first { $0.seconds * sampleRate >= audio.count }!
        let (encoder, frames) = try encode(audio, window: window)
        let start = clock.now
        defer { timings.decoding += clock.now - start }

        let step = try MLMultiArray(shape: [1, 1024, 1], dataType: .float32)
        let target = try MLMultiArray(shape: [1, 1], dataType: .int32)
        let targetLength = try array([1])
        var h = try MLMultiArray(shape: [2, 1, 640], dataType: .float32)
        var c = try MLMultiArray(shape: [2, 1, 640], dataType: .float32)
        for state in [h, c] { state.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in buffer.update(repeating: 0) } }

        func advance(_ token: Int) throws -> MLMultiArray {
            target[0] = NSNumber(value: token)
            let output = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "targets": target, "target_length": targetLength, "h_in": h, "c_in": c,
            ]))
            h = output.featureValue(for: "h_out")!.multiArrayValue!
            c = output.featureValue(for: "c_out")!.multiArrayValue!
            return output.featureValue(for: "decoder")!.multiArrayValue!
        }

        var result: [Int] = []
        var prediction = try advance(Self.blank)
        var frame = 0, symbols = 0
        let (across, along) = (encoder.strides[1].intValue, encoder.strides[2].intValue)
        while frame < frames {
            encoder.withUnsafeBufferPointer(ofType: Float.self) { from in
                step.withUnsafeMutableBufferPointer(ofType: Float.self) { to, _ in
                    for index in 0..<1024 { to[index] = from[index * across + frame * along] }
                }
            }
            let decision = try joint.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "encoder_step": step, "decoder_step": prediction,
            ]))
            let token = decision.featureValue(for: "token_id")!.multiArrayValue![0].intValue
            let duration = decision.featureValue(for: "duration")!.multiArrayValue![0].intValue
            if token == Self.blank {
                (frame, symbols) = (frame + max(duration, 1), 0)
                continue
            }
            result.append(token)
            prediction = try advance(token)
            symbols = duration == 0 ? symbols + 1 : 0
            frame += duration
            if symbols >= 10 { (frame, symbols) = (frame + 1, 0) }
        }
        return result
    }
}

func array(_ values: [Int]) throws -> MLMultiArray {
    let result = try MLMultiArray(shape: [NSNumber(value: values.count)], dataType: .int32)
    for (index, value) in values.enumerated() { result[index] = NSNumber(value: value) }
    return result
}
