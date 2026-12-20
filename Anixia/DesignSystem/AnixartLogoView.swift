import SwiftUI

/// The official Anixart pink cat logo, drawn from the exact 512×512 vector paths of
/// `res/drawable/logo.xml` with the linear gradients from `$logo_new__0/1/2.xml`.
struct AnixartLogoView: View {
    var size: CGFloat = 32

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / AnixartLogoGeometry.viewport
            let transform = CGAffineTransform(scaleX: scale, y: scale)

            for layer in AnixartLogoGeometry.layers {
                let path = layer.path.applying(transform)
                context.fill(
                    path,
                    with: .linearGradient(
                        layer.gradient,
                        startPoint: layer.start.applying(transform),
                        endPoint: layer.end.applying(transform)
                    )
                )
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Anixart")
    }
}

/// Parsed, cached logo geometry (parsing happens once per launch).
private enum AnixartLogoGeometry {
    static let viewport: CGFloat = 512

    struct Layer {
        let path: Path
        let gradient: Gradient
        let start: CGPoint
        let end: CGPoint
    }

    static let layers: [Layer] = {
        let earGradient = Gradient(stops: [
            .init(color: Color(hex: "#646469"), location: 0),
            .init(color: Color(hex: "#26262B"), location: 1),
        ])
        return [
            // Face (`$logo__0`)
            Layer(
                path: SVGPathParser.parse(facePath),
                gradient: Gradient(stops: [
                    .init(color: Color(hex: "#FDAA77"), location: 0),
                    .init(color: Color(hex: "#FF5A67"), location: 0.5),
                    .init(color: Color(hex: "#FA2961"), location: 1),
                ]),
                start: CGPoint(x: 105.99, y: 69.7),
                end: CGPoint(x: 357.11, y: 504.65)
            ),
            // Left ear (`$logo__1`)
            Layer(
                path: SVGPathParser.parse(leftEarPath),
                gradient: earGradient,
                start: CGPoint(x: 40.85, y: 12.81),
                end: CGPoint(x: 95.78, y: 107.95)
            ),
            // Right ear (`$logo__2`)
            Layer(
                path: SVGPathParser.parse(rightEarPath),
                gradient: earGradient,
                start: CGPoint(x: 471.89, y: 12.81),
                end: CGPoint(x: 416.96, y: 107.95)
            ),
        ]
    }()

    static let facePath = "M457.65,186.82c-27.28,-48.22 -71.39,-85.67 -124.36,-104.36c-24.07,-8.49 -49.96,-13.11 -76.92,-13.11c-27.42,0 -53.72,4.78 -78.12,13.53c-52.43,18.84 -96.09,56.08 -123.15,103.93c-18.98,33.56 -29.82,72.33 -29.82,113.63c0,6.1 0.23,12.15 0.71,18.12c2.37,30.67 10.73,59.64 23.9,85.78c18.7,37.05 46.99,68.41 81.95,90.78c4.32,2.76 9.49,3.87 14.56,3.14c5.08,-0.74 9.71,-3.28 13.07,-7.15c3.35,-3.88 5.2,-8.84 5.2,-13.96v-17.69c0,-2.85 -0.08,-5.68 -0.25,-8.47c-0.51,-8.59 8.48,-14.42 16.05,-10.37c22.38,12.02 47.96,18.82 75.14,18.82c27.18,0 52.76,-6.8 75.14,-18.82c7.57,-4.05 16.56,1.78 16.05,10.37c-0.17,2.79 -0.25,5.62 -0.25,8.47v18.66c0,5.11 1.83,10.04 5.16,13.91c3.33,3.88 7.94,6.42 12.99,7.19c5.04,0.76 10.2,-0.31 14.52,-3.03c35.68,-22.38 64.55,-54.09 83.51,-91.7c13.28,-26.17 21.68,-55.21 24.04,-85.96c0.48,-5.96 0.71,-12 0.71,-18.09c-0.01,-41.29 -10.85,-80.06 -29.83,-113.62zM339.49,339.86c-14.82,31.42 -46.82,53.17 -83.89,53.17c-37.07,0 -69.07,-21.75 -83.89,-53.17c-5.69,-12.01 -8.86,-25.42 -8.86,-39.58c0,-5.15 0.42,-10.21 1.24,-15.15c5.38,-32.76 27.92,-59.72 58.08,-71.39c10.37,-4.02 21.64,-6.2 33.44,-6.2c11.8,0 23.06,2.2 33.44,6.2c30.36,11.74 52.99,38.98 58.18,72.01c0.74,4.73 1.13,9.57 1.13,14.53c-0.01,14.16 -3.18,27.57 -8.87,39.58z"

