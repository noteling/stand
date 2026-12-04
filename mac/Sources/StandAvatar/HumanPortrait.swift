import CoreGraphics
import Foundation

/// Three deliberately illustrated people, shared by the face preview and the native camera.
/// A preset is an explicit visual choice: names, voices and employee records never choose
/// a complexion, hairstyle or facial feature. The common renderer owns all labels and state.
enum HumanPortrait {
    private struct Palette {
        let skin: UInt32
        let light: UInt32
        let shade: UInt32
        let blush: UInt32
        let hair: UInt32
        let hairLight: UInt32
        let lip: UInt32
        let iris: UInt32
        let shape: Int

        static func preset(_ name: String?) -> Palette {
            switch name {
            case "portrait-02":
                return Palette(skin: 0xD6AC93, light: 0xEAC5AD, shade: 0xAD7A65, blush: 0xB8786B,
                               hair: 0x302B36, hairLight: 0x51424B, lip: 0xA66C69, iris: 0x56605C, shape: 2)
            case "portrait-03":
                return Palette(skin: 0x895B45, light: 0xAE7C5D, shade: 0x603C30, blush: 0x91513F,
                               hair: 0x22272D, hairLight: 0x41444A, lip: 0x7A4543, iris: 0x392E2A, shape: 3)
            default:
                return Palette(skin: 0xB9815E, light: 0xD7A17B, shade: 0x8A583F, blush: 0xAE6553,
                               hair: 0x2E2925, hairLight: 0x544337, lip: 0x8D5750, iris: 0x4A3D31, shape: 1)
            }
        }
    }

    static func draw(state: AvatarState, in context: CGContext, time: Double) {
        let palette = Palette.preset(state.appearance.preset)
        let accent = color(UInt32(state.appearance.accent.dropFirst(), radix: 16) ?? 0x8B5CF6)
        let offline = state.activity == .offline
        let time = offline || !time.isFinite ? 0 : time
        context.saveGState()
        defer { context.restoreGState() }

        backHair(context, palette)
        clothes(context, palette: palette, accent: accent, breathing: offline ? 0 : sin(time * 1.25) * 0.003)

        context.saveGState()
        // Motion stays small enough to feel attentive in a meeting, rather than performing
        // to the camera. Offline is deterministic and never appears to keep listening.
        context.translateBy(x: 640, y: 330 + (offline ? 0 : sin(time * 1.25) * 1.5))
        context.rotate(by: offline ? 0 : sin(time * 0.47) * 0.012)
        context.translateBy(x: -640, y: -330)

        neck(context, palette)
        ears(context, palette)
        face(context, palette)
        facialPlanes(context, palette)
        let blinkTime = time.truncatingRemainder(dividingBy: 5.7)
        let closed = offline || (blinkTime >= 5.48 && blinkTime < 5.63)
        let thinking = state.activity == .thinking
        let gazeX: CGFloat = offline ? 0 : thinking ? 3 : sin(time * 0.62) * 1.4
        let gazeY: CGFloat = thinking ? 2.2 : 0
        eyes(context, palette: palette, closed: closed, gazeX: gazeX, gazeY: gazeY)
        brows(context, palette: palette, thinking: thinking)
        nose(context, palette)
        let opening = state.activity == .speaking && state.mouth > 0.04 ? min(1, state.mouth) : 0
        mouth(context, palette: palette, opening: opening)
        frontHair(context, palette)
        context.restoreGState()
    }

