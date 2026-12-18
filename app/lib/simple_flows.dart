import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_config.dart';
import 'app_session.dart';
import 'bridge_http.dart' as http;
import 'session_widgets.dart';
import 'workflow_widgets.dart';

/// Fluxos guiados do modo Simples (onda 2 da reestruturação).
///
/// Regras: uma decisão por tela, linguagem comum (nada de "node", "nid"
/// ou "bridge"), botões grandes, progresso "Passo X de Y" e confirmação
/// antes de enviar. Tudo reaproveita os serviços existentes; nada aqui
/// publica direto — notícia vira rascunho para revisão.

Future<Map<String, dynamic>> _getJson(
  String path, [
  Map<String, String>? query,
]) async {
  final uri = AppConfig.endpoint(path);
  final response = await http.get(
    query == null ? uri : uri.replace(queryParameters: query),
    headers: AppSession.instance.authHeaders,
  );
  if (response.statusCode != 200) {
    throw HttpStatusException(response.statusCode);
  }
  return Map<String, dynamic>.from(
    jsonDecode(utf8.decode(response.bodyBytes)) as Map,
  );
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step, required this.total, required this.title});

  final int step;
  final int total;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Passo $step de $total',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: step / total,
          semanticsLabel: 'Passo $step de $total',
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _StepButtons extends StatelessWidget {
  const _StepButtons({
    required this.onBack,
    required this.onNext,
    required this.nextLabel,
    this.busy = false,
  });

  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final String nextLabel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (onBack != null)
            OutlinedButton.icon(
              onPressed: busy ? null : onBack,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Voltar'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(140, 56),
                textStyle: const TextStyle(fontSize: 17),
              ),
            ),
          FilledButton.icon(
            key: const Key('simple-next'),
            onPressed: busy ? null : onNext,
            icon: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward),
            label: Text(nextLabel),
            style: FilledButton.styleFrom(
              minimumSize: const Size(180, 56),
              textStyle: const TextStyle(fontSize: 17),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _pageShell(BuildContext context, List<Widget> children) {
  return Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(padding: const EdgeInsets.all(24), children: children),
    ),
  );
}

/// Assistente "Criar uma notícia": título -> texto -> conferir -> enviar
/// para revisão como rascunho. O fluxo atual não recebe foto; a tela de
/// conferência avisa que a foto pode ser acrescentada depois, na revisão.
class SimpleNewsWizardPage extends StatefulWidget {
  const SimpleNewsWizardPage({super.key});

  @override
  State<SimpleNewsWizardPage> createState() => _SimpleNewsWizardPageState();
}

