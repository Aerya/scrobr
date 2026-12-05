import XCTest
import Flutter
@testable import Runner

final class RunnerTests: XCTestCase {
  func testWidgetLanguageFallbackAndOverride() {
    XCTAssertEqual(WidgetStore.resolvedLanguage("fr"), "fr")
    XCTAssertEqual(WidgetStore.resolvedLanguage("de"), "en")
    XCTAssertEqual(WidgetStore.text("Calendar", "Calendrier", preference: "fr"), "Calendrier")
    XCTAssertEqual(WidgetStore.text("Calendar", "Calendrier", preference: "en"), "Calendar")
  }

  func testSideloadedWidgetGroupResolution() {
    XCTAssertEqual(WidgetStore.groupCandidates(info: ["ALTAppGroups": ["group.net.aerya.scrobr.TEAM"]], profile: nil),
                   ["group.net.aerya.scrobr.TEAM", "group.net.aerya.scrobr"])
    let profile: [String: Any] = ["Entitlements": ["com.apple.security.application-groups": ["group.other.app", "group.net.aerya.scrobr.SIGNER"]]]
    XCTAssertEqual(WidgetStore.groupCandidates(info: [:], profile: profile),
                   ["group.net.aerya.scrobr.SIGNER", "group.net.aerya.scrobr"])
    XCTAssertEqual(WidgetStore.groupCandidates(info: ["ALTAppGroups": ["group.net.aerya.scrobr"]], profile: nil),
                   ["group.net.aerya.scrobr"])
  }

  func testDateOnlyIsNotAnInstant() {
    XCTAssertNil(ScrobrNative.shared.parseInstant("2026-12-05"))
    XCTAssertNil(ScrobrNative.shared.parseInstant("invalid"))
  }

  func testServerTimestampWithoutZoneIsUTC() {
    let native = ScrobrNative.shared
    XCTAssertEqual(native.parseInstant("2026-12-05T12:30:00"),
                   native.parseInstant("2026-12-05T12:30:00Z"))
    XCTAssertEqual(native.parseInstant("2026-12-05T13:30:00+01:00"),
                   native.parseInstant("2026-12-05T12:30:00.000Z"))
    XCTAssertNotNil(native.parseInstant("2026-12-05T12:30:00.123456Z"))
  }

  func testExactTimeWinsOverDateFallback() {
    let native = ScrobrNative.shared
    let entry: [String: Any] = ["release_date": "2026-12-05", "exact_at": "2026-12-06T01:00:00Z"]
    XCTAssertEqual(native.effectiveDate(entry), native.parseInstant("2026-12-06T01:00:00Z"))
    XCTAssertNil(native.effectiveDate(["release_date": "invalid"]))
  }

  @MainActor func testKeychainRoundTripUpdateAndDelete() async {
    let native = ScrobrNative.shared
    let key = "test-" + UUID().uuidString
    func call(_ method: String, _ args: [String: Any]) async -> Any? {
      await withCheckedContinuation { continuation in
        native.secure(method, args) { value in
          if let error = value as? FlutterError {
            XCTFail("Keychain \(method): \(error.message ?? error.code)")
          }
          continuation.resume(returning: value)
        }
      }
    }
    let first = await call("set", ["key": key, "value": "first"])
    XCTAssertNil(first)
    let read = await call("get", ["key": key])
    XCTAssertEqual(read as? String, "first")
    let update = await call("set", ["key": key, "value": "second"])
    XCTAssertNil(update)
    let updated = await call("get", ["key": key])
    XCTAssertEqual(updated as? String, "second")
    let deleted = await call("remove", ["key": key])
    XCTAssertNil(deleted)
    let missing = await call("get", ["key": key])
    XCTAssertNil(missing)
  }
}
