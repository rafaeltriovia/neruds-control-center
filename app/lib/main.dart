import 'package:flutter/material.dart';

import 'app_mode.dart';
import 'app_session.dart';
import 'attention_panel.dart';
import 'copilot_page.dart';
import 'drupal_api.dart';
import 'editorial_page.dart';
import 'identity_page.dart';
import 'mission_page.dart';
import 'monitoring_page.dart';
import 'onboarding_card.dart';
import 'opportunities_page.dart';
import 'ops_page.dart';
import 'portal_read.dart';
import 'simple_flows.dart';
import 'session_widgets.dart';
import 'workflow_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Onda 2: volta ao modo da última abertura (padrão Simples).
  await AppModeController.instance.restore();
  runApp(const NerudsControlApp());
}

class NerudsControlApp extends StatelessWidget {
  const NerudsControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFF58535);
    const gray = Color(0xFF606062);
    const lightGray = Color(0xFFDCDDDF);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: orange,
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF434345),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFFFDEC7),
          onPrimaryContainer: const Color(0xFF352014),
          secondary: gray,
          onSecondary: Colors.white,
          secondaryContainer: orange,
          onSecondaryContainer: const Color(0xFF292321),
          surface: const Color(0xFFFAFAFA),
          onSurface: const Color(0xFF29292B),
          onSurfaceVariant: const Color(0xFF555557),
          outline: gray,
          outlineVariant: lightGray,
        );
    return MaterialApp(
      title: 'NERUDS · Portal e inventário',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF6F6F7),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: lightGray),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          alignLabelWithHint: true,
          filled: true,
          fillColor: Colors.white,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: Color(0xFF434345),
          linearTrackColor: lightGray,
          circularTrackColor: lightGray,
        ),
        navigationRailTheme: const NavigationRailThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xFFFFDEC7),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xFFFFDEC7),
        ),
      ),
      home: const ControlHome(),
    );
  }
}

class ControlHome extends StatefulWidget {
  const ControlHome({super.key});

  @override
  State<ControlHome> createState() => _ControlHomeState();
}

class _ControlHomeState extends State<ControlHome> {
  final DrupalApi api = DrupalApi();
  final PortalReadApi _readApi = PortalReadApi();
  final Set<String> _visited = {'inicio'};
  String _currentKey = 'inicio';
  int index = 0;
  bool _leaving = false;
  late Future<PortalSnapshot> snapshot;
  AttentionData? _attention;
  bool _attentionLoading = false;

  @override
  void initState() {
    super.initState();
    snapshot = api.loadSnapshot();
    if (AppSession.instance.authenticated) _reloadAttention();
    AppSession.instance.addListener(_sessionChanged);
    AppModeController.instance.addListener(_modeChanged);
  }

  /// Páginas visíveis conforme o modo. No Simples, só o dia a dia;
  /// Monitoramento, Oportunidades, Muse e Administração são do Avançado.
  List<({String key, String label, IconData icon})> _destinations() {
    final session = AppSession.instance;
    final advanced = AppModeController.instance.isAdvanced;
    return [
      (key: 'inicio', label: 'Início', icon: Icons.home_outlined),
      (key: 'conteudo', label: 'Conteúdo', icon: Icons.edit_note_outlined),
      (key: 'inventario', label: 'Inventário', icon: Icons.inventory_2_outlined),
      if (advanced) ...[
        (
          key: 'monitoramento',
          label: 'Monitoramento',
          icon: Icons.monitor_heart_outlined,
        ),
        (
          key: 'oportunidades',
          label: 'Oportunidades',
          icon: Icons.rss_feed_outlined,
        ),
        (
          key: 'copilot',
          label: 'Muse',
          icon: Icons.smart_toy_outlined,
        ),
        if (session.canAdminUsers)
          (
            key: 'admin',
            label: 'Administração',
            icon: Icons.manage_accounts_outlined,
          ),
      ],
    ];
  }

  void _modeChanged() {
    if (!mounted) return;
    final keys = _destinations().map((item) => item.key).toList();
    setState(() {
      if (!keys.contains(_currentKey)) _currentKey = 'inicio';
      _visited.add(_currentKey);
      index = keys.indexOf(_currentKey);
    });
  }

