import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Taps a main navigation tab (bottom bar or side rail),
/// by name: 'Ficheiros', 'Fotos', 'Recentes' or 'Mais'.
Future<void> tapHomeTab(WidgetTester tester, String label) async {
  final inBar = find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is NavigationBar || w is NavigationRail,
    ),
    matching: find.text(label),
  );
  await tester.tap(inBar);
  await tester.pumpAndSettle();
}

/// Opens the "Mais" tab and taps the [label] option (e.g. 'Lixo').
Future<void> openFromMore(WidgetTester tester, String label) async {
  await tapHomeTab(tester, 'Mais');
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}

/// Whether the [label] option exists in the "Mais" tab (opens it to check).
Finder moreItem(String label) => find.widgetWithText(ListTile, label);