    private static func clothes(_ context: CGContext, palette: Palette, accent: CGColor, breathing: Double) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 640, y: 150)
        context.scaleBy(x: 1 + breathing, y: 1 + breathing)
        context.translateBy(x: -640, y: -150)
        let coat = path {
            $0.move(to: CGPoint(x: 430, y: 150))
            $0.addLine(to: CGPoint(x: 442, y: 239))
            $0.addCurve(to: CGPoint(x: 551, y: 315), control1: CGPoint(x: 452, y: 287), control2: CGPoint(x: 505, y: 302))
            $0.addCurve(to: CGPoint(x: 601, y: 330), control1: CGPoint(x: 571, y: 319), control2: CGPoint(x: 589, y: 324))
            $0.addLine(to: CGPoint(x: 679, y: 330))
            $0.addCurve(to: CGPoint(x: 729, y: 315), control1: CGPoint(x: 692, y: 324), control2: CGPoint(x: 710, y: 319))
            $0.addCurve(to: CGPoint(x: 838, y: 239), control1: CGPoint(x: 776, y: 302), control2: CGPoint(x: 828, y: 287))
            $0.addLine(to: CGPoint(x: 850, y: 150))
            $0.closeSubpath()
        }
        let navy = mix(color(0x263347), accent, amount: 0.18)
        gradient(context, path: coat, colors: [mix(navy, color(0xFFFFFF), amount: 0.11), navy, color(0x1C2537)],
                 from: CGPoint(x: 474, y: 325), to: CGPoint(x: 802, y: 150))

        // A soft shirt front and shaped lapels, rather than an icon-like block of color.
        fill(context, path {
            $0.move(to: CGPoint(x: 592, y: 327)); $0.addLine(to: CGPoint(x: 640, y: 282))
            $0.addLine(to: CGPoint(x: 688, y: 327)); $0.addLine(to: CGPoint(x: 711, y: 150))
            $0.addLine(to: CGPoint(x: 569, y: 150)); $0.closeSubpath()
        }, color(0xDEDCD8))
        fill(context, path {
            $0.move(to: CGPoint(x: 561, y: 318)); $0.addLine(to: CGPoint(x: 602, y: 328))
            $0.addLine(to: CGPoint(x: 641, y: 282)); $0.addLine(to: CGPoint(x: 591, y: 190))
            $0.addLine(to: CGPoint(x: 597, y: 253)); $0.addLine(to: CGPoint(x: 534, y: 281)); $0.closeSubpath()
        }, mix(navy, color(0xFFFFFF), amount: 0.10))
        fill(context, path {
            $0.move(to: CGPoint(x: 719, y: 318)); $0.addLine(to: CGPoint(x: 678, y: 328))
            $0.addLine(to: CGPoint(x: 639, y: 282)); $0.addLine(to: CGPoint(x: 689, y: 190))
            $0.addLine(to: CGPoint(x: 683, y: 253)); $0.addLine(to: CGPoint(x: 746, y: 281)); $0.closeSubpath()
        }, mix(navy, color(0xFFFFFF), amount: 0.07))
        stroke(context, path {
            $0.move(to: CGPoint(x: 561, y: 317)); $0.addLine(to: CGPoint(x: 534, y: 281))
            $0.addLine(to: CGPoint(x: 597, y: 253)); $0.addLine(to: CGPoint(x: 591, y: 190))
        }, color(0xFFFFFF, alpha: 0.10), width: 1.2)
        stroke(context, path {
            $0.move(to: CGPoint(x: 719, y: 317)); $0.addLine(to: CGPoint(x: 746, y: 281))
            $0.addLine(to: CGPoint(x: 683, y: 253)); $0.addLine(to: CGPoint(x: 689, y: 190))
        }, color(0x0B1423, alpha: 0.4), width: 1.4)
        ellipse(context, CGRect(x: 530, y: 258, width: 9, height: 9), accent)
        stroke(context, path {
            $0.move(to: CGPoint(x: 482, y: 230)); $0.addCurve(to: CGPoint(x: 478, y: 157), control1: CGPoint(x: 483, y: 205), control2: CGPoint(x: 478, y: 178))
            $0.move(to: CGPoint(x: 796, y: 229)); $0.addCurve(to: CGPoint(x: 802, y: 157), control1: CGPoint(x: 797, y: 204), control2: CGPoint(x: 802, y: 177))
        }, color(0x111A29, alpha: 0.5), width: 2)
    }

    private static func neck(_ context: CGContext, _ palette: Palette) {
        let shape = path {
            $0.move(to: CGPoint(x: 600, y: 375)); $0.addLine(to: CGPoint(x: 680, y: 375))
            $0.addCurve(to: CGPoint(x: 686, y: 319), control1: CGPoint(x: 675, y: 352), control2: CGPoint(x: 677, y: 332))
            $0.addCurve(to: CGPoint(x: 640, y: 287), control1: CGPoint(x: 675, y: 301), control2: CGPoint(x: 656, y: 288))
            $0.addCurve(to: CGPoint(x: 594, y: 319), control1: CGPoint(x: 624, y: 288), control2: CGPoint(x: 605, y: 301))
            $0.addCurve(to: CGPoint(x: 600, y: 375), control1: CGPoint(x: 602, y: 332), control2: CGPoint(x: 605, y: 352))
            $0.closeSubpath()
        }
        gradient(context, path: shape, colors: [color(palette.shade), color(palette.skin), color(palette.light)],
                 from: CGPoint(x: 660, y: 371), to: CGPoint(x: 617, y: 292))
        fill(context, path {
            $0.move(to: CGPoint(x: 600, y: 375)); $0.addLine(to: CGPoint(x: 679, y: 375))
            $0.addLine(to: CGPoint(x: 678, y: 342)); $0.addCurve(to: CGPoint(x: 602, y: 338),
                control1: CGPoint(x: 654, y: 326), control2: CGPoint(x: 622, y: 325)); $0.closeSubpath()
        }, color(palette.shade, alpha: 0.45))
        // The open collar sits in front of the lower neck.
        fill(context, path {
            $0.move(to: CGPoint(x: 594, y: 322)); $0.addLine(to: CGPoint(x: 638, y: 286))
            $0.addLine(to: CGPoint(x: 609, y: 267)); $0.addLine(to: CGPoint(x: 579, y: 307)); $0.closeSubpath()
        }, color(0xF1EFEB))
        fill(context, path {
            $0.move(to: CGPoint(x: 686, y: 322)); $0.addLine(to: CGPoint(x: 642, y: 286))
            $0.addLine(to: CGPoint(x: 670, y: 267)); $0.addLine(to: CGPoint(x: 701, y: 307)); $0.closeSubpath()
        }, color(0xD1D0CF))
    }

    private static func ears(_ context: CGContext, _ palette: Palette) {
        for x in [CGFloat(515), CGFloat(735)] {
            let outer = CGPath(ellipseIn: CGRect(x: x, y: 414, width: 30, height: 70), transform: nil)
            gradient(context, path: outer, colors: [color(palette.skin), color(palette.shade)],
                     from: CGPoint(x: x, y: 472), to: CGPoint(x: x + 25, y: 420))
            stroke(context, path {
                $0.move(to: CGPoint(x: x + 13, y: 429))
                $0.addCurve(to: CGPoint(x: x + 13, y: 467), control1: CGPoint(x: x + 23, y: 443), control2: CGPoint(x: x + 23, y: 468))
                $0.addCurve(to: CGPoint(x: x + 8, y: 447), control1: CGPoint(x: x + 3, y: 468), control2: CGPoint(x: x + 4, y: 453))
            }, color(palette.shade, alpha: 0.7), width: 2)
        }
    }

    private static func face(_ context: CGContext, _ palette: Palette) {
        let narrow: CGFloat = palette.shape == 2 ? 7 : palette.shape == 3 ? -3 : 0
        let shape = path {
            $0.move(to: CGPoint(x: 640, y: 601))
            $0.addCurve(to: CGPoint(x: 532, y: 503), control1: CGPoint(x: 570, y: 611), control2: CGPoint(x: 526, y: 571))
            $0.addCurve(to: CGPoint(x: 554 + narrow, y: 377), control1: CGPoint(x: 527, y: 468), control2: CGPoint(x: 532, y: 415))
            $0.addCurve(to: CGPoint(x: 640, y: 327), control1: CGPoint(x: 574 + narrow, y: 345), control2: CGPoint(x: 608, y: 330))
            $0.addCurve(to: CGPoint(x: 726 - narrow, y: 377), control1: CGPoint(x: 673, y: 330), control2: CGPoint(x: 707 - narrow, y: 345))
            $0.addCurve(to: CGPoint(x: 748, y: 503), control1: CGPoint(x: 747, y: 414), control2: CGPoint(x: 753, y: 470))
            $0.addCurve(to: CGPoint(x: 640, y: 601), control1: CGPoint(x: 755, y: 571), control2: CGPoint(x: 711, y: 611))
            $0.closeSubpath()
        }
        gradient(context, path: shape, colors: [color(palette.light), color(palette.skin), color(palette.shade)],
                 from: CGPoint(x: 560, y: 547), to: CGPoint(x: 760, y: 351))
        context.saveGState()
        context.addPath(shape); context.clip()
        if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [color(0xFFF4DF, alpha: 0.15), color(0xFFF4DF, alpha: 0)] as CFArray,
                                 locations: [0, 1]) {
            context.drawRadialGradient(glow, startCenter: CGPoint(x: 588, y: 516), startRadius: 0,
                                       endCenter: CGPoint(x: 588, y: 516), endRadius: 120, options: [])
        }
        context.restoreGState()
    }

    private static func facialPlanes(_ context: CGContext, _ palette: Palette) {
        // Soft planes on the temple, cheek and chin give the face adult proportions.
        fill(context, path {
            $0.move(to: CGPoint(x: 738, y: 514)); $0.addCurve(to: CGPoint(x: 716, y: 379),
                control1: CGPoint(x: 750, y: 470), control2: CGPoint(x: 740, y: 414))
            $0.addCurve(to: CGPoint(x: 688, y: 357), control1: CGPoint(x: 706, y: 364), control2: CGPoint(x: 698, y: 358))
            $0.addCurve(to: CGPoint(x: 719, y: 447), control1: CGPoint(x: 706, y: 385), control2: CGPoint(x: 722, y: 421))
            $0.closeSubpath()
        }, color(palette.shade, alpha: 0.18))
        for x in [CGFloat(556), CGFloat(678)] {
            ellipse(context, CGRect(x: x, y: 420, width: 49, height: 24), color(palette.blush, alpha: 0.13))
        }
        stroke(context, path {
            $0.move(to: CGPoint(x: 616, y: 353)); $0.addCurve(to: CGPoint(x: 664, y: 353),
                control1: CGPoint(x: 630, y: 348), control2: CGPoint(x: 650, y: 348))
        }, color(palette.light, alpha: 0.35), width: 2.6)
    }

    private static func eyes(_ context: CGContext, palette: Palette, closed: Bool, gazeX: CGFloat, gazeY: CGFloat) {
        for center in [CGFloat(590), CGFloat(690)] {
            let upper = path {
                $0.move(to: CGPoint(x: center - 25, y: 475))
                $0.addCurve(to: CGPoint(x: center + 25, y: 475), control1: CGPoint(x: center - 11, y: 488), control2: CGPoint(x: center + 11, y: 488))
            }
            // A separate upper-lid crease avoids the wide-eyed look of an emoji.
            stroke(context, path {
                $0.move(to: CGPoint(x: center - 23, y: 486))
                $0.addCurve(to: CGPoint(x: center + 22, y: 487), control1: CGPoint(x: center - 9, y: 497), control2: CGPoint(x: center + 11, y: 495))
            }, color(palette.shade, alpha: 0.4), width: 1.2)
            if closed {
                stroke(context, path {
                    $0.move(to: CGPoint(x: center - 24, y: 476))
                    $0.addCurve(to: CGPoint(x: center + 24, y: 476), control1: CGPoint(x: center - 10, y: 467), control2: CGPoint(x: center + 10, y: 467))
                }, color(palette.hair, alpha: 0.85), width: 2.7)
                continue
            }
            let white = path {
                $0.move(to: CGPoint(x: center - 25, y: 475))
                $0.addCurve(to: CGPoint(x: center + 25, y: 475), control1: CGPoint(x: center - 11, y: 488), control2: CGPoint(x: center + 11, y: 488))
                $0.addCurve(to: CGPoint(x: center - 25, y: 475), control1: CGPoint(x: center + 10, y: 465), control2: CGPoint(x: center - 11, y: 465))
                $0.closeSubpath()
            }
            fill(context, white, color(0xF1EEE7))
            context.saveGState()
            context.addPath(white); context.clip()
            ellipse(context, CGRect(x: center + gazeX - 8.8, y: 466 + gazeY, width: 17.6, height: 19), color(palette.iris))
            ellipse(context, CGRect(x: center + gazeX - 4.1, y: 470 + gazeY, width: 8.2, height: 10), color(0x1C2024))
            ellipse(context, CGRect(x: center + gazeX + 1.2, y: 479 + gazeY, width: 3.1, height: 3.1), color(0xFFFFFF, alpha: 0.9))
            context.restoreGState()
            stroke(context, upper, color(palette.hair, alpha: 0.85), width: 2.3)
            stroke(context, path {
                $0.move(to: CGPoint(x: center - 21, y: 470))
                $0.addCurve(to: CGPoint(x: center + 21, y: 470), control1: CGPoint(x: center - 9, y: 462), control2: CGPoint(x: center + 9, y: 462))
            }, color(palette.shade, alpha: 0.34), width: 1.2)
        }
    }

    private static func brows(_ context: CGContext, palette: Palette, thinking: Bool) {
        for (index, center) in [CGFloat(590), CGFloat(690)].enumerated() {
            let lift: CGFloat = thinking && index == 0 ? 4 : 0
            let brow = path {
                $0.move(to: CGPoint(x: center - 27, y: 511 + lift))
                $0.addCurve(to: CGPoint(x: center + 26, y: 511), control1: CGPoint(x: center - 10, y: 520 + lift), control2: CGPoint(x: center + 10, y: 519))
                $0.addCurve(to: CGPoint(x: center - 26, y: 507 + lift), control1: CGPoint(x: center + 7, y: 514), control2: CGPoint(x: center - 10, y: 514 + lift))
                $0.closeSubpath()
            }
            fill(context, brow, color(palette.hair, alpha: 0.92))
        }
    }

    private static func nose(_ context: CGContext, _ palette: Palette) {
        fill(context, path {
            $0.move(to: CGPoint(x: 643, y: 478))
            $0.addCurve(to: CGPoint(x: 658, y: 426), control1: CGPoint(x: 644, y: 455), control2: CGPoint(x: 653, y: 439))
            $0.addCurve(to: CGPoint(x: 632, y: 421), control1: CGPoint(x: 652, y: 419), control2: CGPoint(x: 641, y: 417))
            $0.addCurve(to: CGPoint(x: 643, y: 478), control1: CGPoint(x: 642, y: 433), control2: CGPoint(x: 642, y: 456))
            $0.closeSubpath()
        }, color(palette.shade, alpha: 0.24))
        stroke(context, path {
            $0.move(to: CGPoint(x: 636, y: 462))
            $0.addCurve(to: CGPoint(x: 627, y: 433), control1: CGPoint(x: 635, y: 449), control2: CGPoint(x: 625, y: 439))
            $0.addCurve(to: CGPoint(x: 637, y: 427), control1: CGPoint(x: 624, y: 428), control2: CGPoint(x: 631, y: 426))
        }, color(palette.shade, alpha: 0.55), width: 1.8)
        stroke(context, path {
            $0.move(to: CGPoint(x: 648, y: 426))
            $0.addCurve(to: CGPoint(x: 658, y: 428), control1: CGPoint(x: 652, y: 424), control2: CGPoint(x: 655, y: 425))
        }, color(palette.shade, alpha: 0.7), width: 2.0)
        stroke(context, path {
            $0.move(to: CGPoint(x: 638, y: 438)); $0.addLine(to: CGPoint(x: 643, y: 434))
        }, color(palette.light, alpha: 0.65), width: 2.8)
    }

    private static func mouth(_ context: CGContext, palette: Palette, opening: Double) {
        let upperLip = path {
            $0.move(to: CGPoint(x: 607, y: 393))
            $0.addCurve(to: CGPoint(x: 640, y: 397), control1: CGPoint(x: 620, y: 398), control2: CGPoint(x: 630, y: 402))
            $0.addCurve(to: CGPoint(x: 673, y: 393), control1: CGPoint(x: 650, y: 402), control2: CGPoint(x: 661, y: 397))
            $0.addCurve(to: CGPoint(x: 640, y: 389), control1: CGPoint(x: 661, y: 389), control2: CGPoint(x: 650, y: 390))
            $0.addCurve(to: CGPoint(x: 607, y: 393), control1: CGPoint(x: 628, y: 388), control2: CGPoint(x: 619, y: 389))
            $0.closeSubpath()
        }
        fill(context, upperLip, color(palette.lip))
        if opening > 0 {
            let height: CGFloat = 5 + opening * 32
            let width: CGFloat = 58 + opening * 11
            let left: CGFloat = 640 - width / 2
            let right: CGFloat = 640 + width / 2
            let cavity = path {
                $0.move(to: CGPoint(x: left, y: 392))
                $0.addCurve(to: CGPoint(x: right, y: 392), control1: CGPoint(x: 625, y: 397), control2: CGPoint(x: 655, y: 397))
                $0.addCurve(to: CGPoint(x: 640, y: 388 - height), control1: CGPoint(x: right - 3, y: 390 - height), control2: CGPoint(x: 655, y: 384 - height))
                $0.addCurve(to: CGPoint(x: left, y: 392), control1: CGPoint(x: 625, y: 384 - height), control2: CGPoint(x: left + 3, y: 390 - height))
                $0.closeSubpath()
            }
            fill(context, cavity, color(0x492C2D))
            context.saveGState()
            context.addPath(cavity); context.clip()
            fill(context, path {
                $0.move(to: CGPoint(x: 615, y: 395)); $0.addLine(to: CGPoint(x: 665, y: 395))
                $0.addLine(to: CGPoint(x: 663, y: 383)); $0.addCurve(to: CGPoint(x: 617, y: 383),
                    control1: CGPoint(x: 649, y: 380), control2: CGPoint(x: 631, y: 380)); $0.closeSubpath()
            }, color(0xF0E8DF))
            ellipse(context, CGRect(x: 619, y: 382 - height, width: 42, height: 12), mix(color(palette.lip), color(0xB77276), amount: 0.4))
            context.restoreGState()
            stroke(context, path {
                $0.move(to: CGPoint(x: left + 3, y: 388 - height))
                $0.addCurve(to: CGPoint(x: right - 3, y: 388 - height), control1: CGPoint(x: 625, y: 379 - height), control2: CGPoint(x: 655, y: 379 - height))
            }, mix(color(palette.lip), color(palette.light), amount: 0.16), width: 4)
        } else {
            fill(context, path {
                $0.move(to: CGPoint(x: 611, y: 390))
                $0.addCurve(to: CGPoint(x: 669, y: 390), control1: CGPoint(x: 628, y: 383), control2: CGPoint(x: 652, y: 383))
                $0.addCurve(to: CGPoint(x: 611, y: 390), control1: CGPoint(x: 654, y: 377), control2: CGPoint(x: 627, y: 377))
                $0.closeSubpath()
            }, mix(color(palette.lip), color(palette.light), amount: 0.22))
            stroke(context, path {
                $0.move(to: CGPoint(x: 609, y: 393))
                $0.addCurve(to: CGPoint(x: 671, y: 393), control1: CGPoint(x: 628, y: 387), control2: CGPoint(x: 653, y: 387))
            }, color(palette.shade, alpha: 0.85), width: 1.8)
        }
        stroke(context, path {
            $0.move(to: CGPoint(x: 632, y: 407)); $0.addLine(to: CGPoint(x: 634, y: 401))
            $0.move(to: CGPoint(x: 647, y: 407)); $0.addLine(to: CGPoint(x: 646, y: 401))
        }, color(palette.shade, alpha: 0.25), width: 1.1)
    }

    private static func backHair(_ context: CGContext, _ palette: Palette) {
        guard palette.shape == 2 else { return }
        let bob = path {
            $0.move(to: CGPoint(x: 500, y: 327))
            $0.addCurve(to: CGPoint(x: 526, y: 596), control1: CGPoint(x: 476, y: 403), control2: CGPoint(x: 496, y: 552))
            $0.addCurve(to: CGPoint(x: 682, y: 637), control1: CGPoint(x: 553, y: 639), control2: CGPoint(x: 625, y: 646))
            $0.addCurve(to: CGPoint(x: 779, y: 551), control1: CGPoint(x: 738, y: 638), control2: CGPoint(x: 769, y: 602))
            $0.addCurve(to: CGPoint(x: 780, y: 311), control1: CGPoint(x: 797, y: 470), control2: CGPoint(x: 783, y: 371))
            $0.addCurve(to: CGPoint(x: 704, y: 360), control1: CGPoint(x: 747, y: 298), control2: CGPoint(x: 721, y: 327))
            $0.addLine(to: CGPoint(x: 574, y: 360))
            $0.addCurve(to: CGPoint(x: 500, y: 327), control1: CGPoint(x: 556, y: 325), control2: CGPoint(x: 530, y: 309))
            $0.closeSubpath()
        }
        gradient(context, path: bob, colors: [color(palette.hairLight), color(palette.hair), color(0x24202D)],
                 from: CGPoint(x: 518, y: 596), to: CGPoint(x: 764, y: 330))
        for x in [CGFloat(514), CGFloat(528), CGFloat(752), CGFloat(767)] {
            stroke(context, path {
                $0.move(to: CGPoint(x: x, y: 493))
                $0.addCurve(to: CGPoint(x: x + (x < 640 ? -4 : 4), y: 344), control1: CGPoint(x: x - 5, y: 445), control2: CGPoint(x: x + 5, y: 383))
            }, color(palette.hairLight, alpha: 0.36), width: 2.2)
        }
    }

    private static func frontHair(_ context: CGContext, _ palette: Palette) {
        let shape: CGPath
        switch palette.shape {
        case 2:
            shape = path {
                $0.move(to: CGPoint(x: 517, y: 441))
                $0.addCurve(to: CGPoint(x: 544, y: 614), control1: CGPoint(x: 503, y: 507), control2: CGPoint(x: 509, y: 584))
                $0.addCurve(to: CGPoint(x: 670, y: 637), control1: CGPoint(x: 577, y: 644), control2: CGPoint(x: 628, y: 642))
                $0.addCurve(to: CGPoint(x: 758, y: 588), control1: CGPoint(x: 711, y: 640), control2: CGPoint(x: 746, y: 617))
                $0.addCurve(to: CGPoint(x: 766, y: 447), control1: CGPoint(x: 778, y: 550), control2: CGPoint(x: 771, y: 481))
                $0.addLine(to: CGPoint(x: 742, y: 467))
                $0.addCurve(to: CGPoint(x: 727, y: 576), control1: CGPoint(x: 748, y: 514), control2: CGPoint(x: 742, y: 555))
                $0.addCurve(to: CGPoint(x: 671, y: 566), control1: CGPoint(x: 705, y: 568), control2: CGPoint(x: 689, y: 565))
                $0.addCurve(to: CGPoint(x: 599, y: 572), control1: CGPoint(x: 646, y: 584), control2: CGPoint(x: 622, y: 583))
                $0.addCurve(to: CGPoint(x: 548, y: 502), control1: CGPoint(x: 570, y: 558), control2: CGPoint(x: 556, y: 535))
                $0.addLine(to: CGPoint(x: 540, y: 437)); $0.closeSubpath()
            }
        case 3:
            shape = path {
                $0.move(to: CGPoint(x: 530, y: 499))
                $0.addCurve(to: CGPoint(x: 559, y: 621), control1: CGPoint(x: 509, y: 542), control2: CGPoint(x: 526, y: 596))
                $0.addCurve(to: CGPoint(x: 688, y: 636), control1: CGPoint(x: 590, y: 648), control2: CGPoint(x: 637, y: 648))
                $0.addCurve(to: CGPoint(x: 752, y: 563), control1: CGPoint(x: 729, y: 630), control2: CGPoint(x: 752, y: 604))
                $0.addLine(to: CGPoint(x: 744, y: 495)); $0.addLine(to: CGPoint(x: 732, y: 493))
                $0.addLine(to: CGPoint(x: 729, y: 551))
                $0.addCurve(to: CGPoint(x: 686, y: 579), control1: CGPoint(x: 715, y: 565), control2: CGPoint(x: 705, y: 578))
                $0.addCurve(to: CGPoint(x: 583, y: 558), control1: CGPoint(x: 649, y: 558), control2: CGPoint(x: 617, y: 565))
                $0.addCurve(to: CGPoint(x: 540, y: 493), control1: CGPoint(x: 554, y: 552), control2: CGPoint(x: 544, y: 524))
                $0.closeSubpath()
            }
        default:
            shape = path {
                $0.move(to: CGPoint(x: 530, y: 506))
                $0.addCurve(to: CGPoint(x: 539, y: 590), control1: CGPoint(x: 520, y: 542), control2: CGPoint(x: 523, y: 576))
                $0.addCurve(to: CGPoint(x: 576, y: 622), control1: CGPoint(x: 533, y: 611), control2: CGPoint(x: 559, y: 619))
                $0.addCurve(to: CGPoint(x: 615, y: 626), control1: CGPoint(x: 590, y: 639), control2: CGPoint(x: 605, y: 624))
                $0.addCurve(to: CGPoint(x: 655, y: 630), control1: CGPoint(x: 626, y: 638), control2: CGPoint(x: 646, y: 637))
                $0.addCurve(to: CGPoint(x: 698, y: 622), control1: CGPoint(x: 672, y: 638), control2: CGPoint(x: 690, y: 626))
                $0.addCurve(to: CGPoint(x: 739, y: 601), control1: CGPoint(x: 717, y: 628), control2: CGPoint(x: 737, y: 619))
                $0.addCurve(to: CGPoint(x: 750, y: 551), control1: CGPoint(x: 760, y: 587), control2: CGPoint(x: 753, y: 566))
                $0.addLine(to: CGPoint(x: 743, y: 499)); $0.addLine(to: CGPoint(x: 732, y: 512))
                $0.addCurve(to: CGPoint(x: 712, y: 570), control1: CGPoint(x: 731, y: 535), control2: CGPoint(x: 724, y: 558))
                $0.addCurve(to: CGPoint(x: 648, y: 570), control1: CGPoint(x: 684, y: 562), control2: CGPoint(x: 667, y: 580))
                $0.addCurve(to: CGPoint(x: 589, y: 556), control1: CGPoint(x: 627, y: 559), control2: CGPoint(x: 606, y: 568))
                $0.addCurve(to: CGPoint(x: 543, y: 523), control1: CGPoint(x: 565, y: 567), control2: CGPoint(x: 549, y: 552))
                $0.addLine(to: CGPoint(x: 539, y: 493)); $0.closeSubpath()
            }
        }
        gradient(context, path: shape, colors: [color(palette.hairLight), color(palette.hair)],
                 from: CGPoint(x: 555, y: 632), to: CGPoint(x: 720, y: 501))
        context.saveGState()
        context.addPath(shape); context.clip()
        if palette.shape == 1 {
            for (x, y) in [(551, 591), (570, 604), (595, 602), (618, 614), (642, 606), (669, 612), (694, 599), (716, 595), (735, 579), (566, 579), (607, 582), (655, 587)] {
                stroke(context, path {
                    $0.move(to: CGPoint(x: x - 5, y: y - 4))
                    $0.addCurve(to: CGPoint(x: x + 7, y: y + 3), control1: CGPoint(x: x - 7, y: y + 5), control2: CGPoint(x: x + 4, y: y + 9))
                }, color(palette.hairLight, alpha: 0.66), width: 2)
            }
        } else {
            for offset in [CGFloat(0), CGFloat(13), CGFloat(26), CGFloat(39)] {
                stroke(context, path {
                    $0.move(to: CGPoint(x: 544 + offset * 0.3, y: 549 + offset))
                    $0.addCurve(to: CGPoint(x: 700 + offset * 0.6, y: 609 - offset * 0.15),
                                control1: CGPoint(x: 565, y: 606 + offset * 0.5), control2: CGPoint(x: 631, y: 638 - offset * 0.2))
                }, color(palette.hairLight, alpha: 0.44), width: 2)
            }
        }
        context.restoreGState()
    }

    private static func path(_ build: (CGMutablePath) -> Void) -> CGPath {
        let value = CGMutablePath(); build(value); return value
    }

    private static func fill(_ context: CGContext, _ shape: CGPath, _ color: CGColor) {
        context.addPath(shape); context.setFillColor(color); context.fillPath()
    }

    private static func ellipse(_ context: CGContext, _ rect: CGRect, _ color: CGColor) {
        context.setFillColor(color); context.fillEllipse(in: rect)
    }

    private static func stroke(_ context: CGContext, _ shape: CGPath, _ color: CGColor, width: CGFloat) {
        context.addPath(shape); context.setStrokeColor(color); context.setLineWidth(width)
        context.setLineCap(.round); context.setLineJoin(.round); context.strokePath()
    }

    private static func gradient(_ context: CGContext, path: CGPath, colors: [CGColor], from: CGPoint, to: CGPoint) {
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path); context.clip()
        guard let value = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil) else { return }
        context.drawLinearGradient(value, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func mix(_ first: CGColor, _ second: CGColor, amount: CGFloat) -> CGColor {
        let a = first.components ?? [0, 0, 0, 1], b = second.components ?? [0, 0, 0, 1]
        return CGColor(red: a[0] * (1 - amount) + b[0] * amount,
                       green: a[1] * (1 - amount) + b[1] * amount,
                       blue: a[2] * (1 - amount) + b[2] * amount, alpha: 1)
    }
}
