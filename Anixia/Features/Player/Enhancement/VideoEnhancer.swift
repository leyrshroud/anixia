import AVFoundation
import CoreVideo
import Metal
import QuartzCore
import UIKit
import AnixCore

/// Transparent view above the `AVPlayerLayer` that shows processed frames.
final class EnhancedVideoView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    var metalLayer: CAMetalLayer {
        // swiftlint:disable:next force_cast
        layer as! CAMetalLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        clipsToBounds = true
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.itur_709)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var videoGravity: AVLayerVideoGravity = .resizeAspect {
        didSet {
            switch videoGravity {
            case .resizeAspectFill: metalLayer.contentsGravity = .resizeAspectFill
            case .resize: metalLayer.contentsGravity = .resize
            default: metalLayer.contentsGravity = .resizeAspect
            }
        }
    }
}

/// «Улучшение»: takes decoded frames from the player, runs them through Anime4K on the GPU and
/// shows the result above the regular video. The regular layer keeps playing underneath, so
/// Picture in Picture and AirPlay work as usual, and any failure just reveals the original picture.
@MainActor
final class VideoEnhancer {
    enum Failure {
        case tooSlow
        case renderingError
        case noFrames
    }

    /// What is on the screen right now; `nil` while the original picture is shown.
    struct Activity: Equatable {
        let tier: EnhancementTier
        let source: VideoSize
        let output: VideoSize
    }

    static let isSupported: Bool = {
        guard let device = MTLCreateSystemDefaultDevice() else { return false }
        return device.supportsFamily(.apple4)
    }()

    var onFailure: ((Failure) -> Void)?
    var onActivityChange: ((Activity?) -> Void)?

