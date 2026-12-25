import Foundation

public struct VideoSize: Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var shortSide: Int { min(width, height) }
    public var longSide: Int { max(width, height) }
}

/// Strength of «Улучшение», strongest first.
public enum EnhancementTier: Int, CaseIterable, Sendable {
    case medium, small, lite

    public var next: EnhancementTier? {
        EnhancementTier(rawValue: rawValue + 1)
    }
}

/// What the GPU has to do with every frame. Chains and sizes follow the presets of the original app,
/// plus a final sharpening at the output size: on a phone screen the original chain is barely visible.
public struct EnhancementPlan: Equatable, Sendable {
    public struct Texture: Equatable, Sendable {
        public let size: VideoSize
        public let components: Int
    }

    /// Texture `0` is the source frame, the rest are `textures[index - 1]`.
    public struct Pass: Equatable, Sendable {
        public let function: String
        public let inputs: [Int]
        public let output: Int
    }

    public let outputSize: VideoSize
    public let textures: [Texture]
    public let passes: [Pass]
    /// Texture with the finished picture.
    public let result: Int

    /// Sharper sources gain nothing and are too heavy to process.
    public static let maximumSourceHeight = 1080
    private static let minimumUpscale = 1.2
    private static let restoreThreshold = 600

    public static func supports(_ source: VideoSize) -> Bool {
        // Encoders pad the frame, 1080p may come as 1088 lines.
        source.shortSide > 0 && source.shortSide <= maximumSourceHeight + 8
    }

    /// - Parameter display: screen size in pixels, in any orientation.
    public init?(tier: EnhancementTier, source: VideoSize, display: VideoSize) {
        guard Self.supports(source), display.shortSide > 0 else { return nil }
        let output = Self.outputSize(source: source, display: display)
        let isUpscaled = output != source

        var stages: [Anime4KFile.Stage]
        if tier == .lite {
            stages = isUpscaled ? [Self.resampleStage] : []
        } else {
            let restore: Anime4KFile = tier == .medium ? .restoreM : .restoreS
            let upscale: Anime4KFile = tier == .medium ? .upscaleM : .upscaleS
            let denoise: Anime4KFile = tier == .medium ? .upscaleDenoiseM : .upscaleDenoiseS
            stages = Anime4KFile.clampStatistics.stages
            if !isUpscaled {
                stages += restore.stages
            } else if source.shortSide >= Self.restoreThreshold {
                stages += restore.stages + upscale.stages
            } else {
                stages += denoise.stages
            }
            if isUpscaled, output != VideoSize(width: source.width * 2, height: source.height * 2) {
                stages.append(Self.resampleStage)
            }
            stages += Anime4KFile.clampApply.stages
        }
        stages += Anime4KFile.deblur.stages

        var allocator = TextureAllocator(source: source, output: output)
        allocator.run(stages)
        outputSize = output
        textures = allocator.textures
        passes = allocator.passes
        result = allocator.result
    }

    static let resampleStage = Anime4KFile.Stage(
        "anime4k_downscale", inputs: ["MAIN"], output: "MAIN", sizedAs: "OUTPUT"
    )

    /// Doubles the picture at most, never beyond what fits the screen in its best orientation.
    static func outputSize(source: VideoSize, display: VideoSize) -> VideoSize {
        let width = Double(source.width), height = Double(source.height)
        let long = Double(display.longSide), short = Double(display.shortSide)
        let scale = min(2, max(min(long / width, short / height), min(short / width, long / height)))
        if scale >= 2 {
            return VideoSize(width: source.width * 2, height: source.height * 2)
        }
        let scaled = VideoSize(width: Int((width * scale).rounded()), height: Int((height * scale).rounded()))
        let isWorthIt = Double(scaled.width) / width > minimumUpscale && Double(scaled.height) / height > minimumUpscale
        return isWorthIt ? scaled : source
    }
}

/// Turns named shader outputs into numbered textures and reuses the ones that are no longer read.
private struct TextureAllocator {
    private(set) var textures: [EnhancementPlan.Texture] = []
    private(set) var passes: [EnhancementPlan.Pass] = []
    private(set) var result = 0

    private var sizes: [String: VideoSize]
    private var bindings: [String: Int] = ["MAIN": 0]
    private var free: [Int] = []

    init(source: VideoSize, output: VideoSize) {
        sizes = ["MAIN": source, "OUTPUT": output]
    }

    mutating func run(_ stages: [Anime4KFile.Stage]) {
        for (index, stage) in stages.enumerated() {
            let base = sizes[stage.sizedAs] ?? sizes["MAIN"]!
            let size = VideoSize(width: base.width * stage.scale, height: base.height * stage.scale)
            let output = allocate(EnhancementPlan.Texture(size: size, components: stage.components))
            passes.append(EnhancementPlan.Pass(
                function: stage.function,
                inputs: stage.inputs.map { bindings[$0]! },
                output: output
            ))
            if let replaced = bindings.updateValue(output, forKey: stage.output) {
                release(replaced)
            }
            sizes[stage.output] = size

            let remaining = stages[(index + 1)...]
            for (name, texture) in bindings where name != "MAIN" && !Self.isRead(name, by: remaining) {
                bindings[name] = nil
                release(texture)
            }
        }
        result = bindings["MAIN"]!
    }

    private static func isRead(_ name: String, by stages: ArraySlice<Anime4KFile.Stage>) -> Bool {
        for stage in stages {
            if stage.inputs.contains(name) { return true }
            if stage.output == name { return false }
        }
        return false
    }

    private mutating func allocate(_ texture: EnhancementPlan.Texture) -> Int {
        if let position = free.firstIndex(where: { textures[$0 - 1] == texture }) {
            return free.remove(at: position)
        }
        textures.append(texture)
        return textures.count
    }

    private mutating func release(_ texture: Int) {
        if texture != 0 { free.append(texture) }
    }
}
