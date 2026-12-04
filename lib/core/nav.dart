import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/about_screen.dart';
import '../screens/browse_screen.dart';
import '../screens/calendar_screen.dart';
import '../screens/episode_screen.dart';
import '../screens/explore_screen.dart';
import '../screens/history_screen.dart';
import '../screens/list_detail_screen.dart';
import '../screens/lists_screen.dart';
import '../screens/login_screen.dart';
import '../screens/movie_screen.dart';
import '../screens/person_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/show_screen.dart';
import '../screens/stats_screen.dart';
import '../screens/studio_screen.dart';
import 'format.dart';
import 'app_state.dart';

Future<T?> pushScreen<T>(BuildContext context, Widget screen) {
  return Navigator.of(context).push<T>(
    MaterialPageRoute(builder: (_) => screen),
  );
}

void openMedia(BuildContext context, Map<String, dynamic> item) {
  final type = item.s('type') ?? item.s('media_type');
  final tmdb = item.i('tmdb_id');
  final tvdb = item.i('tvdb_id');
  if (tmdb == null && tvdb != null) {
    final app = ScrobScope.read(context);
    final path = switch (type) {
      'episode' => '/show/tvdb/${item.i('show_tvdb_id') ?? tvdb}',
      'person' || 'collection' => null,
      _ => '/show/tvdb/$tvdb',
    };
    if (path != null) {
      launchUrl(
        Uri.parse('${app.server}$path'),
        mode: LaunchMode.externalApplication,
      );
      return;
    }
  }
  switch (type) {
    case 'movie':
      if (tmdb != null) pushScreen(context, MovieScreen(tmdbId: tmdb));
    case 'series':
    case 'show':
      if (tmdb != null) pushScreen(context, ShowScreen(tmdbId: tmdb));
    case 'episode':
      final show = item.i('show_tmdb_id');
      final season = item.i('season_number');
      final episode = item.i('episode_number');
      if (show != null && season != null && episode != null) {
        pushScreen(
          context,
          EpisodeScreen(
            showTmdbId: show,
            seasonNumber: season,
            episodeNumber: episode,
          ),
        );
      }
    case 'person':
      if (tmdb != null) pushScreen(context, PersonScreen(personId: tmdb));
    case 'collection':
      if (tmdb != null) {
        pushScreen(context, BrowseScreen.collection(tmdb));
      }
    default:
      if (tmdb != null) {
        pushScreen(context, MovieScreen(tmdbId: tmdb));
      }
  }
}

void openShow(BuildContext context, int tmdbId) =>
    pushScreen(context, ShowScreen(tmdbId: tmdbId));

void openMovie(BuildContext context, int tmdbId) =>
    pushScreen(context, MovieScreen(tmdbId: tmdbId));

void openPerson(BuildContext context, int personId) =>
    pushScreen(context, PersonScreen(personId: personId));

void openList(BuildContext context, int id) =>
    pushScreen(context, ListDetailScreen(listId: id));

void openLists(BuildContext context) => pushScreen(context, const ListsScreen());

void openProfile(BuildContext context, int userId) =>
    pushScreen(context, ProfileScreen(userId: userId));

void openStats(BuildContext context, int userId) =>
    pushScreen(context, StatsScreen(userId: userId));

void openHistory(BuildContext context) =>
    pushScreen(context, const HistoryScreen());

void openCalendar(BuildContext context) =>
    pushScreen(context, const CalendarScreen());

void openStudio(
  BuildContext context,
  int id, {
  required bool isNetwork,
}) =>
    pushScreen(
      context,
      StudioScreen(id: id, isNetwork: isNetwork),
    );

Future<void> openSearch(BuildContext context, {String type = 'movie'}) async {
  await pushScreen(context, SearchScreen(initialType: type));
}

/// Clears the session and returns to the root route, where the login screen
/// replaces the authenticated shell.
Future<void> signOut(BuildContext context) async {
  final app = ScrobScope.read(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  await app.logout();
  // Capture the navigator before logout: the rebuild can dispose the calling
  // route's context, which previously skipped this pop and left Settings open.
  navigator.popUntil((route) => route.isFirst);
}

void openExplore(BuildContext context, {String type = 'movie'}) =>
    pushScreen(context, ExploreScreen(initialType: type));

void openAbout(BuildContext context) =>
    pushScreen(context, const AboutScreen());

void openSettings(BuildContext context) =>
    pushScreen(context, const SettingsScreen());

void openLogin(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}

