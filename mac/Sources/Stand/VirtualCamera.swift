import AppKit
@preconcurrency import AVFoundation
import Combine
import CoreMediaIO
import Security
import SystemExtensions
import StandAvatar

/// Sends only public appearance/activity state. Speech, transcripts and employee records stay elsewhere.
@MainActor
final class VirtualCameraController: NSObject, ObservableObject, OSSystemExtensionRequestDelegate {
    static let extensionID = "app.stand.mac.camera"
    nonisolated private static let deviceUID = "56455350-4552-4653-5441-4E4443414D31"
    @Published private(set) var status = "Camera not installed. The face preview is available."
    private struct CameraConnection: Sendable {
        let id: CMIODeviceID
        let capabilities: AvatarCameraCapabilities
        let checkedAt: TimeInterval
    }
    private var device: CameraConnection?
    private var last = try! AvatarState(name: "Stand", activity: .offline)
    private var lastDiscovery: TimeInterval = 0
    private let publisher = DispatchQueue(label: "app.stand.camera.publisher")
    private var operations = AvatarCameraOperations()
    private var request: OSSystemExtensionRequest?
    private var activating = false
    /// What this build may do with the camera, and whether anything needs the face redrawn.
    /// A build without a signed camera never searches CoreMediaIO.
    @Published private(set) var gate = CameraGate(info: Bundle.main.infoDictionary)
    /// Called when the face clock should start or stop.
    var onGateChange: (() -> Void)?
    private var watcher: Timer?

    func setPreviewOpen(_ open: Bool) {
        guard gate.previewOpen != open else { return }
        gate.previewOpen = open
        onGateChange?()
    }

    private func setCameraInUse(_ inUse: Bool) {
        guard gate.cameraInUse != inUse else { return }
        gate.cameraInUse = inUse
        onGateChange?()
    }