class _SimpleNewsWizardPageState extends State<SimpleNewsWizardPage> {
  final _title = TextEditingController();
  final _summary = TextEditingController();
  final _body = TextEditingController();
  int _step = 0;
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _summary.dispose();
    _body.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _confirmAndSend() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enviar para revisão?'),
        content: const Text(
          'Sua notícia vira um rascunho e a equipe de revisão é avisada. '
          'Nada aparece no portal antes de outra pessoa revisar e publicar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Ainda não'),
          ),
          FilledButton(
            key: const Key('simple-confirm-send'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Enviar para revisão'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await http.post(
        AppConfig.endpoint('/content/news/draft'),
        headers: AppSession.instance.authHeaders,
        body: jsonEncode({
          'title': _title.text.trim(),
          'summary': _summary.text.trim(),
          'body': _body.text.trim(),
        }),
      );
      if (!mounted) return;
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw workflowResponseError(response);
      }
      setState(() => _sent = true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Seu texto foi mantido. ${workflowError(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.authenticated) {
      return const SessionPrompt(
        title: 'Criar uma notícia',
        message:
            'Entre com sua conta para escrever. Sua notícia vira um '
            'rascunho para a equipe revisar; nada é publicado sem revisão.',
      );
    }
    if (_sent) {
      return _pageShell(context, [
        const Icon(Icons.check_circle_outline, size: 56),
        const SizedBox(height: 20),
        Text(
          'Pronto! Sua notícia foi enviada para revisão.',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        const Text(
          'A equipe vai ler, pode pedir ajustes e só depois publica no '
          'portal. Você acompanha em "Ver minhas pendências".',
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.home_outlined),
          label: const Text('Voltar ao início'),
          style: FilledButton.styleFrom(minimumSize: const Size(200, 56)),
        ),
      ]);
    }
    return _pageShell(context, [
      if (_step == 0) ...[
        const _StepHeader(step: 1, total: 3, title: 'Qual é o título da notícia?'),
        const Text(
          'Escreva em poucas palavras o que aconteceu. '
          'Exemplo: "Oficina de cooperativismo reúne produtores no Jalapão".',
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('simple-news-title'),
          controller: _title,
          autofocus: true,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(
            labelText: 'Título',
            hintText: 'Escreva o título aqui',
          ),
          onChanged: (_) => setState(() {}),
        ),
        _StepButtons(
          onBack: () => Navigator.pop(context),
          nextLabel: 'Continuar',
          onNext: _title.text.trim().length >= 3
              ? () => setState(() => _step = 1)
              : () => _message('Escreva um título um pouco maior.'),
        ),
      ] else if (_step == 1) ...[
        const _StepHeader(step: 2, total: 3, title: 'Conte o que aconteceu'),
        const Text(
          'Escreva com suas palavras: o que foi, quando, onde e quem '
          'participou. Não precisa ser perfeito; a revisão ajuda a ajustar.',
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('simple-news-summary'),
          controller: _summary,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Resumo em uma frase (se quiser)',
            hintText: 'Uma frase que resume a notícia',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('simple-news-body'),
          controller: _body,
          autofocus: true,
          minLines: 6,
          maxLines: 14,
          style: const TextStyle(fontSize: 17),
          decoration: const InputDecoration(
            labelText: 'Texto da notícia',
            hintText: 'Escreva aqui o que aconteceu…',
            alignLabelWithHint: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        _StepButtons(
          onBack: () => setState(() => _step = 0),
          nextLabel: 'Continuar',
          onNext: _body.text.trim().isNotEmpty
              ? () => setState(() => _step = 2)
              : () => _message('Escreva o texto da notícia para continuar.'),
        ),
      ] else ...[
        const _StepHeader(step: 3, total: 3, title: 'Confira antes de enviar'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _title.text.trim(),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_summary.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _summary.text.trim(),
                    style: const TextStyle(fontStyle: FontStyle.italic),
                  ),
                ],
                const SizedBox(height: 12),
                Text(_body.text.trim()),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Tem foto? Você pode acrescentar depois, junto com a equipe de '
          'revisão. Enviar agora não publica nada: vira um rascunho.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        _StepButtons(
          onBack: () => setState(() => _step = 1),
          nextLabel: 'Enviar para revisão',
          busy: _busy,
          onNext: _confirmAndSend,
        ),
      ],
    ]);
  }
}

/// Uma publicação com informações faltando, em linguagem comum.
class _IncompletePublication {
  _IncompletePublication({
    required this.title,
    required this.missing,
    this.viewUrl,
    this.editUrl,
  });

  final String title;
  final List<String> missing;
  final String? viewUrl;
  final String? editUrl;
}

/// "Completar uma publicação": lista simples do que falta preencher.
class SimpleCompletePublicationPage extends StatefulWidget {
  const SimpleCompletePublicationPage({super.key});

  @override
  State<SimpleCompletePublicationPage> createState() =>
      _SimpleCompletePublicationPageState();
}

