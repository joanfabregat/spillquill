import Foundation

extension ModelSource {
    /// Parakeet Ultra for pieces of 15 and 30 seconds, made with training/measure/convert.
    ///
    /// The address names one exact version, so that a later change to the page cannot change what the app downloads.
    public static let ultra = ModelSource(folder: URL(string: "https://huggingface.co/joanfabregat/parakeet-quill/resolve/9806bd76bcf76a5bfa6642090b32ec928df1650d/coreml")!, files: [
        File(path: "Decoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "8ae494580b64189c9330f2a18a6628b95f6b7fae2584fd341aa3df055feb8f34"),
        File(path: "Decoder.mlmodelc/coremldata.bin", size: 566, sha256: "bf807a0e7001196d8d87fe7d500f3793b5f6d964d2a1a4879733b42011555efd"),
        File(path: "Decoder.mlmodelc/metadata.json", size: 3430, sha256: "03e54b0ed252101f72d8a16e39a112db146e21d8e9651d35ee955c0d4ce22890"),
        File(path: "Decoder.mlmodelc/model.mil", size: 13114, sha256: "b4059f9c1d4cdaf340db464c532a5ab32ad0e48b1ef4b83d4c1f79bcdbe6747b"),
        File(path: "Decoder.mlmodelc/weights/weight.bin", size: 23_604_992, sha256: "02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4"),
        File(path: "Encoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "e4a556b5bb5322cf8b5e9b9ff867d0b4bd294ec3cc1b6c107dac2c04e7b0df00"),
        File(path: "Encoder.mlmodelc/coremldata.bin", size: 344, sha256: "c95e2daffa9c1cd5cff052b85cc31e1830d08650ad33828ebee1dade2dae990b"),
        File(path: "Encoder.mlmodelc/metadata.json", size: 7455, sha256: "96da8bbf8e5a9970111576c4cbb50da177a3e032d3717cac240b4a5658a36122"),
        File(path: "Encoder.mlmodelc/model.mil", size: 2_385_693, sha256: "6220134fa08faf940f499575bdf4a81e9995a0f8f843865a650d44d15c2a55a1"),
        File(path: "Encoder.mlmodelc/weights/weight.bin", size: 612_702_110, sha256: "16a1346250419d0c1f9fc06f26ed451d71e33a9603cb8f4dba4aeecad2340a8f"),
        File(path: "JointDecisionv3.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "03478daf19b06151375498caf6860efecae3a7ee5206b852aa63d9800517b7eb"),
        File(path: "JointDecisionv3.mlmodelc/coremldata.bin", size: 598, sha256: "103f4551bc9ed7c8e5e1f785c2093b322119dbc74029c1f0b3b68a393b500394"),
        File(path: "JointDecisionv3.mlmodelc/metadata.json", size: 3574, sha256: "cd5ac3d05288d5e808df08a388a4e6edd0998df267136391bbfa26ab760e47fd"),
        File(path: "JointDecisionv3.mlmodelc/model.mil", size: 11781, sha256: "118bce3a465acb9e8dea9bdf1eae164780ee5e53ee8af94502047498c4d7df76"),
        File(path: "JointDecisionv3.mlmodelc/weights/weight.bin", size: 12_642_764, sha256: "3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25"),
        File(path: "Preprocessor_15.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "b944688a1940fd9b26d1b9781a91622d7afd389098d2167e4e6f3f08e1281e24"),
        File(path: "Preprocessor_15.mlmodelc/coremldata.bin", size: 437, sha256: "028494225e75c70b555032dbe8bb743930b1cf12ce71aa444279b8ca6c7cbbc4"),
        File(path: "Preprocessor_15.mlmodelc/metadata.json", size: 2728, sha256: "757d9ef877b99d35872b8244524d8d9335dbbf2e8f4dfee91770459bb962a145"),
        File(path: "Preprocessor_15.mlmodelc/model.mil", size: 14809, sha256: "8ce11d3c6009f4faa43a1989999964b8ba43b9f83a3d5abd513c1988ca38b9ea"),
        File(path: "Preprocessor_15.mlmodelc/weights/weight.bin", size: 1_959_168, sha256: "e50ec10d5387fdcf4ef7905025c8df3a454d34a575300c8a852b734c08a82344"),
        File(path: "Preprocessor_30.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "b3415d465f0a28ee326928b7978cc006f139c793ef09b470d56fbc331514b63d"),
        File(path: "Preprocessor_30.mlmodelc/coremldata.bin", size: 437, sha256: "b1aa7bbd92e28b9c1dde6528873a83a780425509415f2698c9d0ab3f0f8a63dc"),
        File(path: "Preprocessor_30.mlmodelc/metadata.json", size: 2728, sha256: "6e510fdf5683333b8c69a7d94ef6cf4c3f7c12e9c8f0512ce226ac97cbccc73e"),
        File(path: "Preprocessor_30.mlmodelc/model.mil", size: 14809, sha256: "a20084e4272b7a9c12ef7048f3a973896d84073e3cb85294999def2343f0ae08"),
        File(path: "Preprocessor_30.mlmodelc/weights/weight.bin", size: 2_733_184, sha256: "09d159f1c7b32786eb00ca3b13b3a005112e80de689f95b4e0f4ff6160128756"),
        File(path: "parakeet_v3_vocab.json", size: 151_122, sha256: "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
    ])
}
