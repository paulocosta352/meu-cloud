import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/health/health_repository.dart';
import 'package:meu_cloud/features/health/health_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/health_json.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;
  Object countsResult = {'warning': 0, 'critical': 0};

  setUp(() {
    api = FakeApiClient();
    countsResult = {'warning': 0, 'critical': 0};
    api.responder = (r) async {
      if (r.path == '/admin/health/alerts/count') {
        final c = countsResult;
        if (c is ApiException) throw c;
        return c as Map<String, dynamic>;
      }
      if (r.path.startsWith('/admin/health')) return healthJson();
      return storageJson(admin: true);
    };
  });

  Future<void> pumpWith(
    WidgetTester tester, {
    bool isAdmin = true,
    bool withHealth = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(
          storage: StorageRepository(api),
          isAdmin: isAdmin,
          health: withHealth ? HealthRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder badge() => find.descendant(
    of: find.byTooltip('Saúde dos discos'),
    matching: find.byType(Badge),
  );

  int countCalls() =>
      api.requests.where((r) => r.path == '/admin/health/alerts/count').length;

  testWidgets('admin com health: mostra o botão e pede a contagem', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(find.byTooltip('Saúde dos discos'), findsOneWidget);
    expect(countCalls(), 1);
  });

  testWidgets('utilizador normal: não aparece e não pede a contagem', (
    tester,
  ) async {
    api.responder = (_) async => storageJson();
    await pumpWith(tester, isAdmin: false);
    expect(find.byTooltip('Saúde dos discos'), findsNothing);
    expect(api.requests.where((r) => r.path.contains('health')), isEmpty);
  });

  testWidgets('admin sem health: não aparece', (tester) async {
    await pumpWith(tester, withHealth: false);
    expect(find.byTooltip('Saúde dos discos'), findsNothing);
  });

  testWidgets('sem alertas o número não aparece', (tester) async {
    await pumpWith(tester);
    expect(tester.widget<Badge>(badge()).isLabelVisible, isFalse);
  });

  testWidgets('com alertas mostra o total de avisos e críticos', (
    tester,
  ) async {
    countsResult = {'warning': 2, 'critical': 1};
    await pumpWith(tester);
    expect(tester.widget<Badge>(badge()).isLabelVisible, isTrue);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('com críticos o número fica na cor de erro', (tester) async {
    countsResult = {'warning': 0, 'critical': 1};
    await pumpWith(tester);
    final context = tester.element(find.byType(StorageScreen));
    expect(
      tester.widget<Badge>(badge()).backgroundColor,
      Theme.of(context).colorScheme.error,
    );
  });

  testWidgets('só com avisos o número fica laranja', (tester) async {
    countsResult = {'warning': 2, 'critical': 0};
    await pumpWith(tester);
    expect(
      tester.widget<Badge>(badge()).backgroundColor,
      AppColors.light.warning,
    );
  });

  testWidgets('se a contagem falhar o botão continua lá, sem número', (
    tester,
  ) async {
    countsResult = const ApiException(
      code: 'X',
      message: 'Erro',
      statusCode: 500,
    );
    await pumpWith(tester);
    expect(find.byTooltip('Saúde dos discos'), findsOneWidget);
    expect(tester.widget<Badge>(badge()).isLabelVisible, isFalse);
  });

  testWidgets('abre o ecrã da saúde e, ao voltar, atualiza o número', (
    tester,
  ) async {
    await pumpWith(tester);
    countsResult = {'warning': 1, 'critical': 0};
    await tester.tap(find.byTooltip('Saúde dos discos'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HealthScreen), findsNothing);
    expect(tester.widget<Badge>(badge()).isLabelVisible, isTrue);
    expect(countCalls(), 2);
  });
}
