import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/widgets/async_section.dart';

void main() {
  testWidgets('renders data, loading and error states', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncSection<String>(
            future: Future.value('ready'),
            builder: (context, data) => Text(data),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('ready'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncSection<String>(
            key: UniqueKey(),
            future: Completer<String>().future,
            builder: (context, data) => Text(data),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncSection<String>(
            key: UniqueKey(),
            future: Future<String>.error(Exception('nope')),
            builder: (context, data) => Text(data),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('nope'), findsOneWidget);
  });
}
