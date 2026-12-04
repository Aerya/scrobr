import 'package:material_ui/material_ui.dart';

import '../screens/movie_screen.dart';
import '../screens/show_screen.dart';

/// Central route builders so deep links, notifications and widgets construct
/// the same native destination instead of duplicating MaterialPageRoute calls.
Route<void> movieRoute(int tmdbId) =>
    MaterialPageRoute<void>(builder: (_) => MovieScreen(tmdbId: tmdbId));

Route<void> showRoute(int tmdbId) =>
    MaterialPageRoute<void>(builder: (_) => ShowScreen(tmdbId: tmdbId));
