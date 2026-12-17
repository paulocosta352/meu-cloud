import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/backup/backup_indicator.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/photo_backup.dart';
import 'package:meu_cloud/features/favorites/favorites_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_backup.dart';

Map<String, dynamic> _entry(String path, {bool folder = false}) => {
  'name': path.split('/').last,
  'path': path,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 1,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

const _user = User(id: 1, username: 'paulo', role: 'user');

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  /// The row's star (the actions menu has another one while closing).
  final rowStar = find.byWidgetPredicate(
    (w) => w is Icon && w.icon == Icons.star && w.semanticLabel == 'Favorito',
  );

  Future<void> pump(
    WidgetTester tester, {
    FavoritesRepository? favorites,
    PhotoBackup? backup,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: _user,
          onLogout: () {},
          favorites: favorites,
          backup: backup,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('cache de pastas', () {
    testWidgets('voltar a uma pasta já aberta mostra logo o conteúdo e depois '
        'atualiza', (tester) async {
      Completer<Map<String, dynamic>>? slowRoot;
      var rootEntries = [_entry('docs', folder: true), _entry('velho.txt')];
      api.responder = (r) async {
        final path = r.query?['path'] ?? '';
        if (path == 'docs') {
          return {
            'entries': [_entry('docs/a.txt')],
          };
        }
        if (slowRoot != null) return slowRoot.future;
        return {'entries': rootEntries};
      };
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      expect(find.text('a.txt'), findsOneWidget);

      // The root changes on the server, but the response is slow.
      rootEntries = [_entry('docs', folder: true), _entry('novo.txt')];
      slowRoot = Completer();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Without waiting: the old list shows, not the spinner.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('velho.txt'), findsOneWidget);
      expect(find.text('novo.txt'), findsNothing);

      slowRoot.complete({'entries': rootEntries});
      await tester.pumpAndSettle();
      expect(find.text('novo.txt'), findsOneWidget);
      expect(find.text('velho.txt'), findsNothing);
    });

    testWidgets('a primeira visita a uma pasta mostra o indicador de '
        'carregamento', (tester) async {
      final slow = Completer<Map<String, dynamic>>();
      api.responder = (r) async {
        if ((r.query?['path'] ?? '') == 'docs') return slow.future;
        return {
          'entries': [_entry('docs', folder: true)],
        };
      };
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      slow.complete({
        'entries': [_entry('docs/a.txt')],
      });
      await tester.pumpAndSettle();
      expect(find.text('a.txt'), findsOneWidget);
    });

    testWidgets('se a atualização falha depois da cache, mostra o erro', (
      tester,
    ) async {
      var fail = false;
      api.responder = (r) async {
        final path = r.query?['path'] ?? '';
        if (path == 'docs') {
          return {
            'entries': [_entry('docs/a.txt')],
          };
        }
        if (fail) {
          throw const ApiException(code: 'X', message: 'Servidor em baixo');
        }
        return {
          'entries': [_entry('docs', folder: true)],
        };
      };
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      fail = true;
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Servidor em baixo'), findsOneWidget);
    });
  });

  group('estrela otimista', () {
    late bool failFavorites;
    late Completer<void>? gate;

    setUp(() {
      failFavorites = false;
      gate = null;
      api.responder = (r) async {
        if (r.path == '/favorites' && r.method == 'GET') {
          return {'favorites': <Object>[]};
        }
        if (r.path == '/favorites') {
          await gate?.future;
          if (failFavorites) {
            throw const ApiException(code: 'X', message: 'Sem ligação');
          }
          return {};
        }
        return {
          'entries': [_entry('nota.txt')],
        };
      };
    });

    Future<void> chooseFavorite(WidgetTester tester, String label) async {
      await tester.longPress(find.text('nota.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    testWidgets('o ícone muda logo, antes de o servidor responder', (
      tester,
    ) async {
      gate = Completer();
      await pump(tester, favorites: FavoritesRepository(api));
      expect(find.byIcon(Icons.star), findsNothing);

      await chooseFavorite(tester, 'Adicionar aos favoritos');
      expect(find.byIcon(Icons.star), findsOneWidget);

      gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.text('"nota.txt" adicionado aos favoritos'), findsOneWidget);
    });

    testWidgets('se a API falha ao adicionar, reverte e mostra o erro', (
      tester,
    ) async {
      failFavorites = true;
      await pump(tester, favorites: FavoritesRepository(api));
      await chooseFavorite(tester, 'Adicionar aos favoritos');
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsNothing);
      expect(find.text('Sem ligação'), findsOneWidget);
      expect(find.text('"nota.txt" adicionado aos favoritos'), findsNothing);
    });

    testWidgets('se a API falha ao remover, a estrela volta e mostra o erro', (
      tester,
    ) async {
      final gate = Completer<void>();
      api.responder = (r) async {
        if (r.path == '/favorites' && r.method == 'GET') {
          return {
            'favorites': [
              {
                'space': 'personal',
                'entry': _entry('nota.txt'),
                'createdAt': '2026-11-26T00:00:00Z',
              },
            ],
          };
        }
        if (r.path == '/favorites') {
          await gate.future;
          throw const ApiException(code: 'X', message: 'Sem ligação');
        }
        return {
          'entries': [_entry('nota.txt')],
        };
      };
      await pump(tester, favorites: FavoritesRepository(api));
      expect(rowStar, findsOneWidget);

      await chooseFavorite(tester, 'Remover dos favoritos');
      expect(rowStar, findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(rowStar, findsOneWidget);
      expect(find.text('Sem ligação'), findsOneWidget);
    });
  });

  group('menu de ações do ficheiro', () {
    testWidgets('"Apagar" é a última opção, depois do separador', (
      tester,
    ) async {
      api.responder = (r) async => {
        if (r.path == '/favorites')
          'favorites': <Object>[]
        else
          'entries': [_entry('nota.txt')],
      };
      await pump(tester, favorites: FavoritesRepository(api));
      await tester.longPress(find.text('nota.txt'));
      await tester.pumpAndSettle();

      final tiles = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      expect(tiles.evaluate().length, greaterThan(3));
      final last = tester.widget<ListTile>(tiles.last);
      expect((last.title! as Text).data, 'Apagar "nota.txt"');
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
    });

    testWidgets('em pastas "Apagar" também é a última opção', (tester) async {
      api.responder = (r) async => {
        'entries': [_entry('docs', folder: true)],
      };
      await pump(tester);
      await tester.longPress(find.text('docs'));
      await tester.pumpAndSettle();
      final tiles = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      final last = tester.widget<ListTile>(tiles.last);
      expect((last.title! as Text).data, 'Apagar "docs"');
    });
  });

  group('indicador de backup na barra', () {
    late MemoryBackupStore store;
    late PhotoBackup backup;

    setUp(() async {
      store = MemoryBackupStore();
      backup = PhotoBackup(
        api: FakeApiClient(),
        store: store,
        library: FakeMediaLibrary(),
        network: FakeNetwork(),
        scheduler: FakeScheduler(),
        runnerFactory: () => FakeRunner([], null),
      );
      await backup.start(_user);
      api.responder = (_) async => {'entries': <Object>[]};
    });

    testWidgets('com fotos por enviar, tocar abre o ecrã de backup', (
      tester,
    ) async {
      store.status = const BackupStatus(
        phase: BackupPhase.running,
        total: 2,
        remaining: 2,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: _user,
            onLogout: () {},
            backup: backup,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BackupIndicator), findsOneWidget);
      await tester.tap(find.byTooltip('Backup de fotos: faltam 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Backup de fotos'), findsWidgets);
      expect(find.byType(FilesScreen).hitTestable(), findsNothing);
    });
  });
}
