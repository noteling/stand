import Foundation
import StandCore

// No app, microphone, employee process or network.
func checks() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("brain.json")
    precondition(BrainSettings.file(root: root) == file, "Unset STAND_BRAIN")
    func write(_ json: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: json).write(to: file)
    }
    let attend = URL(string: "stand://attend")!
    let end = URL(string: "stand://end")!
    func action(_ urls: [URL]) -> LaunchAction? { LaunchAction(urls, root: root) }
    precondition(action([attend]) == nil && action([end]) == nil)
    let valid: [String: Any] = ["connectionMode": "synthetics", "syntheticsHome": "/fixture",
                                "syntheticsKeyFile": "/fixture/key", "allowLaunchURL": true]
    for key in valid.keys {
        var missing = valid
        missing[key] = nil
        try write(missing)
        precondition(action([attend]) == nil && action([end]) == nil)
    }
    for bad: Any in [false, 1, 1.0, "true", NSNull()] as [Any] {
        try write(valid.merging(["allowLaunchURL": bad]) { _, new in new })
        precondition(action([attend]) == nil && action([end]) == nil)
    }
    for key in ["syntheticsHome", "syntheticsKeyFile", "connectionMode"] {
        try write(valid.merging([key: " "]) { _, new in new })
        precondition(action([attend]) == nil && action([end]) == nil)
    }
    try write(valid)
    let id = "stand-" + UUID().uuidString.lowercased()
    func request(_ meeting: String, home: String = "/fixture", action: String = "attend") -> SessionRequest? {
        SessionRequest(Data(#"{"action":"\#(action)","home":"\#(home)","meeting":"\#(meeting)"}"#.utf8))
    }
    let r = request(id)!
    precondition(r.matches(BrainSettings.load(root: root)))
    precondition(!request(id, home: "/other")!.matches(BrainSettings.load(root: root)))
    precondition(request(id, action: "talk") == nil && request("../bad") == nil)
    precondition(request(id.uppercased()) == nil)
    precondition(r.consume(in: root) && !r.consume(in: root))
    precondition(action([attend]) == .attend && action([end]) == .end)
    precondition(action([]) == nil && action([attend, end]) == nil)
    for bad in ["stand://attend/", "stand://attend?", "stand://attend?brief=X", "stand://end#",
                "stand://user@end", "stand://end:1", "stand://%65nd", "stand:end", "https://end"] {
        precondition(action([URL(string: bad)!]) == nil)
    }
    precondition(Project.brief(root: root).isEmpty)
    precondition((try? LaunchAction.readBrief(root: root)) == nil)
    try Project.saveBrief(" new ", root: root)
    precondition((try? LaunchAction.readBrief(root: root)) == "new")
    try Data([0xff]).write(to: root.appendingPathComponent("brief.md"))
    precondition((try? LaunchAction.readBrief(root: root)) == nil)
    try write(["connectionMode": "auto", "allowLaunchURL": true])
    precondition(action([attend]) == nil && action([end]) == nil)
}
try checks()
print("Launch checks passed")
