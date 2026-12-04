import 'dart:async';
import 'dart:convert';

import 'package:flipo/api/api_client.dart';
import 'package:flipo/main.dart';
import 'package:flipo/telas/autenticacao.dart';
import 'package:flipo/telas/gerar_ia.dart';
import 'package:flipo/telas/materias.dart';
import 'package:flipo/telas/revisao.dart';
import 'package:flipo/theme.dart';
import 'package:flipo/widgets/aviso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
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

  /// O cartão criado, como o backend devolve para o `POST .../cartoes`.
  http.Response criado(http.Request requisicao) {
    final corpo = jsonDecode(requisicao.body) as Map<String, dynamic>;
    return json(201, {
      'id': 'c${requisicoes.length}',
      ...corpo,
      'origem': 'manual',
      'arquivado': false,
    });
  }

  List<Object?> corposDosPosts() => [
    for (final r in requisicoes)
      if (r.method == 'POST') jsonDecode(r.body),
  ];

  // `FilledButton.icon` cria uma subclasse, que `find.byType` não acha.
  Finder botao(String rotulo) => find.ancestor(
    of: find.text(rotulo),
    matching: find.byWidgetPredicate((w) => w is FilledButton),
  );

  bool habilitado(WidgetTester tester, Finder f) =>
      tester.widget<ButtonStyleButton>(f).onPressed != null;

  /// A ação [rotulo] (Aceitar, Editar, Descartar) do cartão da Revisão com a [pergunta].
  Finder acao(String pergunta, String rotulo) => find.descendant(
    of: find.ancestor(of: find.text(pergunta), matching: find.byType(Card)),
    matching: find.ancestor(
      of: find.text(rotulo),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ),
  );

  Finder estadoDe(String pergunta, String estado) => find.descendant(
    of: find.ancestor(of: find.text(pergunta), matching: find.byType(Card)),
    matching: find.text(estado),
  );

  final campoPergunta = find.widgetWithText(TextFormField, 'Pergunta');
  final campoResposta = find.widgetWithText(TextFormField, 'Resposta');

  /// Espera o aviso da Revisão sumir sozinho (ele dura 4 s) e a tela assentar.
  Future<void> esperarAvisoSair(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  group('pelo app', () {
    /// Abre o app logado, com a matéria Redes, e entra em "Adicionar cartão". [respostas] mapeia
    /// "MÉTODO caminho" para a resposta do backend falso.
    Future<void> abrirAdicionar(
      WidgetTester tester,
      Map<String, FutureOr<http.Response> Function(http.Request)> respostas,
    ) async {
      final todas = <String, FutureOr<http.Response> Function(http.Request)>{
        'GET /api/usuarios/me': (_) =>
            json(200, {'id': 'u1', 'nome': 'Ana', 'email': 'ana@exemplo.com'}),
        'GET /api/materias/m1/topicos': (_) => json(200, []),
        ...respostas,
      };
      await tester.pumpWidget(
        FlipoApp(
          httpClient: MockClient((requisicao) async {
            requisicoes.add(requisicao);
            return todas['${requisicao.method} ${requisicao.url.path}']!(
              requisicao,
            );
          }),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redes'));
      await tester.pumpAndSettle();
      await tester.tap(botao('Adicionar cartão'));
      await tester.pumpAndSettle();
    }

    Map<String, Object> redes(int ativos) => {
      'id': 'm1',
      'nome': 'Redes',
      'totalAtivos': ativos,
      'totalArquivados': 0,
    };

    /// `GET /api/materias`: antes de salvar, sem cartões; nas recargas seguintes, com um.
    FutureOr<http.Response> Function(http.Request) listagem() {
      var chamadas = 0;
      return (_) => json(200, [redes(chamadas++ == 0 ? 0 : 1)]);
    }

    Future<void> irParaRevisao(WidgetTester tester) async {
      await tester.tap(find.text('Criar manualmente'));
      await tester.pumpAndSettle();
      await tester.enterText(campoPergunta, '  O que é TCP? ');
      await tester.enterText(campoResposta, ' Um protocolo confiável. ');
      await tester.tap(botao('Ir para revisão'));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra os dois caminhos, ambos habilitados', (tester) async {
      await abrirAdicionar(tester, {'GET /api/materias': listagem()});

      expect(find.text('Como você quer criar?'), findsOneWidget);
      expect(find.text('Digite a pergunta e a resposta'), findsOneWidget);
      expect(
        find.text('A partir de um texto colado ou de um PDF'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Nos dois caminhos você revisa tudo antes de salvar — nenhum '
          'cartão entra na matéria sem passar pela revisão.',
        ),
        findsOneWidget,
      );
      ListTile caminho(String titulo) =>
          tester.widget<ListTile>(find.widgetWithText(ListTile, titulo));
      expect(caminho('Criar manualmente').enabled, isTrue);
      expect(caminho('Gerar com IA').enabled, isTrue);

      await tester.tap(find.text('Gerar com IA'));
      await tester.pumpAndSettle();
      expect(find.byType(TelaGerarIa), findsOneWidget);
      expect(find.text('Como você quer criar?'), findsNothing);
    });

    testWidgets('o formulário manual valida e leva à Revisão com o cartão '
        'pendente, sem salvar nada', (tester) async {
      await abrirAdicionar(tester, {'GET /api/materias': listagem()});
      await tester.tap(find.text('Criar manualmente'));
      await tester.pumpAndSettle();
      expect(find.text('Novo cartão'), findsOneWidget);
      // A matéria de destino, no texto de apoio.
      expect(find.text('Redes · criação manual'), findsOneWidget);
      expect(
        find.text('Você confere o cartão na revisão antes de salvar.'),
        findsOneWidget,
      );

      await tester.tap(botao('Ir para revisão'));
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsOneWidget);
      expect(find.text('Informe a resposta.'), findsOneWidget);

      // Só espaços não conta.
      await tester.enterText(campoPergunta, '   ');
      await tester.enterText(campoResposta, 'Um protocolo confiável.');
      await tester.tap(botao('Ir para revisão'));
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsOneWidget);
      expect(find.text('Informe a resposta.'), findsNothing);
      expect(find.text('Revisar cartão (1)'), findsNothing);

      await tester.enterText(campoPergunta, '  O que é TCP? ');
      await tester.tap(botao('Ir para revisão'));
      await tester.pumpAndSettle();

      expect(find.text('Revisar cartão (1)'), findsOneWidget);
      expect(find.text('Nada é salvo sem o seu Aceitar'), findsOneWidget);
      expect(find.text('O que é TCP?'), findsOneWidget);
      expect(find.text('Um protocolo confiável.'), findsOneWidget);
      expect(find.text('manual'), findsOneWidget);
      expect(estadoDe('O que é TCP?', 'pendente'), findsOneWidget);
      expect(find.text('1 pendente'), findsOneWidget);
      expect(find.textContaining('Confirmar'), findsNothing);
      expect(corposDosPosts(), isEmpty);

      // Voltar pergunta antes (o cartão pendente não será salvo), e o formulário continua
      // preenchido.
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('1 cartão pendente não será salvo.'), findsOneWidget);
      await tester.tap(find.text('Sair'));
      await tester.pumpAndSettle();
      expect(find.text('Novo cartão'), findsOneWidget);
      expect(find.text('  O que é TCP? '), findsOneWidget);
      expect(corposDosPosts(), isEmpty);
    });

    testWidgets('o formulário não mostra erro antes de tentar; depois da '
        'tentativa, o erro some e volta enquanto o usuário digita', (
      tester,
    ) async {
      await abrirAdicionar(tester, {'GET /api/materias': listagem()});
      await tester.tap(find.text('Criar manualmente'));
      await tester.pumpAndSettle();

      // Escrever e apagar, antes de tocar no botão, não acusa nada.
      await tester.enterText(campoPergunta, 'O que');
      await tester.pump();
      await tester.enterText(campoPergunta, '');
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsNothing);
      expect(find.text('Informe a resposta.'), findsNothing);

      await tester.tap(botao('Ir para revisão'));
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsOneWidget);
      expect(find.text('Informe a resposta.'), findsOneWidget);

      // O erro do campo preenchido some sem tocar de novo no botão; o do outro fica.
      await tester.enterText(campoPergunta, 'O que é TCP?');
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsNothing);
      expect(find.text('Informe a resposta.'), findsOneWidget);

      await tester.enterText(campoResposta, 'Um protocolo confiável.');
      await tester.pump();
      expect(find.text('Informe a resposta.'), findsNothing);

      // E volta se o campo ficar vazio (ou só com espaços).
      await tester.enterText(campoPergunta, '   ');
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsOneWidget);

      expect(find.text('Novo cartão'), findsOneWidget);
      expect(corposDosPosts(), isEmpty);
    });

    testWidgets('aceitar salva na hora e volta sozinho para a matéria, com o '
        'aviso no singular', (tester) async {
      await abrirAdicionar(tester, {
        'GET /api/materias': listagem(),
        'POST /api/materias/m1/cartoes': criado,
      });
      await irParaRevisao(tester);

      await tester.tap(acao('O que é TCP?', 'Aceitar'));
      await tester.pumpAndSettle();

      expect(corposDosPosts(), [
        {'pergunta': 'O que é TCP?', 'resposta': 'Um protocolo confiável.'},
      ]);
      expect(find.text('O que é TCP?'), findsNothing);
      expect(find.text('1 salvo'), findsOneWidget);
      expect(find.text('Cartão salvo'), findsOneWidget);

      // Sem pendentes, volta quando o aviso sai.
      await esperarAvisoSair(tester);
      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Como você quer criar?'), findsNothing);
      expect(find.text('1 cartão salvo em Estudar cartões'), findsOneWidget);
      // A matéria recarregou os totais.
      expect(find.text('1 ativo'), findsOneWidget);
      expect(corposDosPosts(), hasLength(1));
    });

    testWidgets('"Desfazer" do aceite apaga o cartão e o devolve pendente; '
        'aceitar de novo salva outra vez', (tester) async {
      await abrirAdicionar(tester, {
        'GET /api/materias': listagem(),
        'POST /api/materias/m1/cartoes': (r) => json(201, {
          'id': 'tcp',
          ...jsonDecode(r.body) as Map<String, dynamic>,
          'origem': 'manual',
          'arquivado': false,
        }),
        'DELETE /api/cartoes/tcp': (_) => http.Response('', 204),
      });
      await irParaRevisao(tester);
      await tester.tap(acao('O que é TCP?', 'Aceitar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(
        [for (final r in requisicoes) '${r.method} ${r.url.path}'],
        containsAllInOrder([
          'POST /api/materias/m1/cartoes',
          'DELETE /api/cartoes/tcp',
        ]),
      );
      expect(estadoDe('O que é TCP?', 'pendente'), findsOneWidget);
      expect(find.text('1 pendente'), findsOneWidget);

      // Com o cartão pendente de novo, a Revisão não volta sozinha.
      await esperarAvisoSair(tester);
      expect(find.text('Revisar cartão (1)'), findsOneWidget);

      await tester.tap(acao('O que é TCP?', 'Aceitar'));
      await tester.pumpAndSettle();
      expect(corposDosPosts(), hasLength(2));
      await esperarAvisoSair(tester);
      expect(find.text('1 cartão salvo em Estudar cartões'), findsOneWidget);
    });

    testWidgets('descartar o único cartão esvazia a lista, sem salvar; '
        '"Desfazer" o devolve, sair sem ele não pergunta, e sem desfazer volta '
        'sozinho para a matéria, sem aviso', (tester) async {
      await abrirAdicionar(tester, {'GET /api/materias': listagem()});
      await irParaRevisao(tester);

      await tester.tap(acao('O que é TCP?', 'Descartar'));
      await tester.pumpAndSettle();
      expect(find.text('O que é TCP?'), findsNothing);
      expect(find.text('Revisar cartão (1)'), findsOneWidget);
      expect(find.text('1 descartado'), findsOneWidget);
      expect(find.text('Cartão descartado'), findsOneWidget);
      // Um cartão só: o "Desfazer" do aviso basta.
      expect(find.textContaining('Restaurar descartados'), findsNothing);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(estadoDe('O que é TCP?', 'pendente'), findsOneWidget);
      expect(find.text('1 pendente'), findsOneWidget);

      // Sem pendentes, nada se perde ao sair: volta ao formulário, ainda preenchido.
      await tester.tap(acao('O que é TCP?', 'Descartar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Novo cartão'), findsOneWidget);
      expect(find.text('  O que é TCP? '), findsOneWidget);
      expect(find.text('Cartão descartado'), findsNothing);

      // Descartado e sem desfazer: quando o aviso sai, volta para a matéria, sem aviso.
      await tester.tap(botao('Ir para revisão'));
      await tester.pumpAndSettle();
      await tester.tap(acao('O que é TCP?', 'Descartar'));
      await tester.pumpAndSettle();
      await esperarAvisoSair(tester);
      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Novo cartão'), findsNothing);
      expect(find.byType(Aviso), findsNothing);
      expect(corposDosPosts(), isEmpty);
    });

    testWidgets('401 ao salvar volta ao login sem erro', (tester) async {
      await abrirAdicionar(tester, {
        'GET /api/materias': listagem(),
        'POST /api/materias/m1/cartoes': (_) => http.Response('', 401),
      });
      await irParaRevisao(tester);
      await tester.tap(acao('O que é TCP?', 'Aceitar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TelaLogin), findsOneWidget);
      expect(find.text('Sua sessão expirou. Entre de novo.'), findsOneWidget);
    });

    testWidgets('401 que chega depois de a Revisão sair não mexe nela', (
      tester,
    ) async {
      final resposta = Completer<http.Response>();
      await abrirAdicionar(tester, {
        'GET /api/materias': listagem(),
        'POST /api/materias/m1/cartoes': (_) => resposta.future,
      });
      await irParaRevisao(tester);
      await tester.tap(acao('O que é TCP?', 'Aceitar'));
      await tester.pump();

      // Outra requisição expirou a sessão enquanto o salvamento estava no ar.
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((rota) => rota.isFirst);
      await const FlutterSecureStorage().delete(key: 'flipo_token');
      await tester.pumpAndSettle();
      resposta.complete(http.Response('', 401));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TelaMinhasMaterias), findsOneWidget);
    });
  });

  group('a Revisão', () {
    // O que cada chamada de `salvar` recebeu: (pergunta, resposta, origem) de cada cartão.
    late List<List<(String, String, String)>> recebidos;
    // Os ids que `apagar` recebeu.
    late List<String> apagados;
    // Se não for null, `salvar` lança isto.
    Object? falha;
    // Os ids em que `apagar` falha, com "Erro interno.".
    late Set<String> falhamAoApagar;
    // Se não for null, `apagar` só termina quando isto termina.
    Future<void>? esperaAoApagar;
    // Se não for null, `salvar` só termina quando isto termina.
    Future<void>? espera;
    late int ids;
    FimDaRevisao? fim;
    late bool fechou;

    setUp(() {
      recebidos = [];
      apagados = [];
      falha = null;
      falhamAoApagar = {};
      esperaAoApagar = null;
      espera = null;
      ids = 0;
      fim = null;
      fechou = false;
    });

    Future<List<String>> salvarFalso(List<SugestaoDeCartao> cartoes) async {
      recebidos.add([
        for (final c in cartoes) (c.pergunta, c.resposta, c.origem),
      ]);
      if (espera case final f?) await f;
      if (falha case final erro?) throw erro;
      return [for (final _ in cartoes) 'c${ids++}'];
    }

    Future<void> apagarFalso(String id) async {
      apagados.add(id);
      if (esperaAoApagar case final f?) await f;
      if (falhamAoApagar.contains(id)) {
        throw ApiException(500, 'Erro interno.');
      }
    }

    SugestaoDeCartao sugestao(String n, {String origem = 'ia'}) =>
        SugestaoDeCartao(
          pergunta: 'Pergunta $n',
          resposta: 'Resposta $n',
          origem: origem,
        );

    /// Abre a Revisão por cima de uma tela vazia, que guarda o que ela devolve ao fechar.
    Future<void> abrirRevisao(
      WidgetTester tester,
      List<SugestaoDeCartao> sugestoes,
    ) async {
      // Alta o bastante para todos os cartões estarem na tela (a lista só monta os visíveis).
      tester.view.physicalSize = const Size(480, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: temaFlipo,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  fim = await Navigator.of(context).push<FimDaRevisao>(
                    MaterialPageRoute(
                      builder: (_) => TelaRevisao(
                        sugestoes: sugestoes,
                        salvar: salvarFalso,
                        apagar: apagarFalso,
                      ),
                    ),
                  );
                  fechou = true;
                },
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    Future<void> tocar(
      WidgetTester tester,
      String pergunta,
      String rotulo,
    ) async {
      await tester.tap(acao(pergunta, rotulo));
      await tester.pumpAndSettle();
    }

    /// O topo de cada cartão da lista, na ordem das [perguntas].
    List<double> topos(WidgetTester tester, List<String> perguntas) => [
      for (final p in perguntas) tester.getRect(find.text(p)).top,
    ];

    testWidgets('abre com tudo pendente, sem "Confirmar revisão" e sem salvar '
        'nada', (tester) async {
      await abrirRevisao(tester, [
        sugestao('1'),
        sugestao('2'),
        sugestao('3', origem: 'manual'),
      ]);
      expect(find.text('Revisar sugestões (3)'), findsOneWidget);
      expect(find.text('Nada é salvo sem o seu Aceitar'), findsOneWidget);
      expect(find.text('IA'), findsNWidgets(2));
      expect(find.text('manual'), findsOneWidget);
      expect(find.text('pendente'), findsNWidgets(3));
      expect(find.text('3 pendentes'), findsOneWidget);
      expect(find.textContaining('Confirmar'), findsNothing);
      for (final n in ['1', '2', '3']) {
        for (final rotulo in ['Aceitar', 'Editar', 'Descartar']) {
          expect(habilitado(tester, acao('Pergunta $n', rotulo)), isTrue);
        }
      }
      expect(recebidos, isEmpty);
    });

    testWidgets('aceitar salva só aquele cartão, na hora, e o tira da lista; '
        '"Desfazer" o apaga e o devolve pendente ao mesmo lugar', (
      tester,
    ) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      final perguntas = ['Pergunta 1', 'Pergunta 2', 'Pergunta 3'];
      final antes = topos(tester, perguntas);

      await tocar(tester, 'Pergunta 2', 'Aceitar');

      // Nenhuma gravação dos cartões em que o usuário não tocou.
      expect(recebidos, [
        [('Pergunta 2', 'Resposta 2', 'ia')],
      ]);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(find.text('Revisar sugestões (3)'), findsOneWidget);
      expect(find.text('1 salvo · 2 pendentes'), findsOneWidget);
      // Com 2 pendentes, "Aceitar pendentes" continua.
      expect(find.text('Aceitar pendentes (2)'), findsOneWidget);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(apagados, ['c0']);
      expect(estadoDe('Pergunta 2', 'pendente'), findsOneWidget);
      expect(topos(tester, perguntas), antes);
      expect(find.text('3 pendentes'), findsOneWidget);
      expect(find.text('Cartão salvo'), findsNothing);
      expect(recebidos, hasLength(1));
      expect(fechou, isFalse);
    });

    testWidgets('enquanto salva, o cartão fica na lista com as ações '
        'desabilitadas, e dois toques seguidos salvam uma vez só', (
      tester,
    ) async {
      final salvamento = Completer<void>();
      espera = salvamento.future;
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);

      await tester.tap(acao('Pergunta 1', 'Aceitar'));
      await tester.tap(acao('Pergunta 1', 'Aceitar'));
      await tester.pump();

      expect(recebidos, hasLength(1));
      expect(estadoDe('Pergunta 1', 'salvando'), findsOneWidget);
      for (final rotulo in ['Aceitar', 'Editar', 'Descartar']) {
        expect(habilitado(tester, acao('Pergunta 1', rotulo)), isFalse);
        expect(habilitado(tester, acao('Pergunta 2', rotulo)), isTrue);
      }
      expect(find.text('2 pendentes'), findsOneWidget);
      // Só um pendente que não está sendo salvo: sem "Aceitar pendentes".
      expect(find.textContaining('Aceitar pendentes'), findsNothing);

      // Voltar com a gravação no ar não faz nada.
      await tester.pageBack();
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fechou, isFalse);

      salvamento.complete();
      await tester.pumpAndSettle();
      expect(recebidos, hasLength(1));
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('1 salvo · 1 pendente'), findsOneWidget);
    });

    testWidgets('falha ao salvar devolve o cartão pendente com o erro, e '
        'tentar de novo salva', (tester) async {
      falha = ApiException(500, 'Erro interno.');
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);

      await tocar(tester, 'Pergunta 1', 'Aceitar');
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(estadoDe('Pergunta 1', 'Erro interno.'), findsOneWidget);
      expect(estadoDe('Pergunta 2', 'Erro interno.'), findsNothing);
      expect(find.text('2 pendentes'), findsOneWidget);
      expect(find.text('Cartão salvo'), findsNothing);

      falha = null;
      await tocar(tester, 'Pergunta 1', 'Aceitar');
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('Erro interno.'), findsNothing);
      expect(find.text('1 salvo · 1 pendente'), findsOneWidget);
      expect(recebidos, [
        [('Pergunta 1', 'Resposta 1', 'ia')],
        [('Pergunta 1', 'Resposta 1', 'ia')],
      ]);
    });

    testWidgets('cancelar a edição não salva nada; "Salvar" na edição salva o '
        'texto novo na hora, com "Desfazer"', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);

      await tocar(tester, 'Pergunta 1', 'Editar');
      expect(find.text('Editar cartão'), findsOneWidget);
      await tester.enterText(campoPergunta, 'Outra pergunta');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(find.text('Outra pergunta'), findsNothing);
      expect(recebidos, isEmpty);

      // O mesmo formulário, já preenchido, com a mesma validação.
      await tocar(tester, 'Pergunta 1', 'Editar');
      expect(find.text('Resposta 1'), findsOneWidget);
      await tester.enterText(campoPergunta, ' ');
      await tester.tap(botao('Salvar'));
      await tester.pump();
      expect(find.text('Informe a pergunta.'), findsOneWidget);
      await tester.enterText(campoPergunta, ' Outra pergunta ');
      await tester.tap(botao('Salvar'));
      await tester.pumpAndSettle();

      expect(recebidos, [
        [('Outra pergunta', 'Resposta 1', 'ia')],
      ]);
      expect(find.text('Outra pergunta'), findsNothing);
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(find.text('1 salvo · 1 pendente'), findsOneWidget);

      // Desfeito, volta pendente com o texto editado.
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(apagados, ['c0']);
      expect(estadoDe('Outra pergunta', 'pendente'), findsOneWidget);
    });

    final aceitarPendentes = find.textContaining('Aceitar pendentes');

    testWidgets('"Aceitar pendentes" só aparece com 2 ou mais pendentes, e '
        'conta quantos são', (tester) async {
      await abrirRevisao(tester, [
        sugestao('1'),
        sugestao('2'),
        sugestao('3'),
        sugestao('4'),
      ]);
      expect(find.text('Aceitar pendentes (4)'), findsOneWidget);
      // Acima da lista.
      expect(
        tester.getRect(aceitarPendentes).bottom,
        lessThan(tester.getRect(find.text('Pergunta 1')).top),
      );

      await tocar(tester, 'Pergunta 1', 'Aceitar');
      expect(find.text('Aceitar pendentes (3)'), findsOneWidget);

      await tocar(tester, 'Pergunta 2', 'Descartar');
      expect(find.text('Aceitar pendentes (2)'), findsOneWidget);

      await tocar(tester, 'Pergunta 3', 'Descartar');
      expect(find.text('1 salvo · 2 descartados · 1 pendente'), findsOneWidget);
      expect(aceitarPendentes, findsNothing);
    });

    testWidgets('"Aceitar pendentes" salva só os pendentes, num lote só, e '
        '"Desfazer" apaga todos eles e os devolve pendentes', (tester) async {
      await abrirRevisao(tester, [
        sugestao('1'),
        sugestao('2'),
        sugestao('3'),
        sugestao('4'),
      ]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      await tocar(tester, 'Pergunta 2', 'Aceitar');

      await tester.tap(find.text('Aceitar pendentes (2)'));
      await tester.pumpAndSettle();

      expect(recebidos, [
        [('Pergunta 2', 'Resposta 2', 'ia')],
        [
          ('Pergunta 3', 'Resposta 3', 'ia'),
          ('Pergunta 4', 'Resposta 4', 'ia'),
        ],
      ]);
      expect(find.text('2 cartões salvos'), findsOneWidget);
      expect(find.text('3 salvos · 1 descartado'), findsOneWidget);
      for (final n in ['1', '2', '3', '4']) {
        expect(find.text('Pergunta $n'), findsNothing);
      }
      expect(aceitarPendentes, findsNothing);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      // Só os do lote: o salvo antes continua salvo, e o descartado, descartado.
      expect(apagados, unorderedEquals(['c1', 'c2']));
      expect(estadoDe('Pergunta 3', 'pendente'), findsOneWidget);
      expect(estadoDe('Pergunta 4', 'pendente'), findsOneWidget);
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('1 salvo · 1 descartado · 2 pendentes'), findsOneWidget);
      expect(fechou, isFalse);
    });

    testWidgets('falha no "Aceitar pendentes" devolve todos pendentes e mostra '
        'o erro', (tester) async {
      falha = ApiException(500, 'Erro interno.');
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);

      await tester.tap(find.text('Aceitar pendentes (2)'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(estadoDe('Pergunta 2', 'pendente'), findsOneWidget);
      expect(find.text('2 pendentes'), findsOneWidget);
      expect(find.text('Aceitar pendentes (2)'), findsOneWidget);

      await esperarAvisoSair(tester);
      expect(fechou, isFalse);
    });

    testWidgets('falha ao desfazer mostra o erro, e o cartão continua salvo; '
        '"Desfazer" no aviso do erro tenta de novo', (tester) async {
      falhamAoApagar = {'c0'};
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(apagados, ['c0']);
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('1 salvo · 1 pendente'), findsOneWidget);

      falhamAoApagar = {};
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(apagados, ['c0', 'c0']);
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(find.text('2 pendentes'), findsOneWidget);
    });

    testWidgets('"Desfazer" do "Aceitar pendentes" que falha em parte: os '
        'apagados voltam pendentes, os outros continuam salvos, e tentar de '
        'novo apaga só esses', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      await tester.tap(find.text('Aceitar pendentes (3)'));
      await tester.pumpAndSettle();
      falhamAoApagar = {'c1'};

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(apagados, unorderedEquals(['c0', 'c1', 'c2']));
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(estadoDe('Pergunta 3', 'pendente'), findsOneWidget);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(find.text('1 salvo · 2 pendentes'), findsOneWidget);

      falhamAoApagar = {};
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(apagados, hasLength(4));
      expect(apagados.last, 'c1');
      expect(estadoDe('Pergunta 2', 'pendente'), findsOneWidget);
      expect(find.text('3 pendentes'), findsOneWidget);
    });

    testWidgets('com o "Desfazer" do último cartão no ar, não volta sozinha '
        'nem sai; a resposta o devolve pendente', (tester) async {
      final apagamento = Completer<void>();
      esperaAoApagar = apagamento.future;
      await abrirRevisao(tester, [sugestao('1')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      // O aviso já saiu, e nada está pendente, mas o `DELETE` está no ar.
      await esperarAvisoSair(tester);
      expect(fechou, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fechou, isFalse);
      expect(find.text('1 salvo'), findsOneWidget);

      apagamento.complete();
      await tester.pumpAndSettle();
      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(find.text('1 pendente'), findsOneWidget);
      await esperarAvisoSair(tester);
      expect(fechou, isFalse);
    });

    testWidgets('se o "Desfazer" do último cartão falha, mostra o erro e volta '
        'sozinha quando o aviso sai, com o cartão salvo', (tester) async {
      final apagamento = Completer<void>();
      esperaAoApagar = apagamento.future;
      falhamAoApagar = {'c0'};
      await abrirRevisao(tester, [sugestao('1')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      await esperarAvisoSair(tester);
      expect(fechou, isFalse);

      apagamento.complete();
      await tester.pumpAndSettle();
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(fechou, isFalse);

      await esperarAvisoSair(tester);
      expect(fechou, isTrue);
      expect(fim!.aviso, '1 cartão salvo em Estudar cartões');
    });

    testWidgets('com leitor de tela, o aviso com "Desfazer" fica até ser '
        'fechado, e a Revisão não volta sozinha', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await abrirRevisao(tester, [sugestao('1')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');

      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(find.text('Desfazer'), findsOneWidget);
      expect(fechou, isFalse);
    });

    testWidgets('sem pendentes, volta sozinha quando o aviso sai, com o aviso '
        'de quantos foram salvos', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');
      await tocar(tester, 'Pergunta 2', 'Descartar');
      await tocar(tester, 'Pergunta 3', 'Aceitar');

      // O "Desfazer" do último continua valendo enquanto o aviso aparece.
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(find.text('2 salvos · 1 descartado'), findsOneWidget);
      expect(fechou, isFalse);

      await esperarAvisoSair(tester);
      expect(fechou, isTrue);
      expect(fim, isNotNull);
      expect(fim!.aviso, '2 cartões salvos em Estudar cartões');
      expect(apagados, isEmpty);
    });

    testWidgets('sem nada salvo, volta sozinha sem aviso', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      await tocar(tester, 'Pergunta 2', 'Descartar');
      expect(fechou, isFalse);

      await esperarAvisoSair(tester);
      expect(fechou, isTrue);
      expect(fim, isNotNull);
      expect(fim!.aviso, isNull);
      expect(recebidos, isEmpty);
    });

    testWidgets('não volta sozinha com uma gravação no ar: espera a resposta', (
      tester,
    ) async {
      final salvamento = Completer<void>();
      espera = salvamento.future;
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tester.tap(acao('Pergunta 1', 'Aceitar'));
      await tester.pump();
      await tocar(tester, 'Pergunta 2', 'Descartar');

      // O aviso do descarte sai com a gravação ainda no ar.
      await esperarAvisoSair(tester);
      expect(fechou, isFalse);
      expect(estadoDe('Pergunta 1', 'salvando'), findsOneWidget);

      salvamento.complete();
      await tester.pumpAndSettle();
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(fechou, isFalse);

      await esperarAvisoSair(tester);
      expect(fechou, isTrue);
      expect(fim!.aviso, '1 cartão salvo em Estudar cartões');
    });

    testWidgets('sair com pendentes pergunta antes; o que já foi salvo fica, e '
        'a Revisão termina com o aviso', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.text('2 sugestões pendentes não serão salvas.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continuar revisando'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fechou, isFalse);
      expect(find.text('1 salvo · 2 pendentes'), findsOneWidget);

      // Fechar o diálogo tocando fora também fica.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fechou, isFalse);

      // Descartar um pendente atualiza a contagem.
      await tocar(tester, 'Pergunta 3', 'Descartar');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 sugestão pendente não será salva.'), findsOneWidget);
      await tester.tap(find.text('Sair'));
      await tester.pumpAndSettle();

      expect(fechou, isTrue);
      expect(fim!.aviso, '1 cartão salvo em Estudar cartões');
      expect(recebidos, [
        [('Pergunta 1', 'Resposta 1', 'ia')],
      ]);
      expect(apagados, isEmpty);
    });

    testWidgets('sair com pendentes e nada salvo volta sem o fim da Revisão', (
      tester,
    ) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sair'));
      await tester.pumpAndSettle();

      expect(fechou, isTrue);
      expect(fim, isNull);
      expect(recebidos, isEmpty);
    });

    testWidgets('sair sem pendentes não pergunta', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      await tocar(tester, 'Pergunta 2', 'Aceitar');

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(fechou, isTrue);
      expect(fim!.aviso, '1 cartão salvo em Estudar cartões');
    });

    testWidgets('"Desfazer" do descarte devolve o cartão ao mesmo lugar, '
        'pendente', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      final perguntas = ['Pergunta 1', 'Pergunta 2', 'Pergunta 3'];
      final antes = topos(tester, perguntas);

      for (final pergunta in perguntas) {
        await tocar(tester, pergunta, 'Descartar');
        expect(find.text(pergunta), findsNothing);
        expect(find.text('1 descartado · 2 pendentes'), findsOneWidget);
        expect(find.text('Revisar sugestões (3)'), findsOneWidget);

        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(estadoDe(pergunta, 'pendente'), findsOneWidget);
        expect(find.text('Sugestão descartada'), findsNothing);
        expect(find.text('3 pendentes'), findsOneWidget);
        expect(topos(tester, perguntas), antes, reason: pergunta);
      }
      expect(recebidos, isEmpty);
    });

    testWidgets('descartes seguidos: cada aviso troca o anterior, e "Desfazer" '
        'devolve só o último, sem perder nem repetir cartões', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      await tester.tap(acao('Pergunta 1', 'Descartar'));
      await tester.pump();
      await tester.tap(acao('Pergunta 2', 'Descartar'));
      await tester.pumpAndSettle();

      expect(find.text('Sugestão descartada'), findsOneWidget);
      expect(find.text('2 descartados · 1 pendente'), findsOneWidget);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(find.text('Pergunta 1'), findsNothing);
      expect(estadoDe('Pergunta 2', 'pendente'), findsOneWidget);
      expect(find.text('Pergunta 2'), findsOneWidget);
      expect(find.text('Desfazer'), findsNothing);
      expect(find.text('1 descartado · 2 pendentes'), findsOneWidget);
    });

    testWidgets('descartes rápidos, antes de o aviso anterior sair: "Desfazer" '
        'devolve o último, e nenhum aviso fica na fila', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      await tester.tap(acao('Pergunta 2', 'Descartar'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(acao('Pergunta 3', 'Descartar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(estadoDe('Pergunta 3', 'pendente'), findsOneWidget);
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('2 descartados · 1 pendente'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('o aviso do descarte some sozinho, e o cartão fica '
        'descartado', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      expect(find.text('Sugestão descartada'), findsOneWidget);

      await esperarAvisoSair(tester);

      expect(find.text('Sugestão descartada'), findsNothing);
      expect(find.text('Pergunta 1'), findsNothing);
      expect(find.text('1 descartado · 1 pendente'), findsOneWidget);
      expect(fechou, isFalse);
    });

    final restaurar = find.textContaining('Restaurar descartados');

    testWidgets('"Restaurar descartados" aparece com 1 ou mais descartados e '
        'devolve todos pendentes, no mesmo lugar, sem requisição, tirando o '
        'aviso do descarte', (tester) async {
      await abrirRevisao(tester, [
        sugestao('1'),
        sugestao('2'),
        sugestao('3'),
        sugestao('4'),
      ]);
      final perguntas = [
        'Pergunta 1',
        'Pergunta 2',
        'Pergunta 3',
        'Pergunta 4',
      ];
      final antes = topos(tester, perguntas);
      expect(restaurar, findsNothing);

      await tocar(tester, 'Pergunta 1', 'Descartar');
      expect(find.text('Restaurar descartados (1)'), findsOneWidget);
      await tocar(tester, 'Pergunta 3', 'Descartar');
      expect(find.text('Restaurar descartados (2)'), findsOneWidget);
      expect(find.text('2 descartados · 2 pendentes'), findsOneWidget);
      expect(find.text('Sugestão descartada'), findsOneWidget);

      await tester.tap(find.text('Restaurar descartados (2)'));
      await tester.pumpAndSettle();

      expect(estadoDe('Pergunta 1', 'pendente'), findsOneWidget);
      expect(estadoDe('Pergunta 3', 'pendente'), findsOneWidget);
      expect(topos(tester, perguntas), antes);
      expect(find.text('4 pendentes'), findsOneWidget);
      expect(find.text('Revisar sugestões (4)'), findsOneWidget);
      expect(restaurar, findsNothing);
      // O aviso do último descarte sai: o "Desfazer" dele não teria o que desfazer.
      expect(find.byType(SnackBar), findsNothing);
      expect(recebidos, isEmpty);
      expect(apagados, isEmpty);
      expect(fechou, isFalse);
    });

    testWidgets('"Restaurar descartados" não mexe nos salvos, mantém o texto '
        'editado e não tira o aviso de um aceite', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2'), sugestao('3')]);
      // Uma edição cuja gravação falhou fica pendente, com o texto novo.
      falha = ApiException(500, 'Erro interno.');
      await tocar(tester, 'Pergunta 1', 'Editar');
      await tester.enterText(campoPergunta, 'Pergunta 1, revista');
      await tester.tap(botao('Salvar'));
      await tester.pumpAndSettle();
      falha = null;
      await tocar(tester, 'Pergunta 1, revista', 'Descartar');
      await tocar(tester, 'Pergunta 2', 'Aceitar');
      expect(find.text('Cartão salvo'), findsOneWidget);

      await tester.tap(find.text('Restaurar descartados (1)'));
      await tester.pumpAndSettle();

      expect(estadoDe('Pergunta 1, revista', 'pendente'), findsOneWidget);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('1 salvo · 2 pendentes'), findsOneWidget);
      expect(find.text('Cartão salvo'), findsOneWidget);
      expect(recebidos, hasLength(2));
      expect(apagados, isEmpty);
    });

    testWidgets('sem "Restaurar descartados" na criação manual', (
      tester,
    ) async {
      await abrirRevisao(tester, [
        sugestao('1', origem: 'manual'),
        sugestao('2', origem: 'manual'),
      ]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      expect(find.text('Cartão descartado'), findsOneWidget);
      expect(restaurar, findsNothing);
    });

    testWidgets('"Aceitar pendentes" e "Restaurar descartados" cabem num '
        'celular de 390 px, mesmo com o texto grande', (tester) async {
      await abrirRevisao(tester, [
        sugestao('1'),
        sugestao('2'),
        sugestao('3'),
        sugestao('4'),
      ]);
      await tocar(tester, 'Pergunta 1', 'Descartar');
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (final rotulo in [
        'Aceitar pendentes (3)',
        'Restaurar descartados (1)',
      ]) {
        final botao = tester.getRect(
          find.ancestor(
            of: find.text(rotulo),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(botao.left, greaterThanOrEqualTo(0), reason: rotulo);
        expect(botao.right, lessThanOrEqualTo(390), reason: rotulo);
      }
    });

    testWidgets('o aviso não cobre o resumo', (tester) async {
      await abrirRevisao(tester, [sugestao('1'), sugestao('2')]);
      await tocar(tester, 'Pergunta 1', 'Aceitar');

      expect(
        tester.getRect(find.byType(SnackBar)).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.text('1 salvo · 1 pendente')).top,
        ),
      );
    });
  });
}
