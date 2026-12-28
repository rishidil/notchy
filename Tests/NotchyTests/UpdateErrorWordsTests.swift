import Foundation
import Testing
@testable import NotchIsland

/// What the updater says when it can't update, in plain words with the next step.
@Suite struct UpdateErrorWordsTests {
    /// Run straight from Downloads (macOS runs it from a hidden read-only copy) or from the disk image, Update Now said
    /// "Can't write to /private/var/folders/…/AppTranslocation/…/d. Download it from GitHub instead.", a path that
    /// means nothing to most people. Every place Notchy can't replace itself now says to move it to Applications, and
    /// no message ever shows a path.
    @Test func updateErrorsNeverShowAFilePath() {
        let blocked: [(String, Bool)] = [
            ("/private/var/folders/xy/abc123/T/AppTranslocation/1F2E3D4C-0000/d/Notchy.app", false),
            ("/private/var/folders/xy/abc123/T/AppTranslocation/1F2E3D4C-0000/d/Notchy.app", true),
            ("/Volumes/Notchy/Notchy.app", false),
            ("/Volumes/Notchy 1/Notchy.app", false),
            ("/Users/sam/Downloads/Notchy.app", false),
        ]
        for (path, writable) in blocked {
            let message = UpdateService.installBlocker(appPath: path, folderWritable: writable)
            #expect(message != nil, "[\(path)] no reason given")
            guard let message else { continue }
            #expect(!message.contains("/"), "[\(path)] shows a path: \(message)")
            #expect(message.hasSuffix("Drag Notchy into Applications in Finder, then open it from there and try again."),
                    "[\(path)] no next step: \(message)")
            #expect(!message.contains("!") && !message.lowercased().contains("oops"))
        }
        #expect(UpdateService.installBlocker(appPath: blocked[0].0, folderWritable: true)?.contains("protected copy") == true)
        #expect(UpdateService.installBlocker(appPath: "/Volumes/Notchy/Notchy.app", folderWritable: false)?.contains("disk image") == true)
        // Already in Applications on an account that can't change it (not an administrator): never told to move it to
        // Applications, which would go round in circles.
        for path in ["/Applications/Notchy.app", NSHomeDirectory() + "/Applications/Notchy.app",
                     "/Applications/Utilities/Notchy.app", NSHomeDirectory() + "/Applications/Tools/Notchy.app"] {
            let message = UpdateService.installBlocker(appPath: path, folderWritable: false)
            #expect(message?.contains("Drag Notchy into Applications") == false, "[\(path)] \(message ?? "nil")")
            #expect(message?.contains("administrator") == true && message?.contains("/") == false, "[\(path)] \(message ?? "nil")")
        }
        // Where it can replace itself, nothing stops it (an external drive it can write to is fine).
        for path in ["/Applications/Notchy.app", "/Users/sam/Applications/Notchy.app", "/Volumes/External/Apps/Notchy.app"] {
            #expect(UpdateService.installBlocker(appPath: path, folderWritable: true) == nil, "[\(path)] blocked")
        }
    }
}
