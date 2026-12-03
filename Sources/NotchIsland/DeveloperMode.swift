import CommonCrypto
import Foundation

/// Developer mode: an opt-in area (Settings → Developer) for early testers. Members can install any earlier version,
/// get betas, and (later) send bug reports and anonymous usage stats.
///
/// The password keeps this area out of everyday users' way. It isn't access control: Notchy is open source, so anyone
/// can read this check. That's fine because nothing here is dangerous. Every install still has to be signed like the
/// running app. Only a salted PBKDF2 hash of the password ships in the app, so the password itself never appears in
/// the code. Use a long passphrase, since the hash is public.
///
/// Idle cost: none. No timers or observers; the password is only checked when someone presses Join.
final class DeveloperMode: ObservableObject {
    static let shared = DeveloperMode()

    /// To change the password: `scripts/developer-password.sh`, then paste the two lines it prints here.
    static let passwordSalt = "97849d6bbe0eff4efd6c818987185d81"
    static let passwordHash = "05b0472f750135d05c6e8e9178dfc5709e5dc56adf4629f03c0b5509402eed29"
    static let passwordIterations: UInt32 = 310_000

    enum JoinResult: Equatable { case joined, wrongPassword, tooManyTries(seconds: Int) }

    @Published private(set) var isMember = UserDefaults.standard.bool(forKey: "developerMember")
    @Published private(set) var checking = false

    private var failures = 0
    private var lockedUntil: Date?

    /// Checks the password off the main thread (PBKDF2 takes ~0.1 s on purpose) and calls back on main.
    func join(password: String, completion: @escaping (JoinResult) -> Void) {
        if let until = lockedUntil, until > Date() {
            return completion(.tooManyTries(seconds: Int(until.timeIntervalSinceNow.rounded(.up))))
        }
        guard !checking else { return }
        checking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Self.matches(password, salt: Self.passwordSalt, hash: Self.passwordHash,
                                  iterations: Self.passwordIterations)
            DispatchQueue.main.async {
                self.checking = false
                if ok {
                    self.failures = 0
                    self.lockedUntil = nil
                    self.setMember(true)
                    completion(.joined)
                } else {
                    self.failures += 1
                    // After 5 wrong tries, wait 30 s, then 60 s, 120 s… (up to 15 min).
                    if self.failures >= 5 {
                        let wait = min(30 * pow(2, Double(self.failures - 5)), 900)
                        self.lockedUntil = Date().addingTimeInterval(wait)
                        completion(.tooManyTries(seconds: Int(wait)))
                    } else {
                        completion(.wrongPassword)
                    }
                }
            }
        }
    }

    /// Leaves Developer mode: back to regular versions and automatic updates. Joining again needs the password.
    func leave(updater: UpdateService) {
        setMember(false)
        updater.includeBetas = false   // also withdraws an offered beta
        updater.resumeUpdates()        // automatic updates back on, even if they were turned off in About
    }

    private func setMember(_ value: Bool) {
        guard value != isMember else { return }
        isMember = value
        UserDefaults.standard.set(value, forKey: "developerMember")
    }

    // MARK: Password check

    /// True if `password` (ignoring spaces at either end) derives `hash` with `salt` (both hex).
    static func matches(_ password: String, salt: String, hash: String, iterations: UInt32) -> Bool {
        let typed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, let saltData = Data(hex: salt), let expected = Data(hex: hash), !expected.isEmpty,
              let derived = pbkdf2(typed, salt: saltData, iterations: iterations, length: expected.count) else { return false }
        // Constant-time comparison.
        return zip(derived, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func pbkdf2(_ password: String, salt: Data, iterations: UInt32, length: Int) -> Data? {
        let pw = Array(password.utf8)
        guard !pw.isEmpty, length > 0 else { return nil }
        var out = [UInt8](repeating: 0, count: length)
        let status = salt.withUnsafeBytes { saltBytes in
            pw.withUnsafeBufferPointer { pwBytes in
                pwBytes.baseAddress!.withMemoryRebound(to: Int8.self, capacity: pw.count) { pwPtr in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pwPtr, pw.count,
                                         saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &out, length)
                }
            }
        }
        return status == kCCSuccess ? Data(out) : nil
    }
}

extension Data {
    /// Parses an even-length hex string; nil if it isn't one.
    init?(hex: String) {
        guard hex.count.isMultiple(of: 2) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let b = UInt8(hex[i..<j], radix: 16) else { return nil }
            bytes.append(b)
            i = j
        }
        self.init(bytes)
    }
}
