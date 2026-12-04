import 'dart:async';
import 'friendly_error.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accent.dart';
import 'accounts.dart';
import 'api.dart';
import 'app_time.dart';
import 'calendar_notification_plan.dart';
import 'calendar_notifications.dart';
import 'fonts.dart';
import 'format.dart';
import 'home_shortcuts.dart';
import 'secure_store.dart';
import 'server_security.dart';
import 'session.dart';
import 'watch_sync.dart';

const _kServer = 'scrobr_server';
const _kToken = 'scrob_token';
const _kApiKey = 'scrob_api_key';
const _kShowLibrary = 'scrobr_show_library';
const _kCalendarDays = 'scrobr_calendar_days';
const _kCalendarNotifications = 'scrobr_calendar_notifications';
const _kNotificationMinutes = 'scrobr_notification_minutes';
const _kNotificationExact = 'scrobr_notification_exact';
const _kNotifyShows = 'scrobr_notify_shows';
const _kNotifyMovies = 'scrobr_notify_movies';
const _kFollowingListIdPrefix = 'scrobr_following_list_id:';
const _kFollowingMirrorPrefix = 'scrobr_following_mirror:';
const _kLegacyFollowingListId = 'scrobr_following_list_id';
const _kLegacyFollowingMirror = 'scrobr_following_mirror';
const _kWatchQueuePrefix = 'scrobr_watch_queue:';
const _kCachedMe = 'scrobr_cached_me:';
const _kCachedSettings = 'scrobr_cached_settings:';
const _kFontId = 'scrobr_font_id';
const _kTimeZone = 'scrobr_time_zone';
const _kHomeShortcuts = 'scrobr_home_shortcuts';
const kFollowingListName = 'Following · Calendar';
const _kFollowingMarker = 'Calendar follows created by Scrobr.';

class AppState extends ChangeNotifier {
  AppState({String? initialServer})
      : server = normalizeOrigin(initialServer ?? '');

  late SharedPreferences _prefs;
  ApiClient? _client;

  String server;
  String? token;
  String? apiKey;
  Map<String, dynamic>? me;
  Map<String, dynamic>? settings;
  bool initialized = false;
  bool showLibraryTab = false;
  bool calendarNotifications = false;
  int calendarNotificationMinutes = defaultCalendarNotificationMinutes;
  bool calendarExactTimes = true;
  bool notifyShows = true;
  bool notifyMovies = true;
  int calendarDays = 21;
  String accentId = defaultAccentId;
  String? accentSolidId;
  String fontId = 'system';
  String? timeZoneId;
  List<String> homeShortcutOrder = [...defaultHomeShortcutIds];
  Set<String> hiddenHomeShortcuts = {};
  final Set<int> _watchedMovieIds = {};
  final List<QueuedWatch> _watchQueue = [];
  final List<QueuedWatch> _watchSending = [];
  List<QueuedWatch> lastWatchBatch = const [];
  DateTime? watchFlushAt;
  DateTime? lastWatchSyncAt;
  String? watchSyncError;
  bool watchSyncing = false;
  Timer? _watchTimer;
  int _watchRetryAttempt = 0;
  AppLifecycleListener? _lifecycle;
  String? sessionError;
  List<SavedAccount> _accounts = const [];
  final Map<String, _ApiCacheEntry> _getCache = {};
  static const _getCacheLimit = 64;

  bool get hasServer => server.isNotEmpty;
  bool get isLoggedIn => token != null || apiKey != null;
  bool get isApiKeyMode => token == null && apiKey != null;
  bool get isAdmin => me?.b('is_admin') ?? false;
  int? get userId => me?.i('id');
  List<SavedAccount> get accounts => List<SavedAccount>.unmodifiable(_accounts);
  String get currentAccountKey => userId == null
      ? '$server|${apiKey ?? token ?? displayName}'
      : '$server|$userId';
  String get displayName =>
      me?.s('display_name') ?? me?.s('username') ?? (isApiKeyMode ? 'API key' : 'Scrob user');
  String? get fontFamily => appFontById(fontId).family;
  String get origin => server;
  String get proxyUrl => hasServer ? '$server/api/proxy' : '';

  ApiClient get client {
    if (!hasServer) {
      throw StateError('No Scrob server configured');
    }
    return _client ??= ApiClient(
      baseUrl: proxyUrl,
      token: token,
      apiKey: apiKey,
    );
  }

