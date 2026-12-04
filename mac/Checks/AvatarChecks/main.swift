import CoreGraphics
import Foundation
import ImageIO
import StandAvatar

/// Deterministic maintained checks, deliberately without XCTest or an Xcode dependency.
/// They use no employee home, audio hardware, model, network or window server.
private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(message) }
}

private func expectThrows(_ message: String, _ body: () throws -> Void) throws {
    do { try body() }
    catch { return }
    throw CheckFailure("Expected refusal: " + message)
}

private func pcm(_ sample: Int16, seconds: Double) -> Data {
    let values = [Int16](repeating: sample.littleEndian, count: Int(24_000 * seconds))
    return values.withUnsafeBytes { Data($0) }
}

private func renderImage(_ state: AvatarState, time: Double = 1, width: Int = 640, height: Int = 360) throws -> CGImage {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CheckFailure("Could not create the headless frame context")
    }
    AvatarRenderer.draw(state: state, in: context, size: CGSize(width: width, height: height), time: time)
    guard let image = context.makeImage() else { throw CheckFailure("Could not finish the headless frame") }
    return image
}

private func renderBytes(_ state: AvatarState, time: Double = 1) throws -> Data {
    let image = try renderImage(state, time: time)
    guard let bytes = image.dataProvider?.data else { throw CheckFailure("The frame has no pixels") }
    return bytes as Data
}

private func publicIdentity() throws {
    let state = try AvatarState(name: "Vesper", role: "Synthetics engineer",
                                appearance: AvatarAppearance(accent: "#3b82f6"), activity: .listening)
    let bytes = try state.encoded()
    try check(try AvatarState.decode(bytes) == state, "Public state must round-trip")
    guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
        throw CheckFailure("Public state must be a JSON object")
    }
    try check(Set(object.keys) == ["v", "name", "role", "appearance", "activity", "mouth"],
              "Only the public camera schema may be encoded")
    try check(state.appearance.accent == "#3B82F6", "Colors must have one canonical representation")
}