    private var activity: Activity? {
        didSet { if activity != oldValue { onActivityChange?(activity) } }
    }

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            governor = nil
            consecutiveErrors = 0
            silentRestarts = 0
            updateActivity()
        }
    }

    var isPiPActive = false {
        didSet { if isPiPActive != oldValue { updateActivity() } }
    }

    private let player: AVPlayer
    private let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let library: MTLLibrary?
    private var textureCache: CVMetalTextureCache?

    private weak var view: EnhancedVideoView?
    private var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?
    private var displayLink: CADisplayLink?

    private var program: EnhancementProgram?
    private var requestedKey: EnhancementProgram.Key?
    private var pipelines: [String: MTLComputePipelineState] = [:]
    private var screenPipeline: MTLRenderPipelineState?

    private var governor: EnhancementGovernor?
    private var governedSource: VideoSize?
    private var lastCost: TimeInterval = 0
    private var isRendering = false
    private var consecutiveErrors = 0

    /// Shortest distance between two frames, that is, the frame rate of the video.
    private var frameDuration: TimeInterval = VideoEnhancer.defaultFrameDuration
    private var lastItemTime: TimeInterval?
    private var lastFrameArrival: CFTimeInterval?
    private var silentRestarts = 0
    private static let defaultFrameDuration: TimeInterval = 1.0 / 24
    private static let silenceLimit: CFTimeInterval = 2
    /// Changes on every start and stop so that late GPU callbacks can be told apart.
    private var session = 0

    private var isInForeground = true
    private var externalPlaybackObserver: NSKeyValueObservation?
    private var itemStatusObserver: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []

    init(player: AVPlayer) {
        self.player = player
        device = Self.isSupported ? MTLCreateSystemDefaultDevice() : nil
        queue = device?.makeCommandQueue()
        library = device?.makeDefaultLibrary()
        if let device {
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
        }
        observeEnvironment()
    }

    deinit {
        externalPlaybackObserver?.invalidate()
        itemStatusObserver?.invalidate()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func attach(view: EnhancedVideoView) {
        view.metalLayer.device = device
        self.view = view
        updateActivity()
    }

    func detachView() {
        stop()
        view = nil
    }

    func attach(item: AVPlayerItem?) {
        guard item !== self.item else { return }
        stop()
        self.item = item
        silentRestarts = 0
        frameDuration = Self.defaultFrameDuration
        itemStatusObserver?.invalidate()
        itemStatusObserver = item?.observe(\.status, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateActivity() }
        }
        updateActivity()
    }

    // MARK: - Lifecycle

    private func observeEnvironment() {
        externalPlaybackObserver = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateActivity() }
        }
        observe(UIApplication.didEnterBackgroundNotification) { enhancer in
            enhancer.isInForeground = false
            enhancer.updateActivity()
        }
        observe(UIApplication.willEnterForegroundNotification) { enhancer in
            enhancer.isInForeground = true
            enhancer.updateActivity()
        }
        observe(ProcessInfo.thermalStateDidChangeNotification) { enhancer in
            if ProcessInfo.processInfo.thermalState == .serious {
                enhancer.governor?.coolDown()
            }
            enhancer.updateActivity()
        }
    }

    private func observe(_ name: Notification.Name, handler: @escaping @MainActor (VideoEnhancer) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                if let self { handler(self) }
            }
        }
        notificationTokens.append(token)
    }

    private func updateActivity() {
        // An output added to an HLS stream before it is ready may never deliver a single frame.
        let shouldRun = isEnabled && item?.status == .readyToPlay && view != nil && queue != nil && library != nil
            && isInForeground && !isPiPActive && !player.isExternalPlaybackActive
            && ProcessInfo.processInfo.thermalState != .critical
        if shouldRun, displayLink == nil {
            start()
        } else if !shouldRun, displayLink != nil {
            stop()
        }
    }

    private func start() {
        guard let item else { return }
        session += 1
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        item.add(output)
        self.output = output

        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stop() {
        session += 1
        displayLink?.invalidate()
        displayLink = nil
        if let output { item?.remove(output) }
        output = nil
        view?.isHidden = true
        activity = nil
        program = nil
        requestedKey = nil
        isRendering = false
        lastItemTime = nil
        lastFrameArrival = nil
        if let textureCache { CVMetalTextureCacheFlush(textureCache, 0) }
    }

    private func fail(_ failure: Failure) {
        isEnabled = false
        onFailure?(failure)
    }

    // MARK: - Frames

    fileprivate func tick(_ link: CADisplayLink) {
        guard !isRendering, let output else { return }
        guard !isSilent(at: link.timestamp) else {
            restartAfterSilence()
            return
        }
        // The picture reaches the screen only after the GPU is done with it, hence the head start.
        let time = output.itemTime(forHostTime: link.targetTimestamp + min(lastCost, 0.03))
        var displayTime = CMTime.invalid
        guard output.hasNewPixelBuffer(forItemTime: time),
              let frame = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: &displayTime) else { return }
        lastFrameArrival = link.timestamp
        measureFrameDuration(displayTime)

        let source = VideoSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        prepareProgram(for: source)
        guard let program, program.key.source == source else {
            view?.isHidden = true
            activity = nil
            return
        }
        render(frame, with: program)
    }

    /// The video is playing, but the output has not given a frame for a while.
    private func isSilent(at now: CFTimeInterval) -> Bool {
        guard player.timeControlStatus == .playing, let last = lastFrameArrival else {
            lastFrameArrival = now
            return false
        }
        return now - last > Self.silenceLimit
    }

    /// A fresh output usually brings the frames back.
    private func restartAfterSilence() {
        silentRestarts += 1
        if silentRestarts > 3 {
            fail(.noFrames)
        } else {
            stop()
            updateActivity()
        }
    }

    private func measureFrameDuration(_ time: CMTime) {
        guard time.isNumeric else { return }
        let seconds = time.seconds
        if let lastItemTime {
            let distance = seconds - lastItemTime
            if distance > 0.008, distance < 0.1 { frameDuration = min(frameDuration, distance) }
        }
        lastItemTime = seconds
    }

    /// Builds the chain for the current tier in the background; the previous one keeps working meanwhile.
    private func prepareProgram(for source: VideoSize) {
        guard let device, let library, let screen = view?.window?.screen else { return }
        if governor == nil || governedSource != source {
            let isHot = ProcessInfo.processInfo.thermalState == .serious
            governor = EnhancementGovernor(startingAt: isHot ? .small : .medium)
            governedSource = source
        }
        guard let tier = governor?.tier else { return }
        let bounds = screen.nativeBounds.size
        let key = EnhancementProgram.Key(
            tier: tier,
            source: source,
            display: VideoSize(width: Int(bounds.width), height: Int(bounds.height))
        )
        guard key != requestedKey else { return }
        requestedKey = key
        guard let plan = EnhancementPlan(tier: key.tier, source: key.source, display: key.display) else {
            program = nil
            return
        }

        let session = session
        let cached = pipelines
        Task.detached(priority: .userInitiated) { [weak self] in
            let built = Result {
                try EnhancementProgram(key: key, plan: plan, device: device, library: library, cached: cached)
            }
            await self?.finishPreparing(built, key: key, session: session)
        }
    }

    private func finishPreparing(_ built: Result<EnhancementProgram, Error>, key: EnhancementProgram.Key, session: Int) {
        guard session == self.session, key == requestedKey else { return }
        switch built {
        case .success(let program):
            self.program = program
            pipelines.merge(program.pipelines) { current, _ in current }
        case .failure:
            fail(.renderingError)
        }
    }

    private func render(_ frame: CVPixelBuffer, with program: EnhancementProgram) {
        guard let view, let source = makeTexture(from: frame), let screenPipeline = makeScreenPipeline(),
              let commands = queue?.makeCommandBuffer() else {
            registerError()
            return
        }

        let layer = view.metalLayer
        let drawableSize = drawableSize(for: program.plan.outputSize)
        if layer.drawableSize != drawableSize { layer.drawableSize = drawableSize }

        guard program.encode(source: source.texture, into: commands) else {
            registerError()
            return
        }
        guard let drawable = layer.nextDrawable() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            registerError()
            return
        }
        encoder.setRenderPipelineState(screenPipeline)
        encoder.setFragmentTexture(program.result(source: source.texture), index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.present(drawable)

        isRendering = true
        let session = session
        let shown = Activity(tier: program.key.tier, source: program.key.source, output: program.plan.outputSize)
        commands.addCompletedHandler { [weak self] buffer in
            // The frame has to stay alive until the GPU is done reading it.
            withExtendedLifetime((frame, source)) {}
            let cost = buffer.status == .completed ? buffer.gpuEndTime - buffer.gpuStartTime : nil
            Task { @MainActor [weak self] in
                self?.finishFrame(cost: cost, shown: shown, session: session)
            }
        }
        commands.commit()
    }

    private func finishFrame(cost: TimeInterval?, shown: Activity, session: Int) {
        guard session == self.session else { return }
        isRendering = false
        guard let cost else {
            registerError()
            return
        }
        consecutiveErrors = 0
        silentRestarts = 0
        lastCost = cost
        view?.isHidden = false
        activity = shown
        // Frames of the previous chain may still arrive after a switch.
        guard shown.tier == governor?.tier else { return }
        governor?.record(
            cost,
            budget: EnhancementGovernor.budget(frameDuration: frameDuration, rate: Double(player.rate))
        )
        if governor?.tier == nil { fail(.tooSlow) }
    }

    private func registerError() {
        consecutiveErrors += 1
        if consecutiveErrors >= 3 { fail(.renderingError) }
    }

    /// Videos with non-square pixels are stretched to their real proportions here.
    private func drawableSize(for output: VideoSize) -> CGSize {
        var size = CGSize(width: output.width, height: output.height)
        if let presentation = item?.presentationSize, presentation.width > 0, presentation.height > 0 {
            size.width = (size.height * presentation.width / presentation.height).rounded()
        }
        return size
    }

    private func makeTexture(from frame: CVPixelBuffer) -> (texture: MTLTexture, owner: CVMetalTexture)? {
        guard let textureCache else { return nil }
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, frame, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(frame), CVPixelBufferGetHeight(frame), 0, &wrapped
        )
        guard let wrapped, let texture = CVMetalTextureGetTexture(wrapped) else { return nil }
        return (texture, wrapped)
    }

    private func makeScreenPipeline() -> MTLRenderPipelineState? {
        if let screenPipeline { return screenPipeline }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library?.makeFunction(name: "enhancedVideoVertex")
        descriptor.fragmentFunction = library?.makeFunction(name: "enhancedVideoFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        screenPipeline = try? device?.makeRenderPipelineState(descriptor: descriptor)
        return screenPipeline
    }
}

/// `CADisplayLink` retains its target, the proxy keeps it from retaining the enhancer.
@MainActor
private final class DisplayLinkProxy: NSObject {
    private weak var enhancer: VideoEnhancer?

    init(_ enhancer: VideoEnhancer) {
        self.enhancer = enhancer
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let enhancer else {
            link.invalidate()
            return
        }
        enhancer.tick(link)
    }
}
