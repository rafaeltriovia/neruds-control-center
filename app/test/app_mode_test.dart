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

upstream.Response _json(Object value, [int status = 200]) => upstream.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() {
    AppModeController.instance.resetForTesting();
    AppSession.instance.clear();
    AppConfig.configureForTesting(bridgeUrl: 'https://bridge.example.test');
    http.setClientForTesting(
      MockClient((request) async {
        if (request.url.path == '/portal/snapshot') {
          return _json({
            'online': true,
            'portal_url': 'https://portal.example.test',
            'content_types': ['page', 'noticia'],
            'latest_news': [],
          });
        }
        return _json({'items': []});
      }),
    );
  });

  tearDown(() {
    AppModeController.instance.resetForTesting();
    AppSession.instance.clear();
    AppConfig.configureForTesting();
    http.resetClientForTesting();
  });

  testWidgets('modo Simples é o padrão e mostra tarefas do dia a dia', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const NerudsControlApp());
    await tester.pumpAndSettle();

    expect(find.text('O que você quer fazer hoje?'), findsOneWidget);
    expect(find.text('Criar uma notícia'), findsOneWidget);
    expect(find.text('Completar uma publicação'), findsOneWidget);
    expect(find.text('Monitoramento'), findsNothing);
    expect(find.text('Muse'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('modo Avançado libera navegação completa e Muse', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const NerudsControlApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avançado').first);
    await tester.pumpAndSettle();

    expect(find.text('Monitoramento'), findsWidgets);
    expect(find.text('Muse'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
