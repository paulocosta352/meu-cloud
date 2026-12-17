import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/theme/app_colors.dart';
import 'package:meu_cloud/theme/app_theme.dart';

/// WCAG contrast between two colors (1 to 21).
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  final light = buildLightTheme();
  final dark = buildDarkTheme();

  test('cada tema tem o brilho certo', () {
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
  });

  test('ambos têm as cores da app, diferentes em cada modo', () {
    final l = light.extension<AppColors>()!;
    final d = dark.extension<AppColors>()!;
    expect(d.success, isNot(l.success));
    expect(d.warning, isNot(l.warning));
  });

  for (final (name, theme) in [('claro', light), ('escuro', dark)]) {
    test('cores de estado legíveis no tema $name (contraste ≥ 4.5)', () {
      final c = theme.extension<AppColors>()!;
      final surface = theme.colorScheme.surface;
      expect(contrast(c.success, surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.warning, surface), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('sem a extensão no tema, appColors devolve as cores claras', (
    tester,
  ) async {
    late AppColors got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            got = context.appColors;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(got, AppColors.light);
  });
}
