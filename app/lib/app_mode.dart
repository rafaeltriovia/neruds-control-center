import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// Preferência de modo, persistida entre aberturas do app (onda 2).
///
/// Ordem de precedência na abertura:
/// 1. `--dart-define=NERUDS_APP_MODE=avancado|simples` (build de bancada);
/// 2. modo salvo da última vez ([restore]);
/// 3. Simples (padrão seguro para quem está chegando).
class AppModeController extends ChangeNotifier {
  AppModeController._();

  static final AppModeController instance = AppModeController._();

  static const _fromEnvironment = String.fromEnvironment('NERUDS_APP_MODE');
  static const _prefsKey = 'neruds_app_mode';

  AppMode _mode = _fromEnvironment == 'avancado'
      ? AppMode.avancado
      : AppMode.simples;

  AppMode get mode => _mode;
  bool get isSimple => _mode == AppMode.simples;
  bool get isAdvanced => _mode == AppMode.avancado;

  /// Restaura o modo salvo. Chamado uma vez na abertura do app; se o
  /// ambiente de build definiu o modo, ele manda e nada é restaurado.
  /// Falha de leitura nunca trava a abertura: fica o padrão.
  Future<void> restore() async {
    if (_fromEnvironment.isNotEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      final restored = switch (saved) {
        'avancado' => AppMode.avancado,
        'simples' => AppMode.simples,
        _ => null,
      };
      if (restored != null && restored != _mode) {
        _mode = restored;
        notifyListeners();
      }
    } catch (_) {
      // Sem persistência legível, o app abre no Simples.
    }
  }

  void setMode(AppMode value) {
    if (value == _mode) return;
    _mode = value;
    notifyListeners();
    // Persiste sem bloquear a interface; erro aqui só significa que a
    // próxima abertura volta ao padrão.
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_prefsKey, value.name))
        .catchError((_) => false);
  }

  void toggle() => setMode(isSimple ? AppMode.avancado : AppMode.simples);

  @visibleForTesting
  void resetForTesting([AppMode value = AppMode.simples]) {
    _mode = value;
    notifyListeners();
  }
}