  static String normalizeOrigin(String value) {
    var s = value.trim();
    if (s.isEmpty) return '';
    final lower = s.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      s = 'https://$s';
    }
    s = s.replaceAll(RegExp(r'/+$'), '');
    if (s.endsWith('/api/proxy')) {
      s = s.substring(0, s.length - '/api/proxy'.length);
    }
    return s;
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    server = normalizeOrigin(_prefs.getString(_kServer) ?? '');
    showLibraryTab = _prefs.getBool(_kShowLibrary) ?? false;
    calendarNotifications =
        _prefs.getBool(_kCalendarNotifications) ?? false;
    calendarNotificationMinutes = (_prefs.getInt(_kNotificationMinutes) ??
            defaultCalendarNotificationMinutes)
        .clamp(0, 24 * 60 - 1)
        .toInt();
    calendarExactTimes = _prefs.getBool(_kNotificationExact) ?? true;
    notifyShows = _prefs.getBool(_kNotifyShows) ?? true;
    notifyMovies = _prefs.getBool(_kNotifyMovies) ?? true;
    calendarDays = ((_prefs.getInt(_kCalendarDays) ?? 21).clamp(1, 90)).toInt();
    accentId = _prefs.getString(accentPrefKey) ?? defaultAccentId;
    accentSolidId = _prefs.getString(accentSolidPrefKey);
    fontId = appFontById(_prefs.getString(_kFontId)).id;
    final storedZone = _prefs.getString(_kTimeZone);
    timeZoneId = AppTime.isValidZone(storedZone) ? storedZone : null;
    AppTime.initialize(timeZoneId);
    _loadHomeShortcuts();
    applyAccent(accentId);
    applySolidAccent(accentSolidId);
    token = await SecureStore.read('active_token');
    apiKey = await SecureStore.read('active_api_key');
    token ??= _prefs.getString(_kToken);
    apiKey ??= _prefs.getString(_kApiKey);
    _accounts = SavedAccount.decode(_prefs.getString(accountsKey));
    await _migrateCredentialStorage();
    _hydrateCachedSession();
    await _migrateLegacyFollowingPrefs();
    await _loadWatchQueue();
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        if (_watchQueue.isNotEmpty && !watchSyncing) {
          unawaited(flushWatchQueue());
        }
      },
    );
    // Cached prefs/session make the first frame useful immediately. The
    // network refresh runs in the background instead of blocking startup.
    initialized = true;
    notifyListeners();
    if (hasServer && token != null && token!.isNotEmpty) {
      unawaited(_refreshSessionAfterStartup());
    }
  }

  Future<void> _refreshSessionAfterStartup() async {
    try {
      await _loadSession();
      await _rememberCurrentAccount();
      await _loadWatchQueue();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.isUnauthorized && await _sessionIsInvalid()) {
        await _clearCredentials();
      } else {
        sessionError = e.message;
        notifyListeners();
      }
    } catch (e) {
      sessionError = friendlyError(e);
      notifyListeners();
    }
  }

  String get _cachedMeKey => '$_kCachedMe$server';
  String get _cachedSettingsKey => '$_kCachedSettings$server';

  void _hydrateCachedSession() {
    if (!hasServer) return;
    final cachedMe = _prefs.getString(_cachedMeKey);
    if (cachedMe != null && cachedMe.isNotEmpty) {
      try {
        me = asMap(jsonDecode(cachedMe));
      } catch (_) {
        // A corrupt cache must not block the live session.
      }
    }
    final cachedSettings = _prefs.getString(_cachedSettingsKey);
    if (cachedSettings != null && cachedSettings.isNotEmpty) {
      try {
        settings = asMap(jsonDecode(cachedSettings));
      } catch (_) {
        // Keep live settings when they arrive.
      }
    }
  }

  Future<void> _cacheSession() async {
    if (!hasServer) return;
    if (me != null) {
      await _prefs.setString(_cachedMeKey, jsonEncode(me));
    }
    if (settings != null) {
      await _prefs.setString(_cachedSettingsKey, jsonEncode(settings));
    }
  }

  Future<void> _clearCachedSession() async {
    if (!hasServer) return;
    await _prefs.remove(_cachedMeKey);
    await _prefs.remove(_cachedSettingsKey);
  }

  /// Moves legacy plaintext credentials into EncryptedSharedPreferences and
  /// rewrites the saved-account list without secret fields.
  Future<void> _migrateCredentialStorage() async {
    var changed = false;
    if (token != null && token!.isNotEmpty) {
      if (await SecureStore.write('active_token', token)) {
        await _prefs.remove(_kToken);
        changed = true;
      }
    }
    if (apiKey != null && apiKey!.isNotEmpty) {
      if (await SecureStore.write('active_api_key', apiKey)) {
        await _prefs.remove(_kApiKey);
        changed = true;
      }
    }
    var secretsMoved = true;
    for (final account in _accounts) {
      if (account.token != null && account.token!.isNotEmpty) {
        secretsMoved = await SecureStore.write(
              'account_token:${account.key}',
              account.token,
            ) &&
            secretsMoved;
        changed = true;
      }
      if (account.apiKey != null && account.apiKey!.isNotEmpty) {
        secretsMoved = await SecureStore.write(
              'account_api_key:${account.key}',
              account.apiKey,
            ) &&
            secretsMoved;
        changed = true;
      }
    }
    if (changed && secretsMoved) {
      _accounts = [for (final account in _accounts) account.withoutSecrets()];
      await _prefs.setString(accountsKey, SavedAccount.encode(_accounts));
    }
  }

  String _accountTokenKey(String accountKey) => 'account_token:$accountKey';
  String _accountApiKeyKey(String accountKey) => 'account_api_key:$accountKey';

  void _assertServerAllowed() {
    if (server.startsWith('http://') && !isPrivateHttpHost(server)) {
      throw ApiException(
        0,
        insecureServerHint(server) ?? 'HTTPS is required for this server.',
      );
    }
  }

  Future<void> _loadSession() async {
    _assertServerAllowed();
    sessionError = null;
    me = asMap(await client.get('/auth/me'));
    try {
      settings = asMap(await client.get('/auth/settings'));
    } catch (_) {
      // Keep cached settings when the server cannot answer right now.
    }
    await _cacheSession();
  }

  Future<Map<String, dynamic>> login(
    String username,
    String password, {
    bool remember = false,
  }) async {
    _assertServerAllowed();
    final result = asMap(await ApiClient(baseUrl: proxyUrl).postForm(
      '/auth/login',
      {
        'username': username.trim(),
        'password': password,
        'remember': remember,
      },
    ));
    if (result['requires_2fa'] == true) return result;
    await _applyToken(result.s('access_token')!);
    return result;
  }

  Future<Map<String, dynamic>> completeTwoFactor(
    String tempToken,
    String code,
  ) async {
    final result = asMap(await ApiClient(baseUrl: proxyUrl).post(
      '/auth/2fa/verify-login',
      {'temp_token': tempToken, 'code': code.trim()},
    ));
    await _applyToken(result.s('access_token')!);
    return result;
  }

  Future<void> _applyToken(String value) async {
    token = value;
    apiKey = null;
    _client = null;
    await SecureStore.write('active_token', value);
    await SecureStore.delete('active_api_key');
    await _prefs.remove(_kToken);
    await _prefs.remove(_kApiKey);
    await _loadSession();
    await _rememberCurrentAccount();
    await _loadWatchQueue();
    notifyListeners();
  }

  Future<void> loginWithApiKey(String key) async {
    _assertServerAllowed();
    final value = key.trim();
    final check = ApiClient(baseUrl: proxyUrl, apiKey: value);
    await check.get('/history', {'page': 1, 'page_size': 1});
    await _clearCredentials(notify: false);
    apiKey = value;
    await SecureStore.write('active_api_key', value);
    await SecureStore.delete('active_token');
    await _prefs.remove(_kApiKey);
    _client = null;
    try {
      await _loadSession();
    } catch (_) {
      // The profile is optional in API-key mode.
    }
    await _rememberCurrentAccount();
    await _loadWatchQueue();
    notifyListeners();
  }

  Future<void> refresh() async {
    if (token == null) return;
    try {
      await _loadSession();
      await _rememberCurrentAccount();
    } on ApiException catch (e) {
      sessionError = e.message;
      if (e.isUnauthorized) await _clearCredentials(notify: false);
    } catch (e) {
      sessionError = friendlyError(e);
    }
    notifyListeners();
  }

  Future<void> logout() async {
    await _forgetCurrentAccount();
    await _clearCachedSession();
    await _clearCredentials(keepWatchQueue: false);
  }

  Future<void> addAccount() async {
    await _rememberCurrentAccount();
    await _clearCredentials();
  }

  Future<void> switchAccount(SavedAccount account) async {
    if (account.key == currentAccountKey) return;
    final previousServer = server;
    final previousToken = token;
    final previousApiKey = apiKey;
    final previousMe = me;
    final previousSettings = settings;
    final nextToken = await SecureStore.read(_accountTokenKey(account.key)) ??
        account.token;
    final nextApiKey = await SecureStore.read(_accountApiKeyKey(account.key)) ??
        account.apiKey;

    await _clearCredentials(notify: false);
    server = normalizeOrigin(account.server);
    token = nextToken;
    apiKey = nextApiKey;
    _client = null;
    await _prefs.setString(_kServer, server);
    await SecureStore.write('active_token', nextToken);
    await SecureStore.write('active_api_key', nextApiKey);
    try {
      await _loadSession();
      await _rememberCurrentAccount();
      await _loadWatchQueue();
      notifyListeners();
    } catch (e) {
      server = previousServer;
      token = previousToken;
      apiKey = previousApiKey;
      me = previousMe;
      settings = previousSettings;
      _client = null;
      await _prefs.setString(_kServer, server);
      await SecureStore.write('active_token', previousToken);
      await SecureStore.write('active_api_key', previousApiKey);
      await _loadWatchQueue();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _rememberCurrentAccount() async {
    if (!hasServer || (token == null && apiKey == null)) return;
    final account = SavedAccount(
      server: server,
      name: displayName,
      userId: userId,
      token: token,
      apiKey: apiKey,
      avatarUrl: me?.s('avatar_url'),
    );
    final next = [..._accounts];
    final index = next.indexWhere((item) => item.key == account.key);
    if (index >= 0) {
      next[index] = account;
    } else {
      next.add(account);
    }
    _accounts = next;
    await _prefs.setString(accountsKey, SavedAccount.encode(next));
    await SecureStore.write(_accountTokenKey(account.key), token);
    await SecureStore.write(_accountApiKeyKey(account.key), apiKey);
  }

  Future<void> _forgetCurrentAccount() async {
    final current = currentAccountKey;
    final next = _accounts
        .where((account) => account.key != current)
        .toList();
    if (next.length == _accounts.length) return;
    await SecureStore.delete(_accountTokenKey(current));
    await SecureStore.delete(_accountApiKeyKey(current));
    _accounts = next;
    await _prefs.setString(accountsKey, SavedAccount.encode(next));
  }

  Future<void> _clearCredentials({
    bool notify = true,
    bool keepWatchQueue = true,
  }) async {
    if (keepWatchQueue) {
      await _persistWatchQueue();
    } else {
      await _prefs.remove(_watchQueueKey);
    }
    token = null;
    apiKey = null;
    me = null;
    settings = null;
    sessionError = null;
    _client = null;
    _followingListId = null;
    _followingItems = null;
    await SecureStore.delete('active_token');
    await SecureStore.delete('active_api_key');
    await _prefs.remove(_kToken);
    await _prefs.remove(_kApiKey);
    _watchedMovieIds.clear();
    _clearWatchQueue();
    _clearGetCache();
    if (notify) notifyListeners();
  }

  Future<void> setServer(String value) async {
    final next = normalizeOrigin(value);
    if (next.isEmpty || next == server) return;
    await _clearCredentials(notify: false);
    server = next;
    await _prefs.setString(_kServer, next);
    notifyListeners();
  }

  Future<void> setShowLibraryTab(bool value) async {
    showLibraryTab = value;
    await _prefs.setBool(_kShowLibrary, value);
    notifyListeners();
  }

  Future<void> setCalendarDays(int value) async {
    calendarDays = value.clamp(1, 90).toInt();
    await _prefs.setInt(_kCalendarDays, calendarDays);
    notifyListeners();
  }

  bool isMovieWatched(int tmdbId) => _watchedMovieIds.contains(tmdbId);

  List<QueuedWatch> get watchQueue => List.unmodifiable(_watchQueue);
  List<QueuedWatch> get watchSending => List.unmodifiable(_watchSending);
  int get watchPendingCount => _watchQueue.length + _watchSending.length;

  String get _watchQueueKey => '$_kWatchQueuePrefix$currentAccountKey';

  String _watchQueueKeyFor(String accountKey) => '$_kWatchQueuePrefix$accountKey';

  /// Optimistically queues one watched episode/movie. The first queue item
  /// starts a 5-second idle timer; each later item restarts it. The queue is
  /// persisted per account so a force-close cannot lose it.
  bool queueWatch(Map<String, dynamic> media) {
    final key = watchKeyFor(media);
    final body = watchBodyFor(media);
    if (key == null || body == null) return false;
    if (_watchQueue.any((action) => action.key == key) ||
        _watchSending.any((action) => action.key == key)) {
      return true;
    }
    _watchQueue.add(
      QueuedWatch(key: key, label: watchLabelFor(media), body: body),
    );
    HapticFeedback.selectionClick();
    unawaited(_persistWatchQueue());
    _scheduleWatchFlush();
    notifyListeners();
    return true;
  }

  /// Removes a not-yet-sent watch from the queue (the Undo path). Returns
  /// false when it is no longer queued, i.e. it is already being sent or has
  /// been synced, so the caller can say so instead of pretending it worked.
  bool unqueueWatch(String key) {
    final index = _watchQueue.indexWhere((action) => action.key == key);
    if (index < 0) return false;
    _watchQueue.removeAt(index);
    HapticFeedback.lightImpact();
    unawaited(_persistWatchQueue());
    if (_watchQueue.isEmpty) {
      _watchTimer?.cancel();
      _watchTimer = null;
      watchFlushAt = null;
    }
    notifyListeners();
    return true;
  }

  Future<void> _persistWatchQueue({String? accountKey}) async {
    final target = accountKey ?? currentAccountKey;
    final all = <QueuedWatch>[..._watchSending, ..._watchQueue];
    final key = _watchQueueKeyFor(target);
    if (all.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setString(
      key,
      jsonEncode([for (final action in all) action.toJson()]),
    );
  }

  Future<void> _loadWatchQueue() async {
    _watchTimer?.cancel();
    _watchTimer = null;
    _watchQueue.clear();
    _watchSending.clear();
    _watchQueue.addAll(_readQueueFor(currentAccountKey));
    if (_watchQueue.isNotEmpty) _scheduleWatchFlush();
  }

  List<QueuedWatch> _readQueueFor(String accountKey) {
    final raw = _prefs.getString(_watchQueueKeyFor(accountKey));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final actions = <QueuedWatch>[];
      for (final item in asMaps(jsonDecode(raw))) {
        final action = QueuedWatch.fromJson(item);
        if (action != null) actions.add(action);
      }
      return actions;
    } catch (_) {
      // A corrupt queue should not block startup.
      return const [];
    }
  }

  Duration _nextWatchRetryDelay() {
    final exponent = _watchRetryAttempt.clamp(0, 6);
    _watchRetryAttempt++;
    final seconds = (5 * (1 << exponent)).clamp(5, 300);
    return Duration(seconds: seconds);
  }

  void _scheduleWatchFlush({Duration delay = const Duration(seconds: 5)}) {
    _watchTimer?.cancel();
    watchFlushAt = DateTime.now().add(delay);
    _watchTimer = Timer(delay, () {
      unawaited(flushWatchQueue());
    });
  }

  Future<void> flushWatchQueue() async {
    if (watchSyncing) return;
    _watchTimer?.cancel();
    _watchTimer = null;
    watchFlushAt = null;
    if (_watchQueue.isEmpty) {
      notifyListeners();
      return;
    }
    final epoch = currentAccountKey;
    final batch = List<QueuedWatch>.of(_watchQueue);
    _watchQueue.clear();
    _watchSending.addAll(batch);
    watchSyncing = true;
    watchSyncError = null;
    notifyListeners();
    unawaited(_persistWatchQueue(accountKey: epoch));

    final failed = <QueuedWatch>[];
    var sent = 0;
    for (var i = 0; i < batch.length; i++) {
      final action = batch[i];
      try {
        await client.post('/history', action.body);
        sent++;
        _watchSending.remove(action);
        unawaited(_persistWatchQueue(accountKey: epoch));
        notifyListeners();
      } catch (e) {
        watchSyncError = friendlyError(e);
        failed.addAll(batch.sublist(i));
        break;
      }
    }
    _watchSending.clear();
    watchSyncing = false;
    lastWatchBatch = batch;
    lastWatchSyncAt = DateTime.now();

    // The account changed while the request was in flight. Put the failed
    // actions back under the account that owned them, never into B's queue.
    if (currentAccountKey != epoch) {
      await _persistQueueFor(epoch, failed);
      notifyListeners();
      return;
    }

    _watchQueue.insertAll(0, failed);
    if (_watchQueue.isNotEmpty) {
      if (failed.isNotEmpty) {
        _scheduleWatchFlush(delay: _nextWatchRetryDelay());
      } else {
        _watchRetryAttempt = 0;
        _scheduleWatchFlush();
      }
    } else {
      _watchRetryAttempt = 0;
    }
    await _persistWatchQueue();
    notifyListeners();
    if (sent > 0) bumpHistory();
  }

  Future<void> _persistQueueFor(String accountKey, List<QueuedWatch> actions) async {
    final key = _watchQueueKeyFor(accountKey);
    final merged = <String, QueuedWatch>{
      for (final action in _readQueueFor(accountKey)) action.key: action,
      for (final action in actions) action.key: action,
    };
    if (merged.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setString(
      key,
      jsonEncode([for (final action in merged.values) action.toJson()]),
    );
  }

  void _clearWatchQueue() {
    _watchTimer?.cancel();
    _watchTimer = null;
    _watchQueue.clear();
    _watchSending.clear();
    lastWatchBatch = const [];
    watchFlushAt = null;
    lastWatchSyncAt = null;
    watchSyncError = null;
    watchSyncing = false;
    _watchRetryAttempt = 0;
  }

  /// Flush pending watches when the app returns to the foreground.
  Future<void> resumeWatchQueue() async {
    if (_watchQueue.isEmpty || watchSyncing) return;
    await flushWatchQueue();
  }

  void noteMovieWatched(int tmdbId, bool watched) {
    if (watched) {
      _watchedMovieIds.add(tmdbId);
    } else {
      _watchedMovieIds.remove(tmdbId);
    }
  }

  Future<bool> setCalendarNotifications(bool enabled) async {
    calendarNotifications = enabled;
    await _prefs.setBool(_kCalendarNotifications, enabled);
    var granted = false;
    try {
      granted = await CalendarNotifications.setEnabled(enabled);
    } catch (error) {
      CalendarNotificationDebugLog.add(
        'settings',
        'setEnabled failed: $error',
        level: 'ERROR',
      );
    }
    if (enabled) {
      // Schedule whatever is already stored immediately, without waiting for
      // the next six-hour background refresh.
      await CalendarNotifications.reschedule();
    }
    notifyListeners();
    return granted;
  }

  /// Time of day used for releases that only have a date. Default 09:00.
  Future<void> setCalendarNotificationMinutes(int minutes) async {
    final value = minutes.clamp(0, 24 * 60 - 1).toInt();
    calendarNotificationMinutes = value;
    await _prefs.setInt(_kNotificationMinutes, value);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  /// When on, the background worker asks TVmaze for exact episode air times.
  Future<void> setNotifyShows(bool enabled) async {
    notifyShows = enabled;
    await _prefs.setBool(_kNotifyShows, enabled);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  Future<void> setNotifyMovies(bool enabled) async {
    notifyMovies = enabled;
    await _prefs.setBool(_kNotifyMovies, enabled);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  Future<void> setCalendarExactTimes(bool enabled) async {
    calendarExactTimes = enabled;
    await _prefs.setBool(_kNotificationExact, enabled);
    await CalendarNotifications.reschedule();
    if (enabled) await CalendarNotifications.runSyncNow();
    notifyListeners();
  }

  Future<void> setAccent(String id) async {
    accentId = accentById(id).id;
    applyAccent(accentId);
    await _prefs.setString(accentPrefKey, accentId);
    notifyListeners();
  }

  Future<void> setFont(String id) async {
    fontId = appFontById(id).id;
    await _prefs.setString(_kFontId, fontId);
    notifyListeners();
  }

  Future<void> setTimeZone(String? id) async {
    timeZoneId = AppTime.isValidZone(id) ? id : null;
    AppTime.initialize(timeZoneId);
    if (timeZoneId == null) {
      await _prefs.remove(_kTimeZone);
    } else {
      await _prefs.setString(_kTimeZone, timeZoneId!);
    }
    notifyListeners();
  }

  void _loadHomeShortcuts() {
    final raw = _prefs.getString(_kHomeShortcuts);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = asMap(jsonDecode(raw));
      homeShortcutOrder = normalizeHomeShortcutOrder(data['order']);
      hiddenHomeShortcuts = normalizeHiddenHomeShortcuts(data['hidden']);
    } catch (_) {
      // Keep the defaults if a stored value is malformed.
    }
  }

  String? listSortFor(int listId) =>
      _prefs.getString(_listSortKey(listId));

  Future<void> setListSortFor(int listId, String sortId) async {
    await _prefs.setString(_listSortKey(listId), sortId);
  }

  String _listSortKey(int listId) =>
      'scrobr_list_sort:${server}|${userId ?? 'anon'}:$listId';

  Future<void> saveHomeShortcuts(
    List<String> order,
    Set<String> hidden,
  ) async {
    homeShortcutOrder = normalizeHomeShortcutOrder(order);
    hiddenHomeShortcuts = normalizeHiddenHomeShortcuts(hidden);
    await _prefs.setString(
      _kHomeShortcuts,
      jsonEncode({
        'order': homeShortcutOrder,
        'hidden': hiddenHomeShortcuts.toList(),
      }),
    );
    notifyListeners();
  }

  Future<void> setSolidAccent(String? id) async {
    accentSolidId = id == null ? null : accentById(id).id;
    applySolidAccent(accentSolidId);
    if (accentSolidId == null) {
      await _prefs.remove(accentSolidPrefKey);
    } else {
      await _prefs.setString(accentSolidPrefKey, accentSolidId!);
    }
    notifyListeners();
  }

  int? _followingListId;
  List<Map<String, dynamic>>? _followingItems;
  Future<bool>? _renewingSession;

  bool _isFollowingList(Map<String, dynamic> list) =>
      (list.s('description') ?? '').contains(_kFollowingMarker);

  String get _followingListKey => '$_kFollowingListIdPrefix$currentAccountKey';
  String get _followingMirrorKey =>
      '$_kFollowingMirrorPrefix$currentAccountKey';

  Future<void> _migrateLegacyFollowingPrefs() async {
    final legacyId = _prefs.getInt(_kLegacyFollowingListId);
    if (legacyId != null && !_prefs.containsKey(_followingListKey)) {
      await _prefs.setInt(_followingListKey, legacyId);
      await _prefs.remove(_kLegacyFollowingListId);
    }
    final legacyMirror = _prefs.getString(_kLegacyFollowingMirror);
    if (legacyMirror != null &&
        legacyMirror.isNotEmpty &&
        !_prefs.containsKey(_followingMirrorKey)) {
      await _prefs.setString(_followingMirrorKey, legacyMirror);
      await _prefs.remove(_kLegacyFollowingMirror);
    }
  }

  Future<int> ensureFollowingList() async {
    if (_followingListId != null) return _followingListId!;

    final stored = _prefs.getInt(_followingListKey);
    if (stored != null && await _useFollowingList(stored)) {
      return stored;
    }

    final lists = asMap(await get('/lists')).maps('lists');
    for (final list in lists) {
      if (!_isFollowingList(list)) continue;
      final id = list.i('id');
      if (id != null && await _useFollowingList(id)) return id;
    }

    final created = asMap(await post('/lists', {
      'name': kFollowingListName,
      'description': _kFollowingMarker,
      'privacy_level': 'private',
    }));
    final id = created.i('id');
    if (id == null) {
      throw ApiException(0, 'Could not create the Following list');
    }
    _followingListId = id;
    await _prefs.setInt(_followingListKey, id);
    await _restoreFollowingMirror(id);
    return id;
  }

  Future<void> _restoreFollowingMirror(int id) async {
    final raw = _prefs.getString(_followingMirrorKey) ??
        _prefs.getString(_kLegacyFollowingMirror);
    if (raw == null || raw.isEmpty) return;
    try {
      for (final media in asMaps(jsonDecode(raw))) {
        final tmdbId = media.i('tmdb_id');
        final type = media.s('type');
        if (tmdbId == null || type == null) continue;
        try {
          await post('/lists/$id/items', {
            'tmdb_id': tmdbId,
            'media_type': type,
          });
        } catch (_) {
          // One stale item must not block the rest of the restore.
        }
      }
    } catch (_) {
      // Ignore a corrupt mirror; the list itself is still usable.
    }
  }

  Future<bool> _useFollowingList(int id) async {
    try {
      final list = asMap(await get('/lists/$id'));
      if (list.i('id') == null) return false;
      if (list.s('privacy_level') != 'private') {
        await patch('/lists/$id', {
          'name': list.s('name'),
          'description': list.s('description'),
          'privacy_level': 'private',
        });
      }
      _followingListId = id;
      await _prefs.setInt(_followingListKey, id);
      return true;
    } on ApiException catch (e) {
      if (e.status == 404) return false;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> followingItems({
    bool refresh = false,
  }) async {
    if (!refresh && _followingItems != null) return _followingItems!;
    final id = await ensureFollowingList();
    try {
      final list = asMap(await get('/lists/$id'));
      final items = list.maps('items');
      _followingItems = items;
      final media = items.map((item) => asMap(item['media'])).toList();
      await _prefs.setString(_followingMirrorKey, jsonEncode(media));
      return items;
    } catch (_) {
      final raw = _prefs.getString(_followingMirrorKey) ??
          _prefs.getString(_kLegacyFollowingMirror);
      if (raw != null && raw.isNotEmpty) {
        try {
          return asMaps(jsonDecode(raw))
              .map((media) => <String, dynamic>{'media': media})
              .toList();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<bool> isFollowing(String type, int tmdbId) async {
    final items = await followingItems();
    return items.any((item) {
      final media = asMap(item['media']);
      return media.s('type') == type && media.i('tmdb_id') == tmdbId;
    });
  }

  Future<bool> toggleFollowing(String type, int tmdbId) async {
    final listId = await ensureFollowingList();
    final items = await followingItems(refresh: true);
    Map<String, dynamic>? existing;
    for (final item in items) {
      final media = asMap(item['media']);
      if (media.s('type') == type && media.i('tmdb_id') == tmdbId) {
        existing = item;
        break;
      }
    }

    if (existing != null) {
      final itemId = existing.i('id');
      if (itemId != null) {
        await delete('/lists/$listId/items/$itemId');
      }
    } else {
      await post('/lists/$listId/items', {
        'tmdb_id': tmdbId,
        'media_type': type,
      });
    }

    _followingItems = null;
    bumpFollowing();
    final updated = await followingItems(refresh: true);
    return updated.any((item) {
      final media = asMap(item['media']);
      return media.s('type') == type && media.i('tmdb_id') == tmdbId;
    });
  }

  /// Checks that the URL points at a live Scrob API before it is saved.
  static Future<String> verifyServer(String value) async {
    final origin = normalizeOrigin(value);
    if (origin.isEmpty) {
      throw ApiException(0, 'Enter your server URL');
    }
    if (origin.startsWith('http://') && !isPrivateHttpHost(origin)) {
      throw ApiException(
        0,
        insecureServerHint(origin) ?? 'HTTPS is required for this server.',
      );
    }
    final api = ApiClient(baseUrl: '$origin/api/proxy');
    Map<String, dynamic> data;
    try {
      data = asMap(await api.get('/auth/has-users'));
    } on ApiException catch (e) {
      if (e.status == 401 || e.status == 404) {
        throw ApiException(e.status, 'No Scrob server found at $origin');
      }
      throw ApiException(
        e.status,
        'Could not connect to $origin: ${e.message}',
      );
    } catch (_) {
      throw ApiException(0, 'Could not connect to $origin');
    }
    if (!data.containsKey('has_users')) {
      throw ApiException(0, 'That URL is not a Scrob server.');
    }
    return origin;
  }

  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    final key = '$path|${query == null ? '' : jsonEncode(query)}';
    if (cacheTtl != null) {
      final cached = _getCache[key];
      if (cached != null &&
          DateTime.now().difference(cached.at) < cacheTtl) {
        return cached.data;
      }
      final persisted = _prefs.getString(_persistedCacheKey(key));
      if (persisted != null && persisted.isNotEmpty) {
        try {
          final stored = asMap(jsonDecode(persisted));
          final at = DateTime.fromMillisecondsSinceEpoch(
            asInt(stored['at']) ?? 0,
          );
          if (DateTime.now().difference(at) < cacheTtl) {
            final data = stored['data'];
            _getCache[key] = _ApiCacheEntry(data, at);
            return data;
          }
        } catch (_) {
          // A corrupt cached feed falls through to the network.
        }
      }
    }
    final data = await _guard(() => client.get(path, query));
    if (cacheTtl != null) {
      final now = DateTime.now();
      if (_getCache.length >= _getCacheLimit) {
        _getCache.remove(_getCache.keys.first);
      }
      _getCache[key] = _ApiCacheEntry(data, now);
      try {
        await _prefs.setString(
          _persistedCacheKey(key),
          jsonEncode({'at': now.millisecondsSinceEpoch, 'data': data}),
        );
      } catch (_) {
        // Feed caching is best-effort.
      }
    }
    return data;
  }

  String _persistedCacheKey(String key) =>
      'scrobr_get_cache:$currentAccountKey:$key';

  void _clearGetCache() {
    _getCache.clear();
    for (final key in _prefs.getKeys().toList()) {
      if (key.startsWith('scrobr_get_cache:')) {
        unawaited(_prefs.remove(key));
      }
    }
  }

  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.post(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.patch(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> put(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.put(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    final result = await _guard(() => client.delete(path, query));
    _clearGetCache();
    return result;
  }

  Future<Uint8List> getBytes(
    String path, [
    Map<String, dynamic>? query,
  ]) async =>
      await _guard(() => client.getBytes(path, query)) as Uint8List;

  Future<dynamic> postMultipart(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    Map<String, String> fields = const {},
    String? mimeType,
  }) =>
      _guard(() => client.postMultipart(
            path,
            field: field,
            bytes: bytes,
            filename: filename,
            fields: fields,
            mimeType: mimeType,
          ));

  Future<bool> _renewSession() {
    final existing = _renewingSession;
    if (existing != null) return existing;
    final future = _doRenewSession();
    _renewingSession = future;
    future.whenComplete(() {
      if (identical(_renewingSession, future)) _renewingSession = null;
    });
    return future;
  }

  Future<bool> _doRenewSession() async {
    if (token == null || token!.isEmpty) return false;
    try {
      final oldClient = _client ??
          ApiClient(baseUrl: proxyUrl, token: token, apiKey: apiKey);
      final next = await renewSessionToken(oldClient);
      if (next == null) return false;
      token = next;
      _client = ApiClient(baseUrl: proxyUrl, token: next);
      await SecureStore.write('active_token', next);
      await _rememberCurrentAccount();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A 401 from one route does not prove the whole session is gone (a route
  /// can be permission-gated or an API key can be limited). Confirm against
  /// `/auth/me` before wiping credentials and the pending watch queue.
  Future<bool> _sessionIsInvalid() async {
    if (token == null || token!.isEmpty) return false;
    try {
      await client.get('/auth/me');
      return false;
    } on ApiException catch (error) {
      return error.isUnauthorized;
    } catch (_) {
      // A network failure is not evidence that the session expired.
      return false;
    }
  }

  Future<dynamic> _guard(Future<dynamic> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      if (e.isUnauthorized && token != null) {
        final renewed = await _renewSession();
        if (renewed) {
          try {
            return await request();
          } on ApiException catch (retryError) {
            if (retryError.isUnauthorized && await _sessionIsInvalid()) {
              await _clearCredentials();
            }
            rethrow;
          }
        }
        if (await _sessionIsInvalid()) {
          await _clearCredentials();
        }
      }
      rethrow;
    }
  }

  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    try {
      return await get(path, query, cacheTtl);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateSettings(Map<String, dynamic> patch) async {
    final result = await this.patch('/auth/settings', patch);
    settings = asMap(result);
    notifyListeners();
  }

  Future<void> updateProfile(Map<String, dynamic> patch) async {
    await this.patch('/profile/me', patch);
    await refresh();
  }

  int avatarVersion = 0;
  int historyRevision = 0;
  int followingRevision = 0;
  int listRevision = 0;

  void bumpHistory() {
    historyRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpFollowing() {
    followingRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpLists() {
    listRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpAvatar() {
    avatarVersion++;
    notifyListeners();
  }

  String? imageUrl(String? path, {String size = 'w500'}) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('/')) {
      var url = '$proxyUrl$path';
      if (path.contains('/profile/avatar/')) {
        url = '$url${url.contains('?') ? '&' : '?'}v=$avatarVersion';
      }
      return url;
    }
    // The image proxy accepts a JWT, not an API key. In API-key mode use the
    // public TMDB/TVDB URL directly so covers still render.
    if (apiKey != null && apiKey!.isNotEmpty && token == null) {
      if (path.startsWith('http://') || path.startsWith('https://')) {
        return path;
      }
    }
    final tmdb =
        RegExp(r'image\.tmdb\.org/t/p/[^/]+(/.*)$').firstMatch(path);
    if (tmdb != null) return '$proxyUrl/media/image/$size${tmdb.group(1)}';
    final tvdb = RegExp(r'artworks\.thetvdb\.com(/.*)$').firstMatch(path);
    if (tvdb != null) return '$proxyUrl/media/image/tvdb${tvdb.group(1)}';
    return path;
  }

  /// Public fallback for a proxied poster URL, used only when the
  /// authenticated image proxy fails. TMDB artwork is public.
  String? directImageUrl(String? url) {
    if (url == null) return null;
    final tmdb = RegExp(
      r'/api/proxy/media/image/(w\d+|original)/(.+)$',
    ).firstMatch(url);
    if (tmdb != null) {
      return 'https://image.tmdb.org/t/p/${tmdb.group(1)}/${tmdb.group(2)}';
    }
    final tvdb = RegExp(
      r'/api/proxy/media/image/tvdb(/.*)$',
    ).firstMatch(url);
    if (tvdb != null) {
      return 'https://artworks.thetvdb.com${tvdb.group(1)}';
    }
    return null;
  }

  /// Headers for own-proxy images. The media-image endpoint requires a JWT
  /// even though posters contain no private data. Dart's HttpClient strips
  /// Authorization/Cookie on cross-origin redirects, so the header cannot leak
  /// when the proxy 302s to image.tmdb.org.
  Map<String, String>? imageHeaders(String? url) {
    if (!hasServer || url == null || !url.startsWith(proxyUrl)) return null;
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'X-Api-Key': (apiKey != null && apiKey!.isNotEmpty)
          ? apiKey!
          : ApiClient.proxyGateKey,
    };
  }
}

class _ApiCacheEntry {
  const _ApiCacheEntry(this.data, this.at);

  final dynamic data;
  final DateTime at;
}

class ScrobScope extends InheritedNotifier<AppState> {
  const ScrobScope({
    required AppState super.notifier,
    required super.child,
    super.key,
  });

  /// Rebuilds the caller when any app state changes. Use in `build`.
  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ScrobScope>();
    assert(scope != null, 'ScrobScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Reads the current state without subscribing the caller. Use in tap
  /// handlers, timers and one-shot async work to avoid needless rebuilds.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ScrobScope>();
    assert(scope != null, 'ScrobScope is missing above this widget');
    return scope!.notifier!;
  }
}
