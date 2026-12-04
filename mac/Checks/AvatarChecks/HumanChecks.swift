import CoreGraphics
import Foundation
import ImageIO
import StandAvatar

private struct HumanCheckFailure: Error, CustomStringConvertible {
    let description: String
}

private func humanCheck(_ value: @autoclosure () throws -> Bool, _ reason: String) throws {
    guard try value() else { throw HumanCheckFailure(description: reason) }
}

private func humanRefuses(_ data: String) throws {
    do { _ = try AvatarAppearance.decode(Data(data.utf8)) }
    catch { return }
    throw HumanCheckFailure(description: "Unsupported human appearance was accepted")
}

func humanAppearanceChecks() throws {
    let robot = try AvatarAppearance.decode(Data(##"{"v":1,"style":"robot","accent":"#8B5CF6"}"##.utf8))
    let encoded = try JSONEncoder().encode(robot)
    let oldKeys = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    try humanCheck(robot == .robot && robot.preset == nil, "Saved robot records remain v1")
    try humanCheck(Set(oldKeys.keys) == ["v", "style", "accent"], "Robot encoding stays compatible with old cameras")
    try humanCheck(AvatarAppearance.default.style == "human", "The new default is an illustrated person")
    for preset in AvatarAppearance.humanPresets {
        let appearance = try AvatarAppearance.human(preset: preset, accent: "#14b8a6")
        let data = try JSONEncoder().encode(appearance)
        try humanCheck(try AvatarAppearance.decode(data) == appearance, "Human preset must round-trip")
        try humanCheck(appearance.v == 2 && appearance.accent == "#14B8A6", "Human data is versioned and canonical")
    }
    for invalid in [
        ##"{"v":2,"style":"human","accent":"#8B5CF6"}"##,
        ##"{"v":2,"style":"human","preset":null,"accent":"#8B5CF6"}"##,
        ##"{"v":2,"style":"human","preset":"other","accent":"#8B5CF6"}"##,
        ##"{"v":1,"style":"robot","preset":null,"accent":"#8B5CF6"}"##,
        ##"{"v":2,"style":"robot","preset":"portrait-01","accent":"#8B5CF6"}"##,
        ##"{"v":2,"style":"human","preset":"portrait-01","accent":"#8B5CF6","file":"private.png"}"##,
        ##"{"v":true,"style":"human","preset":"portrait-01","accent":"#8B5CF6"}"##
    ] { try humanRefuses(invalid) }
    let legacy = try AvatarState.decode(Data(#"{"v":1,"name":"Aster","activity":"idle"}"#.utf8))
    try humanCheck(legacy.appearance == .robot, "Unspecified legacy wire appearance stays robot")
}

private func humanImage(_ state: AvatarState, time: Double, width: Int = 640, height: Int = 360) throws -> CGImage {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw HumanCheckFailure(description: "Could not create portrait context")
    }
    AvatarRenderer.draw(state: state, in: context, size: CGSize(width: width, height: height), time: time)
    guard let image = context.makeImage() else { throw HumanCheckFailure(description: "No portrait image") }
    return image
}

private func humanPixels(_ state: AvatarState, time: Double = 1) throws -> Data {
    guard let pixels = try humanImage(state, time: time).dataProvider?.data else {
        throw HumanCheckFailure(description: "No portrait pixels")
    }
    return pixels as Data
}

// The bitmap and video checks may expose either pixel-row convention. Both corresponding
// strips exclude mouth/text/clothing for an eye region and exclude eyes for a mouth region.
private func humanRegion(_ rect: CGRect, _ body: (Int) -> Void) {
    let minX = max(0, Int(rect.minX / 2)), maxX = min(640, Int(rect.maxX / 2))
    let minY = max(0, Int(rect.minY / 2)), maxY = min(360, Int(rect.maxY / 2))
    for y in minY..<maxY {
        for x in minX..<maxX {
            body((y * 640 + x) * 4)
            body(((359 - y) * 640 + x) * 4)
        }
    }
}

func humanRenderingChecks() throws {
    var portraits = [Data]()
    for preset in AvatarAppearance.humanPresets {
        let state = try AvatarState(name: "Aster", role: "Engineer", appearance: .human(preset: preset), activity: .speaking)
        let closed = try humanPixels(state)
        let opened = try humanPixels(state.updating(mouth: 0.9))
        var mouthChanges = 0
        humanRegion(CGRect(x: 590, y: 340, width: 110, height: 80)) { offset in
            if (0..<3).contains(where: { abs(Int(closed[offset + $0]) - Int(opened[offset + $0])) > 10 }) {
                mouthChanges += 1
            }
        }
        try humanCheck(mouthChanges > 20, "Speech must move this portrait's mouth")
        let listening = try state.updating(activity: .listening, mouth: 0)
        try humanCheck(try humanPixels(listening) == humanPixels(listening.updating(mouth: 1)),
                       "A mouth envelope must not animate someone who is listening")
        let offline = try state.updating(activity: .offline, mouth: 1)
        try humanCheck(try humanPixels(offline, time: 1) == humanPixels(offline, time: 5.55),
                       "An offline portrait must be static, even with a stale speech envelope")
        func whites(_ pixels: Data) -> Int {
            var count = 0
            humanRegion(CGRect(x: 550, y: 450, width: 180, height: 55)) { offset in
                if pixels[offset] > 235 && pixels[offset + 1] > 232 && pixels[offset + 2] > 225 { count += 1 }
            }
            return count
        }
        let openEyes = whites(try humanPixels(listening, time: 5.3))
        let blink = whites(try humanPixels(listening, time: 5.55))
        try humanCheck(openEyes > 30 && blink < openEyes / 3, "Blinking must close human eyes, independently of head motion")
        portraits.append(try humanPixels(listening))
    }
    try humanCheck(Set(portraits).count == AvatarAppearance.humanPresets.count, "Portrait choices must produce distinct faces")
}

func renderHumanFixtures(at path: String) throws {
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    for preset in AvatarAppearance.humanPresets {
        for speaking in [false, true] {
            let state = try AvatarState(name: "Aster", role: "Synthetics colleague", appearance: .human(preset: preset),
                                        activity: speaking ? .speaking : .listening, mouth: speaking ? 0.75 : 0)
            let file = directory.appendingPathComponent(preset + (speaking ? "-speaking" : "") + ".png")
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else {
                throw HumanCheckFailure(description: "Could not export portrait")
            }
            CGImageDestinationAddImage(destination, try humanImage(state, time: 1, width: 1280, height: 720), nil)
            guard CGImageDestinationFinalize(destination) else { throw HumanCheckFailure(description: "Could not save portrait") }
            print("Rendered " + file.path)
        }
    }
}
