import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/main.dart';
import 'package:meu_cloud/theme/app_colors.dart';
import 'package:meu_cloud/theme/theme_settings.dart';

import '../helpers/fake_api_client.dart';
import '../helpers/fake_token_storage.dart';

/// The app follows the chosen theme, without restarting.
void main() {
  testWidgets('escolher Escuro e depois Claro muda logo o ecrã', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('pt')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final api = FakeApiClient();
    final theme = ThemeSettings();
    await tester.pumpWidget(
      MeuCloudApp(
        api: api,
        auth: AuthRepository(api, FakeTokenStorage()),
        files: FilesRepository(api),
        theme: theme,
      ),
    );
    await tester.pumpAndSettle();

    ThemeData current() =>
        Theme.of(tester.element(find.byType(Scaffold).first));
    expect(current().brightness, Brightness.light);
    expect(current().extension<AppColors>(), AppColors.light);

    await theme.choose(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(current().brightness, Brightness.dark);
    expect(current().extension<AppColors>(), AppColors.dark);

    await theme.choose(ThemeMode.light);
    await tester.pumpAndSettle();
    expect(current().brightness, Brightness.light);
  });
}
