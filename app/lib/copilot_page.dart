import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_config.dart';
import 'app_session.dart';
import 'bridge_http.dart' as http;
import 'session_widgets.dart';
import 'workflow_widgets.dart';

/// Console Muse (modo Avançado).
///
/// O Muse propõe ações; aqui uma pessoa com permissão de revisão aprova ou
/// recusa cada proposta antes de qualquer execução. Aprovar não executa
/// nada: a proposta fica "aprovada para execução" e o resultado é
/// registrado depois, com trilha de auditoria na bridge.
class CopilotPage extends StatefulWidget {
  const CopilotPage({super.key});

  @override
  State<CopilotPage> createState() => _CopilotPageState();
}

class _CopilotPageState extends State<CopilotPage> {
  static const _filters = <String?, String>{
    null: 'Todas',
    'pendente': 'Pendentes',
    'aprovada_para_execucao': 'Aprovadas',
    'recusada': 'Recusadas',
    'executada': 'Executadas',
    'falhou': 'Falharam',
  };

  String? _status = 'pendente';
  List<Map<String, dynamic>> _items = const [];
  bool _loading = false;
  bool _busy = false;
  String? _error;
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _sameSession(int epoch, String? token) {
    final session = AppSession.instance;
    return mounted && session.identityEpoch == epoch && session.token == token;
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _load() async {
    final session = AppSession.instance;
    if (!session.authenticated) return;
    final epoch = session.identityEpoch;
    final token = session.token;
    final request = ++_requestVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await http.get(
        AppConfig.endpoint('/copilot/proposals').replace(
          queryParameters: {if (_status != null) 'status': _status!},
        ),
        headers: session.authHeaders,
      );
      if (!_sameSession(epoch, token) || request != _requestVersion) return;
      if (response.statusCode != 200) {
        throw workflowResponseError(response);
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      setState(() {
        _items = (data['items'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      });
    } catch (error) {
      if (_sameSession(epoch, token) && request == _requestVersion) {
        setState(() => _error = workflowError(error));
      }
    } finally {
      if (mounted && request == _requestVersion) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _decide(Map<String, dynamic> item, String decision) async {
    final session = AppSession.instance;
    if (_busy || !session.authenticated || !session.canReview) return;
    final id = item['id'];
    if (id == null) return;
    final epoch = session.identityEpoch;
    final token = session.token;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _DecisionDialog(item: item, decision: decision),
    );
    if (note == null || !_sameSession(epoch, token)) return;
    setState(() => _busy = true);
    try {
      final response = await http.post(
        AppConfig.endpoint('/copilot/proposals/$id/decision'),
        headers: session.authHeaders,
        body: jsonEncode({
          'decision': decision,
          if (note.isNotEmpty) 'note': note,
        }),
      );
      if (!_sameSession(epoch, token)) return;
      if (response.statusCode != 200) {
        throw workflowResponseError(response);
      }
      _message(
        decision == 'aprovada_para_execucao'
            ? 'Proposta aprovada. Nada foi executado ainda: a execução é o '
                  'próximo passo, com registro do resultado.'
            : 'Proposta recusada e registrada na auditoria.',
      );
      await _load();
    } catch (error) {
      if (_sameSession(epoch, token)) _message(workflowError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.instance;
    if (!session.authenticated) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Propostas do Muse',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          const Text(
            'Entre com sua conta para ver as propostas de ação do Muse. '
            'Nada é executado sem aprovação de uma pessoa.',
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => showSignInDialog(context),
            icon: const Icon(Icons.login),
            label: const Text('Entrar'),
          ),
        ],
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Propostas do Muse',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Atualizar propostas',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'O Muse propõe, você decide. Aprovar não executa nada na '
              'hora: a proposta fica liberada para execução e o resultado '
              'é registrado depois, com auditoria.',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _filters.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _status == entry.key,
                    onSelected: (_) {
                      setState(() => _status = entry.key);
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Não foi possível carregar as propostas',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(_error!),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              )
            else if (!_loading && _items.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Nenhuma proposta neste filtro. Quando o Muse '
                    'registrar uma proposta, ela aparece aqui para decisão.',
                  ),
                ),
              )
            else
              ..._items.map(
                (item) => _ProposalCard(
                  item: item,
                  busy: _busy,
                  canDecide: session.canReview,
                  onDecide: _decide,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _statusLabel(String? status) => switch (status) {
  'pendente' => 'Aguardando decisão',
  'aprovada_para_execucao' => 'Aprovada para execução',
  'recusada' => 'Recusada',
  'executada' => 'Executada',
  'falhou' => 'Falhou',
  _ => status ?? '—',
};

String _riskLabel(String? risk) => switch (risk) {
  'baixo' => 'Risco baixo',
  'medio' => 'Risco médio',
  'alto' => 'Risco alto',
  _ => 'Risco não informado',
};

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.item,
    required this.busy,
    required this.canDecide,
    required this.onDecide,
  });

  final Map<String, dynamic> item;
  final bool busy;
  final bool canDecide;
  final void Function(Map<String, dynamic> item, String decision) onDecide;

  @override
  Widget build(BuildContext context) {
    final status = item['status']?.toString();
    final pending = status == 'pendente';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  avatar: Icon(
                    pending
                        ? Icons.hourglass_top_outlined
                        : Icons.fact_check_outlined,
                    size: 18,
                  ),
                  label: Text(_statusLabel(status)),
                ),
                Chip(label: Text(_riskLabel(item['risk']?.toString()))),
                if ((item['kind']?.toString() ?? '').isNotEmpty)
                  Chip(label: Text(item['kind'].toString())),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              item['title']?.toString() ?? 'Sem título',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(item['description']?.toString() ?? ''),
            const SizedBox(height: 12),
            Text(
              'Proposto por ${item['proposed_by'] ?? '—'}'
              '${item['decided_by'] != null ? ' · decidido por ${item['decided_by']}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if ((item['decision_note']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Justificativa: ${item['decision_note']}'),
            ],
            if ((item['result_note']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Resultado: ${item['result_note']}'),
            ],
            if (pending) ...[
              const SizedBox(height: 16),
              if (!canDecide)
                const Text(
                  'Sua conta pode acompanhar, mas só quem revisa aprova '
                  'ou recusa propostas.',
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => onDecide(item, 'aprovada_para_execucao'),
                      icon: const Icon(Icons.check),
                      label: const Text('Aprovar para execução'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => onDecide(item, 'recusada'),
                      icon: const Icon(Icons.close),
                      label: const Text('Recusar'),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({required this.item, required this.decision});

  final Map<String, dynamic> item;
  final String decision;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final _note = TextEditingController();
  String? _error;

  bool get _refusing => widget.decision == 'recusada';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _confirm() {
    final note = _note.text.trim();
    if (_refusing && note.isEmpty) {
      setState(() => _error = 'Informe o motivo da recusa.');
      return;
    }
    Navigator.pop(context, note);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _refusing ? 'Recusar proposta' : 'Aprovar para execução',
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.item['title']?.toString() ?? ''),
            const SizedBox(height: 12),
            Text(
              _refusing
                  ? 'A proposta não será executada. O motivo fica na '
                        'auditoria para o Muse aprender o limite.'
                  : 'Aprovar libera a execução, mas não executa nada agora '
                        'e não publica conteúdo. O resultado será registrado '
                        'depois.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: _refusing
                    ? 'Motivo da recusa (obrigatório)'
                    : 'Justificativa (opcional)',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: Text(_refusing ? 'Recusar' : 'Aprovar'),
        ),
      ],
    );
  }
}
