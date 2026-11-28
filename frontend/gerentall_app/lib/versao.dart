/// Versão do app. O padrão precisa ser a do pubspec.yaml (um teste confere);
/// o empacotamento passa a versão certa com --dart-define=VERSAO_DO_APP.
const String versaoDoApp = String.fromEnvironment('VERSAO_DO_APP', defaultValue: '1.0.0');