private func appearanceValidation() throws {
    try check(try AvatarAppearance.decode(Data(##"{"v":1,"style":"robot","accent":"#8B5CF6"}"##.utf8)) == .robot,
              "A versioned configuration must decode")
    for json in [##"{}"##, ##"{"v":2,"style":"robot","accent":"#8B5CF6"}"##,
                 ##"{"v":true,"style":"robot","accent":"#8B5CF6"}"##,
                 ##"{"v":1,"style":"human","accent":"#8B5CF6"}"##,
                 ##"{"v":1,"style":"robot","accent":"red"}"##,
                 ##"{"v":1,"style":"robot","accent":"#GGGGGG"}"##, ##"{"file":"/private/face.png"}"##] {
        try expectThrows(json) { _ = try AvatarAppearance.decode(Data(json.utf8)) }
    }
}

private func publicDataValidation() throws {
    let baseline = #"{"v":1,"name":"Aster","activity":"idle"}"#
    try check(try AvatarState.decode(Data(baseline.utf8)).name == "Aster", "A minimal public state must decode")
    for json in [
        #"{"v":2,"name":"Aster","activity":"idle"}"#,
        #"{"v":1,"name":"","activity":"idle"}"#,
        #"{"v":1,"name":"Aster\nsecret","activity":"idle"}"#,
        #"{"v":1,"name":"Aster","activity":"busy"}"#,
        #"{"v":1,"name":"Aster","activity":"speaking","mouth":1.01}"#,
        #"{"v":1,"name":"Aster","activity":"speaking","mouth":-0.1}"#,
        #"{"v":1,"name":"Aster","activity":"idle","private_view":"do not send"}"#
    ] { try expectThrows(json) { _ = try AvatarState.decode(Data(json.utf8)) } }
    try expectThrows("UTF-8 name limit") { _ = try AvatarState(name: String(repeating: "é", count: 61)) }
    try expectThrows("role limit") { _ = try AvatarState(name: "Aster", role: String(repeating: "x", count: 301)) }
    try expectThrows("non-finite mouth") { _ = try AvatarState(name: "Aster", mouth: .nan) }
    try expectThrows("state size") { _ = try AvatarState.decode(Data(repeating: 32, count: 4097)) }
    try expectThrows("appearance size") { _ = try AvatarAppearance.decode(Data(repeating: 32, count: 4097)) }
}

private func queuedSpeech() throws {
    let timeline = AvatarAudioTimeline()
    timeline.enqueue(pcm(0, seconds: 0.5), at: 100)
    // Both chunks arrive together; the second cannot be audible until the first runs out.
    timeline.enqueue(pcm(12_000, seconds: 0.5), at: 100)
    try check(timeline.mouthLevel(at: 99.9) == 0, "No mouth movement before playback")
    try check(timeline.mouthLevel(at: 100.2) == 0, "Generated-ahead speech must wait in the queue")
    try check(timeline.mouthLevel(at: 100.6) > 0.5, "The queued second chunk must animate when heard")
    try check(timeline.mouthLevel(at: 101.01) == 0, "The mouth must close when playback finishes")
}

private func quietSpeechGaps() throws {
    let timeline = AvatarAudioTimeline()
    timeline.enqueue(pcm(Int16.min, seconds: 0.1) + pcm(0, seconds: 0.1) + pcm(1_000, seconds: 0.1), at: 10)
    try check(timeline.mouthLevel(at: 10.04) == 1, "Full negative-scale PCM must be handled safely")
    try check(timeline.mouthLevel(at: 10.14) == 0, "Quiet gaps must close the mouth")
    try check(timeline.mouthLevel(at: 10.24) > 0, "Quiet speech must remain visible")
    try check(timeline.mouthLevel(at: 10.25) < 1, "Quiet speech must not look like full amplitude")
}

private func interruptionFlush() throws {
    let timeline = AvatarAudioTimeline()
    timeline.enqueue(pcm(12_000, seconds: 2), at: 50)
    try check(timeline.mouthLevel(at: 50.1) > 0, "Speech must start")
    timeline.flush()
    try check(timeline.mouthLevel(at: 50.2) == 0, "Interruption must close the mouth immediately")
    timeline.enqueue(pcm(6_000, seconds: 0.1), at: 50.3)
    try check(timeline.mouthLevel(at: 50.31) > 0, "New speech must not wait behind discarded speech")
    try check(timeline.mouthLevel(at: 50.41) == 0, "New speech must finish on its own timeline")
}

private func malformedAudio() throws {
    let timeline = AvatarAudioTimeline()
    timeline.enqueue(Data(), at: 0)
    timeline.enqueue(Data([0xff]), at: 0)
    timeline.enqueue(pcm(1_000, seconds: 0.1), at: .nan)
    timeline.enqueue(pcm(1_000, seconds: 0.1), at: .infinity)
    try check(timeline.mouthLevel(at: 0) == 0, "Invalid callbacks may not queue speech")
    try check(timeline.mouthLevel(at: .nan) == 0, "An invalid clock query is closed")
    timeline.enqueue(pcm(1_000, seconds: 0.1) + Data([0xff]), at: 1)
    try check(timeline.mouthLevel(at: 1.01) > 0, "Complete samples before a trailing byte must play")
    try check(timeline.mouthLevel(at: 1.11) == 0, "An incomplete trailing byte must not extend playback")
}

private func concurrentCallbacks() throws {
    let timeline = AvatarAudioTimeline()
    let sample = pcm(12_000, seconds: 0.25)
    // A stress smoke check for concurrent access, not a proof of one particular race
    // interleaving. The implementation serializes envelope calculation and flush under
    // the same lock; this final assertion checks the resulting quiescent state.
    DispatchQueue.concurrentPerform(iterations: 80) { index in
        if index.isMultiple(of: 3) { timeline.flush() }
        else { timeline.enqueue(sample, at: Double(index) / 100) }
        _ = timeline.mouthLevel(at: Double(index) / 100)
    }
    timeline.flush()
    try check(timeline.mouthLevel(at: 0.81) == 0, "A final flush must leave no callback's speech queued")
    try check(timeline.mouthLevel(at: 100) == 0, "No stale future mouth movement after final flush")
}

private func visiblePublicStates() throws {
    let listening = try AvatarState(name: "Aster", role: "Engineer", activity: .listening)
    let bytes = try renderBytes(listening)
    try check(bytes.count == 640 * 360 * 4, "The renderer must fill a complete frame")
    try check(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 }, "Camera frames must be opaque")
    try check(try bytes != renderBytes(listening.updating(activity: .offline)), "Offline must be visibly explicit")
    try check(try bytes != renderBytes(listening.updating(activity: .thinking)), "Thinking must be visible")
    try check(try bytes != renderBytes(AvatarState(name: "Vesper", role: "Engineer", activity: .listening)),
              "The frame must display the actual employee name")
}

private func mouthAndBlink() throws {
    let speaking = try AvatarState(name: "Aster", appearance: .robot, activity: .speaking, mouth: 0)
    let closed = try renderBytes(speaking)
    let opened = try renderBytes(speaking.updating(mouth: 0.9))
    try check(closed != opened, "The mouth must reflect the playback envelope")
    // Count eye-colored pixels in two generous eye strips, excluding the mouth and text.
    // The strips include the small bob/pupil motion at either time. Their pixel count
    // should collapse when the eyes close; motion alone cannot make this check pass.
    func eyePixels(_ bytes: Data) -> Int {
        var count = 0
        for y in 90..<280 {
            for x in Array(275..<302) + Array(338..<365) {
                let offset = (y * 640 + x) * 4
                let red = bytes[offset], green = bytes[offset + 1], blue = bytes[offset + 2]
                if (190...220).contains(red), green >= 230, blue >= 245 { count += 1 }
            }
        }
        return count
    }
    let openEyes = eyePixels(try renderBytes(speaking, time: 5.3))
    let blinkingEyes = eyePixels(try renderBytes(speaking, time: 5.55))
    try check(openEyes > 150, "The eye-region check must find both open eyes")
    try check(blinkingEyes < openEyes / 3, "Blinking must close the eyes, independently of bob or pupil motion")
    let offline = try speaking.updating(activity: .offline)
    try check(try renderBytes(offline, time: 1) == renderBytes(offline, time: 5.55), "Offline must not appear to be listening or speaking")
}

private func renderFixtures(at path: String) throws {
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for activity in [AvatarActivity.idle, .speaking, .thinking, .offline] {
        let state = try AvatarState(name: "Vesper", role: "Synthetics engineer", activity: activity,
                                    mouth: activity == .speaking ? 0.75 : 0)
        let image = try renderImage(state, width: 1280, height: 720)
        let file = directory.appendingPathComponent(activity.rawValue + ".png")
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else {
            throw CheckFailure("Could not create PNG fixture: " + file.path)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CheckFailure("Could not save fixture: " + file.path) }
        print("Rendered " + file.path)
    }
}

private func cameraGate() throws {
    let ordinary = CameraGate(info: ["StandCameraIncluded": false, "StandCameraActivationReady": false])
    let inspection = CameraGate(info: ["StandCameraIncluded": true, "StandCameraActivationReady": false])
    let signed = CameraGate(info: ["StandCameraIncluded": true, "StandCameraActivationReady": true])
    for gate in [CameraGate(info: nil), CameraGate(info: [:]), ordinary,
                 CameraGate(info: ["StandCameraIncluded": "true", "StandCameraActivationReady": "true"])] {
        try check(!gate.showsCameraControls, "A build without the camera must not show the Camera menu")
        try check(!gate.mayUseCamera, "A build without the camera must never look for it")
    }
    try check(inspection.showsCameraControls, "A build that includes the camera shows its menu")
    try check(!inspection.mayUseCamera, "An unsigned inspection camera is never searched for")
    try check(signed.showsCameraControls && signed.mayUseCamera, "A signed camera build may use the camera")
    // Ready without included cannot be produced by camera-bundle.sh; it must still not search.
    try check(!CameraGate(info: ["StandCameraIncluded": false, "StandCameraActivationReady": true]).mayUseCamera,
              "Ready alone must not search for a camera that is not in the app")

    for base in [ordinary, inspection, signed] {
        var gate = base
        try check(!gate.faceClockRuns && !gate.publishes, "Nothing redraws with no preview and no camera use")
        gate.previewOpen = true
        try check(gate.faceClockRuns, "The open preview runs the face clock")
        try check(!gate.publishes, "The preview alone sends nothing to the camera")
        gate.previewOpen = false
        gate.cameraInUse = true
        try check(gate.publishes == base.mayUseCamera, "Only a usable camera in use receives states")
        try check(gate.faceClockRuns == base.mayUseCamera, "Camera use runs the clock only where the camera may be used")
    }
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.isEmpty || (arguments.count == 2 && arguments[0] == "--render-dir") else {
        throw CheckFailure("Usage: AvatarChecks [--render-dir PATH]")
    }
    let scenarios: [(String, () throws -> Void)] = [
        ("public identity round-trip", publicIdentity),
        ("appearance configuration validation", appearanceValidation),
        ("public schema and size bounds", publicDataValidation),
        ("generated-ahead audio follows playback", queuedSpeech),
        ("speech amplitude and quiet gaps", quietSpeechGaps),
        ("interruption flush and resume", interruptionFlush),
        ("malformed audio and clock", malformedAudio),
        ("concurrent callbacks and flush", concurrentCallbacks),
        ("headless public-state frames", visiblePublicStates),
        ("mouth and blink frames", mouthAndBlink),
        ("camera gating", cameraGate),
        ("human appearance schema and legacy records", humanAppearanceChecks),
        ("human portrait animation and presets", humanRenderingChecks),
        ("running camera capabilities and legacy downgrade", cameraCapabilityChecks)
    ]
    for (name, scenario) in scenarios {
        try scenario()
        print("PASS " + name)
    }
    if arguments.count == 2 {
        try renderFixtures(at: arguments[1])
        try renderHumanFixtures(at: arguments[1])
    }
    print("PASS all \(scenarios.count) avatar checks")
} catch {
    fputs("AvatarChecks failed: \(error)\n", stderr)
    exit(1)
}
