import Testing
@testable import NotchIsland

/// Which calendar accounts Settings → Connections → Calendar accounts shows as connected. Notchy reads every calendar
/// through macOS (EventKit), so this only names the account a calendar comes from; it never adds or reads accounts.
@Suite("Calendar accounts")
struct CalendarAccountsTests {
    private func kind(_ title: String, exchange: Bool = false) -> CalendarAccountKind {
        CalendarService.accountKind(sourceTitle: title, isExchange: exchange)
    }

    private func info(_ source: String, _ kind: CalendarAccountKind) -> CalendarService.CalendarInfo {
        .init(id: source, title: "Calendar", source: source, color: nil, kind: kind)
    }

    @Test func googleAndGmailAccountsCountAsGoogle() {
        #expect(kind("Google") == .google)
        #expect(kind("someone@gmail.com") == .google)
        #expect(kind("GMAIL") == .google)
    }

    @Test func outlookAndMicrosoft365AccountsCountAsMicrosoft() {
        #expect(kind("Outlook") == .microsoft)
        #expect(kind("someone@outlook.com") == .microsoft)
        #expect(kind("someone@hotmail.com") == .microsoft)
        #expect(kind("someone@live.com") == .microsoft)
        #expect(kind("Microsoft 365") == .microsoft)
        #expect(kind("Office 365") == .microsoft)
        #expect(kind("Exchange", exchange: true) == .microsoft)
    }

    @Test func anExchangeAccountCountsAsMicrosoftWhateverItsName() {
        #expect(kind("Work", exchange: true) == .microsoft)
        #expect(kind("someone@company.com", exchange: true) == .microsoft)
    }

    @Test func accountNamesMatchWhateverTheirCase() {
        #expect(kind("OutLook.COM") == .microsoft)
        #expect(kind("gOoGlE") == .google)
        #expect(kind("MICROSOFT") == .microsoft)
    }

    @Test func iCloudAndOtherAccountsAreNeitherGoogleNorMicrosoft() {
        #expect(kind("iCloud") == .other)
        #expect(kind("On My Mac") == .other)
        #expect(kind("Other") == .other)
        #expect(kind("Subscribed Calendars") == .other)
        #expect(kind("") == .other)
        #expect(kind("Olive") == .other) // "live" alone isn't Microsoft
    }

    @Test func lookalikeNamesAndDomainsArentMicrosoftOrGoogle() {
        #expect(kind("jane@olive.com") == .other)
        #expect(kind("Book Exchange") == .other)
        #expect(kind("j@exchangerate.com") == .other)
        #expect(kind("j@xmsn.com") == .other)
        #expect(kind("j@googleworks.co") == .other)
    }

    @Test func anExchangeAccountWinsOverAGoogleLookingName() {
        #expect(kind("j@google-partner.com", exchange: true) == .microsoft)
    }

    @Test func connectedStateComesFromTheCalendarsAccountKind() {
        let none: [CalendarService.CalendarInfo] = [info("iCloud", .other)]
        #expect(!CalendarService.hasAccount(.google, in: none))
        #expect(!CalendarService.hasAccount(.microsoft, in: none))

        let both = [info("iCloud", .other), info("Google", .google), info("Work", .microsoft)]
        #expect(CalendarService.hasAccount(.google, in: both))
        #expect(CalendarService.hasAccount(.microsoft, in: both))

        // It reads the kind worked out on the fetch queue, not the name again.
        let onlyMicrosoft = [info("Google-looking name", .microsoft)]
        #expect(!CalendarService.hasAccount(.google, in: onlyMicrosoft))
        #expect(CalendarService.hasAccount(.microsoft, in: onlyMicrosoft))
    }
}
