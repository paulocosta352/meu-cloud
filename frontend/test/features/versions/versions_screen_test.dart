import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/versions/versions_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _version(int id, int size, String created) => {
  'id': id,
  'size': size,
  'modifiedAt': '2026-03-01T10:00:00.000Z',
  'createdAt': created,
};

/// The date as the screen shows it (local time, dd/MM/yyyy HH:mm).
String _shown(String iso) {
  final d = DateTime.parse(iso).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

final _entry = FileEntry(
  name: 'nota.txt',
  path: 'docs/nota.txt',
  isFolder: false,
  size: 10,
  modifiedAt: DateTime.utc(2026),
);

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> versions;

  setUp(() {
    api = FakeApiClient();
    versions = [
      _version(9, 2048, '2026-03-05T12:00:00.000Z'),
      _version(4, 10, '2026-03-02T08:30:00.000Z'),
    ];
    api.responder = (r) async {
      if (r.method == 'GET') return {'versions': versions};
      return {};
    };
  });

  test('FileVersion.fromJson lê id, tamanho e datas', () {
    final v = FileVersion.fromJson(_version(3, 77, '2026-03-05T12:00:00.000Z'));
    expect(v.id, 3);
    expect(v.size, 77);
    expect(v.modifiedAt, DateTime.utc(2026, 3, 1, 10));
    expect(v.createdAt, DateTime.utc(2026, 3, 5, 12));
  });

  Widget screen({bool readOnly = false, int? shareId}) => MaterialApp(
    home: VersionsScreen(
      files: shareId == null
          ? FilesRepository(api)
          : FilesRepository(api).forShare(shareId),
      space: Space.personal,
      entry: _entry,
      readOnly: readOnly,
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    bool readOnly = false,
    int? shareId,
  }) async {
    await tester.pumpWidget(screen(readOnly: readOnly, shareId: shareId));
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> posts() =>
      api.requests.where((r) => r.method == 'POST').toList();

  Future<void> confirmRestore(WidgetTester tester) async {
    await tester.tap(find.text('Restaurar').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Restaurar'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mostra o indicador de carregamento enquanto espera', (
    tester,
  ) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await tester.pumpWidget(screen());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete({'versions': <dynamic>[]});
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('pede as versões do ficheiro e mostra o título com o nome', (
    tester,
  ) async {
    await pump(tester);
    final r = api.requests.first;
    expect(r.path, '/versions');
    expect(r.query, {'space': 'personal', 'path': 'docs/nota.txt'});
    expect(find.text('Versões de "nota.txt"'), findsOneWidget);
  });

  testWidgets('lista as versões com data, tamanho e botão Restaurar', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.text('Substituído a ${_shown('2026-03-05T12:00:00.000Z')}'),
      findsOneWidget,
    );
    expect(
      find.text('Substituído a ${_shown('2026-03-02T08:30:00.000Z')}'),
      findsOneWidget,
    );
    expect(
      find.text('2,0 KB · ficheiro de ${_shown('2026-03-01T10:00:00.000Z')}'),
      findsOneWidget,
    );
    expect(find.textContaining('10 B · ficheiro de'), findsOneWidget);
    expect(find.text('Restaurar'), findsNWidgets(2));
    expect(find.text('Ainda não há versões anteriores.'), findsNothing);
  });

  testWidgets('sem versões explica que ainda não há nenhuma', (tester) async {
    versions = [];
    await pump(tester);
    expect(find.text('Ainda não há versões anteriores.'), findsOneWidget);
    expect(find.text('Restaurar'), findsNothing);
  });

  testWidgets('erro ao carregar mostra a mensagem do servidor', (tester) async {
    api.responder = (_) async => throw const ApiException(
      code: 'VERSIONS_UNAVAILABLE',
      message: 'Sem versões aqui',
      statusCode: 400,
    );
    await pump(tester);
    expect(find.text('Sem versões aqui'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('numa pasta partilhada os pedidos levam ?share=', (tester) async {
    await pump(tester, shareId: 5);
    expect(api.requests.first.query?['share'], '5');
  });

  testWidgets('só ver (readOnly): lista as versões mas sem botão Restaurar', (
    tester,
  ) async {
    await pump(tester, readOnly: true);
    expect(
      find.text('Substituído a ${_shown('2026-03-05T12:00:00.000Z')}'),
      findsOneWidget,
    );
    expect(find.text('Restaurar'), findsNothing);
  });

  group('restaurar', () {
    testWidgets('pede confirmação antes de restaurar', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Restaurar').first);
      await tester.pumpAndSettle();
      expect(find.text('Restaurar esta versão?'), findsOneWidget);
      expect(posts(), isEmpty);
    });

    testWidgets('Cancelar não restaura nada', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Restaurar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(posts(), isEmpty);
      expect(find.text('Restaurar esta versão?'), findsNothing);
      expect(find.text('Versão restaurada'), findsNothing);
    });

    testWidgets('confirmar faz POST com path e id e mostra o snackbar', (
      tester,
    ) async {
      await pump(tester);
      await confirmRestore(tester);
      final post = posts().single;
      expect(post.path, '/versions/restore');
      expect(post.query, {'space': 'personal'});
      expect(post.data, {'path': 'docs/nota.txt', 'id': 9});
      expect(find.text('Versão restaurada'), findsOneWidget);
    });

    testWidgets('depois de restaurar volta a carregar a lista', (tester) async {
      await pump(tester);
      final before = api.requests.where((r) => r.method == 'GET').length;
      await confirmRestore(tester);
      expect(api.requests.where((r) => r.method == 'GET').length, before + 1);
    });

    testWidgets('erro ao restaurar mostra a mensagem e não o snackbar', (
      tester,
    ) async {
      await pump(tester);
      api.responder = (r) async {
        if (r.method == 'POST') {
          throw const ApiException(
            code: 'VERSION_NOT_FOUND',
            message: 'Versão já não existe',
            statusCode: 404,
          );
        }
        return {'versions': versions};
      };
      await confirmRestore(tester);
      expect(find.text('Versão já não existe'), findsOneWidget);
      expect(find.text('Versão restaurada'), findsNothing);
    });
  });

  group('resultado ao voltar', () {
    Future<void> openFromHost(WidgetTester tester, List<bool?> results) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  results.add(
                    await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => VersionsScreen(
                          files: FilesRepository(api),
                          space: Space.personal,
                          entry: _entry,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('sem restaurar devolve false', (tester) async {
      final results = <bool?>[];
      await openFromHost(tester, results);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('depois de restaurar devolve true', (tester) async {
      final results = <bool?>[];
      await openFromHost(tester, results);
      await confirmRestore(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(results, [true]);
    });

    testWidgets('restauro cancelado continua a devolver false', (tester) async {
      final results = <bool?>[];
      await openFromHost(tester, results);
      await tester.tap(find.text('Restaurar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(results, [false]);
    });
  });
}
