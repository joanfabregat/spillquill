import AVFoundation

let sampleRate = 16_000

/// The recording as 16 kHz mono samples.
func samples(of url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let source = file.processingFormat
    guard file.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(file.length))
    else { return [] }
    try file.read(into: buffer)
    if source.sampleRate == Double(sampleRate), source.channelCount == 1 {
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
    let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!
    let converter = AVAudioConverter(from: source, to: target)!
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / source.sampleRate) + 1024
    let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity)!
    var given = false
    var failure: NSError?
    converter.convert(to: output, error: &failure) { _, status in
        status.pointee = given ? .endOfStream : .haveData
        defer { given = true }
        return given ? nil : buffer
    }
    if let failure { throw failure }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

/// Splits what is longer than `limit` samples at the quietest 240 ms in the last third of each piece.
func pieces(of audio: [Float], limit: Int) -> [ArraySlice<Float>] {
    var result: [ArraySlice<Float>] = []
    var start = 0
    let step = sampleRate / 50, width = 12
    while audio.count - start > limit {
        let energies = stride(from: start + limit * 2 / 3, to: start + limit - step, by: step).map { index in
            audio[index..<index + step].reduce(Float(0)) { $0 + $1 * $1 }
        }
        var best = 0, lowest = Float.infinity
        for index in 0...(energies.count - width) {
            let sum = energies[index..<index + width].reduce(0, +)
            // The latest one, when several are equally quiet.
            if sum <= lowest { (best, lowest) = (index, sum) }
        }
        let cut = start + limit * 2 / 3 + (best + width / 2) * step
        result.append(audio[start..<cut])
        start = cut
    }
    result.append(audio[start...])
    return result
}
