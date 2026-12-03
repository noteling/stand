/// When the app may look for Stand Camera, when the face is redrawn, and whether the camera
/// controls are shown. Pure, so the gating is checked without a camera or a window server.
public struct CameraGate: Equatable, Sendable {
    /// The build carries the camera extension (Info.plist StandCameraIncluded).
    public let included: Bool
    /// The build was signed with camera profiles (Info.plist StandCameraActivationReady).
    public let ready: Bool
    public var previewOpen = false
    /// A meeting app is taking frames from Stand Camera just now.
    public var cameraInUse = false

    public init(info: [String: Any]?) {
        included = info?["StandCameraIncluded"] as? Bool == true
        ready = info?["StandCameraActivationReady"] as? Bool == true
    }

    /// The Camera menu and its status caption. "Show face" is shown to everyone.
    public var showsCameraControls: Bool { included }
    /// Look for the camera device at all (CoreMediaIO searches).
    public var mayUseCamera: Bool { included && ready }
    /// Send face states to the camera.
    public var publishes: Bool { mayUseCamera && cameraInUse }
    /// The 50 ms face clock.
    public var faceClockRuns: Bool { previewOpen || publishes }
}
