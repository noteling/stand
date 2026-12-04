import CoreGraphics
import CoreText
import Foundation

/// One renderer for the preview, screen sharing and the camera extension. There is no AppKit,
/// window capture, network, file access or model invocation in this drawing path.
public enum AvatarRenderer {
    public static func draw(state: AvatarState, in context: CGContext, size: CGSize, time: Double) {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return }
        let time = time.isFinite ? time : 0
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(true)
        context.setFillColor(color(0x0C1020))
        context.fill(CGRect(origin: .zero, size: size))
        // Letterbox rather than stretching the face in a tall preview or a camera's crop.
        let scale = min(size.width / 1280, size.height / 720)
        context.translateBy(x: (size.width - 1280 * scale) / 2, y: (size.height - 720 * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        let stage = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let space = CGColorSpaceCreateDeviceRGB()
        if let gradient = CGGradient(colorsSpace: space, colors: [color(0x0C1020), color(0x1D2140)] as CFArray,
                                     locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 720), end: CGPoint(x: 1280, y: 0), options: [])
        }
        context.saveGState()
        context.clip(to: stage)
        let accent = accentColor(state.appearance.accent)
        let offline = state.activity == .offline
        let light = offline ? color(0x8792A8) : accent
        if let halo = CGGradient(colorsSpace: space, colors: [light.copy(alpha: 0.20)!, light.copy(alpha: 0)!] as CFArray,
                                 locations: [0, 1]) {
            context.drawRadialGradient(halo, startCenter: CGPoint(x: 640, y: 405), startRadius: 40,
                                       endCenter: CGPoint(x: 640, y: 405), endRadius: 340, options: [])
        }

        // A quiet stage, with a clear state label that remains legible in a small meeting tile.
        rounded(context, CGRect(x: 42, y: 642, width: 238, height: 40), radius: 20,
                fill: color(0xFFFFFF, alpha: 0.07))
        context.setFillColor(offline ? color(0x8792A8) : color(0x5EE1B3))
        context.fillEllipse(in: CGRect(x: 59, y: 657, width: 10, height: 10))
        text(status(state.activity), context, center: CGPoint(x: 170, y: 656), width: 185, size: 19,
             color: color(0xD6DDEF), weight: "Medium")

