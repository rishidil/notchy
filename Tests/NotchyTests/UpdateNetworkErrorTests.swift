import Foundation
import Testing
@testable import NotchIsland

/// The updater tells apart why GitHub couldn't be reached, so the next step is the right one.
@Suite struct UpdateNetworkErrorTests {
    private static let api = URL(string: "https://api.github.com/repos/rishidil/notchy/releases")!

    private static func reply(_ status: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: api, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    /// Every failed check, version list or download said "You're offline. Connect to the internet and try again.",
    /// even on a Mac that was online and GitHub was down, slow, or had asked Notchy to wait. Only a Mac that really
    /// is offline hears that now; GitHub being unreachable, GitHub's limit and a broken download each say their own
    /// thing.
    @Test func onlyAnOfflineMacIsToldItsOffline() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func say(_ e: URLError.Code?, _ r: URLResponse? = nil, download: Bool = false) -> String? {
            UpdateService.networkFailure(error: e.map { URLError($0) }, response: r, download: download, now: now)
        }
        for download in [false, true] {
            for code: URLError.Code in [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff] {
                #expect(say(code, download: download) == UpdateService.offline, "[\(code.rawValue)]")
            }
            for code: URLError.Code in [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut, .secureConnectionFailed,
                                        .serverCertificateUntrusted] {
                #expect(say(code, download: download) == UpdateService.gitHubUnreachable, "[\(code.rawValue)]")
            }
            #expect(say(nil, Self.reply(503), download: download) == UpdateService.gitHubUnreachable)
            #expect(say(nil, Self.reply(500), download: download) == UpdateService.gitHubUnreachable)
            // GitHub's limit for asking without an account: how long to wait comes from its headers.
            let reset = String(Int(now.timeIntervalSince1970) + 25 * 60)
            #expect(say(nil, Self.reply(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": reset]), download: download)
                    == "GitHub is busy. Try again in 25 minutes.")
            #expect(say(nil, Self.reply(429, ["Retry-After": "30"]), download: download) == "GitHub is busy. Try again in 1 minute.")
            #expect(say(nil, Self.reply(429, ["Retry-After": "0"]), download: download) == "GitHub is busy. Try again in 1 minute.")
            // Headers are the network's: absurd numbers can't crash Notchy.
            for value in ["1e300", "-1e300", "inf", "nan", "-5"] {
                let reply = Self.reply(429, ["Retry-After": value])
                #expect(say(nil, reply, download: download)?.hasPrefix("GitHub is busy. Try again in") == true, "[\(value)]")
                let reset = Self.reply(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": value])
                #expect(say(nil, reset, download: download)?.hasPrefix("GitHub is busy. Try again in") == true, "[\(value)]")
            }
            #expect(say(nil, Self.reply(429), download: download) == "GitHub is busy. Try again in an hour.")
            // GitHub's short "slow down" limit says Retry-After: a far-off hourly reset with requests left doesn't count.
            let farReset = String(Int(now.timeIntervalSince1970) + 50 * 60)
            #expect(say(nil, Self.reply(429, ["Retry-After": "60", "X-RateLimit-Remaining": "10", "X-RateLimit-Reset": farReset]),
                        download: download) == "GitHub is busy. Try again in 1 minute.")
            #expect(say(nil, Self.reply(403, ["Retry-After": "120", "X-RateLimit-Remaining": "0", "X-RateLimit-Reset": farReset]),
                        download: download) == "GitHub is busy. Try again in 2 minutes.")
            #expect(say(nil, Self.reply(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "99999999999"]), download: download)
                    == "GitHub is busy. Try again in an hour.", "a far-off reset caps at an hour")
            #expect(say(nil, Self.reply(200), download: download) == nil, "a request that worked isn't a failure")
        }
        // A download that broke off partway, or came back as an error page, is a bad download, not "offline".
        for code: URLError.Code in [.networkConnectionLost, .badServerResponse, .cannotDecodeContentData, .cannotWriteToFile,
                                    .zeroByteResource, .unknown] {
            #expect(say(code, download: true) == UpdateService.badDownload, "[\(code.rawValue)]")
            #expect(say(code) != UpdateService.offline, "[\(code.rawValue)] a check said offline")
        }
        #expect(say(nil, Self.reply(404), download: true) == UpdateService.badDownload)
        #expect(say(nil, Self.reply(403), download: true) == UpdateService.badDownload, "a plain 403 isn't the limit")
        #expect(say(nil, nil, download: true) == UpdateService.badDownload)
        // Every message: plain words that end with what to do next.
        for message in [UpdateService.offline, UpdateService.gitHubUnreachable, UpdateService.badDownload] {
            #expect(message.contains("Try again") || message.contains("try again"))
            #expect(!message.contains("!") && !message.contains("/"))
        }
    }
}
