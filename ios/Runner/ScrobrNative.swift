import Flutter
import UIKit
import Security
import UserNotifications
import BackgroundTasks
import UniformTypeIdentifiers
import WidgetKit

// The same channel contracts as Android, with iOS-owned persistence and scheduling.
final class ScrobrNative: NSObject, UIDocumentPickerDelegate, URLSessionTaskDelegate {
    static let shared = ScrobrNative()
    private let prefs = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private let backupTaskID = "net.aerya.scrobr.backup"
    private let refreshTaskID = "net.aerya.scrobr.calendar"
    private var channels: [FlutterMethodChannel] = []
    private var linkChannel: FlutterMethodChannel?
    private var initialLink: String?
    private var pendingPicker: FlutterResult?
    private var logLines: [String] = []
    private var backupRunning = false
    private var credentialsGeneration = 0
    private var notificationQueue = DispatchQueue(label: "net.aerya.scrobr.notifications")
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)

    private func key(_ name: String) -> String { "flutter." + name }
    private func string(_ name: String) -> String? { prefs.string(forKey: key(name)) }
    private func bool(_ name: String, _ fallback: Bool = false) -> Bool {
        (prefs.object(forKey: key(name)) as? Bool) ?? fallback
    }
    private func integer(_ name: String, _ fallback: Int) -> Int {
        (prefs.object(forKey: key(name)) as? NSNumber)?.intValue ?? fallback
    }
    private func log(_ text: String) {
        DispatchQueue.main.async {
            self.logLines.append("\(ISO8601DateFormatter().string(from: Date())) | ios | \(text)")
            self.logLines = Array(self.logLines.suffix(300))
        }
    }
    private func finish(_ result: @escaping FlutterResult, _ value: Any?) {
        DispatchQueue.main.async { result(value) }
    }
    private func failure(_ result: @escaping FlutterResult, _ error: Error) {
        finish(result, FlutterError(code: "ios", message: error.localizedDescription, details: nil))
    }
    private func error(_ message: String) -> NSError {
        NSError(domain: "Scrobr", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backupTaskID, using: nil) { task in
            let operation = Task {
                var success = false
                do { try await self.backup(); success = true } catch { self.recordBackupError(error) }
                try? self.scheduleBackup()
                task.setTaskCompleted(success: success)
            }
            task.expirationHandler = { operation.cancel() }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            let operation = Task {
                var success = false
                do { try await self.refreshCalendar(); success = true } catch { self.recordNotificationError(error) }
                self.scheduleRefresh()
                task.setTaskCompleted(success: success)
            }
            task.expirationHandler = { operation.cancel() }
        }
    }

    func attach(to messenger: FlutterBinaryMessenger) {
        for name in ["secure", "backup", "notifications", "deeplinks"] {
            let channel = FlutterMethodChannel(name: "com.dw.scrobr/\(name)", binaryMessenger: messenger)
            channels.append(channel)
            if name == "deeplinks" { linkChannel = channel }
            channel.setMethodCallHandler { [weak self] call, result in
                guard let self = self else { return }
                let args = call.arguments as? [String: Any] ?? [:]
                switch name {
                case "secure": self.secure(call.method, args, result)
                case "backup": self.backupCall(call.method, args, result)
                case "notifications": self.notificationCall(call.method, args, result)
                default:
                    if call.method == "getInitialLink" { result(self.initialLink) }
                    else { result(FlutterMethodNotImplemented) }
                }
            }
        }
        scheduleRefresh()
        try? scheduleBackup()
    }

    func open(_ url: URL) {
        // Custom links work without Associated Domains or a paid signing team.
        guard url.scheme?.lowercased() == "scrobr" else { return }
        initialLink = url.absoluteString
        linkChannel?.invokeMethod("link", arguments: url.absoluteString)
    }

    private func secureQuery(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "net.aerya.scrobr.credentials",
         kSecAttrAccount as String: name]
    }
    private func readSecret(_ name: String) throws -> String? {
        var query = secureQuery(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw error("Keychain unavailable (\(status))") }
        return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }
    func secure(_ method: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
        guard let name = args["key"] as? String else { failure(result, error("Missing key")); return }
        do {
            let query = secureQuery(name)
            switch method {
            case "get": result(try readSecret(name)); return
            case "remove":
                let status = SecItemDelete(query as CFDictionary)
                if name == "active_token" || name == "active_api_key" {
                    credentialsGeneration += 1
                    center.removeAllPendingNotificationRequests()
                    prefs.removeObject(forKey: "scrobr.ios.entries")
                    prefs.removeObject(forKey: "scrobr.ios.lastSchedule")
                    WidgetStore.write([])
                    WidgetCenter.shared.reloadAllTimelines()
                }
                guard status == errSecSuccess || status == errSecItemNotFound else { throw error("Keychain error (\(status))") }
            case "set":
                guard let value = args["value"] as? String else { throw error("Missing value") }
                let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8),
                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
                var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                if status == errSecItemNotFound {
                    status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
                }
                guard status == errSecSuccess else { throw error("Keychain error (\(status))") }
            default: result(FlutterMethodNotImplemented); return
            }
            result(nil)
        } catch { failure(result, error) }
    }

    // Do not forward credentials to a redirect target.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    private func request(_ path: String, method: String = "GET") async throws -> Data {
        guard var base = string("scrobr_server"), !base.isEmpty else { throw error("Server is not configured") }
        while base.hasSuffix("/") { base.removeLast() }
        if !base.hasSuffix("/api/proxy") { base += "/api/proxy" }
        guard let url = URL(string: base + path), ["http", "https"].contains(url.scheme ?? "") else { throw error("Invalid server URL") }
        let token = try readSecret("active_token")
        let apiKey = try readSecret("active_api_key")
        guard token != nil || apiKey != nil else { throw error("Sign in again to run background tasks") }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = method
        request.setValue("Scrobr-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue(apiKey ?? "scrob-native-client", forHTTPHeaderField: "X-Api-Key")
        if let token = token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw error("Request failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))")
        }
        return data
    }

    private var presenter: UIViewController? {
        var controller = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }
    private func backupCall(_ method: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
        switch method {
        case "pickDirectory":
            guard pendingPicker == nil, let presenter = presenter else { failure(result, error("Folder picker is unavailable")); return }
            pendingPicker = result
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            presenter.present(picker, animated: true)
        case "directoryName": result((args["uri"] as? String).flatMap { URL(string: $0)?.lastPathComponent })
        case "schedule":
            do { try scheduleBackup(); result(nil) } catch { failure(result, error) }
        case "backupNow":
            Task {
                do { try await backup(); finish(result, nil) }
                catch { recordBackupError(error); failure(result, error) }
            }
        default: result(FlutterMethodNotImplemented)
        }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        pendingPicker?(nil); pendingPicker = nil
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        defer { pendingPicker = nil }
        guard let url = urls.first, let result = pendingPicker else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            prefs.set(bookmark, forKey: "scrobr.ios.backupBookmark")
            result(url.absoluteString)
        } catch { failure(result, error) }
    }
    private func scheduleBackup() throws {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: backupTaskID)
        let frequency = string("scrobr_backup_frequency") ?? "off"
        guard frequency != "off", prefs.data(forKey: "scrobr.ios.backupBookmark") != nil else { return }
        let calendar = Calendar.current
        let now = Date()
        var next = calendar.date(bySettingHour: integer("scrobr_backup_hour", 3), minute: integer("scrobr_backup_minute", 0), second: 0, of: now) ?? now
        if next <= now {
            next = calendar.date(byAdding: frequency == "monthly" ? .month : .day,
                                 value: frequency == "weekly" ? 7 : 1, to: next) ?? now.addingTimeInterval(86400)
        }
        let request = BGProcessingTaskRequest(identifier: backupTaskID)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = next
        try BGTaskScheduler.shared.submit(request)
    }
    private func recordBackupError(_ error: Error) {
        prefs.set(error.localizedDescription, forKey: key("scrobr_backup_last_error"))
        log("Backup failed: \(error.localizedDescription)")
    }
    @MainActor private func backup() async throws {
        // Calls enter on the main actor through the channel or BGTask callback.
        guard !backupRunning else { throw error("A backup is already running") }
        backupRunning = true
        defer { backupRunning = false }
        guard let bookmark = prefs.data(forKey: "scrobr.ios.backupBookmark") else { throw error("Choose a backup folder first") }
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        if stale { prefs.set(try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil), forKey: "scrobr.ios.backupBookmark") }
        let bytes = try await request("/admin/backup")
        try Task.checkCancellation()
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let file = folder.appendingPathComponent("scrobr-backup-\(stamp).bak")
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &coordinationError) { target in
            do { try bytes.write(to: target, options: .atomic) } catch { writeError = error }
        }
        if let error = coordinationError { throw error }
        if let error = writeError { throw error }
        let keep = max(1, min(100, integer("scrobr_backup_keep", 7)))
        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            .filter { $0.lastPathComponent.hasPrefix("scrobr-backup-") && $0.pathExtension == "bak" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in backups.dropFirst(keep) { try FileManager.default.removeItem(at: old) }
        prefs.set(file.lastPathComponent, forKey: key("scrobr_backup_last"))
        prefs.removeObject(forKey: key("scrobr_backup_last_error"))
        log("Backup saved")
    }

    private var notificationsEnabled: Bool { bool("scrobr_calendar_notifications") }
    private var fallbackMinutes: Int { max(0, min(1439, integer("scrobr_notification_minutes", 540))) }
    private var notificationCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
    private func authorized() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }
    private func scheduleRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
        guard (try? readSecret("active_token")) != nil || (try? readSecret("active_api_key")) != nil else { return }
        let task = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        task.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        do { try BGTaskScheduler.shared.submit(task) }
        catch { log("Calendar background refresh unavailable: \(error.localizedDescription)") }
    }
    private func recordNotificationError(_ error: Error) {
        prefs.set(error.localizedDescription, forKey: "scrobr.ios.notificationError")
        log("Calendar refresh failed: \(error.localizedDescription)")
    }
    private func notificationCall(_ method: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
        Task {
            do {
                switch method {
                case "setLanguage":
                    let language = args["language"] as? String ?? "system"
                    if ["system", "en", "fr"].contains(language) {
                        prefs.set(language, forKey: key("scrobr_language"))
                        publishWidget()
                        _ = try await reschedule()
                    }
                    finish(result, nil)
                case "setEnabled":
                    let enabled = args["enabled"] as? Bool ?? false
                    prefs.set(enabled, forKey: key("scrobr_calendar_notifications"))
                    if enabled { _ = try await center.requestAuthorization(options: [.alert, .sound, .badge]) }
                    else { center.removeAllPendingNotificationRequests() }
                    scheduleRefresh()
                    if enabled { _ = try await reschedule() }
                    finish(result, await authorized())
                case "permission", "notificationsEnabled": finish(result, await authorized())
                case "exactAlarmPermission": finish(result, true)
                case "requestExactAlarmPermission": finish(result, nil)
                case "openNotificationSettings":
                    await MainActor.run { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    finish(result, nil)
                case "syncEntries":
                    let incoming = args["entries"] as? [[String: Any]] ?? []
                    mergeEntries(incoming, replace: args["replace"] as? Bool ?? true, origin: "app")
                    scheduleRefresh()
                    await enrichEpisodeTimes()
                    let count = try await reschedule()
                    let exact = incoming.filter { parseInstant($0["exact_at"] as? String) != nil }.count
                    finish(result, ["scheduled": count, "total": incoming.count, "exact": exact, "fallback": incoming.count - exact])
                case "reschedule": finish(result, try await reschedule())
                case "runSyncNow":
                    if notificationsEnabled { try await refreshCalendar() }
                    finish(result, notificationsEnabled)
                case "scheduled": finish(result, await scheduled())
                case "status":
                    let allowed = await authorized()
                    let upcoming = await scheduled()
                    let token = try readSecret("active_token")
                    let apiKey = try readSecret("active_api_key")
                    finish(result, ["enabled": notificationsEnabled, "permission": allowed,
                        "notifications_enabled": allowed, "exact_alarm_required": false, "exact_alarm_allowed": true,
                        "fallback_minutes": fallbackMinutes, "exact_episode_times": bool("scrobr_notification_exact", true),
                        "time_zone": notificationCalendar.timeZone.identifier, "scheduled_count": upcoming.count,
                        "last_sync_at": prefs.object(forKey: "scrobr.ios.lastSync") ?? NSNull(),
                        "last_error": (prefs.string(forKey: "scrobr.ios.notificationError") as Any?) ?? NSNull(),
                        "needs_sign_in": token == nil && apiKey == nil, "upcoming": upcoming,
                        "channel_importance": allowed ? 3 : 0, "battery_optimizations_ignored": true,
                        "now": Date().timeIntervalSince1970 * 1000])
                case "testNow", "scheduleTest":
                    guard await authorized() else { finish(result, method == "testNow" ? false : nil); return }
                    let tests = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("test:") }
                    if tests.count >= 4 {
                        center.removePendingNotificationRequests(withIdentifiers: Array(tests.prefix(tests.count - 3)).map(\.identifier))
                    }
                    let delay = method == "testNow" ? 1 : max(1, args["delay_seconds"] as? Int ?? 10)
                    let at = Date(timeIntervalSinceNow: Double(delay))
                    let content = UNMutableNotificationContent()
                    content.title = args["title"] as? String ?? WidgetStore.text("Test release", "Sortie de test")
                    content.body = args["subtitle"] as? String ?? WidgetStore.text("Test notification", "Notification de test")
                    content.sound = .default
                    let request = UNNotificationRequest(identifier: "test:\(UUID().uuidString)", content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(delay), repeats: false))
                    try await center.add(request)
                    finish(result, method == "testNow" ? true : at.timeIntervalSince1970 * 1000)
                case "cancelTests":
                    let ids = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("test:") }.map(\.identifier)
                    center.removePendingNotificationRequests(withIdentifiers: ids)
                    finish(result, nil)
                case "logs": finish(result, logLines.joined(separator: "\n"))
                case "clearLogs": logLines.removeAll(); finish(result, nil)
                default: finish(result, FlutterMethodNotImplemented)
                }
            } catch { recordNotificationError(error); failure(result, error) }
        }
    }
    func parseInstant(_ value: String?) -> Date? {
        guard var value = value, value.count > 10 else { return nil }
        if !value.hasSuffix("Z") && value.range(of: "[+-][0-9]{2}:?[0-9]{2}$", options: .regularExpression) == nil { value += "Z" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
    func effectiveDate(_ entry: [String: Any]) -> Date? {
        if let instant = parseInstant(entry["exact_at"] as? String) { return instant }
        guard let date = entry["release_date"] as? String else { return nil }
        let parts = date.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return notificationCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: fallbackMinutes / 60, minute: fallbackMinutes % 60))
    }
    private func entries() -> [[String: Any]] {
        guard let data = prefs.data(forKey: "scrobr.ios.entries") else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }
    private func mergeEntries(_ incoming: [[String: Any]], replace: Bool, origin: String) {
        var current = [String: [String: Any]]()
        for entry in entries() {
            guard let id = entry["key"] as? String else { continue }
            if !replace || entry["origin"] as? String != origin { current[id] = entry }
        }
        for var entry in incoming {
            guard let id = entry["key"] as? String, effectiveDate(entry) != nil else { continue }
            entry["origin"] = origin
            current[id] = entry
        }
        let kept = current.values.filter { (effectiveDate($0) ?? .distantPast) > Date(timeIntervalSinceNow: -86400) }
            .sorted { (effectiveDate($0) ?? .distantFuture) < (effectiveDate($1) ?? .distantFuture) }
        prefs.set(try? JSONSerialization.data(withJSONObject: Array(kept.prefix(400))), forKey: "scrobr.ios.entries")
        publishWidget()
    }
    private func reschedule() async throws -> Int {
        // Serialize complete remove/add operations so overlapping calendar updates cannot lose requests.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int, Error>) in
            notificationQueue.async {
                let done = DispatchSemaphore(value: 0)
                Task {
                    do { continuation.resume(returning: try await self.replaceRequests()) }
                    catch { continuation.resume(throwing: error) }
                    done.signal()
                }
                done.wait()
            }
        }
    }
    private func replaceRequests() async throws -> Int {
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { !$0.identifier.hasPrefix("test:") }.map(\.identifier))
        guard notificationsEnabled, await authorized() else { return 0 }
        let now = Date()
        let previous = prefs.dictionary(forKey: "scrobr.ios.lastSchedule") ?? [:]
        let planned = entries().compactMap { entry -> (String, Date, [String: Any])? in
            guard let id = entry["key"] as? String, var at = effectiveDate(entry) else { return nil }
            if at <= now {
                guard parseInstant(entry["exact_at"] as? String) == nil,
                      notificationCalendar.isDate(at, inSameDayAs: now) else { return nil }
                if let old = previous[id] as? [String: Any],
                   old["release"] as? String == entry["release_date"] as? String,
                   let stamp = old["at"] as? Double {
                    guard stamp > now.timeIntervalSince1970 else { return nil }
                    at = Date(timeIntervalSince1970: stamp)
                } else { at = now.addingTimeInterval(2) }
            }
            let movie = entry["media_type"] as? String == "movie"
            guard bool(movie ? "scrobr_notify_movies" : "scrobr_notify_shows", true) else { return nil }
            return (id, at, entry)
        }.sorted { $0.1 < $1.1 }
        // iOS accepts at most 64 pending local notifications; reserve four slots for tests.
        var count = 0
        var schedule = previous
        for (id, at, entry) in planned.prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = entry["title"] as? String ?? "Scrobr"
            content.body = displaySubtitle(entry)
            content.sound = .default
            content.userInfo = ["exact": parseInstant(entry["exact_at"] as? String) != nil, "source": entry["origin"] as? String ?? "app"]
            if let tmdb = entry["show_tmdb_id"] as? NSNumber ?? entry["tmdb_id"] as? NSNumber {
                let kind = entry["media_type"] as? String == "movie" ? "movie" : "show"
                content.userInfo["link"] = "scrobr://\(kind)/\(tmdb)"
            }
            let components = notificationCalendar.dateComponents([.timeZone, .year, .month, .day, .hour, .minute, .second], from: at)
            try await center.add(UNNotificationRequest(identifier: id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
            schedule[id] = ["release": entry["release_date"] as? String ?? "", "at": at.timeIntervalSince1970]
            count += 1
            if !notificationsEnabled {
                center.removeAllPendingNotificationRequests()
                return 0
            }
        }
        let validKeys = Set(entries().compactMap { $0["key"] as? String })
        prefs.set(schedule.filter { validKeys.contains($0.key) }, forKey: "scrobr.ios.lastSchedule")
        log("Scheduled \(count) notifications; pending limit 60 plus test slots")
        return count
    }
    private func scheduled() async -> [[String: Any]] {
        await center.pendingNotificationRequests().map { request in
            var at: Date?
            if let trigger = request.trigger as? UNCalendarNotificationTrigger { at = trigger.nextTriggerDate() }
            if let trigger = request.trigger as? UNTimeIntervalNotificationTrigger { at = trigger.nextTriggerDate() }
            return ["key": request.identifier, "title": request.content.title, "subtitle": request.content.body,
                    "at": at.map { $0.timeIntervalSince1970 * 1000 } ?? 0,
                    "exact": request.content.userInfo["exact"] as? Bool ?? false,
                    "source": request.content.userInfo["source"] as? String ?? "test"]
        }.sorted { ($0["at"] as? Double ?? 0) < ($1["at"] as? Double ?? 0) }
    }
    private func refreshCalendar() async throws {
        guard (try? readSecret("active_token")) != nil || (try? readSecret("active_api_key")) != nil else { return }
        let generation = credentialsGeneration
        var data = try await request("/calendar?days=14")
        var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let calendar = root["calendar"] as? [String: Any] ?? root
        let computed = parseInstant(root["computed_at"] as? String ?? calendar["computed_at"] as? String)
        if computed == nil || Date().timeIntervalSince(computed!) >= 6 * 3600 {
            if let refreshed = try? await request("/calendar/refresh?days=14", method: "POST") {
                data = refreshed
                root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            }
        }
        let payload = root["calendar"] as? [String: Any] ?? root
        let raw = payload["entries"] as? [[String: Any]] ?? []
        let parsed = raw.compactMap { row -> [String: Any]? in
            guard let date = row["air_date"] as? String ?? row["release_date"] as? String, date.count >= 10 else { return nil }
            let movie = row["media_type"] as? String == "movie" || (row["media_type"] == nil && row["show_tmdb_id"] == nil && row["show_tvdb_id"] == nil && row["season_number"] == nil)
            let title = movie ? (row["title"] as? String ?? row["show_title"] as? String) : (row["show_title"] as? String ?? row["title"] as? String)
            guard let title = title, !title.isEmpty else { return nil }
            let slug = title.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            let season = row["season_number"] as? Int
            let episode = row["episode_number"] as? Int
            let show = row["show_tmdb_id"] as? Int ?? row["show_tvdb_id"] as? Int
            let id: String
            if movie { id = "movie:\((row["tmdb_id"] as? Int).map(String.init) ?? String(slug.prefix(80)))" }
            else if let show = show, let season = season, let episode = episode { id = "episode:\(show):\(season):\(episode)" }
            else { id = "episode:\(slug.prefix(80)):\(date.prefix(10)):\(season.map(String.init) ?? "null"):\(episode.map(String.init) ?? "null")" }
            var entry = row
            entry["key"] = id
            entry["media_type"] = movie ? "movie" : "episode"
            entry["title"] = title
            entry["release_date"] = String(date.prefix(10))
            entry["exact_at"] = parseInstant(date) == nil ? nil : date
            entry["subtitle"] = movie ? WidgetStore.text("Movie release", "Sortie du film") : "\(season.map { String(format: "S%02d", $0) } ?? "")\(episode.map { String(format: "E%02d", $0) } ?? "") \(row["episode_name"] as? String ?? WidgetStore.text("New episode", "Nouvel épisode"))"
            return entry
        }
        let partial = (root["failed_fetches"] as? Int ?? payload["failed_fetches"] as? Int ?? 0) > 0
        guard generation == credentialsGeneration else { return }
        mergeEntries(parsed, replace: !partial, origin: "server")
        await enrichEpisodeTimes()
        _ = try await reschedule()
        prefs.set(Date().timeIntervalSince1970 * 1000, forKey: "scrobr.ios.lastSync")
        prefs.removeObject(forKey: "scrobr.ios.notificationError")
        scheduleRefresh()
    }
    private func enrichEpisodeTimes() async {
        guard bool("scrobr_notification_exact", true) else { return }
        var all = entries()
        let horizon = Date(timeIntervalSinceNow: 7 * 86400)
        var cache = prefs.dictionary(forKey: "scrobr.ios.tvmaze") as? [String: [String: Any]] ?? [:]
        var lookups = 0
        for index in all.indices {
            if Task.isCancelled { break }
            guard all[index]["media_type"] as? String == "episode",
                  parseInstant(all[index]["exact_at"] as? String) == nil,
                  let date = effectiveDate(all[index]), date <= horizon,
                  let season = all[index]["season_number"] as? Int,
                  let episode = all[index]["episode_number"] as? Int else { continue }
            do {
                var tvdb = all[index]["show_tvdb_id"] as? Int
                if tvdb == nil, let tmdb = all[index]["show_tmdb_id"] as? Int {
                    let key = "tmdb:\(tmdb)"
                    if let cached = cache[key], let at = cached["at"] as? Double, Date().timeIntervalSince1970 - at < 7 * 86400 {
                        tvdb = cached["id"] as? Int
                    } else if lookups < 20 {
                        lookups += 1
                        let data = try await request("/shows/\(tmdb)")
                        let show = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                        tvdb = show["tvdb_id"] as? Int ?? (show["external_ids"] as? [String: Any])?["tvdb_id"] as? Int
                        cache[key] = ["at": Date().timeIntervalSince1970, "id": tvdb ?? 0]
                    }
                }
                guard let tvdb = tvdb, tvdb > 0 else { continue }
                let key = "tvdb:\(tvdb)"
                var cached = cache[key]
                if cached == nil || Date().timeIntervalSince1970 - (cached?["at"] as? Double ?? 0) >= 86400 {
                    guard lookups < 20 else { continue }
                    lookups += 1
                    let show = try await publicJSON("https://api.tvmaze.com/lookup/shows?thetvdb=\(tvdb)") as? [String: Any] ?? [:]
                    guard let id = show["id"] as? Int else { continue }
                    let webOnly = show["network"] is NSNull && !(show["webChannel"] is NSNull) && show["webChannel"] != nil
                    var times = [String: String]()
                    if !webOnly {
                        let episodes = try await publicJSON("https://api.tvmaze.com/shows/\(id)/episodes") as? [[String: Any]] ?? []
                        for row in episodes {
                            if let season = row["season"] as? Int, let episode = row["number"] as? Int,
                               let stamp = row["airstamp"] as? String, parseInstant(stamp) != nil {
                                times["\(season):\(episode)"] = stamp
                            }
                        }
                    }
                    cached = ["at": Date().timeIntervalSince1970, "times": times]
                    cache[key] = cached
                }
                if let stamp = (cached?["times"] as? [String: String])?["\(season):\(episode)"] {
                    all[index]["exact_at"] = stamp
                    all[index]["exact_source"] = "tvmaze"
                }
            } catch { log("TVmaze lookup unavailable; keeping release-date fallback") }
        }
        // Keep the cache bounded and preserve the source of each existing entry.
        cache = cache.filter { Date().timeIntervalSince1970 - ($0.value["at"] as? Double ?? 0) < 7 * 86400 }
        prefs.set(cache, forKey: "scrobr.ios.tvmaze")
        // An account switch or a newer calendar may have arrived while networking.
        // Only enrich rows that still exist with the same date; never resurrect old rows.
        let resolved = Dictionary(uniqueKeysWithValues: all.compactMap { row -> (String, [String: Any])? in
            guard let id = row["key"] as? String else { return nil }
            return (id, row)
        })
        let current = entries().map { row -> [String: Any] in
            guard let id = row["key"] as? String, let updated = resolved[id],
                  row["release_date"] as? String == updated["release_date"] as? String,
                  parseInstant(row["exact_at"] as? String) == nil,
                  let stamp = updated["exact_at"] as? String else { return row }
            var enriched = row
            enriched["exact_at"] = stamp
            enriched["exact_source"] = updated["exact_source"]
            return enriched
        }
        prefs.set(try? JSONSerialization.data(withJSONObject: current), forKey: "scrobr.ios.entries")
        publishWidget()
    }
    private func publicJSON(_ url: String) async throws -> Any {
        try await Task.sleep(nanoseconds: 350_000_000)
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 15)
        request.setValue("Scrobr-iOS", forHTTPHeaderField: "User-Agent")
        // A separate request carries no Scrob session headers.
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw error("TVmaze unavailable") }
        return try JSONSerialization.jsonObject(with: data)
    }

    private func displaySubtitle(_ entry: [String: Any]) -> String {
        if entry["media_type"] as? String == "movie" {
            return WidgetStore.text("Movie release", "Sortie du film")
        }
        return entry["subtitle"] as? String ?? WidgetStore.text("New release", "Nouvelle sortie")
    }

    private func publishWidget() {
        let releases = entries().compactMap { row -> WidgetRelease? in
            guard let id = row["key"] as? String, let date = effectiveDate(row) else { return nil }
            let movie = row["media_type"] as? String == "movie"
            let tmdb = row["show_tmdb_id"] as? Int ?? row["tmdb_id"] as? Int
            let link = tmdb.map { "scrobr://\(movie ? "movie" : "show")/\($0)" } ?? "scrobr://calendar"
            return WidgetRelease(id: id, title: row["title"] as? String ?? "Scrobr",
                subtitle: displaySubtitle(row), date: date,
                exact: parseInstant(row["exact_at"] as? String) != nil, link: link)
        }
        if !WidgetStore.write(releases) { log("Widget shared group unavailable; keep the extension and App Groups when signing") }
        WidgetCenter.shared.reloadAllTimelines()
    }

}