class _SimpleCompletePublicationPageState
    extends State<SimpleCompletePublicationPage> {
  late Future<List<_IncompletePublication>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<_IncompletePublication>> _load() async {
    final body = await _getJson('/portal/lacunas', {
      'tipo': 'publicacao_cientifica',
      'limite_nodes': '50',
    });
    final byTitle = <String, _IncompletePublication>{};
    for (final type in (body['types'] as List? ?? const [])) {
      if (type is! Map) continue;
      for (final field in (type['fields'] as List? ?? const [])) {
        if (field is! Map) continue;
        final label = (field['label'] ?? 'informação').toString().trim();
        for (final node in (field['nodes'] as List? ?? const [])) {
          if (node is! Map) continue;
          final title = (node['title'] ?? 'Sem título').toString();
          final item = byTitle.putIfAbsent(
            title,
            () => _IncompletePublication(
              title: title,
              missing: [],
              viewUrl: node['view_url']?.toString(),
              editUrl: node['edit_url']?.toString(),
            ),
          );
          if (!item.missing.contains(label)) item.missing.add(label);
        }
      }
    }
    final items = byTitle.values.toList()
      ..sort((a, b) => b.missing.length.compareTo(a.missing.length));
    return items;
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.authenticated) {
      return const SessionPrompt(
        title: 'Completar uma publicação',
        message: 'Entre com sua conta para ver o que falta preencher.',
      );
    }
    return FutureBuilder<List<_IncompletePublication>>(
      future: _future,
      builder: (context, result) {
        if (result.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Procurando publicações para completar',
            ),
          );
        }
        if (result.hasError) {
          return _pageShell(context, [
            const _StepHeader(
              step: 1,
              total: 2,
              title: 'Não consegui buscar agora',
            ),
            Text(workflowError(result.error!)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => setState(() => _future = _load()),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar de novo'),
              style: FilledButton.styleFrom(minimumSize: const Size(200, 56)),
            ),
          ]);
        }
        final items = result.data ?? const [];
        return _pageShell(context, [
          const _StepHeader(
            step: 1,
            total: 2,
            title: 'Escolha uma publicação para completar',
          ),
          const Text(
            'Estas publicações estão no portal, mas faltam informações. '
            'Toque em uma para ver o que falta. Tenha a fonte do lado '
            '(a página da revista, por exemplo) e preencha só o que '
            'estiver confirmado nela.',
          ),
          const SizedBox(height: 16),
          if (items.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Que bom: nenhuma publicação incompleta nesta lista. '
                  'Volte depois ou escolha outra tarefa no início.',
                ),
              ),
            ),
          ...items.map(
            (item) => Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Completar publicação')),
                      body: _PublicationDetail(item: item),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const Icon(Icons.menu_book_outlined, size: 32),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.missing.length == 1
                                  ? 'Falta: ${item.missing.first}'
                                  : 'Faltam ${item.missing.length} informações: '
                                        '${item.missing.join(', ')}',
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, size: 30),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

class _PublicationDetail extends StatelessWidget {
  const _PublicationDetail({required this.item});

  final _IncompletePublication item;

  @override
  Widget build(BuildContext context) {
    return _pageShell(context, [
      const _StepHeader(step: 2, total: 2, title: 'O que falta nesta publicação'),
      Text(item.title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 16),
      ...item.missing.map(
        (label) => Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(16),
            leading: const Icon(Icons.help_outline, size: 28),
            title: Text('Falta preencher: $label'),
            subtitle: const Text(
              'Confira na fonte original antes de preencher. '
              'Se não encontrar, deixe em branco e avise a equipe.',
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      const Text(
        'Para preencher, abra a ficha no portal e entre com sua conta. '
        'Salve só o que você confirmou na fonte.',
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          PortalLinkButton(
            label: 'Abrir a ficha para preencher',
            url: item.editUrl,
            editing: true,
          ),
          PortalLinkButton(label: 'Ver como está no portal', url: item.viewUrl),
        ],
      ),
    ]);
  }
}

/// "Minhas pendências": rascunhos próprios + tarefas atribuídas, numa
/// lista só, em linguagem comum.
class SimplePendingPage extends StatefulWidget {
  const SimplePendingPage({super.key});

  @override
  State<SimplePendingPage> createState() => _SimplePendingPageState();
}

class _SimplePendingPageState extends State<SimplePendingPage> {
  late Future<List<({IconData icon, String title, String detail})>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<({IconData icon, String title, String detail})>> _load() async {
    final items = <({IconData icon, String title, String detail})>[];
    // Rascunhos próprios: aguardando ajuste vêm primeiro.
    try {
      final drafts = await _getJson('/content/news/drafts', {
        'mine_only': 'true',
      });
      for (final draft in (drafts['items'] as List? ?? const [])) {
        if (draft is! Map) continue;
        final status = (draft['status'] ?? '').toString();
        if (status != 'changes_requested' && status != 'pending') continue;
        items.add((
          icon: status == 'changes_requested'
              ? Icons.rate_review_outlined
              : Icons.hourglass_top_outlined,
          title: (draft['title'] ?? 'Notícia sem título').toString(),
          detail: status == 'changes_requested'
              ? 'A revisão pediu ajustes. Abra em "Continuar um rascunho" '
                    'para ver o que mudar.'
              : 'Aguardando a equipe revisar. Você não precisa fazer '
                    'nada agora.',
        ));
      }
    } catch (_) {
      // Sem rascunhos legíveis, a lista segue com as tarefas.
    }
    // Tarefas do inventário atribuídas a esta conta.
    final username = AppSession.instance.username ?? '';
    if (username.isNotEmpty) {
      try {
        final missionsResponse = await http.get(
          AppConfig.endpoint('/missions'),
          headers: AppSession.instance.authHeaders,
        );
        if (missionsResponse.statusCode == 200) {
          final missions =
              jsonDecode(utf8.decode(missionsResponse.bodyBytes)) as List? ??
              const [];
          for (final mission in missions.whereType<Map>()) {
            final id = mission['id'];
            if (id == null) continue;
            final tasks = await _getJson('/missions/$id/tasks', {
              'owner': username,
              'limit': '50',
            });
            for (final task in (tasks['items'] as List? ?? const [])) {
              if (task is! Map) continue;
              final status = (task['status'] ?? '').toString().toLowerCase();
              if (status.contains('conclu') || status.contains('done')) {
                continue;
              }
              items.add((
                icon: Icons.checklist_outlined,
                title: (task['title'] ?? 'Tarefa sem título').toString(),
                detail:
                    'Tarefa do inventário para você. '
                    '${(task['action'] ?? '').toString().trim()}'
                        .trim(),
              ));
            }
          }
        }
      } catch (_) {
        // Idem: pendência parcial é melhor que tela de erro.
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.authenticated) {
      return const SessionPrompt(
        title: 'Minhas pendências',
        message: 'Entre com sua conta para ver o que espera por você.',
      );
    }
    return FutureBuilder<List<({IconData icon, String title, String detail})>>(
      future: _future,
      builder: (context, result) {
        if (result.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Buscando suas pendências',
            ),
          );
        }
        final items = result.data ?? const [];
        return _pageShell(context, [
          Text(
            'Minhas pendências',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          const Text('O que espera por você, numa lista só.'),
          const SizedBox(height: 20),
          if (items.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.celebration_outlined, size: 40),
                    SizedBox(height: 16),
                    Text(
                      'Nada esperando por você agora. 🎉',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Quando a revisão pedir um ajuste ou uma tarefa '
                      'for atribuída a você, ela aparece aqui.',
                    ),
                  ],
                ),
              ),
            ),
          ...items.map(
            (item) => Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(item.icon, size: 32),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(item.detail),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => setState(() => _future = _load()),
            icon: const Icon(Icons.refresh),
            label: const Text('Atualizar a lista'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(200, 56)),
          ),
        ]);
      },
    );
  }
}
