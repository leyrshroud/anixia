import SwiftUI
import UIKit

// MARK: - Visibility of a root tab

private struct AnixTabActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// `false` inside a root tab that is kept alive but hidden: its animations should sleep.
    var anixTabIsActive: Bool {
        get { self[AnixTabActiveKey.self] }
        set { self[AnixTabActiveKey.self] = newValue }
    }
}

// MARK: - Snowfall (`utils/ui/snowfall/SnowfallView`)

/// Snowflakes drifting down behind the main header: 35 six-armed flakes that fade out towards
/// the bottom edge and start again above the top. Same numbers as Anixart's winter look.
struct SnowfallView: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.anixTabIsActive) private var tabIsActive

    @State private var simulation = SnowfallSimulation()
    @State private var isOnScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Weak devices in Anixart show the flakes standing still; here it is Low Power Mode or Reduce Motion.
    private var isStatic: Bool { reduceMotion || lowPower }
    private var isPaused: Bool { isStatic || !isOnScreen || !tabIsActive || scenePhase != .active }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: isPaused)) { timeline in
            Canvas(rendersAsynchronously: false) { context, size in
                simulation.draw(
                    in: &context,
                    size: size,
                    density: displayScale,
                    now: timeline.date,
                    animate: !isStatic
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

/// Flake state lives in a class: `Canvas` redraws every frame and mutates it in place.
final class SnowfallSimulation {
    // `SnowfallView` attributes in `include_main_header.xml`.
    static let flakeCount = 35
    static let alphaMin = 110
    static let alphaMax = 230
    static let angleMax = 1.0 // degrees
    static let sizeMinDp = 3
    static let sizeMaxDp = 6
    static let speedMinDp = 4.0 // dp per second
    static let speedMaxDp = 20.0
    static let alreadyFalling = true
    static let fading = true
    /// `color/snowfall_flake` (night): #B3FFFFFF.
    static let flakeOpacity = Double(0xB3) / 255

    private struct Flake {
        var size = 0 // radius, px
        var x = 0.0
        var y = 0.0
        var dx = 0.0
        var dy = 0.0
        var rotation = 0.0 // degrees
        var rotationSpeed = 0.0 // degrees per second
        var alpha = 255
        var paintAlpha = 255
        var path = Path()
        var lineWidth: CGFloat = 1
    }

    private var flakes: [Flake] = []
    private var width = 0.0
    private var height = 0.0
    private var density = 0.0
    private var lastTick: Date?
    private var randomizer = SnowRandomizer()

    func draw(in context: inout GraphicsContext, size: CGSize, density: CGFloat, now: Date, animate: Bool) {
        let w = Double(size.width * density)
        let h = Double(size.height * density)
        guard w > 0, h > 0 else { return }
        if flakes.isEmpty || w != width || h != height || Double(density) != self.density {
            width = w
            height = h
            self.density = Double(density)
            flakes = (0..<Self.flakeCount).map { _ in
                var flake = Flake()
                reset(&flake, startY: nil)
                return flake
            }
            lastTick = nil
        }

        if animate {
            let elapsed = lastTick.map { now.timeIntervalSince($0) } ?? 0
            let dt = min(max(elapsed, 0), 0.05)
            for index in flakes.indices {
                step(&flakes[index], dt: dt)
            }
        }
        lastTick = now

        context.scaleBy(x: 1 / density, y: 1 / density)
        for flake in flakes {
            var layer = context
            layer.translateBy(x: flake.x, y: flake.y)
            layer.rotate(by: .degrees(flake.rotation))
            layer.opacity = Self.flakeOpacity * Double(flake.paintAlpha) / 255
            layer.stroke(
                flake.path,
                with: .color(.white),
                style: StrokeStyle(lineWidth: flake.lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func step(_ flake: inout Flake, dt: Double) {
        flake.x += flake.dx * dt
        flake.y += flake.dy * dt
        flake.rotation = (flake.rotation + flake.rotationSpeed * dt).truncatingRemainder(dividingBy: 360)
        if flake.y > height {
            reset(&flake, startY: -Double(flake.size))
        }
        updateFade(&flake)
    }

    private func reset(_ flake: inout Flake, startY: Double?) {
        let sizeMin = Int((Double(Self.sizeMinDp) * density).rounded())
        let sizeMax = Int((Double(Self.sizeMaxDp) * density).rounded())
        let speedMin = Self.speedMinDp * density
        let speedMax = Self.speedMaxDp * density

        let size = randomizer.int(sizeMin, sizeMax, gaussian: true)
        flake.size = size
        flake.rotation = randomizer.next() * 360
        flake.rotationSpeed = randomizer.gaussian() * 72

        let t = sizeMax > sizeMin ? Double(size - sizeMin) / Double(sizeMax - sizeMin) : 0
        let speed = (speedMax - speedMin) * t + speedMin
        let sign: Double = randomizer.next() < 0.5 ? -1 : 1
        let angle = randomizer.next() * (Self.angleMax + 1) * sign * .pi / 180
        flake.dx = sin(angle) * speed
        flake.dy = cos(angle) * speed

        flake.alpha = randomizer.int(Self.alphaMin, Self.alphaMax, gaussian: false)
        flake.x = randomizer.next() * (width + 1)
        if let startY {
            flake.y = startY
        } else {
            flake.y = randomizer.next() * (height + 1)
            if !Self.alreadyFalling { flake.y -= height + Double(size) }
        }

        (flake.path, flake.lineWidth) = Self.sprite(size: Double(size), density: density)
        updateFade(&flake)
    }

    private func updateFade(_ flake: inout Flake) {
        guard Self.fading, height > 0 else {
            flake.paintAlpha = flake.alpha
            return
        }
        let faded = Double(flake.alpha) * (height - flake.y) / height
        flake.paintAlpha = Int(min(max(faded, 0), 255))
    }

    /// Six arms; flakes from 3.4 dp up also get a pair of side twigs on every arm. Centred at 0,0.
    static func sprite(size s: Double, density: Double) -> (Path, CGFloat) {
        let strokeWidth = max(1, 0.18 * s)
        let armLength = s - strokeWidth / 2
        let branched = s >= 3.4 * density
        var path = Path()
        for i in 0..<6 {
            let angle = Double(i) * 2 * .pi / 6 - .pi / 2
            let end = CGPoint(x: cos(angle) * armLength, y: sin(angle) * armLength)
            path.move(to: .zero)
            path.addLine(to: end)
            guard branched else { continue }
            let base = CGPoint(x: cos(angle) * armLength * 0.55, y: sin(angle) * armLength * 0.55)
            let twig = armLength * 0.32
            for side in [-1.0, 1.0] {
                let twigAngle = angle + side * .pi / 3
                path.move(to: base)
                path.addLine(to: CGPoint(x: base.x + cos(twigAngle) * twig, y: base.y + sin(twigAngle) * twig))
            }
        }
        return (path, CGFloat(strokeWidth))
    }
}

/// `snowfall/Randomizer`: uniform numbers and a narrow bell curve clipped to -1…1.
struct SnowRandomizer {
    private var generator = SystemRandomNumberGenerator()
    private var spareGaussian: Double?

    mutating func next() -> Double {
        Double.random(in: 0..<1, using: &generator)
    }

    /// `Random.nextGaussian()` (polar Box–Muller, like Java).
    private mutating func nextGaussian() -> Double {
        if let spare = spareGaussian {
            spareGaussian = nil
            return spare
        }
        while true {
            let v1 = 2 * next() - 1
            let v2 = 2 * next() - 1
            let s = v1 * v1 + v2 * v2
            if s < 1, s != 0 {
                let multiplier = (-2 * log(s) / s).squareRoot()
                spareGaussian = v2 * multiplier
                return v1 * multiplier
            }
        }
    }

    mutating func gaussian() -> Double {
        while true {
            let value = nextGaussian() / 3
            if (-1...1).contains(value) { return value }
        }
    }

    mutating func int(_ min: Int, _ max: Int, gaussian: Bool) -> Int {
        let range = max - min
        guard range > 0 else { return min }
        if gaussian {
            return Int(abs(self.gaussian()) * Double(range + 1)) + min
        }
        return Int.random(in: 0...range, using: &generator) + min
    }
}

// MARK: - Snowdrift (`utils/ui/snowfall/SnowdriftDrawable`)

/// A lumpy strip of snow lying on the top edge of a capsule (the header tabs bar).
struct SnowdriftOverlay: View {
    @Environment(\.displayScale) private var displayScale

    /// Night colours of the drift: white on top, cold blue-grey underneath.
    static let topColor = Color(.sRGB, red: 1, green: 1, blue: 1)
    static let bottomColor = Color(.sRGB, red: Double(0xC7) / 255, green: Double(0xD6) / 255, blue: Double(0xEE) / 255)

    var body: some View {
        GeometryReader { proxy in
            let path = Self.path(in: CGRect(origin: .zero, size: proxy.size), density: displayScale)
            let bounds = path.boundingRect
            if !bounds.isEmpty {
                path.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
                    .fill(LinearGradient(colors: [Self.topColor, Self.bottomColor], startPoint: .top, endPoint: .bottom))
                    .frame(width: bounds.width, height: bounds.height)
                    .position(x: bounds.midX, y: bounds.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The drift outline in points. Measurements follow the Android drawable, which works in dp.
    static func path(in rect: CGRect, density: CGFloat) -> Path {
        let d = Double(density)
        let w = Double(rect.width) * d
        let h = Double(rect.height) * d
        guard w > 0, h > 0 else { return Path() }
        let left = Double(rect.minX) * d
        let top = Double(rect.minY) * d
        let right = left + w

        let r = min(w, h) / 2
        let straight = w - 2 * r
        let arcLength = 0.733 * r
        let total = 2 * arcLength + straight
        let fadeLength = 6 * d + arcLength
        let count = max(2, Int((total / d).rounded(.up)))

        var path = Path()
        var inner: [CGPoint] = []
        for i in 0...count {
            let s = Double(i) * total / Double(count)
            let angle: Double
            let cx: Double
            if s < arcLength {
                angle = (s - arcLength) / r
                cx = left + r
            } else if s <= arcLength + straight {
                angle = 0
                cx = left + r + (s - arcLength)
            } else {
                angle = (s - arcLength - straight) / r
                cx = right - r
            }
            let sinA = sin(angle)
            let cosA = cos(angle)
            let px = r * sinA + cx
            let py = top + r - r * cosA

            let t = min(max(min(s, total - s) / fadeLength, 0), 1)
            let taper = t * t * (3 - 2 * t)

            let u = s / d
            let k = Int((u / 32).rounded(.down))
            var bump = 0.0
            for j in (k - 1)...(k + 1) {
                let center = (Double(j) + 0.25 + hash(j, 7) * 0.5) * 32
                let width = (hash(j, 8) * 0.55 + 0.65) * 32
                let distance = abs(u - center) / width
                if distance < 1 {
                    let c = cos(distance * .pi / 2)
                    bump = max(bump, (hash(j, 9) * 0.6 + 0.4) * c * c)
                }
            }
            bump *= 0.85

            let m = Int((u / 9).rounded(.down))
            let a = hash(m, 31)
            let b = hash(m + 1, 31) - a
            let f = min(max(u / 9 - Double(m), 0), 1)
            let noise = f * f * (3 - 2 * f) * b + a

            let height = ((noise * 0.15 + bump) * 3.5 + 1.25) * taper * d
            let under = taper * d

            let outer = CGPoint(x: (px + sinA * height) / d, y: (py - cosA * height) / d)
            if i == 0 { path.move(to: outer) } else { path.addLine(to: outer) }
            inner.append(CGPoint(x: (px - sinA * under) / d, y: (py + cosA * under) / d))
        }
        for point in inner.reversed() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }

    /// Integer hash → 0…1, the same bit mixing as the drawable (32-bit wrap-around).
    static func hash(_ a: Int, _ b: Int) -> Double {
        var v = Int32(truncatingIfNeeded: a) &* 374_761_393 &+ Int32(truncatingIfNeeded: b) &* 668_265_263
        v ^= Int32(bitPattern: UInt32(bitPattern: v) >> 13)
        v = v &* 1_274_126_177
        v ^= Int32(bitPattern: UInt32(bitPattern: v) >> 16)
        return Double(v & 0xFFFF) / 65535
    }
}