  void _selectKey(String key) {
    if (_leaving) return;
    final keys = _destinations().map((item) => item.key).toList();
    if (!keys.contains(key)) key = 'inicio';
    setState(() {
      _visited.add(key);
      _currentKey = key;
      index = keys.indexOf(key);
    });
  }

  /// Índices antigos usados por painéis existentes (atenção/onboarding):
  /// 0 início, 1 conteúdo, 2 inventário, 3 monitoramento, 4 oportunidades,
  /// 5 administração. Áreas ocultas no modo Simples voltam ao Início.
  void _selectLegacy(int value) {
    const keys = [
      'inicio',
      'conteudo',
      'inventario',
      'monitoramento',
      'oportunidades',
      'admin',
    ];
    _selectKey(value >= 0 && value < keys.length ? keys[value] : 'inicio');
  }

  void _sessionChanged() {
    if (!mounted) return;
    _reloadAttention();
    _modeChanged();
  }

  Future<void> _reloadAttention() async {
    final session = AppSession.instance;
    if (!session.authenticated) {
      setState(() {
        _attention = null;
        _attentionLoading = false;
      });
      return;
    }
    final epoch = session.identityEpoch;
    final token = session.token;
    setState(() => _attentionLoading = true);
    final data = await _readApi.loadAttention();
    // A sign-out/sign-in or same-user reauthentication while the requests
    // were in flight must not let stale data overwrite the panel.
    if (!mounted || session.identityEpoch != epoch || session.token != token) {
      return;
    }
    setState(() {
      _attention = data;
      _attentionLoading = false;
    });
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_sessionChanged);
    AppModeController.instance.removeListener(_modeChanged);
    super.dispose();
  }

  void refresh() {
    setState(() => snapshot = api.loadSnapshot());
    _reloadAttention();
  }

  void _select(int value) {
    final keys = _destinations().map((item) => item.key).toList();
    if (value < 0 || value >= keys.length) return;
    _selectKey(keys[value]);
  }

  Future<void> _logout() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await signOut(context);
    if (mounted) setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.instance;
    final epoch = session.identityEpoch;
    final destinationItems = _destinations();
    final destinations = destinationItems
        .map(
          (item) => NavigationDestination(
            icon: Icon(item.icon),
            label: item.label,
          ),
        )
        .toList();
    // Lazy first visit, retained afterwards. Identity changes create fresh pages.
    Widget pageFor(String key) {
      if (!_visited.contains(key)) return const SizedBox.shrink();
      return switch (key) {
        'inicio' => DashboardPage(
          snapshot: snapshot,
          attention: _attention,
          attentionLoading: _attentionLoading,
          onRefresh: refresh,
          onSelect: _selectLegacy,
          onSelectKey: _selectKey,
        ),
        'conteudo' => EditorialPage(key: ValueKey('editorial-$epoch')),
        'inventario' => MissionPage(key: ValueKey('mission-$epoch')),
        'monitoramento' => MonitoringPage(
          key: ValueKey('monitoring-$epoch'),
          onNavigate: _selectLegacy,
        ),
        'oportunidades' => OpportunitiesPage(
          key: ValueKey('opportunities-$epoch'),
        ),
        'copilot' => CopilotPage(key: ValueKey('copilot-$epoch')),
        'admin' => AdminPage(key: ValueKey('admin-$epoch')),
        _ => const SizedBox.shrink(),
      };
    }

    final pages = destinationItems.map((item) => pageFor(item.key)).toList();
    index = destinationItems.indexWhere((item) => item.key == _currentKey);
    if (index < 0) index = 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        return Scaffold(
          appBar: AppBar(
            title: constraints.maxWidth >= 480
                ? const Text(
                    'NERUDS',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1),
                  )
                : null,
            actions: [
              const _ModeToggle(),
              const SizedBox(width: 4),
              if (session.authenticated)
                PopupMenuButton<String>(
                  enabled: !_leaving,
                  tooltip: 'Conta de ${session.username}',
                  onSelected: (_) => _logout(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      enabled: false,
                      child: Text('Conectado como ${session.username}'),
                    ),
                    const PopupMenuItem(
                      value: 'logout',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.logout),
                        title: Text('Sair da conta'),
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.account_circle_outlined),
                        if (constraints.maxWidth >= 820) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(
                              session.username ?? '',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        const Icon(Icons.expand_more),
                      ],
                    ),
                  ),
                )
              else
                TextButton.icon(
                  onPressed: () => showSignInDialog(context),
                  icon: const Icon(Icons.login),
                  label: Text(session.expired ? 'Entrar novamente' : 'Entrar'),
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide) ...[
                  NavigationRail(
                    extended: true,
                    minExtendedWidth: 210,
                    selectedIndex: index,
                    onDestinationSelected: _select,
                    leading: const Padding(
                      padding: EdgeInsets.fromLTRB(12, 22, 12, 28),
                      child: Text('Portal e inventário'),
                    ),
                    destinations: destinations
                        .map(
                          (item) => NavigationRailDestination(
                            icon: item.icon,
                            label: Text(item.label),
                          ),
                        )
                        .toList(),
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  key: const ValueKey('workspace'),
                  child: Stack(
                    children: [
                      ExcludeFocus(
                        excluding: _leaving,
                        child: AbsorbPointer(
                          absorbing: _leaving,
                          child: IndexedStack(index: index, children: pages),
                        ),
                      ),
                      if (_leaving)
                        Positioned.fill(
                          child: ColoredBox(
                            color: const Color(0xE6FFFFFF),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(),
                                  const SizedBox(height: 16),
                                  Text(
                                    'Encerrando a sessão',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: _select,
                  destinations: destinations
                      .map(
                        (item) => NavigationDestination(
                          icon: item.icon,
                          label: switch (item.label) {
                            'Oportunidades' => 'Pautas',
                            'Administração' => 'Contas',
                            _ => item.label,
                          },
                          tooltip: item.label,
                        ),
                      )
                      .toList(),
                ),
        );
      },
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.snapshot,
    required this.attention,
    required this.attentionLoading,
    required this.onRefresh,
    required this.onSelect,
    required this.onSelectKey,
  });

  final Future<PortalSnapshot> snapshot;

  /// Shared attention snapshot — also feeds the recommended next action.
  final AttentionData? attention;
  final bool attentionLoading;
  final VoidCallback onRefresh;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onSelectKey;

  @override
  Widget build(BuildContext context) {
    if (AppModeController.instance.isSimple) {
      return _SimpleHome(
        attention: attention,
        attentionLoading: attentionLoading,
        onRefresh: onRefresh,
        onSelect: onSelect,
        onSelectKey: onSelectKey,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = constraints.maxWidth < 600 ? 16.0 : 32.0;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: ListView(
              padding: EdgeInsets.all(inset),
              children: [
                Text(
                  'O trabalho do núcleo, em continuidade',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Cuide do acervo, prepare conteúdos e deixe o próximo passo '
                  'claro para quem continua o trabalho.',
                ),
                const SizedBox(height: 24),
                OnboardingCard(
                  data: attention,
                  loading: attentionLoading,
                  onNavigate: onSelect,
                ),
                const SizedBox(height: 24),
                AttentionPanel(
                  data: attention,
                  loading: attentionLoading,
                  onRefresh: onRefresh,
                  onNavigate: onSelect,
                ),
                const SizedBox(height: 24),
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.inventory_2_outlined, size: 30),
                        const SizedBox(height: 16),
                        Text(
                          'Continuar o inventário',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Encontre a ficha existente, confira a fonte e registre '
                          'a proposta. Filtre por responsável e tipo de conteúdo '
                          'para escolher sua próxima tarefa.',
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () => onSelect(2),
                          icon: const Icon(Icons.arrow_forward),
                          label: const Text('Abrir tarefas do inventário'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, inner) {
                    final width = inner.maxWidth >= 700
                        ? (inner.maxWidth - 16) / 2
                        : inner.maxWidth;
                    return Wrap(
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: width,
                          child: _StartCard(
                            icon: Icons.edit_note_outlined,
                            title: 'Preparar uma notícia',
                            description:
                                'Transforme uma atualização, chamada, vaga ou relato '
                                'em texto para revisão. O envio cria um rascunho.',
                            action: 'Abrir conteúdo',
                            onPressed: () => onSelect(1),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _StartCard(
                            icon: Icons.rss_feed_outlined,
                            title: 'Examinar oportunidades',
                            description:
                                'Confira a origem e o prazo, registre uma decisão '
                                'e continue a pauta que já foi criada.',
                            action: 'Abrir oportunidades',
                            onPressed: () => onSelect(4),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  'Um registro que outra pessoa consegue continuar',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Fonte recebida, proposta revisada e página pública conferida '
                  'são etapas diferentes. Registre o que foi feito e o que ainda '
                  'depende de outra pessoa na própria tarefa.',
                ),
                const SizedBox(height: 28),
                FutureBuilder<PortalSnapshot>(
                  future: snapshot,
                  builder: (context, result) {
                    final data = result.data;
                    if (result.connectionState == ConnectionState.waiting) {
                      return const LinearProgressIndicator(
                        semanticsLabel: 'Consultando o portal',
                      );
                    }
                    if (data == null || data.error != null || !data.online) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Consulta ao portal indisponível',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                data?.error ??
                                    'Não foi possível consultar o portal. Tente novamente.',
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: onRefresh,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Tentar novamente'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'No portal agora',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Chip(
                              avatar: Icon(
                                Icons.check_circle_outline,
                                size: 18,
                              ),
                              label: Text('Portal disponível'),
                            ),
                            PortalLinkButton(
                              label: 'Abrir portal',
                              url: data.portalUrl,
                            ),
                            IconButton(
                              tooltip: 'Atualizar notícias',
                              onPressed: onRefresh,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        if (data.latestNews.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Nenhuma notícia pública foi retornada nesta consulta.',
                            ),
                          ),
                        ...data.latestNews.map(
                          (item) => Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item['title'] ?? 'Sem título',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  if ((item['public_url'] ?? '').isNotEmpty)
                                    PortalLinkButton(
                                      label: 'Ler no portal',
                                      url: item['public_url'],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.action,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String description;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 28),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(description),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onPressed, child: Text(action)),
        ],
      ),
    ),
  );
}

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Administração',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Contas individuais e passagem de responsabilidade ajudam o trabalho '
          'a continuar quando a equipe muda.',
        ),
        const SizedBox(height: 24),
        const _ModeCard(),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(20),
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('Usuários e papéis'),
            subtitle: const Text(
              'Criar contas extensionistas, recuperar o acesso e encerrar '
              'vínculos com transferência de tarefas.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: !AppSession.instance.canAdminUsers
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Equipe e acessos')),
                        body: const IdentityPage(),
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(20),
            leading: const Icon(Icons.monitor_heart_outlined),
            title: const Text('Saúde do serviço'),
            subtitle: const Text(
              'Dependências (portal, Tailscale, e-mail, banco) e backups '
              'do quadro de trabalho.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: !AppSession.instance.canAdminUsers
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Saúde do serviço')),
                        body: const OpsPage(),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Alternância Simples/Avançado, sempre visível na barra superior.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle();

  @override
  Widget build(BuildContext context) {
    final controller = AppModeController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        // Em telas estreitas ou texto ampliado, só ícones: o rótulo completo
        // estourava a AppBar (overflow nos testes de tela estreita).
        final width = MediaQuery.sizeOf(context).width;
        if (width < 560) {
          // Um botão só: alterna o modo sem estourar a AppBar estreita.
          final avancado = controller.mode == AppMode.avancado;
          return IconButton(
            tooltip: avancado ? 'Modo Avançado (toque para Simples)' : 'Modo Simples (toque para Avançado)',
            icon: Icon(avancado ? Icons.tune_outlined : Icons.wb_sunny_outlined),
            onPressed: () => controller
                .setMode(avancado ? AppMode.simples : AppMode.avancado),
          );
        }
        final showLabels = width >= 700 &&
            MediaQuery.textScalerOf(context).scale(1) <= 1.3;
        return SegmentedButton<AppMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            ButtonSegment(
              value: AppMode.simples,
              icon: const Icon(Icons.wb_sunny_outlined, size: 18),
              label: showLabels ? const Text('Simples') : null,
              tooltip: 'Modo Simples',
            ),
            ButtonSegment(
              value: AppMode.avancado,
              icon: const Icon(Icons.tune_outlined, size: 18),
              label: showLabels ? const Text('Avançado') : null,
              tooltip: 'Modo Avançado',
            ),
          ],
          selected: {controller.mode},
          onSelectionChanged: (selection) =>
              controller.setMode(selection.first),
        );
      },
    );
  }
}

/// Mesmo alternador, explicado, para a página de Administração.
class _ModeCard extends StatelessWidget {
  const _ModeCard();

  @override
  Widget build(BuildContext context) {
    final controller = AppModeController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Modo de uso',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(controller.mode.description),
                const SizedBox(height: 12),
                const _ModeToggle(),
                const SizedBox(height: 8),
                const Text(
                  'O modo muda só a interface. Permissões continuam '
                  'vindo da conta no portal.',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Início do modo Simples: uma pergunta, cartões grandes, uma decisão
/// por vez. Sem monitoramento, oportunidades ou administração.
class _SimpleHome extends StatelessWidget {
  const _SimpleHome({
    required this.attention,
    required this.attentionLoading,
    required this.onRefresh,
    required this.onSelect,
    required this.onSelectKey,
  });

  final AttentionData? attention;
  final bool attentionLoading;
  final VoidCallback onRefresh;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onSelectKey;

  @override
  Widget build(BuildContext context) {
    final session = AppSession.instance;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'O que você quer fazer hoje?',
              style: Theme.of(
                context,
              ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              session.authenticated
                  ? 'Escolha uma tarefa. Você pode parar no meio e '
                        'continuar depois: nada é publicado sem revisão.'
                  : 'Entre com sua conta para começar. Nada é publicado '
                        'sem revisão de outra pessoa.',
            ),
            const SizedBox(height: 24),
            if (!session.authenticated)
              FilledButton.icon(
                onPressed: () => showSignInDialog(context),
                icon: const Icon(Icons.login),
                label: const Text('Entrar com minha conta'),
              ),
            const SizedBox(height: 8),
            _TaskCard(
              icon: Icons.campaign_outlined,
              title: 'Criar uma notícia',
              description:
                  'Conte a novidade com suas palavras. Vira um rascunho '
                  'para a equipe revisar.',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Criar uma notícia')),
                    body: const SimpleNewsWizardPage(),
                  ),
                ),
              ),
            ),
            _TaskCard(
              icon: Icons.drafts_outlined,
              title: 'Continuar um rascunho',
              description:
                  'Volte ao texto que você começou e veja o que a '
                  'revisão pediu.',
              onPressed: () => onSelectKey('conteudo'),
            ),
            _TaskCard(
              icon: Icons.menu_book_outlined,
              title: 'Completar uma publicação',
              description:
                  'Preencha o que falta numa publicação: ano, revista, '
                  'resumo, capa. Com a fonte do lado.',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: const Text('Completar uma publicação'),
                    ),
                    body: const SimpleCompletePublicationPage(),
                  ),
                ),
              ),
            ),
            _TaskCard(
              icon: Icons.checklist_outlined,
              title: 'Ver minhas pendências',
              description:
                  'Suas tarefas no inventário, na ordem do que fazer '
                  'primeiro.',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Minhas pendências')),
                    body: const SimplePendingPage(),
                  ),
                ),
              ),
            ),
            _TaskCard(
              icon: Icons.support_agent_outlined,
              title: 'Pedir ajuda ou revisão',
              description:
                  'Travou em alguma tarefa? Envie o rascunho para '
                  'revisão e conte onde travou.',
              onPressed: () => onSelectKey('conteudo'),
            ),
            const SizedBox(height: 24),
            OnboardingCard(
              data: attention,
              loading: attentionLoading,
              onNavigate: onSelect,
            ),
            const SizedBox(height: 16),
            AttentionPanel(
              data: attention,
              loading: attentionLoading,
              onRefresh: onRefresh,
              onNavigate: onSelect,
            ),
            const SizedBox(height: 24),
            const Text(
              'Precisa de monitoramento, oportunidades ou do Muse? '
              'Troque para o modo Avançado no topo da tela.',
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Icon(icon, size: 36),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 32),
            ],
          ),
        ),
      ),
    );
  }
}
