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
  /// resposta. A usuária é Ana, sem matérias e sem chave de IA.
  Future<void> abrirApp(
    WidgetTester tester,
    Map<String, FutureOr<http.Response> Function()> respostas,
  ) async {
    final todas = <String, FutureOr<http.Response> Function()>{
      'GET /api/usuarios/me': () =>
          json(200, {'id': 'u1', 'nome': 'ana', 'email': 'ana@exemplo.com'}),
      'GET /api/materias': () => json(200, []),
      'GET /api/usuarios/me/chaves': () => json(200, []),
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
    // Só a chave de IA, que Minhas matérias não carrega.
    expect(requisicoes.map((r) => '${r.method} ${r.url.path}'), [
      'GET /api/usuarios/me/chaves',
    ]);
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
      unorderedEquals([
        'GET /api/usuarios/me',
        'GET /api/materias',
        'GET /api/usuarios/me/chaves',
      ]),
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

  group('chave de IA', () {
    const chave = 'sk-ant-api03-segredo';
    final usarChave = find.widgetWithText(OutlinedButton, 'Usar minha chave');
    final configurada = find.text('Chave da Anthropic: configurada');
    final campoChave = find.widgetWithText(TextField, 'Chave da Anthropic');
    final botaoSalvar = find.widgetWithText(FilledButton, 'Salvar');
    final botaoRemover = find.widgetWithText(FilledButton, 'Remover');
    final cancelar = find.widgetWithText(OutlinedButton, 'Cancelar');
    const comChave = [
      {'id': 'k1', 'provedor': 'anthropic'},
    ];

    Iterable<http.Request> envios() => requisicoes.where(
      (r) => '${r.method} ${r.url.path}' == 'POST /api/usuarios/me/chaves',
    );

    Future<void> abrirDialogo(WidgetTester tester) async {
      await tester.tap(usarChave);
      await tester.pumpAndSettle();
    }

    Future<void> digitarESalvar(WidgetTester tester, String texto) async {
      await tester.enterText(campoChave, texto);
      await tester.pump();
      await tester.tap(botaoSalvar);
    }

    testWidgets('enquanto carrega, mostra o indicador, e Sair e Apagar conta '
        'continuam disponíveis', (tester) async {
      final resposta = Completer<http.Response>();
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => resposta.future,
      });

      await tester.tap(find.byTooltip('Conta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Chave de IA'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(usarChave, findsNothing);
      expect(configurada, findsNothing);
      expect(find.text('Sair'), findsOneWidget);
      expect(linkApagar, findsOneWidget);

      resposta.complete(json(200, []));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(usarChave, findsOneWidget);
    });

    testWidgets('se não carregar, mostra o erro e "Tentar de novo", sem '
        'impedir de sair', (tester) async {
      var falhar = true;
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => falhar
            ? json(500, {'mensagem': 'Erro interno.'})
            : json(200, comChave),
      });
      await abrirConta(tester);

      expect(find.text('Erro interno.'), findsOneWidget);
      expect(usarChave, findsNothing);
      expect(find.text('Sair'), findsOneWidget);
      expect(linkApagar, findsOneWidget);

      falhar = false;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.text('Erro interno.'), findsNothing);
      expect(configurada, findsOneWidget);

      await tester.tap(find.text('Sair'));
      await tester.pumpAndSettle();
      expect(find.byType(TelaLogin), findsOneWidget);
    });

    testWidgets('sem chave, explica e oferece "Usar minha chave"', (
      tester,
    ) async {
      await abrirApp(tester, {});
      await abrirConta(tester);

      expect(
        find.text(
          'Gere cartões com IA usando a sua própria conta da Anthropic.',
        ),
        findsOneWidget,
      );
      expect(usarChave, findsOneWidget);
      expect(configurada, findsNothing);
      expect(find.text('Remover'), findsNothing);
    });

    testWidgets('com chave, mostra só que está configurada, com "Remover"', (
      tester,
    ) async {
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => json(200, comChave),
      });
      await abrirConta(tester);

      expect(configurada, findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Remover'), findsOneWidget);
      expect(usarChave, findsNothing);
    });

    testWidgets('o diálogo diz onde criar a chave e quem paga; o campo é '
        'oculto, sem sugestões, e "Salvar" só ativa com texto', (tester) async {
      await abrirApp(tester, {});
      await abrirConta(tester);
      await abrirDialogo(tester);

      expect(
        find.text(
          'Crie a chave em console.anthropic.com. Os cartões que você gerar '
          'passam a ser cobrados na sua conta da Anthropic.',
        ),
        findsOneWidget,
      );
      final campo = tester.widget<TextField>(campoChave);
      expect(campo.obscureText, isTrue);
      expect(campo.autocorrect, isFalse);
      expect(campo.enableSuggestions, isFalse);
      expect(campo.autofillHints, isEmpty);
      expect(campo.smartDashesType, SmartDashesType.disabled);
      expect(tester.widget<FilledButton>(botaoSalvar).enabled, isFalse);

      await tester.enterText(campoChave, '   ');
      await tester.pump();
      expect(tester.widget<FilledButton>(botaoSalvar).enabled, isFalse);
      // Enter com o campo em branco não envia.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(envios(), isEmpty);

      await tester.enterText(campoChave, chave);
      await tester.pump();
      expect(tester.widget<FilledButton>(botaoSalvar).enabled, isTrue);

      // Mostrar e ocultar a chave.
      await tester.tap(find.byTooltip('Mostrar a chave'));
      await tester.pump();
      expect(tester.widget<TextField>(campoChave).obscureText, isFalse);
      await tester.tap(find.byTooltip('Ocultar a chave'));
      await tester.pump();
      expect(tester.widget<TextField>(campoChave).obscureText, isTrue);

      await tester.tap(cancelar);
      await tester.pumpAndSettle();
      expect(dialogo, findsNothing);
      expect(envios(), isEmpty);
      expect(usarChave, findsOneWidget);
    });

    testWidgets('salvar manda a chave sem espaços nas pontas, fecha, mostra '
        'configurada e "Chave salva."; a chave não fica em lugar nenhum', (
      tester,
    ) async {
      await abrirApp(tester, {
        'POST /api/usuarios/me/chaves': () =>
            json(201, {'id': 'k1', 'provedor': 'anthropic'}),
      });
      await abrirConta(tester);
      await abrirDialogo(tester);

      await digitarESalvar(tester, '  $chave\n');
      await tester.pumpAndSettle();

      final envio = envios().single;
      expect(envio.headers['Authorization'], 'Bearer jwt-ana');
      expect(jsonDecode(envio.body), {'provedor': 'anthropic', 'chave': chave});
      expect(dialogo, findsNothing);
      expect(configurada, findsOneWidget);
      expect(usarChave, findsNothing);
      expect(find.text('Chave salva.'), findsOneWidget);
      expect(find.textContaining('sk-ant'), findsNothing);
      expect(find.byType(EditableText), findsNothing);
    });

    for (final (status, mensagem) in [
      (400, 'A chave passa do limite de 500 caracteres.'),
      (422, 'A Anthropic recusou esta chave.'),
      (
        502,
        'Não foi possível falar com a Anthropic para testar a chave. Tente '
            'novamente.',
      ),
      (503, 'Este servidor não está configurado para guardar chaves de IA.'),
    ]) {
      testWidgets('$status mostra a mensagem no campo, com o diálogo aberto e '
          'nada configurado', (tester) async {
        await abrirApp(tester, {
          'POST /api/usuarios/me/chaves': () =>
              json(status, {'mensagem': mensagem}),
        });
        await abrirConta(tester);
        await abrirDialogo(tester);

        await digitarESalvar(tester, chave);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(campoChave).decoration?.errorText,
          mensagem,
        );
        expect(dialogo, findsOneWidget);
        expect(tester.widget<TextField>(campoChave).readOnly, isFalse);
        // Dá para corrigir e tentar de novo.
        expect(tester.widget<FilledButton>(botaoSalvar).enabled, isTrue);
        expect(find.text('Chave salva.'), findsNothing);
        expect(await armazenamento.read(key: 'flipo_token'), 'jwt-ana');

        await tester.tap(cancelar);
        await tester.pumpAndSettle();
        expect(usarChave, findsOneWidget);
        expect(configurada, findsNothing);
      });
    }

    testWidgets('outro erro aparece abaixo do campo, com o diálogo aberto', (
      tester,
    ) async {
      await abrirApp(tester, {
        'POST /api/usuarios/me/chaves': () =>
            json(500, {'mensagem': 'Erro interno.'}),
      });
      await abrirConta(tester);
      await abrirDialogo(tester);

      await digitarESalvar(tester, chave);
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: dialogo, matching: find.text('Erro interno.')),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(campoChave).decoration?.errorText,
        isNull,
      );
    });

    testWidgets('enquanto o servidor testa a chave, o campo e os botões '
        'travam, o diálogo não fecha e não há segundo envio', (tester) async {
      final resposta = Completer<http.Response>();
      await abrirApp(tester, {
        'POST /api/usuarios/me/chaves': () => resposta.future,
      });
      await abrirConta(tester);
      await abrirDialogo(tester);

      await digitarESalvar(tester, chave);
      await tester.pump();

      expect(
        find.descendant(
          of: dialogo,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(campoChave).readOnly, isTrue);
      expect(tester.widget<OutlinedButton>(cancelar).enabled, isFalse);
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(of: dialogo, matching: find.byType(FilledButton)),
            )
            .enabled,
        isFalse,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      expect(dialogo, findsOneWidget);
      expect(envios(), hasLength(1));

      resposta.complete(json(201, {'id': 'k1', 'provedor': 'anthropic'}));
      await tester.pumpAndSettle();
      expect(dialogo, findsNothing);
      expect(configurada, findsOneWidget);
      expect(envios(), hasLength(1));
    });

    testWidgets('"Remover" pede confirmação; cancelar não remove', (
      tester,
    ) async {
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => json(200, comChave),
      });
      await abrirConta(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Remover'));
      await tester.pumpAndSettle();

      expect(find.text('Remover a chave?'), findsOneWidget);
      expect(
        find.text(
          'Sem a sua chave, a geração por IA passa a usar a do servidor, se '
          'ele tiver uma; se não tiver, deixa de funcionar até você '
          'configurar outra.',
        ),
        findsOneWidget,
      );

      await tester.tap(cancelar);
      await tester.pumpAndSettle();
      expect(dialogo, findsNothing);
      expect(exclusoes(), isEmpty);
      expect(configurada, findsOneWidget);
    });

    testWidgets('confirmar remove a chave pelo id e volta a oferecer "Usar '
        'minha chave"', (tester) async {
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => json(200, comChave),
        'DELETE /api/usuarios/me/chaves/k1': () => http.Response('', 204),
      });
      await abrirConta(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Remover'));
      await tester.pumpAndSettle();
      await tester.tap(botaoRemover);
      await tester.pumpAndSettle();

      expect(exclusoes().single.url.path, '/api/usuarios/me/chaves/k1');
      expect(dialogo, findsNothing);
      expect(configurada, findsNothing);
      expect(usarChave, findsOneWidget);
      expect(await armazenamento.read(key: 'flipo_token'), 'jwt-ana');
    });

    testWidgets('erro ao remover fica no diálogo, e a chave continua '
        'configurada', (tester) async {
      await abrirApp(tester, {
        'GET /api/usuarios/me/chaves': () => json(200, comChave),
        'DELETE /api/usuarios/me/chaves/k1': () =>
            json(500, {'mensagem': 'Erro interno.'}),
      });
      await abrirConta(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Remover'));
      await tester.pumpAndSettle();
      await tester.tap(botaoRemover);
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: dialogo, matching: find.text('Erro interno.')),
        findsOneWidget,
      );
      await tester.tap(cancelar);
      await tester.pumpAndSettle();
      expect(configurada, findsOneWidget);
    });
  });
}
