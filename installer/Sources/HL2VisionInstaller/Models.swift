import Foundation

struct Team: Identifiable, Hashable, Sendable {
    let id: String       // Apple team ID
    let name: String
    let isFree: Bool     // free provisioning team (personal team)

    var label: String { "\(name) (\(id))" + (isFree ? " · Personal Team" : " · Paid team") }
}

struct XcodeInfo: Sendable, Equatable {
    let appPath: String
    let version: String

    var major: Int { Int(version.split(separator: ".").first ?? "") ?? 0 }
    var developerDir: String { appPath + "/Contents/Developer" }
}

struct Headset: Identifiable, Sendable, Equatable {
    var id: String           // CoreDevice identifier
    var udid: String
    var name: String
    var osVersion: String
    var paired: Bool
    var developerMode: Bool
    var reachable: Bool
    var ddiAvailable: Bool

    var ready: Bool { paired && developerMode && reachable && ddiAvailable }
}

enum CheckState: Equatable {
    case ok, missing, warning, working
}

enum XcodeAction: Equatable {
    case none, getXcode, openXcode
}

enum InstallPhase: String, Sendable {
    case prepare = "Preparing files"
    case generate = "Generating Xcode project"
    case build = "Building the visionOS app"
    case install = "Installing on Vision Pro"
    case launch = "Launching the app"
    case done = "Done"
}

struct InstallResult: Sendable {
    let appPath: String
    let bundleID: String
    let launched: Bool
}

struct InstallerError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
