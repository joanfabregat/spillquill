import Foundation

/// Another way of writing for Parakeet Ultra. It replaces the two small parts of the model that write the text, and is
/// downloaded on its own.
public struct WritingStyle: Equatable, Sendable {
    /// Also the name of its folder.
    public let name: String
    public let source: ModelSource

    init(name: String, source: ModelSource) { (self.name, self.source) = (name, source) }

    /// Writes a single short sentence without a final period. From Parakeet Quill, made with training/measure/convert.
    public static let casual = WritingStyle(name: "casual", source: ModelSource(
        folder: URL(string: "https://huggingface.co/joanfabregat/parakeet-quill/resolve/9806bd76bcf76a5bfa6642090b32ec928df1650d/coreml/casual")!, files: [
            .init(path: "Decoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "05e1f121fca3170c634e69f625616abc220d429f12b9c84ff0176051d8836357"),
            .init(path: "Decoder.mlmodelc/coremldata.bin", size: 566, sha256: "6aac20cdaa7a6401b6fb8f795e7313d2a1d32cbf3c27197739c1ca1b65edfb04"),
            .init(path: "Decoder.mlmodelc/metadata.json", size: 3430, sha256: "287d26faf4642ed5e9ea6b7e184483cfadd47c6cc42404992dd1ad3224a1a768"),
            .init(path: "Decoder.mlmodelc/model.mil", size: 13114, sha256: "b4059f9c1d4cdaf340db464c532a5ab32ad0e48b1ef4b83d4c1f79bcdbe6747b"),
            .init(path: "Decoder.mlmodelc/weights/weight.bin", size: 23_604_992, sha256: "04f224316a9b756fb19c61308b905caefe4b443739ff0cf2667b1e34379aed8f"),
            .init(path: "JointDecisionv3.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "16f3bd8b588545cb9520225eea30f802822a3565d62064cb4ba2cacec561ba51"),
            .init(path: "JointDecisionv3.mlmodelc/coremldata.bin", size: 598, sha256: "2ec20fd91ad70f4e48207a7e08669ca8da8f3f756a5e107a3aff3cbe69dab7d1"),
            .init(path: "JointDecisionv3.mlmodelc/metadata.json", size: 3574, sha256: "836a0b665aa1eb703cc14c55ad608553f47220b88ced5d86f62498dd23e9bf27"),
            .init(path: "JointDecisionv3.mlmodelc/model.mil", size: 11781, sha256: "118bce3a465acb9e8dea9bdf1eae164780ee5e53ee8af94502047498c4d7df76"),
            .init(path: "JointDecisionv3.mlmodelc/weights/weight.bin", size: 12_642_764, sha256: "295f41c69e341e2471e02cda00604e04da3cda87b1da3d900609d7ba72a54c38"),
        ]))

    /// Writes shortened words in full, such as "I am going to" for "I'm gonna". Made like the one above.
    public static let formal = WritingStyle(name: "formal", source: ModelSource(
        folder: URL(string: "https://huggingface.co/joanfabregat/parakeet-quill/resolve/9806bd76bcf76a5bfa6642090b32ec928df1650d/coreml/formal")!, files: [
            .init(path: "Decoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "05e1f121fca3170c634e69f625616abc220d429f12b9c84ff0176051d8836357"),
            .init(path: "Decoder.mlmodelc/coremldata.bin", size: 566, sha256: "4a12e5a6278c1bd23a9b9bdedda514569d672042223c5fcae5e87a44e7645cdf"),
            .init(path: "Decoder.mlmodelc/metadata.json", size: 3430, sha256: "287d26faf4642ed5e9ea6b7e184483cfadd47c6cc42404992dd1ad3224a1a768"),
            .init(path: "Decoder.mlmodelc/model.mil", size: 13114, sha256: "b4059f9c1d4cdaf340db464c532a5ab32ad0e48b1ef4b83d4c1f79bcdbe6747b"),
            .init(path: "Decoder.mlmodelc/weights/weight.bin", size: 23_604_992, sha256: "ca36ea2ebdb6bf86af58c58aca0f12f383f04308f53d966496268fdb4beb3187"),
            .init(path: "JointDecisionv3.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "16f3bd8b588545cb9520225eea30f802822a3565d62064cb4ba2cacec561ba51"),
            .init(path: "JointDecisionv3.mlmodelc/coremldata.bin", size: 598, sha256: "a39d08efa7dfa0220d2415df6f55de28cc5d3664dfcfe8798549afb63aaf3386"),
            .init(path: "JointDecisionv3.mlmodelc/metadata.json", size: 3574, sha256: "836a0b665aa1eb703cc14c55ad608553f47220b88ced5d86f62498dd23e9bf27"),
            .init(path: "JointDecisionv3.mlmodelc/model.mil", size: 11781, sha256: "118bce3a465acb9e8dea9bdf1eae164780ee5e53ee8af94502047498c4d7df76"),
            .init(path: "JointDecisionv3.mlmodelc/weights/weight.bin", size: 12_642_764, sha256: "7e614a7574e7b0ac78363285e33469593cccb46d6bb1328085cb59d62455acb3"),
        ]))
}
