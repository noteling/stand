import Foundation
import CoreMediaIO
import CoreMedia
import CoreVideo
import CoreGraphics
import CoreImage
import ImageIO
import StandAvatar

private let cameraID = UUID(uuidString: "56455350-4552-4653-5441-4E4443414D31")!
private let streamID = UUID(uuidString: "56455350-4552-4653-5441-4E4443414D32")!
// Custom CoreMediaIO property: selector 'stnd', global scope, main element.
private let avatarProperty = CMIOExtensionProperty(rawValue: "4cc_stnd_glob_0000")
private let capabilityProperty = CMIOExtensionProperty(rawValue: "4cc_stav_glob_0000")
private let frameDuration = CMTime(value: 1, timescale: 30)

private func failure(_ message: String) -> NSError {
    NSError(domain: "app.stand.camera", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

private func capabilityState() throws -> CMIOExtensionPropertyState<AnyObject> {
    let value = String(decoding: try AvatarCameraCapabilities.current.encoded(), as: UTF8.self) as NSString
    let attributes = CMIOExtensionPropertyAttributes<AnyObject>(minValue: nil, maxValue: nil,
                                                              validValues: nil, readOnly: true)
    return CMIOExtensionPropertyState<AnyObject>(value: value, attributes: attributes)
}

/// Receipt time, rather than caller-provided clocks, determines whether the producer is alive.
private final class AvatarFeed {
    private var state = try! AvatarState(name: "Stand", activity: .offline)
    private var received: UInt64 = 0
    private(set) var json = ""
    static let ttl: UInt64 = 3_000_000_000

    func receive(_ text: String, at now: UInt64 = DispatchTime.now().uptimeNanoseconds) throws {
        let data = Data(text.utf8)
        let replacement = try AvatarState.decode(data)
        state = replacement
        received = now
        json = text
    }

    func current(at now: UInt64 = DispatchTime.now().uptimeNanoseconds) -> AvatarState {
        guard received != 0, now >= received, now - received <= Self.ttl else {
            return try! AvatarState(name: state.name, role: state.role, appearance: state.appearance,
                                    activity: .offline, mouth: 0)
        }
        return state
    }
}

/// The same frame-production path is used by the stream and the non-installing `--check` command.
private final class CameraFrames {
    static let width = 1280
    static let height = 720
    let format: CMVideoFormatDescription
    private let pool: CVPixelBufferPool

    init() throws {
        var pool: CVPixelBufferPool?
        let attributes: [String: Any] = [
            kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
              let pool else { throw failure("Could not create camera frame pool") }
        self.pool = pool
        var description: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault,
                                             codecType: kCVPixelFormatType_32BGRA,
                                             width: Int32(Self.width), height: Int32(Self.height),
                                             extensions: nil, formatDescriptionOut: &description) == noErr,
              let description else { throw failure("Could not describe camera format") }
        format = description
    }

    func make(state: AvatarState, hostTime: CMTime) throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 6] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, pool, limits, &buffer) == kCVReturnSuccess,
              let buffer else { throw failure("Camera frame pool is busy") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let address = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(data: address, width: Self.width, height: Self.height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw failure("Could not draw camera frame") }
        AvatarRenderer.draw(state: state, in: context,
                            size: CGSize(width: Self.width, height: Self.height),
                            time: CMTimeGetSeconds(hostTime))
        var timing = CMSampleTimingInfo(duration: frameDuration, presentationTimeStamp: hostTime, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                      formatDescription: format, sampleTiming: &timing,
                                                      sampleBufferOut: &sample) == noErr,
              let sample else { throw failure("Could not create camera sample") }
        return sample
    }
}

private final class CameraStream: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    let formats: [CMIOExtensionStreamFormat]
    private let frames: CameraFrames
    private let feed: AvatarFeed
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    private var consumers = 0
    private var dropped = false

    init(feed: AvatarFeed, queue: DispatchQueue) throws {
        self.feed = feed
        self.queue = queue
        frames = try CameraFrames()
        formats = [CMIOExtensionStreamFormat(formatDescription: frames.format,
                                            maxFrameDuration: frameDuration, minFrameDuration: frameDuration,
                                            validFrameDurations: nil)]
        super.init()
        stream = CMIOExtensionStream(localizedName: "Stand Camera video", streamID: streamID,
                                     direction: .source, clockType: .hostTime, source: self)
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.streamActiveFormatIndex, .streamFrameDuration] }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let result = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { result.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { result.frameDuration = frameDuration }
        return result
    }

    func setStreamProperties(_ properties: CMIOExtensionStreamProperties) throws {
        if let index = properties.activeFormatIndex, index != 0 { throw failure("Stand Camera has one video format") }
        if let duration = properties.frameDuration, CMTimeCompare(duration, frameDuration) != 0 {
            throw failure("Stand Camera runs at 30 frames per second")
        }
    }

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool { true }

    func startStream() throws {
        consumers += 1
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(33_333_333), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.sendFrame() }
        self.timer = timer
        timer.resume()
    }

    func stopStream() throws {
        consumers = max(0, consumers - 1)
        guard consumers == 0 else { return }
        timer?.cancel()
        timer = nil
    }

    private func sendFrame() {
        autoreleasepool {
            let time = CMClockGetTime(CMClockGetHostTimeClock())
            do {
                let sample = try frames.make(state: feed.current(), hostTime: time)
                let nanoseconds = CMTimeConvertScale(time, timescale: 1_000_000_000, method: .default).value
                stream.send(sample, discontinuity: dropped ? .sampleDropped : [],
                            hostTimeInNanoseconds: UInt64(max(0, nanoseconds)))
                dropped = false
            } catch {
                // A bounded pool drops a frame rather than accumulating video latency or memory.
                dropped = true
            }
        }
    }
}

