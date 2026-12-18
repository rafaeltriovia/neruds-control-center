import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as upstream;
import 'package:http/testing.dart';
import 'package:neruds_control_center/app_config.dart';
import 'package:neruds_control_center/app_mode.dart';
import 'package:neruds_control_center/app_session.dart';
import 'package:neruds_control_center/bridge_http.dart' as http;
import 'package:neruds_control_center/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

upstream.Response _json(Object value, [int status = 200]) => upstream.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final requests = <upstream.Request>[];

  setUp(() {
    requests.clear();
    AppModeController.instance.resetForTesting();
    AppSession.instance.clear();
    AppSession.instance.setSession(
      tokenValue: 'fixture-simple',
      usernameValue: 'extensionista.1',
    );
    AppConfig.configureForTesting(
      bridgeUrl: 'https://bridge.example.test',
      portalUrl: 'https://portal.example.test',
    );
    http.setClientForTesting(
      MockClient((request) async {
        requests.add(request);
        switch (request.url.path) {
          case '/portal/snapshot':
            return _json({
              'online': true,
              'portal_url': 'https://portal.example.test',
              'content_types': ['noticia'],
              'latest_news': [],
            });
          case '/content/news/draft':
            return _json({'ok': true, 'id': 42, 'published': false}, 201);
          case '/content/news/drafts':
            return _json({
              'items': [
                {
                  'title': 'Oficina no Jalapão',
                  'status': 'changes_requested',
                },
              ],
            });
          case '/portal/lacunas':
            return _json({
              'types': [
                {
                  'type': 'publicacao_cientifica',
                  'label': 'Publicação Científica',
                  'published': 10,
                  'fields': [
                    {
                      'field': 'field_ano_publicacao',
                      'label': 'Ano de publicação',
                      'missing': 1,
                      'nodes': [
                        {
                          'nid': 150,
                          'title': 'Governança pública na UFT',
                          'view_url': 'https://portal.example.test/node/150',
                          'edit_url':
                              'https://portal.example.test/node/150/edit',
                        },
                      ],
                    },
                    {
                      'field': 'field_resumo_publicacao',
                      'label': 'Resumo',
                      'missing': 1,
                      'nodes': [
                        {
                          'nid': 150,
                          'title': 'Governança pública na UFT',
                          'view_url': 'https://portal.example.test/node/150',
                          'edit_url':
                              'https://portal.example.test/node/150/edit',
                        },
                      ],
                    },
                  ],
                },
              ],
            });
          case '/missions':
            return _json([
              {'id': 1, 'title': 'Missão inventário'},
            ]);
          case '/missions/1/tasks':
            return _json({
              'items': [
                {
                  'title': 'Conferir publicação do Jalapão',
                  'status': 'A pesquisar',
                  'action': 'Buscar a fonte e registrar.',
                },
              ],
            });
          default:
            return _json({'items': []});
        }
      }),
    );
  });

  tearDown(() {
    AppModeController.instance.resetForTesting();
    AppSession.instance.clear();
    AppConfig.configureForTesting();
    http.resetClientForTesting();
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const NerudsControlApp());
    await tester.pumpAndSettle();
  }

  test('modo salvo é restaurado na abertura e troca persiste', () async {
    SharedPreferences.setMockInitialValues({'neruds_app_mode': 'avancado'});
    AppModeController.instance.resetForTesting();
    await AppModeController.instance.restore();
    expect(AppModeController.instance.mode, AppMode.avancado);

    AppModeController.instance.setMode(AppMode.simples);
    await Future<void>.delayed(Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('neruds_app_mode'), 'simples');

    SharedPreferences.setMockInitialValues({});
    AppModeController.instance.resetForTesting(AppMode.avancado);
    await AppModeController.instance.restore();
    // Sem nada salvo, restore não força troca (padrão é da abertura).
    expect(AppModeController.instance.mode, AppMode.avancado);
  });

  testWidgets('assistente de notícia: passos, confirmação e rascunho', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Criar uma notícia'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 de 3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('simple-news-title')));
    await tester.enterText(
      find.byKey(const Key('simple-news-title')),
      'Oficina reúne produtores',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('simple-next')));
    await tester.tap(find.byKey(const Key('simple-next')));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 de 3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('simple-news-body')));
    await tester.enterText(
      find.byKey(const Key('simple-news-body')),
      'A oficina aconteceu no sábado, com 30 produtores.',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('simple-next')));
    await tester.tap(find.byKey(const Key('simple-next')));
    await tester.pumpAndSettle();
    expect(find.text('Passo 3 de 3'), findsOneWidget);
    expect(find.text('Confira antes de enviar'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('simple-next')));
    await tester.tap(find.byKey(const Key('simple-next')));
    await tester.pumpAndSettle();
    expect(find.text('Enviar para revisão?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('simple-confirm-send')));
    await tester.pumpAndSettle();

    expect(
      find.text('Pronto! Sua notícia foi enviada para revisão.'),
      findsOneWidget,
    );
    final draft = requests.singleWhere(
      (r) => r.url.path == '/content/news/draft',
    );
    final body = jsonDecode(draft.body) as Map<String, dynamic>;
    expect(body['title'], 'Oficina reúne produtores');
    expect(tester.takeException(), isNull);
  });

  testWidgets('completar publicação lista o que falta em linguagem comum', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Completar uma publicação'));
    await tester.pumpAndSettle();

    expect(find.text('Governança pública na UFT'), findsOneWidget);
    expect(
      find.textContaining('Faltam 2 informações'),
      findsOneWidget,
    );
    await tester.tap(find.text('Governança pública na UFT'));
    await tester.pumpAndSettle();
    expect(find.text('Falta preencher: Ano de publicação'), findsOneWidget);
    expect(find.text('Falta preencher: Resumo'), findsOneWidget);
    expect(find.textContaining('nid'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('minhas pendências junta rascunho e tarefa', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Ver minhas pendências'));
    await tester.pumpAndSettle();

    expect(find.text('Oficina no Jalapão'), findsOneWidget);
    expect(find.textContaining('pediu ajustes'), findsOneWidget);
    expect(find.text('Conferir publicação do Jalapão'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