    static let leftEarPath = "M25.27,73.21c0,21.34 2.89,41.99 8.3,61.6c3.89,14.09 21.99,17.95 31.29,6.67c21.17,-25.61 47.36,-46.91 77.07,-62.42c11.74,-6.12 13.02,-22.41 2.43,-30.36c-22.58,-16.96 -48.88,-29.22 -77.47,-35.32c-21.58,-4.6 -36.64,6.56 -39.64,29.38c-1.31,9.96 -1.98,20.13 -1.98,30.45z"

    static let rightEarPath = "M487.47,73.21c0,21.34 -2.89,41.99 -8.3,61.6c-3.89,14.09 -21.99,17.95 -31.29,6.67c-21.17,-25.61 -47.36,-46.91 -77.07,-62.42c-11.74,-6.12 -13.02,-22.41 -2.43,-30.36c22.58,-16.96 48.88,-29.22 77.47,-35.32c21.58,-4.6 36.65,6.56 39.64,29.38c1.31,9.96 1.98,20.13 1.98,30.45z"
}

/// Minimal SVG/Android `pathData` parser: M/m, L/l, H/h, V/v, C/c, S/s, Q/q, Z/z.
enum SVGPathParser {
    static func parse(_ data: String) -> Path {
        var tokens = tokenize(data)[...]
        var path = Path()
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastControl: CGPoint?
        var command: Character = "M"

        func number() -> CGFloat? {
            guard case .number(let value)? = tokens.first else { return nil }
            tokens.removeFirst()
            return value
        }

        func point(relative: Bool) -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }

        while let token = tokens.first {
            if case .command(let c) = token {
                command = c
                tokens.removeFirst()
                if c == "Z" || c == "z" {
                    path.closeSubpath()
                    current = subpathStart
                    lastControl = nil
                    continue
                }
            }

            let relative = command.isLowercase
            switch command {
            case "M", "m":
                guard let p = point(relative: relative) else { tokens.removeFirst(); continue }
                path.move(to: p)
                current = p
                subpathStart = p
                lastControl = nil
                // Subsequent pairs after a moveto are implicit linetos.
                command = relative ? "l" : "L"
            case "L", "l":
                guard let p = point(relative: relative) else { tokens.removeFirst(); continue }
                path.addLine(to: p)
                current = p
                lastControl = nil
            case "H", "h":
                guard let x = number() else { tokens.removeFirst(); continue }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastControl = nil
            case "V", "v":
                guard let y = number() else { tokens.removeFirst(); continue }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastControl = nil
            case "C", "c":
                guard let c1 = point(relative: relative),
                      let c2 = point(relative: relative),
                      let end = point(relative: relative) else { tokens.removeFirst(); continue }
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case "S", "s":
                guard let c2 = point(relative: relative),
                      let end = point(relative: relative) else { tokens.removeFirst(); continue }
                let c1: CGPoint
                if let lastControl {
                    c1 = CGPoint(x: 2 * current.x - lastControl.x, y: 2 * current.y - lastControl.y)
                } else {
                    c1 = current
                }
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case "Q", "q":
                guard let c = point(relative: relative),
                      let end = point(relative: relative) else { tokens.removeFirst(); continue }
                path.addQuadCurve(to: end, control: c)
                current = end
                lastControl = nil
            default:
                tokens.removeFirst()
            }
        }
        return path
    }

    private enum Token {
        case command(Character)
        case number(CGFloat)
    }

    private static func tokenize(_ data: String) -> [Token] {
        var tokens: [Token] = []
        var buffer = ""

        func flush() {
            if !buffer.isEmpty, let value = Double(buffer) {
                tokens.append(.number(CGFloat(value)))
            }
            buffer = ""
        }

        for char in data {
            if char.isLetter && char != "e" && char != "E" {
                flush()
                tokens.append(.command(char))
            } else if char == "," || char == " " || char == "\n" || char == "\t" {
                flush()
            } else if char == "-" {
                // A minus starts a new number unless it follows an exponent marker.
                if let last = buffer.last, last == "e" || last == "E" {
                    buffer.append(char)
                } else {
                    flush()
                    buffer.append(char)
                }
            } else if char == "." && buffer.contains(".") {
                // `1.5.5` shorthand → `1.5`, `.5`
                flush()
                buffer.append(char)
            } else {
                buffer.append(char)
            }
        }
        flush()
        return tokens
    }
}