    /// Every 2 s, and only in a signed camera build: is a meeting app taking Stand Camera's frames?
    /// The face is sent to the camera only while one is.
    func startWatching() {
        guard gate.mayUseCamera, watcher == nil else { return }
        let watcher = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkUse() }
        }
        self.watcher = watcher
        RunLoop.main.add(watcher, forMode: .common)
        checkUse()
    }

    func stopWatching() {
        watcher?.invalidate()
        watcher = nil
    }

    private func checkUse() {
        guard gate.mayUseCamera, let ticket = operations.begin(.checkUse) else { return }
        let cachedDevice = device
        let wasInUse = gate.cameraInUse
        publisher.async { [weak self] in
            var camera = cachedDevice ?? Self.findDevice()
            var inUse = camera.map { Self.runningSomewhere($0.id) } ?? false
            if let cachedDevice,
               AvatarCameraOperations.needsCapabilityRefresh(checkedAt: cachedDevice.checkedAt,
                                                             now: ProcessInfo.processInfo.systemUptime,
                                                             wasInUse: wasInUse, isInUse: inUse) {
                camera = Self.findDevice()
                inUse = camera.map { Self.runningSomewhere($0.id) } ?? false
            }
            Task { @MainActor [weak self] in
                guard let self, self.operations.finish(ticket) else { return }
                if let camera { self.rememberConnection(camera) }
                else { self.invalidateConnection() }
                self.setCameraInUse(inUse)
            }
        }
    }

    func activate() {
        guard Bundle.main.object(forInfoDictionaryKey: "StandCameraActivationReady") as? Bool == true,
              Self.signedForActivation() else {
            status = "Camera activation needs a Developer ID signed build with camera provisioning profiles. The face preview still works."
            return
        }
        guard Bundle.main.bundleURL.standardizedFileURL.path.hasPrefix("/Applications/") else {
            status = "Move Stand to Applications, then enable the camera again."
            return
        }
        guard request == nil else { return }
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: Self.extensionID, queue: .main)
        self.request = request
        activating = true
        request.delegate = self
        status = "Requesting camera activation…"
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func deactivate() {
        guard request == nil else { return }
        stopPublishing()
        let request = OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: Self.extensionID, queue: .main)
        self.request = request
        activating = false
        request.delegate = self
        status = "Requesting camera removal…"
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func publish(_ state: AvatarState) {
        last = state
        guard gate.publishes else { return }
        // At most one operation is in flight. Next tick picks up the newest state rather than
        // queueing old mouth poses; a stalled system service cannot block the main/UI thread.
        let now = ProcessInfo.processInfo.systemUptime
        if device == nil, now - lastDiscovery < 2 { return }
        if device == nil { lastDiscovery = now }
        guard let ticket = operations.begin(.publish) else { return }
        let cachedDevice = device
        publisher.async { [weak self] in
            let camera = cachedDevice ?? Self.findDevice()
            let result = camera.map { Self.write(state, to: $0) }
            let robotFallback = camera?.capabilities.requiresFallback(for: state) ?? false
            Task { @MainActor [weak self] in
                guard let self, self.operations.finish(ticket) else { return }
                if result == noErr, let camera { self.rememberConnection(camera) }
                else { self.invalidateConnection() }
                if let result, result != noErr {
                    self.status = "Camera is unavailable (\(result)). The face preview still works."
                } else if camera != nil {
                    self.status = robotFallback
                        ? "Camera uses the robot fallback. Update Stand Camera to show the illustrated human face."
                        : "Camera ready. Select Stand Camera in your meeting app."
                }
            }
        }
    }

    func stopPublishing() {
        operations.invalidate()
        let offline = try! AvatarState(name: last.name, role: last.role, appearance: last.appearance,
                                      activity: .offline, mouth: 0)
        // Only a signed camera build looks for the device, here as everywhere.
        if gate.mayUseCamera {
            let cachedDevice = device
            publisher.async {
                // Follows any in-flight speaking update. The extension also expires state on crash.
                if let device = cachedDevice ?? Self.findDevice() { _ = Self.write(offline, to: device) }
            }
        }
        last = offline
    }

    nonisolated private static func address(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector, mScope: UInt32(kCMIOObjectPropertyScopeGlobal),
                                  mElement: UInt32(kCMIOObjectPropertyElementMain))
    }

    private func invalidateConnection() {
        operations.invalidate()
        device = nil
        lastDiscovery = 0
        setCameraInUse(false)
    }

    private func rememberConnection(_ candidate: CameraConnection) {
        if let current = device, current.id == candidate.id, current.capabilities == candidate.capabilities {
            // An older publication completion must not erase the refresh timestamp from a newer use check.
            if candidate.checkedAt > current.checkedAt { device = candidate }
        } else {
            operations.invalidate()
            device = candidate
        }
    }

    nonisolated private static func findDevice() -> CameraConnection? {
        var property = address(UInt32(kCMIOHardwarePropertyDevices))
        var count: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &property, 0, nil, &count) == noErr,
              count > 0, count % UInt32(MemoryLayout<CMIODeviceID>.size) == 0 else { return nil }
        var devices = [CMIODeviceID](repeating: 0, count: Int(count) / MemoryLayout<CMIODeviceID>.size)
        var used: UInt32 = 0
        let result = devices.withUnsafeMutableBytes {
            CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &property, 0, nil, count, &used, $0.baseAddress!)
        }
        guard result == noErr, used <= count else { return nil }
        for device in devices.prefix(Int(used) / MemoryLayout<CMIODeviceID>.size) {
            var uidAddress = address(UInt32(kCMIODevicePropertyDeviceUID))
            // CMIOHardwareDevice.h transfers the UID's CFObject ownership to the caller.
            var uid: Unmanaged<CFString>?
            var written: UInt32 = 0
            guard CMIOObjectGetPropertyData(device, &uidAddress, 0, nil, UInt32(MemoryLayout<Unmanaged<CFString>?>.size), &written, &uid) == noErr,
                  let uid else { continue }
            let value = uid.takeRetainedValue()
            guard (value as String).uppercased() == deviceUID else { continue }
            var custom = address(0x7374_6E64) // 'stnd'
            if CMIOObjectHasProperty(device, &custom) {
                return CameraConnection(id: device, capabilities: readCapabilities(device),
                                        checkedAt: ProcessInfo.processInfo.systemUptime)
            }
        }
        return nil
    }

    /// The optional property is a CFString pointer, not an arbitrary byte buffer. Decode only a tiny value.
    /// A missing, unreadable or malformed property means the already-shipped robot protocol.
    nonisolated private static func readCapabilities(_ device: CMIODeviceID) -> AvatarCameraCapabilities {
        var property = address(0x7374_6176) // 'stav'
        guard CMIOObjectHasProperty(device, &property) else { return .robotOnly }
        var bytes: UInt32 = 0
        let pointerSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard CMIOObjectGetPropertyDataSize(device, &property, 0, nil, &bytes) == noErr,
              bytes == pointerSize else { return .robotOnly }
        var raw: Unmanaged<CFString>?
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(device, &property, 0, nil, pointerSize, &used, &raw) == noErr,
              let raw else { return .robotOnly }
        let value = raw.takeRetainedValue()
        guard used == pointerSize, CFGetTypeID(value) == CFStringGetTypeID(),
              CFStringGetLength(value) <= AvatarCameraCapabilities.maximumEncodedBytes else { return .robotOnly }
        return .resolve(Data((value as String).utf8))
    }

    /// Whether any app is streaming from the device. If the property can't be read, a found
    /// Stand Camera counts as in use, so the camera never shows a stale face for want of it.
    nonisolated private static func runningSomewhere(_ device: CMIODeviceID) -> Bool {
        var property = address(UInt32(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var running: UInt32 = 0
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(device, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr,
              used == UInt32(MemoryLayout<UInt32>.size) else { return true }
        return running != 0
    }

    nonisolated private static func write(_ state: AvatarState, to camera: CameraConnection) -> OSStatus {
        // Downconversion happens only at the camera boundary; the preview retains its configured appearance.
        guard let state = try? camera.capabilities.adapting(state), let data = try? state.encoded(),
              let text = String(data: data, encoding: .utf8) else { return OSStatus(kCMIOHardwareIllegalOperationError) }
        var property = address(0x7374_6E64)
        let string = text as CFString
        var value = Unmanaged.passUnretained(string)
        return withExtendedLifetime(string) {
            CMIOObjectSetPropertyData(camera.id, &property, 0, nil, UInt32(MemoryLayout<Unmanaged<CFString>>.size), &value)
        }
    }

    /// An edited Info.plist cannot turn an ad-hoc bundle into an activatable extension.
    private static func signedForActivation() -> Bool {
        func signingInfo(_ url: URL) -> [String: Any]? {
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
                  SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess
            else { return nil }
            var info: CFDictionary?
            guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
            else { return nil }
            return info as? [String: Any]
        }
        let extensionURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/SystemExtensions/\(extensionID).systemextension")
        guard let host = signingInfo(Bundle.main.bundleURL), let camera = signingInfo(extensionURL),
              let team = host[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty,
              camera[kSecCodeInfoTeamIdentifier as String] as? String == team,
              let hostRights = host[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
              hostRights["com.apple.developer.system-extension.install"] as? Bool == true,
              let cameraRights = camera[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
              cameraRights["com.apple.security.app-sandbox"] as? Bool == true,
              FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appendingPathComponent("Contents/embedded.provisionprofile").path),
              FileManager.default.fileExists(atPath: extensionURL.appendingPathComponent("Contents/embedded.provisionprofile").path)
        else { return false }
        return true
    }

    /// Explicit acceptance check, after activation. It never installs a camera or joins a call.
    /// Use the packaged app, whose usage description lets macOS request camera consent.
    static func checkOutput() async throws -> String {
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video,
                                                       position: .unspecified).devices
        guard let camera = devices.first(where: { $0.uniqueID.uppercased() == deviceUID }) else {
            throw cameraCheckError("Stand Camera is not available to AVFoundation. Activate the signed camera before checking its output.")
        }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String != nil else {
            throw cameraCheckError("Run this check with the packaged Stand.app executable, which includes the camera usage description.")
        }
        let authorized: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: authorized = true
        case .notDetermined: authorized = await AVCaptureDevice.requestAccess(for: .video)
        default: authorized = false
        }
        guard authorized else {
            throw cameraCheckError("Allow Stand to access cameras in System Settings → Privacy & Security → Camera, then retry the output check.")
        }
        return try await CameraOutputCheck().run(camera: camera)
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        Task { @MainActor in
            self.status = "Allow Stand Camera in System Settings → General → Login Items & Extensions → Camera Extensions."
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        Task { @MainActor in
            self.request = nil
            self.status = "Camera setup failed: \(error.localizedDescription)"
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        Task { @MainActor in
            self.request = nil
            self.invalidateConnection()
            if result == .willCompleteAfterReboot {
                self.status = "Camera setup will finish after restarting the Mac."
            } else {
                self.status = self.activating ? "Camera setup completed. Select Stand Camera in your meeting app."
                    : "Camera removed. The face preview is available."
            }
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension replacement: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }
}

private func cameraCheckError(_ message: String) -> NSError {
    NSError(domain: "app.stand.camera.check", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

/// Captures only the camera with Stand's stable UID. No microphone, physical camera, or network is used.
private final class CameraOutputCheck: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "app.stand.camera.check.session")
    private let videoQueue = DispatchQueue(label: "app.stand.camera.check.frames")
    private var completion: CheckedContinuation<String, Error>?
    private var frames = 0
    private var lastTimestamp: CMTime?

    func run(camera: AVCaptureDevice) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            videoQueue.async {
                self.completion = continuation
                self.videoQueue.asyncAfter(deadline: .now() + 8) { [weak self] in
                    self?.finish(.failure(cameraCheckError("Stand Camera did not deliver three valid frames within eight seconds.")))
                }
                self.sessionQueue.async {
                    do {
                        let input = try AVCaptureDeviceInput(device: camera)
                        let output = AVCaptureVideoDataOutput()
                        output.alwaysDiscardsLateVideoFrames = true
                        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                        output.setSampleBufferDelegate(self, queue: self.videoQueue)
                        self.session.beginConfiguration()
                        guard self.session.canAddInput(input), self.session.canAddOutput(output) else {
                            self.session.commitConfiguration()
                            throw cameraCheckError("Could not configure Stand Camera capture.")
                        }
                        self.session.addInput(input)
                        self.session.addOutput(output)
                        self.session.commitConfiguration()
                        self.session.startRunning()
                    } catch {
                        self.videoQueue.async { self.finish(.failure(error)) }
                    }
                }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard completion != nil else { return }
        let stamp = CMSampleBufferGetPresentationTimeStamp(sample)
        guard let image = CMSampleBufferGetImageBuffer(sample),
              CVPixelBufferGetWidth(image) == 1280, CVPixelBufferGetHeight(image) == 720,
              CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA, stamp.isNumeric,
              lastTimestamp.map({ CMTimeCompare(stamp, $0) > 0 }) ?? true else {
            finish(.failure(cameraCheckError("Stand Camera delivered an invalid video format or non-increasing timestamp.")))
            return
        }
        lastTimestamp = stamp
        frames += 1
        if frames == 3 {
            finish(.success("PASS Stand Camera discovered through AVFoundation and delivered three 1280×720 BGRA frames with increasing timestamps."))
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let continuation = completion else { return }
        completion = nil
        // Stop on a separate session queue, never synchronously inside a frame callback.
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
        // A capture driver can stall startRunning/stopRunning. The acceptance timeout
        // must still return; cleanup remains queued on the dedicated session queue.
        continuation.resume(with: result)
    }
}
