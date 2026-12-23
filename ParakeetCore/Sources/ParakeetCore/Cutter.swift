/// Splits a recording that is too long for the model.
enum Cutter {
    struct Piece: Equatable {
        /// What the model hears, in samples.
        var heard: Range<Int>
        /// Which part of it counts. Smaller than `heard` where two pieces overlap.
        var kept: Range<Int>
    }

    /// 240 ms, the shortest pause worth cutting at.
    private static let pause = 12
    /// Without a pause, both pieces hear one second more, so that the word at the cut is whole in at least one of them.
    private static let overlap = Audio.rate

    /// Cuts in the last third of each piece, or before that when little would be left for the next one: at the quietest moment, or where the speaker is least loud.
    static func pieces(of samples: [Float], limit: Int) -> [Piece] {
        var pieces: [Piece] = []
        var heardFrom = 0, keptFrom = 0
        while samples.count - heardFrom > limit {
            // Earlier near the end, so that the last piece is not a sentence on its own: the model would write it as a
            // short message, which in some styles has no final period.
            let end = samples.count / Audio.step * Audio.step
            let last = min(heardFrom + limit - overlap, end - limit / 3), first = last - (limit / 3 - overlap)
            let loudness = Audio.loudness(of: samples[first..<last])
            var sum = loudness[..<pause].reduce(0, +)
            var (best, lowest) = (0, sum)
            for index in 1...(loudness.count - pause) {
                sum += loudness[index + pause - 1] - loudness[index - 1]
                // The latest one, when several are equally quiet.
                if sum <= lowest { (best, lowest) = (index, sum) }
            }
            let cut = first + (best + pause / 2) * Audio.step
            let usual = Audio.loudness(of: samples[heardFrom..<last]).sorted()
            // Compared with the louder half, which is speech in all but the emptiest recordings.
            let isPause = lowest / Float(pause) <= 0.25 * usual[usual.count * 3 / 4]
            pieces.append(Piece(heard: heardFrom..<(isPause ? cut : cut + overlap), kept: keptFrom..<cut))
            keptFrom = cut
            heardFrom = isPause ? cut : cut - overlap
        }
        pieces.append(Piece(heard: heardFrom..<samples.count, kept: keptFrom..<samples.count))
        return pieces
    }
}
