import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Toca num separador da navegação principal (barra em baixo ou lateral),
/// pelo nome: 'Ficheiros', 'Fotos', 'Recentes' ou 'Mais'.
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

/// Abre o separador "Mais" e toca na opção [label] (ex.: 'Lixo').
Future<void> openFromMore(WidgetTester tester, String label) async {
  await tapHomeTab(tester, 'Mais');
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}

/// A opção [label] existe no separador "Mais" (abre-o para ver).
Finder moreItem(String label) => find.widgetWithText(ListTile, label);
