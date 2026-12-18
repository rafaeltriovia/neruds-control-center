import 'package:flutter/foundation.dart';

/// Dois modos de uso do Control Center (docs/REESTRUTURACAO_DOIS_MODOS.md).
///
/// - [simples]: tarefas guiadas do dia a dia, linguagem comum, uma decisão
///   por tela. É o padrão, pensado para extensionistas e quem tem pouca
///   experiência digital.
/// - [avancado]: tudo do simples + navegação completa (monitoramento,
///   oportunidades, administração) e o console Muse, onde propostas de
///   ação da IA são aprovadas ou recusadas por uma pessoa antes de qualquer
///   execução.
///
/// O modo é uma preferência de interface, não uma permissão: quem pode
/// revisar/publicar continua sendo decidido pela conta no Drupal (bridge).
/// Trocar para o modo avançado não libera nada que a conta já não podia.
enum AppMode {
  simples,
  avancado;

  String get label => switch (this) {
    AppMode.simples => 'Simples',
    AppMode.avancado => 'Avançado',
  };

  String get description => switch (this) {
    AppMode.simples => 'Tarefas do dia a dia, passo a passo.',
    AppMode.avancado =>
      'Todas as áreas + propostas do Muse com aprovação humana.',
  };
}

/// Preferência de modo da sessão atual.
///
/// Segue o padrão existente de sessão/config: singleton em memória (como
/// a sessão do app) com padrão vindo do ambiente de build
/// (`--dart-define=NERUDS_APP_MODE=avancado`), sem nova dependência.
/// Persistência entre aberturas do app fica para a próxima onda.
class AppModeController extends ChangeNotifier {
  AppModeController._();

  static final AppModeController instance = AppModeController._();

  static const _fromEnvironment = String.fromEnvironment('NERUDS_APP_MODE');

  AppMode _mode = _fromEnvironment == 'avancado'
      ? AppMode.avancado
      : AppMode.simples;

  AppMode get mode => _mode;
  bool get isSimple => _mode == AppMode.simples;
  bool get isAdvanced => _mode == AppMode.avancado;

  void setMode(AppMode value) {
    if (value == _mode) return;
    _mode = value;
    notifyListeners();
  }

  void toggle() =>
      setMode(isSimple ? AppMode.avancado : AppMode.simples);

  @visibleForTesting
  void resetForTesting([AppMode value = AppMode.simples]) {
    _mode = value;
    notifyListeners();
  }
}
