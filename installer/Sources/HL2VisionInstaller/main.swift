import Foundation
import AppKit

let cliArgs = CommandLine.arguments

if cliArgs.contains("--check") {
    Task {
        await CLI.runCheck()
        exit(0)
    }
    RunLoop.main.run()
} else if cliArgs.contains("--install") {
    Task {
        let code = await CLI.runInstall()
        exit(code)
    }
    RunLoop.main.run()
} else {
    NSApplication.shared.setActivationPolicy(.regular)
    HL2VisionInstallerApp.main()
}
