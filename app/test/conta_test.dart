import 'dart:async';
import 'dart:convert';

import 'package:flipo/main.dart';
import 'package:flipo/telas/autenticacao.dart';
import 'package:flipo/telas/conta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const armazenamento = FlutterSecureStorage();
  late List<http.Request> requisicoes;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'flipo_token': 'jwt-ana'});
    requisicoes = [];
  });

  http.Response json(int status, Object corpo) => http.Response.bytes(
    utf8.encode(jsonEncode(corpo)),
    status,
    headers: {'content-type': 'application/json'},
  );

  Map<String, Object> materia(String id, int ativos, int arquivados) => {
    'id': id,
    'nome': 'Matéria $id',
    'totalAtivos': ativos,
    'totalArquivados': arquivados,
  };

  /// Abre o app já logado, com um backend falso: [respostas] mapeia "MÉTODO caminho" para a
  /// resposta. A usuária é Ana, sem matérias.
  Future<void> abrirApp(
    WidgetTester tester,
    Map<String, FutureOr<http.Response> Function()> respostas,
  ) async {
    final todas = <String, FutureOr<http.Response> Function()>{
      'GET /api/usuarios/me': () =>
          json(200, {'id': 'u1', 'nome': 'ana', 'email': 'ana@exemplo.com'}),
      'GET /api/materias': () => json(200, []),
      ...respostas,
    };
    await tester.pumpWidget(
      FlipoApp(
        httpClient: MockClient((requisicao) async {
          requisicoes.add(requisicao);
          return todas['${requisicao.method} ${requisicao.url.path}']!();
        }),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> abrirConta(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Conta'));
    await tester.pumpAndSettle();
  }

  final linkApagar = find.widgetWithText(TextButton, 'Apagar conta');
  final botaoApagar = find.widgetWithText(FilledButton, 'Apagar conta');
  final campoSenha = find.widgetWithText(TextField, 'Senha');
  final dialogo = find.byType(AlertDialog);

  Future<void> abrirConfirmacao(WidgetTester tester) async {
    await tester.tap(linkApagar);
    await tester.pumpAndSettle();
  }

  Iterable<http.Request> exclusoes() =>
      requisicoes.where((r) => r.method == 'DELETE');

  testWidgets('mostra avatar com a inicial, nome e e-mail, com o que Minhas '
      'matérias já carregou', (tester) async {
    await abrirApp(tester, {});
    requisicoes.clear();

    await abrirConta(tester);

    expect(find.byType(TelaConta), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TelaConta),
        matching: find.descendant(
          of: find.byType(CircleAvatar),
          matching: find.text('A'),
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('ana@exemplo.com'), findsOneWidget);
    expect(find.text('Sair'), findsOneWidget);
    expect(linkApagar, findsOneWidget);
    expect(requisicoes, isEmpty);
  });

  testWidgets('se Minhas matérias não carregou, a Conta busca a usuária; a '
      'falha não impede de sair', (tester) async {
    var falhar = true;
    await abrirApp(tester, {
      'GET /api/usuarios/me': () => falhar
          ? json(500, {'mensagem': 'Erro interno.'})
          : json(200, {'id': 'u1', 'nome': 'Ana', 'email': 'ana@exemplo.com'}),
    });
    requisicoes.clear();

    await abrirConta(tester);
    expect(
      requisicoes.map((r) => '${r.method} ${r.url.path}'),
      unorderedEquals(['GET /api/usuarios/me', 'GET /api/materias']),
    );
    expect(find.text('Erro interno.'), findsOneWidget);
    expect(find.text('Sair'), findsOneWidget);

    falhar = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(find.text('Erro interno.'), findsNothing);
    expect(find.text('ana@exemplo.com'), findsOneWidget);

    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();
    expect(find.byType(TelaLogin), findsOneWidget);
    expect(await armazenamento.read(key: 'flipo_token'), isNull);
  });

  testWidgets('enquanto a usuária carrega, Sair já funciona', (tester) async {
    final resposta = Completer<http.Response>();
    var primeira = true;
    await abrirApp(tester, {
      'GET /api/usuarios/me': () {
        if (primeira) {
          primeira = false;
          return json(500, {'mensagem': 'Erro interno.'});
        }
        return resposta.future;
      },
    });

    // O indicador gira enquanto a resposta não vem: sem pumpAndSettle.
    await tester.tap(find.byTooltip('Conta'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();

    expect(find.byType(TelaLogin), findsOneWidget);
    resposta.complete(
      json(200, {'id': 'u1', 'nome': 'Ana', 'email': 'ana@exemplo.com'}),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TelaLogin), findsOneWidget);
  });

  group('a confirmação diz o que vai ser apagado', () {
    const fim = 'Não dá para desfazer.';
    for (final (caso, materias, texto) in [
      (
        'matérias e cartões, ativos e arquivados',
        [materia('m1', 3, 1), materia('m2', 0, 2), materia('m3', 0, 0)],
        'Isto apaga para sempre sua conta, 3 matérias e 6 cartões. $fim',
      ),
      (
        'no singular',
        [materia('m1', 0, 1)],
        'Isto apaga para sempre sua conta, 1 matéria e 1 cartão. $fim',
      ),
      (
        'matérias sem cartões',
        [materia('m1', 0, 0), materia('m2', 0, 0)],
        'Isto apaga para sempre sua conta e 2 matérias. $fim',
      ),
      ('sem matérias', <Object>[], 'Isto apaga para sempre sua conta. $fim'),
    ]) {
      testWidgets(caso, (tester) async {
        await abrirApp(tester, {
          'GET /api/materias': () => json(200, materias),
        });
        await abrirConta(tester);
        await abrirConfirmacao(tester);

        expect(find.text('Apagar conta?'), findsOneWidget);
        expect(find.text(texto), findsOneWidget);
      });
    }

    testWidgets('sem as matérias, a frase fica sem números', (tester) async {
      await abrirApp(tester, {
        'GET /api/materias': () => json(500, {'mensagem': 'Erro interno.'}),
      });
      await abrirConta(tester);
      await abrirConfirmacao(tester);

      expect(
        find.text(
          'Isto apaga para sempre sua conta e todas as suas matérias e '
          'cartões. $fim',
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('"Apagar conta" só ativa com a senha preenchida, e cancelar não '
      'apaga', (tester) async {
    await abrirApp(tester, {});
    await abrirConta(tester);
    await abrirConfirmacao(tester);

    final campo = tester.widget<TextField>(campoSenha);
    expect(campo.obscureText, isTrue);
    expect(campo.autofillHints, [AutofillHints.password]);
    expect(tester.widget<FilledButton>(botaoApagar).enabled, isFalse);

    await tester.enterText(campoSenha, '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(botaoApagar).enabled, isFalse);
    // Enter com a senha em branco não envia.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(exclusoes(), isEmpty);

    await tester.enterText(campoSenha, 'segredo123');
    await tester.pump();
    expect(tester.widget<FilledButton>(botaoApagar).enabled, isTrue);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(dialogo, findsNothing);
    expect(find.byType(TelaConta), findsOneWidget);
    expect(exclusoes(), isEmpty);
  });

  testWidgets('senha errada mostra "Senha incorreta." no campo, com o diálogo '
      'aberto e a sessão intacta', (tester) async {
    await abrirApp(tester, {
      'DELETE /api/usuarios/me': () =>
          json(403, {'mensagem': 'Senha incorreta.'}),
    });
    await abrirConta(tester);
    await abrirConfirmacao(tester);

    await tester.enterText(campoSenha, 'errada');
    await tester.pump();
    await tester.tap(botaoApagar);
    await tester.pumpAndSettle();

    expect(jsonDecode(exclusoes().single.body), {'senha': 'errada'});
    expect(
      tester.widget<TextField>(campoSenha).decoration?.errorText,
      'Senha incorreta.',
    );
    expect(dialogo, findsOneWidget);
    expect(find.byType(TelaConta), findsOneWidget);
    expect(await armazenamento.read(key: 'flipo_token'), 'jwt-ana');
    expect(find.text('Sua sessão expirou. Entre de novo.'), findsNothing);
    // Dá para tentar de novo.
    expect(tester.widget<FilledButton>(botaoApagar).enabled, isTrue);
  });

  testWidgets('outro erro aparece no diálogo, que continua aberto', (
    tester,
  ) async {
    await abrirApp(tester, {
      'DELETE /api/usuarios/me': () => json(500, {'mensagem': 'Erro interno.'}),
    });
    await abrirConta(tester);
    await abrirConfirmacao(tester);

    await tester.enterText(campoSenha, 'segredo123');
    await tester.pump();
    await tester.tap(botaoApagar);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: dialogo, matching: find.text('Erro interno.')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(campoSenha).decoration?.errorText, isNull);
    expect(await armazenamento.read(key: 'flipo_token'), 'jwt-ana');
  });

  testWidgets('enquanto apaga, o campo e os botões travam e o diálogo não '
      'fecha', (tester) async {
    final resposta = Completer<http.Response>();
    await abrirApp(tester, {'DELETE /api/usuarios/me': () => resposta.future});
    await abrirConta(tester);
    await abrirConfirmacao(tester);

    await tester.enterText(campoSenha, 'segredo123');
    await tester.pump();
    await tester.tap(botaoApagar);
    await tester.pump();

    expect(
      find.descendant(
        of: dialogo,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(campoSenha).readOnly, isTrue);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Cancelar'),
          )
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(of: dialogo, matching: find.byType(FilledButton)),
          )
          .enabled,
      isFalse,
    );
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(dialogo, findsOneWidget);
    expect(exclusoes(), hasLength(1));

    resposta.complete(http.Response('', 204));
    await tester.pumpAndSettle();
    expect(find.byType(TelaLogin), findsOneWidget);
  });

  testWidgets('apagar (com Enter) limpa o token e volta ao login com "Conta '
      'apagada."', (tester) async {
    await abrirApp(tester, {
      'DELETE /api/usuarios/me': () => http.Response('', 204),
    });
    await abrirConta(tester);
    await abrirConfirmacao(tester);
    requisicoes.clear();

    await tester.enterText(campoSenha, 'segredo123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final requisicao = exclusoes().single;
    expect(requisicao.url.path, '/api/usuarios/me');
    expect(jsonDecode(requisicao.body), {'senha': 'segredo123'});
    expect(await armazenamento.read(key: 'flipo_token'), isNull);
    expect(find.byType(TelaLogin), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Conta apagada.'), findsOneWidget);
    expect(find.text('Sua sessão expirou. Entre de novo.'), findsNothing);
    // Ao fechar a Conta, a lista não recarrega: a sessão acabou.
    expect(requisicoes, hasLength(1));
  });

  testWidgets('401 ao apagar volta ao login como sessão expirada', (
    tester,
  ) async {
    await abrirApp(tester, {
      'DELETE /api/usuarios/me': () => http.Response('', 401),
    });
    await abrirConta(tester);
    await abrirConfirmacao(tester);

    await tester.enterText(campoSenha, 'segredo123');
    await tester.pump();
    await tester.tap(botaoApagar);
    await tester.pumpAndSettle();

    expect(find.byType(TelaLogin), findsOneWidget);
    expect(dialogo, findsNothing);
    expect(await armazenamento.read(key: 'flipo_token'), isNull);
    expect(find.text('Sua sessão expirou. Entre de novo.'), findsOneWidget);
    expect(find.text('Conta apagada.'), findsNothing);
  });
}
