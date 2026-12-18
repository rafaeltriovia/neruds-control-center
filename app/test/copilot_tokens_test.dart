import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as upstream;
import 'package:http/testing.dart';
import 'package:neruds_control_center/app_config.dart';
import 'package:neruds_control_center/app_session.dart';
import 'package:neruds_control_center/bridge_http.dart' as http;
import 'package:neruds_control_center/copilot_page.dart';

upstream.Response _json(Object value, [int status = 200]) => upstream.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final tokens = <Map<String, dynamic>>[];

  setUp(() {
    tokens.clear();
    AppSession.instance.clear();
    AppSession.instance.setSession(
      tokenValue: 'fixture-coord',
      usernameValue: 'coordenador.test',
      canReviewValue: true,
      canPublishValue: true,
    );
    AppConfig.configureForTesting(bridgeUrl: 'https://bridge.example.test');
    http.setClientForTesting(
      MockClient((request) async {
        switch (request.url.path) {
          case '/copilot/proposals':
            return _json({'items': []});
          case '/copilot/service-tokens':
            if (request.method == 'POST') {
              final token = {
                'id': 1,
                'name': 'muse',
                'scopes': ['proposals:create', 'proposals:result'],
                'created_by': 'coordenador.test',
                'created_at': '2026-12-18T00:00:00+00:00',
                'expires_at': '2027-03-18T00:00:00+00:00',
                'revoked': false,
              };
              tokens.add(token);
              return _json({
                'ok': true,
                'token': {...token, 'secret': 'ncc_svc_exemplo_segredo'},
              }, 201);
            }
            return _json({'items': tokens});
          default:
            if (request.method == 'DELETE' &&
                request.url.path.startsWith('/copilot/service-tokens/')) {
              tokens.first['revoked'] = true;
              return _json({'ok': true, 'token': tokens.first});
            }
            return _json({'detail': 'não encontrado'}, 404);
        }
      }),
    );
  });

  testWidgets('coordenação cria acesso, vê o segredo uma vez e revoga', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CopilotPage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Acesso do Muse'), findsOneWidget);
    expect(find.text('Nenhum acesso criado ainda.'), findsOneWidget);

    await tester.tap(find.text('Criar acesso').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar acesso').last);
    await tester.pumpAndSettle();

    expect(find.text('Guarde este acesso agora'), findsOneWidget);
    expect(find.textContaining('ncc_svc_exemplo_segredo'), findsOneWidget);
    await tester.tap(find.text('Já guardei'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ncc_svc_exemplo_segredo'), findsNothing);

    await tester.tap(find.text('Revogar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revogar').last);
    await tester.pumpAndSettle();
    expect(find.text('Revogado'), findsOneWidget);
  });

  testWidgets('revisor sem publicar não vê a gestão de acesso', (tester) async {
    AppSession.instance.setSession(
      tokenValue: 'fixture-revisor',
      usernameValue: 'revisor.test',
      canReviewValue: true,
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CopilotPage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Acesso do Muse'), findsNothing);
  });
}
