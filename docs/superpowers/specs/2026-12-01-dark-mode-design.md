# Modo escuro — design

## Porquê
Dar à app (Android e Web) um acabamento profissional: um tema escuro e outro claro, que por defeito segue
o dispositivo. Faz parte do "Polimento da app" no Roteiro do README.

## Objetivos
- Tema claro e tema escuro, ambos a partir da mesma cor (índigo).
- Opção **Tema: Dispositivo / Claro / Escuro** em "A minha conta", ao lado da língua. Por defeito, Dispositivo.
- A escolha fica guardada como a língua (armazenamento seguro no Android, localStorage na web).
- **Todas as cores num ficheiro à parte**, para ser fácil acrescentar ou afinar cores sem procurar pela app.

## Fora do âmbito
- Outras cores de destaque, ou temas além de claro e escuro.
- Animações, haptics e Lotties (tarefas seguintes do Roteiro).
- Os visualizadores de fotos e vídeos mantêm o fundo preto nos dois modos.

## Abordagens consideradas
1. **Só `darkTheme` no `MaterialApp`** e deixar as cores fixas como estão. Rápido, mas os laranjas e os verdes
   escuros ficam ilegíveis no fundo escuro, e as cores continuam espalhadas.
2. **Ficheiro de tema com `ColorScheme` + `ThemeExtension` para as cores de estado** (escolhida). As cores-base
   vêm do índigo; as cores próprias da app (ok, aviso, pasta) ficam numa extensão do tema com um valor para
   cada modo. Os ecrãs pedem `context.appColors.success`, e não `Colors.green.shade600`.
3. **Pacote externo de temas** (p. ex. flex_color_scheme). Mais opções, mas acrescenta uma dependência
   para o que o Material 3 já faz.

## Design
- `lib/theme/app_colors.dart`: **o único sítio com valores de cor**. Tem a cor-base e as cores de estado
  (`success`, `warning`, `folder`, …), cada uma com a versão clara e a escura.
- `lib/theme/app_theme.dart`: monta `lightTheme` e `darkTheme` (Material 3, `ColorScheme.fromSeed`, mais a
  extensão `AppColors`) e acrescenta `context.appColors`.
- `lib/theme/theme_settings.dart`: `ThemeSettings` (um `ValueNotifier<ThemeMode>`) e o armazenamento,
  seguindo o padrão de `LanguageSettings`.
- `lib/theme/theme_picker.dart`: escolher o tema em "A minha conta", como o `LanguagePicker`.
- `main.dart`: os três `MaterialApp` passam a usar `theme`, `darkTheme` e `themeMode`.
- Substituir as cores fixas (`Colors.green/orange/amber.shade…`) dos ecrãs por `context.appColors.*`.
  Os visualizadores (preto e branco de propósito) ficam iguais.
- Textos novos em `app_pt.arb` e `app_en.arb`.

## Verificação
- Testes de widget: guardar e ler a escolha, o seletor muda o tema, e `appColors` dá cores diferentes em
  cada modo.
- `flutter analyze` sem avisos.
- Screenshots no emulador Android (Argent), nos dois modos, dos ecrãs com cores de estado.

## Fica ao critério de quem implementa
- Os valores exatos das cores escuras (contraste mínimo de 4.5:1 com o fundo).
