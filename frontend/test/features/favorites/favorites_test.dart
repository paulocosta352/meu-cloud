import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/favorites/favorites_repository.dart';
import 'package:meu_cloud/features/favorites/quick_access_screen.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _file(
  String path,
  String modified, {
  bool folder = false,
}) => {
  'name': path.split('/').last,
  'path': path,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 3,
  'modifiedAt': modified,
};

void main() {
  late FakeApiClient api;
  late FavoritesRepository favorites;

  setUp(() {
    api = FakeApiClient();
    favorites = FavoritesRepository(api);
  });

  group('FavoritesRepository', () {
    test(
      'recentes dos dois espaços, juntos e do mais novo para o mais velho',
      () async {
        api.responder = (r) async => {
          'entries': r.query!['space'] == 'personal'
              ? [_file('a.jpg', '2026-11-20T10:00:00Z')]
              : [_file('b.txt', '2026-11-25T10:00:00Z')],
        };
        final list = await favorites.recent();
        expect(list.map((e) => (e.space, e.entry.name)), [
          (Space.shared, 'b.txt'),
          (Space.personal, 'a.jpg'),
        ]);
      },
    );

    test('marcar e desmarcar', () async {
      await favorites.add(Space.shared, 'x/y');
      expect(api.requests.last.method, 'POST');
      expect(api.requests.last.query, {'space': 'shared', 'path': 'x/y'});
      await favorites.remove(Space.personal, 'a');
      expect(api.requests.last.method, 'DELETE');
    });
  });

  group('ecrã "Acesso rápido"', () {
    testWidgets('recentes e favoritos; tocar devolve o item', (tester) async {
      api.responder = (r) async => r.path == '/favorites'
          ? {
              'favorites': [
                {
                  'space': 'personal',
                  'entry': _file('Fotos', '2026-01-01T00:00:00Z', folder: true),
                  'createdAt': '2026-11-26T00:00:00Z',
                },
              ],
            }
          : {
              'entries': r.query!['space'] == 'personal'
                  ? [_file('Fotos/praia.jpg', '2026-11-25T10:00:00Z')]
                  : <Object>[],
            };
      SpacedEntry? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await Navigator.of(context).push<SpacedEntry>(
                  MaterialPageRoute(
                    builder: (_) => QuickAccessScreen(favorites: favorites),
                  ),
                );
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('praia.jpg'), findsOneWidget);
      expect(find.text('Pessoal/Fotos · 3 B'), findsOneWidget);

      await tester.tap(find.text('Favoritos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fotos'));
      await tester.pumpAndSettle();
      expect(chosen?.entry.path, 'Fotos');
    });

    testWidgets('sem favoritos: explica como os criar', (tester) async {
      api.responder = (r) async => r.path == '/favorites'
          ? {'favorites': <Object>[]}
          : {'entries': <Object>[]};
      await tester.pumpWidget(
        MaterialApp(
          home: QuickAccessScreen(favorites: favorites, initialTab: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Ainda não tens favoritos'), findsOneWidget);
    });
  });

  group('no ecrã dos ficheiros', () {
    late Set<String> favs;

    Future<void> pump(WidgetTester tester) async {
      favs = {'personal:nota.txt'};
      api.responder = (r) async {
        if (r.path == '/favorites' && r.method == 'GET') {
          return {
            'favorites': [
              for (final k in favs)
                {
                  'space': k.split(':').first,
                  'entry': _file(k.split(':').last, '2026-01-01T00:00:00Z'),
                  'createdAt': '2026-11-26T00:00:00Z',
                },
            ],
          };
        }
        if (r.path == '/favorites') return {};
        if (r.path == '/files/recent') {
          return {
            'entries': r.query!['space'] == 'personal'
                ? [_file('docs/novo.txt', '2026-11-26T09:00:00Z')]
                : <Object>[],
          };
        }
        final path = r.query?['path'] ?? '';
        return {
          'entries': path == 'docs'
              ? [_file('docs/novo.txt', '2026-11-26T09:00:00Z')]
              : [
                  _file('docs', '2026-01-01T00:00:00Z', folder: true),
                  _file('nota.txt', '2026-01-01T00:00:00Z'),
                  _file('outro.txt', '2026-01-01T00:00:00Z'),
                ],
        };
      };
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: const User(id: 1, username: 'ana', role: 'user'),
            onLogout: () {},
            favorites: favorites,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('estrela nos favoritos; marcar e desmarcar pelo menu', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byIcon(Icons.star), findsOneWidget);

      await tester.longPress(find.text('outro.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar aos favoritos'));
      await tester.pumpAndSettle();
      expect(api.requests.last.method, 'POST');
      expect(api.requests.last.query, {
        'space': 'personal',
        'path': 'outro.txt',
      });
      expect(find.byIcon(Icons.star), findsNWidgets(2));

      await tester.longPress(find.text('nota.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remover dos favoritos'));
      await tester.pumpAndSettle();
      expect(api.requests.last.method, 'DELETE');
      expect(find.text('"nota.txt" saiu dos favoritos'), findsOneWidget);
    });

    testWidgets('escolher um recente abre a pasta onde está', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Recentes e favoritos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('novo.txt'));
      await tester.pumpAndSettle();
      final last = api.requests.lastWhere((r) => r.path == '/files');
      expect(last.query, {'space': 'personal', 'path': 'docs'});
      expect(find.text('novo.txt'), findsOneWidget);
    });
  });
}
