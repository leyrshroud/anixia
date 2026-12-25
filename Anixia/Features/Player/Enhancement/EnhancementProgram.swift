import Metal
import AnixCore

/// `EnhancementPlan` turned into compiled kernels and allocated textures.
struct EnhancementProgram {
    struct Key: Equatable, Sendable {
        let tier: EnhancementTier
        let source: VideoSize
        let display: VideoSize
    }

    enum BuildError: Error {
        case missingFunction(String)
        case outOfMemory
    }

    let key: Key
    let plan: EnhancementPlan
    let pipelines: [String: MTLComputePipelineState]
    private let textures: [MTLTexture]

    init(
        key: Key,
        plan: EnhancementPlan,
        device: MTLDevice,
        library: MTLLibrary,
        cached: [String: MTLComputePipelineState]
    ) throws {
        self.key = key
        self.plan = plan

        var pipelines = cached
        for pass in plan.passes where pipelines[pass.function] == nil {
            guard let function = library.makeFunction(name: pass.function) else {
                throw BuildError.missingFunction(pass.function)
            }
            pipelines[pass.function] = try device.makeComputePipelineState(function: function)
        }
        self.pipelines = pipelines

        textures = try plan.textures.map { texture in
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: texture.components == 1 ? .r16Float : .rgba16Float,
                width: texture.size.width,
                height: texture.size.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            guard let allocated = device.makeTexture(descriptor: descriptor) else { throw BuildError.outOfMemory }
            return allocated
        }
    }

    func result(source: MTLTexture) -> MTLTexture {
        texture(plan.result, source: source)
    }

    func encode(source: MTLTexture, into commands: MTLCommandBuffer) -> Bool {
        guard let encoder = commands.makeComputeCommandEncoder() else { return false }
        defer { encoder.endEncoding() }
        for pass in plan.passes {
            guard let pipeline = pipelines[pass.function] else { return false }
            encoder.setComputePipelineState(pipeline)
            for (index, input) in pass.inputs.enumerated() {
                encoder.setTexture(texture(input, source: source), index: index)
            }
            let output = texture(pass.output, source: source)
            encoder.setTexture(output, index: pass.inputs.count)

            let width = pipeline.threadExecutionWidth
            encoder.dispatchThreads(
                MTLSize(width: output.width, height: output.height, depth: 1),
                threadsPerThreadgroup: MTLSize(
                    width: width,
                    height: pipeline.maxTotalThreadsPerThreadgroup / width,
                    depth: 1
                )
            )
        }
        return true
    }

    private func texture(_ index: Int, source: MTLTexture) -> MTLTexture {
        index == 0 ? source : textures[index - 1]
    }
}
