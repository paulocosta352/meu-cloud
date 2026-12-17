import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/invites/invites_repository.dart';
import 'package:meu_cloud/features/invites/invites_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _invite(
  int id,
  String status, {
  String role = 'user',
  String created = '2026-12-01T10:00:00.000Z',
}) => {
  'id': id,
  'role': role,
  'status': status,
  'createdBy': 1,
  'createdAt': created,
  'expiresAt': '2026-12-08T10:00:00.000Z',
  'usedBy': null,
  'usedAt': null,
};

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> invites;

  setUp(() {
    api = FakeApiClient();
    invites = [];
    api.responder = (r) async {
      if (r.method == 'POST' && r.path == '/invites') {
        return {
          'invite': {..._invite(9, 'active'), 'code': 'K7RM-2XQP-9HTA'},
        };
      }
      if (r.path == '/invites') return {'invites': invites};
      return {};
    };
  });

  group('InvitesRepository', () {
    test('list lê os convites', () async {
      invites = [_invite(1, 'used', role: 'admin')];
      final list = await InvitesRepository(api).list();
      expect(list.single.id, 1);
      expect(list.single.role, 'admin');
      expect(list.single.isActive, isFalse);
    });

    test('create envia validade e papel e devolve o código', () async {
      final created = await InvitesRepository(api)
          .create(days: 30, role: 'admin');
      expect(api.requests.single.data, {'expiresInDays': 30, 'role': 'admin'});
      expect(created.code, 'K7RM-2XQP-9HTA');
      expect(created.invite.isActive, isTrue);
    });

    test('revoke apaga pelo id', () async {
      await InvitesRepository(api).revoke(4);
      expect(api.requests.single.method, 'DELETE');
      expect(api.requests.single.path, '/invites/4');
    });
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: InvitesScreen(invites: InvitesRepository(api))),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sem convites mostra a mensagem de vazio', (tester) async {
    await pump(tester);
    expect(find.text('Ainda não há convites.'), findsOneWidget);
  });

  testWidgets('mostra o estado de cada convite, mais recentes primeiro', (
    tester,
  ) async {
    invites = [
      _invite(1, 'used', created: '2026-11-01T10:00:00.000Z'),
      _invite(2, 'active', created: '2026-12-01T10:00:00.000Z'),
      _invite(3, 'expired', created: '2026-10-01T10:00:00.000Z'),
    ];
    await pump(tester);
    final active = tester.getTopLeft(find.textContaining('Por usar')).dy;
    final used = tester.getTopLeft(find.text('Usado')).dy;
    expect(active, lessThan(used));
    expect(find.text('Expirado'), findsOneWidget);
    // Only the active one can be revoked.
    expect(find.byTooltip('Revogar'), findsOneWidget);
  });

  testWidgets('criar convite mostra o código uma vez e atualiza a lista', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Novo convite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 dias'));
    await tester.tap(find.text('Administrador'));
    await tester.pumpAndSettle();
    expect(find.textContaining('pode gerir o servidor'), findsOneWidget);
    await tester.tap(find.text('Criar'));
    await tester.pumpAndSettle();

    final post = api.requests.firstWhere((r) => r.method == 'POST');
    expect(post.data, {'expiresInDays': 30, 'role': 'admin'});
    expect(find.text('K7RM-2XQP-9HTA'), findsOneWidget);
    expect(find.textContaining('não volta a aparecer'), findsOneWidget);

    // Tapping outside doesn't close it: the code would be lost.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('K7RM-2XQP-9HTA'), findsOneWidget);

    invites = [_invite(9, 'active')];
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('K7RM-2XQP-9HTA'), findsNothing);
    expect(find.textContaining('Por usar'), findsOneWidget);
  });

  testWidgets('cancelar o novo convite não cria nada', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Novo convite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('revogar pede confirmação e apaga', (tester) async {
    invites = [_invite(5, 'active')];
    await pump(tester);
    await tester.tap(find.byTooltip('Revogar'));
    await tester.pumpAndSettle();
    expect(find.text('Revogar este convite?'), findsOneWidget);
    invites = [];
    await tester.tap(find.widgetWithText(FilledButton, 'Revogar'));
    await tester.pumpAndSettle();
    expect(
      api.requests.where((r) => r.method == 'DELETE').single.path,
      '/invites/5',
    );
    expect(find.text('Ainda não há convites.'), findsOneWidget);
  });

  testWidgets('falha ao atualizar mantém a lista e só avisa', (tester) async {
    invites = [_invite(5, 'active')];
    await pump(tester);
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'Sem ligação');
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Por usar'), findsOneWidget);
    expect(find.text('Tentar outra vez'), findsNothing);
    expect(find.text('Sem ligação'), findsOneWidget); // in the SnackBar
  });

  testWidgets('Copiar mostra "Código copiado" no próprio diálogo', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester);
    await tester.tap(find.text('Novo convite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copiar'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Código copiado'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(copied, 'K7RM-2XQP-9HTA');
  });

  testWidgets('erro ao carregar mostra a mensagem e "Tentar outra vez"', (
    tester,
  ) async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'Sem ligação');
    await pump(tester);
    expect(find.text('Sem ligação'), findsOneWidget);
    api.responder = (_) async => {'invites': <Object>[]};
    await tester.tap(find.text('Tentar outra vez'));
    await tester.pumpAndSettle();
    expect(find.text('Ainda não há convites.'), findsOneWidget);
  });
}