private final class CameraDevice: NSObject, CMIOExtensionDeviceSource {
    private(set) var device: CMIOExtensionDevice!
    private let feed = AvatarFeed()
    private var source: CameraStream!

    init(queue: DispatchQueue) throws {
        super.init()
        device = CMIOExtensionDevice(localizedName: "Stand Camera", deviceID: cameraID,
                                     legacyDeviceID: nil, source: self)
        source = try CameraStream(feed: feed, queue: queue)
        try device.addStream(source.stream)
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.deviceModel, .deviceTransportType, avatarProperty, capabilityProperty] }

    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let result = CMIOExtensionDeviceProperties(dictionary: [:])
        if properties.contains(.deviceModel) { result.model = "Stand animated employee" }
        if properties.contains(.deviceTransportType) { result.transportType = 0x7669_7274 } // 'virt'
        if properties.contains(avatarProperty) {
            result.setPropertyState(CMIOExtensionPropertyState(value: feed.json as NSString), forProperty: avatarProperty)
        }
        if properties.contains(capabilityProperty) { result.setPropertyState(try capabilityState(), forProperty: capabilityProperty) }
        return result
    }

    func setDeviceProperties(_ properties: CMIOExtensionDeviceProperties) throws {
        guard properties.propertiesDictionary[capabilityProperty] == nil else {
            throw failure("Camera capabilities are read-only")
        }
        guard let value = properties.propertiesDictionary[avatarProperty] else { return }
        guard let text = value.value as? String else { throw failure("Avatar state must be bounded JSON text") }
        try feed.receive(text)
    }
}

private final class CameraProvider: NSObject, CMIOExtensionProviderSource {
    private(set) var provider: CMIOExtensionProvider!
    private var camera: CameraDevice!
    private let queue = DispatchQueue(label: "app.stand.camera.frames", qos: .userInteractive)

    override init() {
        super.init()
        provider = CMIOExtensionProvider(source: self, clientQueue: queue)
        do {
            camera = try CameraDevice(queue: queue)
            try provider.addDevice(camera.device)
        } catch { fatalError("Stand Camera initialization failed: \(error.localizedDescription)") }
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.providerName, .providerManufacturer] }
    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {}

    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let result = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerName) { result.name = "Stand Camera" }
        if properties.contains(.providerManufacturer) { result.manufacturer = "Stand" }
        return result
    }
    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

private func checkCamera(snapshot: String? = nil) throws {
    let advertised = try capabilityState()
    guard advertised.attributes?.isReadOnly == true,
          let capabilityText = advertised.value as? String,
          try AvatarCameraCapabilities.decode(Data(capabilityText.utf8)) == .current
    else { throw failure("Camera capability advertisement is not read-only or is invalid") }
    let feed = AvatarFeed()
    let speaking = try AvatarState(name: "Aster", role: "Engineer", activity: .speaking, mouth: 0.8)
    let text = String(decoding: try speaking.encoded(), as: UTF8.self)
    try feed.receive(text, at: 1_000_000_000)
    guard feed.current(at: 2_000_000_000).activity == .speaking,
          feed.current(at: 4_000_000_001).activity == .offline,
          feed.current(at: 4_000_000_001).mouth == 0 else { throw failure("Camera heartbeat expiry failed") }
    var didReject = false
    do {
        try feed.receive(String(repeating: "x", count: 4097), at: 2_000_000_000)
    } catch { didReject = true }
    guard didReject, feed.current(at: 2_000_000_000) == speaking else {
        throw failure("Camera accepted an oversized state or changed the previous state after rejection")
    }
    let frames = try CameraFrames()
    let time = CMTime(value: 123, timescale: 30)
    let sample = try frames.make(state: speaking, hostTime: time)
    guard let buffer = CMSampleBufferGetImageBuffer(sample),
          CVPixelBufferGetWidth(buffer) == 1280, CVPixelBufferGetHeight(buffer) == 720,
          CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
          CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(sample), time) == 0,
          CMTimeCompare(CMSampleBufferGetDuration(sample), frameDuration) == 0
    else { throw failure("Camera frame format or timing failed") }
    if let snapshot {
        // Read the actual video buffer, rather than drawing a second preview. This catches
        // row-orientation errors that a preview rendered directly into an NSView cannot show.
        let image = CIImage(cvPixelBuffer: buffer)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let picture = context.createCGImage(image, from: image.extent),
              let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: snapshot) as CFURL,
                                                                "public.png" as CFString, 1, nil)
        else { throw failure("Could not create camera snapshot") }
        CGImageDestinationAddImage(destination, picture, nil)
        guard CGImageDestinationFinalize(destination) else { throw failure("Could not write camera snapshot") }
        print("Camera sample snapshot: \(snapshot)")
    }
    print("PASS Stand Camera frame production, bounded state and stale-producer expiry (no extension installed)")
}

if CommandLine.arguments.contains("--check") {
    do {
        let position = CommandLine.arguments.firstIndex(of: "--snapshot")
        if let position, position + 1 >= CommandLine.arguments.count { throw failure("--snapshot needs a PNG file path") }
        try checkCamera(snapshot: position.map { CommandLine.arguments[$0 + 1] })
    } catch {
        fputs("Stand Camera check failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else {
    let source = CameraProvider()
    CMIOExtensionProvider.startService(provider: source.provider)
    CFRunLoopRun()
}
