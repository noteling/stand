import Foundation
import StandAvatar

private struct CapabilityCheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func requireCapability(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CapabilityCheckFailure(message) }
}

/// Pure old/new camera compatibility checks; no installed camera, framework service or private state needed.
func cameraCapabilityChecks() throws {
    try requireCapability(try AvatarCameraCapabilities.decode(Data(#"{"state":1,"appearance":[1,2]}"#.utf8)) == .current,
                          "The current camera capability must decode")
    try requireCapability(try AvatarCameraCapabilities.decode(Data(#"{"state":1,"appearance":[2,1]}"#.utf8)) == .current,
                          "Capability order is a set, with a canonical representation")
    try requireCapability(try AvatarCameraCapabilities.decode(AvatarCameraCapabilities.current.encoded()) == .current,
                          "Camera capabilities must round-trip")
    try requireCapability(AvatarCameraCapabilities.resolve(nil) == .robotOnly,
                          "A legacy camera without capabilities must use the robot protocol")

    for json in ["", "{}", "[]", "null", "true", "7",
                 #"{"state":true,"appearance":[1,2]}"#,
                 #"{"state":1,"appearance":[true]}"#,
                 #"{"state":1,"appearance":[1,false]}"#,
                 #"{"state":2,"appearance":[1,2]}"#,
                 #"{"state":1,"appearance":[1,3]}"#,
                 #"{"state":1,"appearance":[2]}"#,
                 #"{"state":1,"appearance":[]}"#,
                 #"{"state":1,"appearance":[1,1]}"#,
                 #"{"state":1,"appearance":[1,2,3]}"#,
                 #"{"state":1,"appearance":[1.5]}"#,
                 #"{"state":1,"appearance":"1,2"}"#,
                 #"{"state":1,"appearance":[1],"path":"/private/avatar"}"#,
                 String(repeating: " ", count: AvatarCameraCapabilities.maximumEncodedBytes + 1)] {
        let data = Data(json.utf8)
        var refused = false
        do { _ = try AvatarCameraCapabilities.decode(data) } catch { refused = true }
        try requireCapability(refused, "Malformed or unsupported camera capability must be refused")
        try requireCapability(AvatarCameraCapabilities.resolve(data) == .robotOnly,
                              "Malformed or unsupported capabilities must select the legacy robot baseline")
    }

    let human = try AvatarAppearance(v: 2, style: "human", accent: "#14B8A6", preset: "portrait-02")
    let state = try AvatarState(name: "Vesper", role: "Engineer", appearance: human, activity: .speaking, mouth: 0.83)
    let oldCamera = AvatarCameraCapabilities.robotOnly
    try requireCapability(oldCamera.requiresFallback(for: state), "The old camera must need human fallback")
    let downgraded = try oldCamera.adapting(state)
    try requireCapability(downgraded.appearance.v == 1 && downgraded.appearance.style == "robot" &&
                          downgraded.appearance.accent == state.appearance.accent,
                          "A legacy camera must receive a robot while preserving the configured accent")
    try requireCapability(downgraded.v == state.v && downgraded.name == state.name && downgraded.role == state.role &&
                          downgraded.activity == state.activity && downgraded.mouth == state.mouth,
                          "A visual downgrade must preserve identity, speech activity and mouth level")
    try requireCapability(!AvatarCameraCapabilities.current.requiresFallback(for: state) &&
                          AvatarCameraCapabilities.current.adapting(state) == state,
                          "A current camera must retain the entire human state")
    try requireCapability(oldCamera.adapting(downgraded) == downgraded,
                          "Robot state adaptation must be idempotent")
    let wire = try JSONSerialization.jsonObject(with: downgraded.encoded()) as! [String: Any]
    let appearance = wire["appearance"] as! [String: Any]
    try requireCapability(Set(appearance.keys) == ["v", "style", "accent"] && appearance["preset"] == nil,
                          "Legacy camera wire appearance must contain only the original v1 fields")
    let offline = try state.updating(activity: .offline, mouth: 0)
    let offlineWire = try oldCamera.adapting(offline)
    try requireCapability(offlineWire.activity == .offline && offlineWire.mouth == 0 && offlineWire.name == state.name,
                          "Offline publication must retain its gate and zero mouth when downgraded")
    try cameraOperationEpochChecks()
}

private func cameraOperationEpochChecks() throws {
    var operations = AvatarCameraOperations()
    guard let oldCheck = operations.begin(.checkUse), let oldPublication = operations.begin(.publish) else {
        throw CapabilityCheckFailure("The independent camera operations must begin")
    }
    try requireCapability(operations.begin(.checkUse) == nil && operations.begin(.publish) == nil,
                          "Each operation has at most one in-flight request")
    operations.invalidate() // Activation completed, or the connection was invalidated.
    try requireCapability(operations.begin(.checkUse) == nil && operations.begin(.publish) == nil,
                          "Invalidation cannot release a slot whose old callback is still pending")
    try requireCapability(!operations.finish(oldCheck), "A late use check cannot restore pre-activation capabilities")
    guard let newCheck = operations.begin(.checkUse) else { throw CapabilityCheckFailure("A completed old check must release its own slot") }
    try requireCapability(!operations.finish(oldCheck) && operations.begin(.checkUse) == nil,
                          "A duplicate old completion cannot clear a new use check")
    try requireCapability(!operations.finish(oldPublication), "A late publication cannot restore a pre-activation connection")
    guard let newPublication = operations.begin(.publish) else { throw CapabilityCheckFailure("A completed old publication must release its own slot") }
    try requireCapability(!operations.finish(oldPublication) && operations.begin(.publish) == nil,
                          "A duplicate old completion cannot clear a new publication")
    try requireCapability(operations.finish(newCheck) && operations.finish(newPublication),
                          "Current-epoch completions remain authorized")
    try requireCapability(!AvatarCameraOperations.needsCapabilityRefresh(checkedAt: 10, now: 100,
                                                                        wasInUse: false, isInUse: false),
                          "An unused camera does not refresh capabilities")
    try requireCapability(AvatarCameraOperations.needsCapabilityRefresh(checkedAt: 10, now: 11,
                                                                       wasInUse: false, isInUse: true),
                          "A new streaming period must revalidate the running extension")
    try requireCapability(!AvatarCameraOperations.needsCapabilityRefresh(checkedAt: 10, now: 14.9,
                                                                        wasInUse: true, isInUse: true) &&
                          AvatarCameraOperations.needsCapabilityRefresh(checkedAt: 10, now: 15,
                                                                       wasInUse: true, isInUse: true),
                          "An in-use stable device ID must refresh after five seconds")
    try requireCapability(AvatarCameraOperations.needsCapabilityRefresh(checkedAt: 10, now: 9,
                                                                       wasInUse: true, isInUse: true),
                          "A stale clock anchor must not preserve capabilities indefinitely")
}