        context.saveGState()
        if state.appearance.style == "human" {
            HumanPortrait.draw(state: state, in: context, time: time)
        } else {
        let bob = offline ? 0 : sin(time * 1.5) * 3
        context.translateBy(x: 0, y: bob)
        // Shoulders and neck give the portrait a presence without pretending to be a person.
        rounded(context, CGRect(x: 459, y: 156, width: 362, height: 144), radius: 62,
                fill: offline ? color(0x3E485A) : shade(accent, factor: 0.62))
        rounded(context, CGRect(x: 548, y: 249, width: 184, height: 63), radius: 20, fill: color(0xB8C3DC))
        rounded(context, CGRect(x: 572, y: 246, width: 136, height: 65), radius: 14, fill: color(0x7C8CA9))
        rounded(context, CGRect(x: 584, y: 196, width: 112, height: 28), radius: 14,
                fill: color(0xFFFFFF, alpha: 0.12))
        for n in 0..<3 {
            context.setFillColor(color(0xFFFFFF, alpha: offline ? 0.18 : 0.6))
            context.fillEllipse(in: CGRect(x: 614 + n * 20, y: 206, width: 9, height: 9))
        }
        // Ears and antenna.
        rounded(context, CGRect(x: 425, y: 370, width: 47, height: 100), radius: 22, fill: light)
        rounded(context, CGRect(x: 808, y: 370, width: 47, height: 100), radius: 22, fill: light)
        rounded(context, CGRect(x: 634, y: 561, width: 12, height: 52), radius: 6, fill: color(0xB8C3DC))
        context.setFillColor(light)
        context.fillEllipse(in: CGRect(x: 622, y: 600, width: 36, height: 36))
        // The bright shell and inset face form a friendly robot, distinct from a human webcam.
        rounded(context, CGRect(x: 452, y: 285, width: 376, height: 288), radius: 64,
                fill: offline ? color(0xA4AEBF) : color(0xE7EDF8))
        rounded(context, CGRect(x: 470, y: 303, width: 340, height: 252), radius: 49,
                fill: offline ? color(0x838FA5) : color(0xFFFFFF))
        rounded(context, CGRect(x: 482, y: 323, width: 316, height: 210), radius: 40, fill: color(0x16233A))
        // A restrained screen reflection.
        rounded(context, CGRect(x: 500, y: 496, width: 100, height: 12), radius: 6, fill: color(0xFFFFFF, alpha: 0.05))

        let blinkTime = time.truncatingRemainder(dividingBy: 5.7)
        let blink = !offline && blinkTime >= 5.48 && blinkTime < 5.63
        let eyeHeight: CGFloat = offline || blink ? 7 : 44
        let eyeY: CGFloat = state.activity == .thinking ? 436 : 424
        let look = offline ? 0 : sin(time * 0.8) * 3
        let eyeColor = offline ? color(0x8792A8) : color(0xCBF4FF)
        rounded(context, CGRect(x: 561 + look, y: eyeY + (44 - eyeHeight) / 2, width: 29, height: eyeHeight),
                radius: eyeHeight / 2, fill: eyeColor)
        rounded(context, CGRect(x: 690 + look, y: eyeY + (44 - eyeHeight) / 2, width: 29, height: eyeHeight),
                radius: eyeHeight / 2, fill: eyeColor)
        // The mouth follows the actual queued audio envelope, including quiet speech gaps.
        let opening = state.activity == .speaking ? max(0, min(1, state.mouth)) : 0
        if opening > 0.025 {
            let height: CGFloat = 10 + opening * 44
            rounded(context, CGRect(x: 603, y: 369 - height / 2, width: 74, height: height),
                    radius: min(22, height / 2), fill: eyeColor)
            if opening > 0.4 {
                rounded(context, CGRect(x: 618, y: 369 - height / 2 + 4, width: 44, height: 8),
                        radius: 4, fill: light)
            }
        } else if offline {
            rounded(context, CGRect(x: 615, y: 368, width: 50, height: 6), radius: 3, fill: eyeColor)
        } else {
            context.setStrokeColor(eyeColor)
            context.setLineWidth(7)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 611, y: 381))
            context.addCurve(to: CGPoint(x: 669, y: 381), control1: CGPoint(x: 625, y: 365), control2: CGPoint(x: 655, y: 365))
            context.strokePath()
        }
        // Thinking is a visual state; it does not expose what the brain is thinking about.
        if state.activity == .thinking {
            for n in 0..<3 {
                let bright = (Int(time * 2) % 3 + 3) % 3 == n
                context.setFillColor(light.copy(alpha: bright ? 1 : 0.25)!)
                context.fillEllipse(in: CGRect(x: 878 + n * 23, y: 489, width: 12, height: 12))
            }
        }
        }
        context.restoreGState()

        text(state.name, context, center: CGPoint(x: 640, y: 98), width: 1050, size: 39,
             color: color(0xF2F5FF), weight: "Semibold")
        if !state.role.isEmpty {
            text(state.role, context, center: CGPoint(x: 640, y: 58), width: 1050, size: 22,
                 color: color(0xAAB7CF), weight: "Regular")
        }
        if offline {
            text("Camera connected · employee offline", context, center: CGPoint(x: 640, y: 20), width: 1050,
                 size: 15, color: color(0x8A97B0), weight: "Regular")
        }
        context.restoreGState()
    }

    private static func status(_ activity: AvatarActivity) -> String {
        switch activity {
        case .idle: return "READY"
        case .listening: return "LISTENING"
        case .speaking: return "SPEAKING"
        case .thinking: return "THINKING"
        case .offline: return "OFFLINE"
        }
    }

    private static func rounded(_ context: CGContext, _ rect: CGRect, radius: CGFloat, fill: CGColor) {
        context.setFillColor(fill)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func accentColor(_ hex: String) -> CGColor {
        color(UInt32(hex.dropFirst(), radix: 16) ?? 0x8B5CF6)
    }

    private static func shade(_ value: CGColor, factor: CGFloat) -> CGColor {
        let c = value.components ?? [0.54, 0.36, 0.96, 1]
        return CGColor(red: c[0] * factor, green: c[1] * factor, blue: c[2] * factor, alpha: 1)
    }

    /// CoreText draws plain text into a bounded line, using an ellipsis for long names or roles.
    private static func text(_ text: String, _ context: CGContext, center: CGPoint, width: CGFloat, size: CGFloat,
                             color: CGColor, weight: String) {
        let font = CTFontCreateWithName(("HelveticaNeue-" + weight) as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        let clipped = CTLineCreateTruncatedLine(line, Double(width), .end, token) ?? line
        let bounds = CTLineGetBoundsWithOptions(clipped, .useGlyphPathBounds)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: center.x - bounds.width / 2 - bounds.minX, y: center.y)
        CTLineDraw(clipped, context)
        context.restoreGState()
    }
}
