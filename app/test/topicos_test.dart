import 'dart:convert';

import 'package:flipo/main.dart';
import 'package:flipo/telas/editar_cartao.dart';
import 'package:flipo/telas/estudo.dart';
import 'package:flipo/telas/materias.dart';
import 'package:flipo/widgets/coluna_central.dart';
import 'package:flipo/widgets/seletor_de_topico.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Tópicos dentro da matéria (docs/01-fluxos-de-usuario.md, seções 3, 3a, 4, 5, 6 e 7), pelo app
/// inteiro, com um backend falso que guarda o estado dos tópicos e dos cartões.
void main() {
  const materia = 'Processos de Software';
  late List<http.Request> requisicoes;
  late List<Map<String, Object?>> topicos;
  late List<Map<String, Object?>> cartoes;
  late int ids;
  // Troca a resposta do [backend] numa rota ("MÉTODO caminho"); devolvendo null, segue para ele.
  late Map<String, http.Response? Function(http.Request)> trocas;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'flipo_token': 'jwt-ana'});
    requisicoes = [];
    topicos = [];
    cartoes = [];
    ids = 100;
    trocas = {};
  });

  http.Response json(int status, Object? corpo) => http.Response.bytes(
    utf8.encode(jsonEncode(corpo)),
    status,
    headers: {'content-type': 'application/json'},
  );

  Map<String, Object?> cartao(
    int n, {
    String? topico,
    bool arquivado = false,
  }) => {
    'id': 'c$n',
    'pergunta': 'Pergunta $n',
    'resposta': 'Resposta $n',
    'origem': 'manual',
    'arquivado': arquivado,
    'topicoId': topico,
  };

  Map<String, Object?> totais(
    String id,
    String nome,
    Iterable<Map<String, Object?>> deles,
  ) => {
    'id': id,
    'nome': nome,
    'totalAtivos': deles.where((c) => c['arquivado'] == false).length,
    'totalArquivados': deles.where((c) => c['arquivado'] == true).length,
  };

  Map<String, Object?> topicoJson(Map<String, Object?> t) => totais(
    t['id']! as String,
    t['nome']! as String,
    cartoes.where((c) => c['topicoId'] == t['id']),
  );

  Map<String, Object?> comId(List<Map<String, Object?>> lista, String id) =>
      lista.singleWhere((x) => x['id'] == id);

  /// O backend falso, com o estado de [topicos] e [cartoes] na matéria m1.
  http.Response backend(http.Request r) {
    final segmentos = r.url.pathSegments;
    final id = segmentos.elementAtOrNull(2);
    final corpo = r.body.isEmpty
        ? null
        : jsonDecode(r.body) as Map<String, dynamic>;
    switch ('${r.method} ${r.url.path}') {
      case 'GET /api/usuarios/me':
        return json(200, {'id': 'u1', 'nome': 'Ana', 'email': 'a@b.com'});
      case 'GET /api/materias':
        return json(200, [totais('m1', materia, cartoes)]);
      case 'GET /api/materias/m1/topicos':
        return json(200, [for (final t in topicos) topicoJson(t)]);
      case 'POST /api/materias/m1/topicos':
        final novo = {'id': 't${ids++}', 'nome': corpo!['nome']};
        topicos.add(novo);
        return json(201, topicoJson(novo));
      case 'GET /api/materias/m1/cartoes':
        final filtro = r.url.queryParameters;
        return json(200, [
          for (final c in cartoes)
            if ('${c['arquivado']}' == filtro['arquivado'] &&
                (!filtro.containsKey('topicoId') ||
                    c['topicoId'] == filtro['topicoId']))
              c,
        ]);
      case 'POST /api/materias/m1/cartoes':
        final novo = {
          'id': 'c${ids++}',
          'pergunta': corpo!['pergunta'],
          'resposta': corpo['resposta'],
          'origem': 'manual',
          'arquivado': false,
          'topicoId': corpo['topicoId'],
        };
        cartoes.add(novo);
        return json(201, novo);
      case 'POST /api/materias/m1/cartoes/gerar-ia':
        return json(200, [
          {'pergunta': 'O que é sprint?', 'resposta': 'Um ciclo curto.'},
          {'pergunta': 'O que é backlog?', 'resposta': 'A lista de itens.'},
        ]);
      case 'POST /api/materias/m1/cartoes/lote':
        final novos = [
          for (final c in (corpo!['cartoes'] as List).cast<Map>())
            {
              'id': 'c${ids++}',
              'pergunta': c['pergunta'],
              'resposta': c['resposta'],
              'origem': 'ia',
              'arquivado': false,
              'topicoId': corpo['topicoId'],
            },
        ];
        cartoes.addAll(novos);
        return json(201, novos);
    }
    if (segmentos[1] == 'topicos') {
      if (r.method == 'PATCH') {
        return json(
          200,
          topicoJson(comId(topicos, id!)..['nome'] = corpo!['nome']),
        );
      }
      if (r.method == 'DELETE') {
        topicos.removeWhere((t) => t['id'] == id);
        for (final c in cartoes) {
          if (c['topicoId'] == id) c['topicoId'] = null;
        }
        return http.Response('', 204);
      }
    }
    if (segmentos[1] == 'cartoes' && r.method == 'PATCH') {
      final c = comId(cartoes, id!);
      switch (segmentos.elementAtOrNull(3)) {
        case 'topico':
          c['topicoId'] = corpo!['topicoId'];
        case 'arquivar':
          c['arquivado'] = true;
        case 'desarquivar':
          c['arquivado'] = false;
        case null:
          c['pergunta'] = corpo!['pergunta'];
          c['resposta'] = corpo['resposta'];
      }
      return json(200, c);
    }
    throw StateError('inesperada: ${r.method} ${r.url}');
  }

  /// Entra no app já logado, num celular de 390×844, e abre a matéria.
  Future<void> abrirMateria(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      FlipoApp(
        httpClient: MockClient((r) async {
          requisicoes.add(r);
          return trocas['${r.method} ${r.url.path}']?.call(r) ?? backend(r);
        }),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(materia));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder alvo) async {
    await tester.ensureVisible(alvo);
    await tester.pumpAndSettle();
    await tester.tap(alvo);
    await tester.pumpAndSettle();
  }

  Future<void> abrirTopico(WidgetTester tester, String nome) async {
    await abrirMateria(tester);
    await tocar(tester, find.text(nome));
  }

  // `FilledButton.icon` cria uma subclasse, que `find.byType` não acha.
  Finder botao(String rotulo) => find.ancestor(
    of: find.text(rotulo),
    matching: find.byWidgetPredicate((w) => w is FilledButton),
  );

  final seletor = find.byType(SeletorDeTopico);

  /// O tópico escolhido no seletor da tela; null é "Sem tópico".
  String? escolhido(WidgetTester tester) => tester
      .state<FormFieldState<String?>>(
        find.descendant(
          of: seletor,
          matching: find.byWidgetPredicate((w) => w is FormField<String?>),
        ),
      )
      .value;

  Future<void> escolher(WidgetTester tester, String opcao) async {
    await tocar(tester, seletor);
    // O menu aberto fica por cima: a última ocorrência é a do menu.
    await tester.tap(find.text(opcao).last);
    await tester.pumpAndSettle();
  }

  List<String> mudancas() => [
    for (final r in requisicoes)
      if (r.method != 'GET') '${r.method} ${r.url.path}',
  ];

  Object? corpoDe(String rota) => jsonDecode(
    requisicoes.lastWhere((r) => '${r.method} ${r.url.path}' == rota).body,
  );

  group('tela da matéria', () {
    testWidgets('sem tópicos, mostra só o link "Novo tópico", que cria um '
        'pedindo só o nome', (tester) async {
      cartoes = [cartao(1)];
      await abrirMateria(tester);

      expect(find.text('Estudar cartões'), findsOneWidget);
      expect(find.text('Tópicos'), findsNothing);
      expect(find.text('Novo tópico'), findsOneWidget);

      await tocar(tester, find.text('Novo tópico'));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '  Scrum ');
      await tocar(tester, botao('Criar'));

      expect(mudancas(), ['POST /api/materias/m1/topicos']);
      expect(corpoDe('POST /api/materias/m1/topicos'), {'nome': 'Scrum'});
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Tópicos'), findsOneWidget);
      expect(find.text('Scrum'), findsOneWidget);
      expect(find.text('nenhum cartão'), findsOneWidget);
      expect(find.text('Novo tópico'), findsOneWidget);
    });

    testWidgets('o nome do tópico tem a validação do nome da matéria', (
      tester,
    ) async {
      await abrirMateria(tester);
      await tocar(tester, find.text('Novo tópico'));

      await tester.enterText(find.byType(TextField), '   ');
      await tocar(tester, botao('Criar'));
      expect(find.text('Informe o nome.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a' * 256);
      await tocar(tester, botao('Criar'));
      expect(
        find.text('O nome pode ter no máximo 255 caracteres.'),
        findsOneWidget,
      );
      expect(mudancas(), isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a' * 255);
      await tocar(tester, botao('Criar'));
      expect(corpoDe('POST /api/materias/m1/topicos'), {'nome': 'a' * 255});
    });

    testWidgets('se os tópicos não carregam ao abrir, a matéria fica como era, '
        'sem a seção de tópicos', (tester) async {
      cartoes = [cartao(1), cartao(2, arquivado: true)];
      trocas['GET /api/materias/m1/topicos'] = (_) =>
          json(500, {'mensagem': 'Erro interno.'});
      await abrirMateria(tester);

      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Estudar cartões'), findsOneWidget);
      expect(find.text('1 ativo'), findsOneWidget);
      expect(find.text('Arquivo'), findsOneWidget);
      expect(find.text('1 arquivado'), findsOneWidget);
      expect(find.text('Erro interno.'), findsNothing);
      expect(find.text('Tentar de novo'), findsNothing);
      expect(find.text('Novo tópico'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('404 nos tópicos ao abrir: a matéria não existe mais, e a tela '
        'volta para a lista', (tester) async {
      trocas['GET /api/materias/m1/topicos'] = (_) =>
          json(404, {'mensagem': 'Matéria não encontrada.'});
      await abrirMateria(tester);

      expect(find.byType(TelaMateria), findsNothing);
      expect(find.byType(TelaMinhasMaterias), findsOneWidget);
    });

    testWidgets('lista os tópicos, cada um com o total de ativos', (
      tester,
    ) async {
      topicos = [
        {'id': 't1', 'nome': 'RUP'},
        {'id': 't2', 'nome': 'Scrum'},
        {'id': 't3', 'nome': 'XP'},
      ];
      cartoes = [
        cartao(1),
        cartao(2, topico: 't1'),
        cartao(3, topico: 't1'),
        cartao(4, topico: 't2', arquivado: true),
      ];
      await abrirMateria(tester);

      // Os totais da matéria contam os cartões com e sem tópico.
      expect(find.text('3 ativos'), findsOneWidget);
      expect(find.text('1 arquivado'), findsOneWidget);
      Finder resumo(String topico) => find.descendant(
        of: find.ancestor(of: find.text(topico), matching: find.byType(Card)),
        matching: find.byType(Text),
      );
      expect(tester.widgetList<Text>(resumo('RUP')).map((t) => t.data), [
        'RUP',
        '2 ativos',
      ]);
      expect(tester.widgetList<Text>(resumo('Scrum')).map((t) => t.data), [
        'Scrum',
        'tudo arquivado',
      ]);
      expect(tester.widgetList<Text>(resumo('XP')).map((t) => t.data), [
        'XP',
        'nenhum cartão',
      ]);
      // O link fica depois do último tópico.
      expect(
        tester.getTopLeft(find.text('Novo tópico')).dy >
            tester.getTopLeft(find.text('XP')).dy,
        isTrue,
      );
    });
  });

  group('tópico selecionado', () {
    setUp(() {
      topicos = [
        {'id': 't1', 'nome': 'RUP'},
        {'id': 't2', 'nome': 'Scrum'},
      ];
      cartoes = [
        cartao(1),
        cartao(2, topico: 't2'),
        cartao(3, topico: 't2', arquivado: true),
        cartao(4, topico: 't1'),
      ];
    });

    testWidgets('mostra a matéria acima do nome, sem Arquivo, e estuda só os '
        'cartões do tópico, com "Matéria · Tópico" no cabeçalho', (
      tester,
    ) async {
      await abrirTopico(tester, 'Scrum');

      expect(find.byType(TelaTopico), findsOneWidget);
      final titulo = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(Text),
      );
      expect(tester.widgetList<Text>(titulo).map((t) => t.data), [
        materia,
        'Scrum',
      ]);
      expect(find.text('1 ativo'), findsOneWidget);
      expect(find.text('Arquivo'), findsNothing);
      expect(botao('Adicionar cartão'), findsOneWidget);

      await tocar(tester, find.text('Estudar cartões'));

      final busca = requisicoes.lastWhere(
        (r) => r.url.path == '/api/materias/m1/cartoes',
      );
      expect(busca.url.queryParameters, {
        'arquivado': 'false',
        'topicoId': 't2',
      });
      expect(find.text('$materia · Scrum'), findsOneWidget);
      expect(find.text('cartão 1 de 1'), findsOneWidget);
      expect(find.text('Pergunta 2'), findsOneWidget);
      // O nome do tópico já está no cabeçalho: não se repete no cartão.
      expect(find.text('Scrum'), findsNothing);

      await tocar(tester, find.text('Próximo cartão'));
      expect(find.text('Você passou pelos cartões ativos'), findsOneWidget);
      await tocar(tester, find.text('Voltar para o tópico'));
      expect(find.byType(TelaTopico), findsOneWidget);
    });

    testWidgets('em tela larga, o cabeçalho de duas linhas fica na coluna do '
        'conteúdo, mesmo com fonte grande', (tester) async {
      await abrirTopico(tester, 'Scrum');
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const esquerda = (1280 - ColunaCentral.larguraMaxima) / 2;
      const direita = esquerda + ColunaCentral.larguraMaxima;
      for (final escala in [1.0, 2.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = escala;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'escala $escala');
        final barra = tester.getRect(find.byType(AppBar));
        expect(barra.width, 1280, reason: 'escala $escala');
        final conteudo = tester.getRect(find.byType(NavigationToolbar));
        expect(conteudo.left, esquerda, reason: 'escala $escala');
        expect(conteudo.right, direita, reason: 'escala $escala');
        for (final alvo in [
          find.byType(BackButton),
          find.byTooltip('Mais opções'),
          find.text(materia),
          find.text('Scrum'),
        ]) {
          final r = tester.getRect(alvo);
          expect(r.left, greaterThanOrEqualTo(esquerda), reason: '$alvo');
          expect(r.right, lessThanOrEqualTo(direita), reason: '$alvo');
          expect(r.top, greaterThanOrEqualTo(barra.top), reason: '$alvo');
          expect(r.bottom, lessThanOrEqualTo(barra.bottom), reason: '$alvo');
        }
      }
    });

    testWidgets('"Renomear tópico" no menu ⋮ troca o nome, aqui e na matéria', (
      tester,
    ) async {
      await abrirTopico(tester, 'Scrum');

      await tocar(tester, find.byTooltip('Mais opções'));
      expect(find.text('Renomear tópico'), findsOneWidget);
      expect(find.text('Apagar tópico'), findsOneWidget);
      await tocar(tester, find.text('Renomear tópico'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Scrum',
      );
      await tester.enterText(find.byType(TextField), 'Scrum Guide');
      await tocar(tester, botao('Salvar'));

      expect(mudancas(), ['PATCH /api/topicos/t2']);
      expect(corpoDe('PATCH /api/topicos/t2'), {'nome': 'Scrum Guide'});
      expect(find.text('Scrum Guide'), findsOneWidget);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Scrum Guide'), findsOneWidget);
      expect(find.text('Scrum'), findsNothing);
    });

    testWidgets('"Apagar tópico" pede confirmação e devolve os cartões para a '
        'matéria, sem apagar nenhum', (tester) async {
      await abrirTopico(tester, 'Scrum');

      await tocar(tester, find.byTooltip('Mais opções'));
      await tocar(tester, find.text('Apagar tópico'));
      expect(find.text('Apagar tópico?'), findsOneWidget);
      expect(
        find.text(
          'Os 2 cartões de "Scrum" voltam para a matéria "$materia". '
          'Nenhum cartão é apagado.',
        ),
        findsOneWidget,
      );

      // Cancelar não apaga.
      await tocar(tester, find.text('Cancelar'));
      expect(mudancas(), isEmpty);
      expect(find.byType(TelaTopico), findsOneWidget);

      await tocar(tester, find.byTooltip('Mais opções'));
      await tocar(tester, find.text('Apagar tópico'));
      await tocar(tester, botao('Apagar'));

      expect(mudancas(), ['DELETE /api/topicos/t2']);
      expect(find.byType(TelaTopico), findsNothing);
      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Scrum'), findsNothing);
      expect(find.text('RUP'), findsOneWidget);
      // Os totais da matéria não mudam: os cartões só voltaram para ela.
      expect(find.text('3 ativos'), findsOneWidget);
      expect(find.text('1 arquivado'), findsOneWidget);
    });

    Future<void> estudarEVoltar(WidgetTester tester) async {
      await tocar(tester, find.text('Estudar cartões'));
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
    }

    testWidgets('apagado em outro aparelho, o tópico volta para a matéria ao '
        'recarregar', (tester) async {
      await abrirTopico(tester, 'Scrum');
      topicos.removeWhere((t) => t['id'] == 't2');
      for (final c in cartoes) {
        if (c['topicoId'] == 't2') c['topicoId'] = null;
      }

      await estudarEVoltar(tester);

      expect(find.byType(TelaTopico), findsNothing);
      expect(find.byType(TelaMateria), findsOneWidget);
      expect(find.text('Scrum'), findsNothing);
      expect(find.text('RUP'), findsOneWidget);
    });

    testWidgets('com a matéria apagada em outro aparelho (404), o tópico e a '
        'matéria voltam até a lista', (tester) async {
      await abrirTopico(tester, 'Scrum');
      trocas['GET /api/materias/m1/topicos'] = (_) =>
          json(404, {'mensagem': 'Matéria não encontrada.'});

      await estudarEVoltar(tester);

      expect(find.byType(TelaTopico), findsNothing);
      expect(find.byType(TelaMateria), findsNothing);
      expect(find.byType(TelaMinhasMaterias), findsOneWidget);
    });

    testWidgets('a confirmação de apagar fica no singular com um cartão', (
      tester,
    ) async {
      await abrirTopico(tester, 'RUP');

      await tocar(tester, find.byTooltip('Mais opções'));
      await tocar(tester, find.text('Apagar tópico'));

      expect(
        find.text(
          'O cartão de "RUP" volta para a matéria "$materia". '
          'Nenhum cartão é apagado.',
        ),
        findsOneWidget,
      );
    });
  });

  group('destino da criação', () {
    /// Toca [aceitar] na Revisão e espera o aviso sair: sem pendentes, ela volta sozinha.
    Future<void> aceitarEEsperar(WidgetTester tester, Finder aceitar) async {
      await tocar(tester, aceitar);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('sem tópicos na matéria, a criação manual e o Gerar com IA não '
        'mostram o seletor, e o cartão vai sem topicoId', (tester) async {
      await abrirMateria(tester);
      await tocar(tester, botao('Adicionar cartão'));
      await tocar(tester, find.text('Gerar com IA'));
      expect(seletor, findsNothing);
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      await tocar(tester, find.text('Criar manualmente'));
      expect(seletor, findsNothing);
      expect(find.text('Tópico'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pergunta'),
        'P',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Resposta'),
        'R',
      );
      await tocar(tester, botao('Ir para revisão'));
      await aceitarEEsperar(tester, find.text('Aceitar'));

      expect(corpoDe('POST /api/materias/m1/cartoes'), {
        'pergunta': 'P',
        'resposta': 'R',
      });
    });

    group('com tópicos', () {
      setUp(() {
        topicos = [
          {'id': 't1', 'nome': 'RUP'},
          {'id': 't2', 'nome': 'Scrum'},
        ];
      });

      Future<void> criarManual(WidgetTester tester) async {
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Pergunta'),
          'O que é sprint?',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Resposta'),
          'Um ciclo curto.',
        );
        await tocar(tester, botao('Ir para revisão'));
        await aceitarEEsperar(tester, find.text('Aceitar'));
      }

      testWidgets('pela matéria, o padrão é "Sem tópico", e a Revisão salva no '
          'tópico escolhido', (tester) async {
        await abrirMateria(tester);
        await tocar(tester, botao('Adicionar cartão'));
        await tocar(tester, find.text('Criar manualmente'));

        // O seletor fica com o texto de apoio da matéria, que continua lá.
        expect(find.text('$materia · criação manual'), findsOneWidget);
        expect(seletor, findsOneWidget);
        expect(escolhido(tester), isNull);
        expect(find.text('Sem tópico'), findsWidgets);

        await escolher(tester, 'Scrum');
        expect(escolhido(tester), 't2');
        await criarManual(tester);

        expect(corpoDe('POST /api/materias/m1/cartoes'), {
          'pergunta': 'O que é sprint?',
          'resposta': 'Um ciclo curto.',
          'topicoId': 't2',
        });
        // De volta à matéria, com os totais do tópico já atualizados.
        expect(find.byType(TelaMateria), findsOneWidget);
        expect(find.text('1 cartão salvo em Estudar cartões'), findsOneWidget);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text('Scrum'),
              matching: find.byType(Card),
            ),
            matching: find.text('1 ativo'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('pelo tópico, o padrão é o tópico, e a criação manual salva '
          'nele', (tester) async {
        await abrirTopico(tester, 'Scrum');
        await tocar(tester, botao('Adicionar cartão'));
        await tocar(tester, find.text('Criar manualmente'));

        expect(escolhido(tester), 't2');
        await criarManual(tester);

        expect(
          (corpoDe('POST /api/materias/m1/cartoes')! as Map)['topicoId'],
          't2',
        );
        // De volta ao tópico, com o aviso e o total novo.
        expect(find.byType(TelaTopico), findsOneWidget);
        expect(find.text('1 cartão salvo em Estudar cartões'), findsOneWidget);
        expect(find.text('1 ativo'), findsOneWidget);
      });

      Future<void> gerarEConfirmar(WidgetTester tester) async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Texto'),
          'Texto sobre Scrum.',
        );
        await tocar(tester, botao('Gerar sugestões'));
        await aceitarEEsperar(tester, find.text('Aceitar pendentes (2)'));
      }

      testWidgets('Gerar com IA pelo tópico tem o tópico como padrão e o manda '
          'no lote', (tester) async {
        await abrirTopico(tester, 'Scrum');
        await tocar(tester, botao('Adicionar cartão'));
        await tocar(tester, find.text('Gerar com IA'));

        expect(
          find.text('$materia · a partir de um texto colado ou de um PDF'),
          findsOneWidget,
        );
        expect(escolhido(tester), 't2');
        await gerarEConfirmar(tester);

        // O gerar-ia não recebe tópico: o destino só importa no lote.
        expect(
          (corpoDe('POST /api/materias/m1/cartoes/gerar-ia')! as Map)
              .containsKey('topicoId'),
          isFalse,
        );
        expect(corpoDe('POST /api/materias/m1/cartoes/lote'), {
          'topicoId': 't2',
          'cartoes': [
            {'pergunta': 'O que é sprint?', 'resposta': 'Um ciclo curto.'},
            {'pergunta': 'O que é backlog?', 'resposta': 'A lista de itens.'},
          ],
        });
        expect(find.byType(TelaTopico), findsOneWidget);
        expect(find.text('2 ativos'), findsOneWidget);
      });

      testWidgets('Gerar com IA pelo tópico: cada "Aceitar" grava só aquele '
          'cartão, num lote com o tópico', (tester) async {
        await abrirTopico(tester, 'Scrum');
        await tocar(tester, botao('Adicionar cartão'));
        await tocar(tester, find.text('Gerar com IA'));
        await tester.enterText(
          find.widgetWithText(TextField, 'Texto'),
          'Texto sobre Scrum.',
        );
        await tocar(tester, botao('Gerar sugestões'));

        await tocar(
          tester,
          find.descendant(
            of: find.ancestor(
              of: find.text('O que é backlog?'),
              matching: find.byType(Card),
            ),
            matching: find.text('Aceitar'),
          ),
        );

        expect(mudancas(), [
          'POST /api/materias/m1/cartoes/gerar-ia',
          'POST /api/materias/m1/cartoes/lote',
        ]);
        expect(corpoDe('POST /api/materias/m1/cartoes/lote'), {
          'topicoId': 't2',
          'cartoes': [
            {'pergunta': 'O que é backlog?', 'resposta': 'A lista de itens.'},
          ],
        });
        // A outra sugestão continua pendente na Revisão, sem gravar nada.
        expect(find.text('O que é sprint?'), findsOneWidget);
        expect(find.text('1 salvo · 1 pendente'), findsOneWidget);
      });

      testWidgets('Gerar com IA com "Sem tópico" salva o lote direto na '
          'matéria', (tester) async {
        await abrirTopico(tester, 'Scrum');
        await tocar(tester, botao('Adicionar cartão'));
        await tocar(tester, find.text('Gerar com IA'));

        await escolher(tester, 'Sem tópico');
        expect(escolhido(tester), isNull);
        await gerarEConfirmar(tester);

        expect(
          (corpoDe('POST /api/materias/m1/cartoes/lote')! as Map).containsKey(
            'topicoId',
          ),
          isFalse,
        );
        expect(cartoes.every((c) => c['topicoId'] == null), isTrue);
      });
    });
  });

  group('nome do tópico nos cartões da matéria toda', () {
    setUp(() {
      topicos = [
        {'id': 't2', 'nome': 'Scrum'},
      ];
      cartoes = [
        cartao(1),
        cartao(2, topico: 't2'),
        cartao(3, topico: 't2', arquivado: true),
      ];
    });

    testWidgets('no estudo da matéria, o cartão de um tópico mostra o nome '
        'acima da pergunta; o sem tópico, não', (tester) async {
      await abrirMateria(tester);
      await tocar(tester, find.text('Estudar cartões'));

      final busca = requisicoes.lastWhere(
        (r) => r.url.path == '/api/materias/m1/cartoes',
      );
      expect(busca.url.queryParameters, {'arquivado': 'false'});
      expect(find.text(materia), findsOneWidget);
      expect(find.text('Pergunta 1'), findsOneWidget);
      expect(find.text('Scrum'), findsNothing);

      await tocar(tester, find.text('Próximo cartão'));
      expect(find.text('Pergunta 2'), findsOneWidget);
      expect(find.text('Scrum'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text('Scrum')).dy <=
            tester.getTopLeft(find.text('Pergunta 2')).dy,
        isTrue,
      );
    });

    testWidgets('no Arquivo, o cartão de um tópico mostra o nome acima da '
        'pergunta', (tester) async {
      await abrirMateria(tester);
      await tocar(tester, find.text('Arquivo'));

      expect(find.text('Pergunta 3'), findsOneWidget);
      expect(find.text('Scrum'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text('Scrum')).dy <=
            tester.getTopLeft(find.text('Pergunta 3')).dy,
        isTrue,
      );
    });

    testWidgets('Gerenciar cartões mostra o tópico de cada cartão que tem um', (
      tester,
    ) async {
      await abrirMateria(tester);
      await tocar(tester, find.byTooltip('Mais opções'));
      await tocar(tester, find.text('Gerenciar cartões'));

      Finder noCartao(String pergunta, String texto) => find.descendant(
        of: find.ancestor(of: find.text(pergunta), matching: find.byType(Card)),
        matching: find.text(texto),
      );
      expect(noCartao('Pergunta 1', 'Scrum'), findsNothing);
      expect(noCartao('Pergunta 2', 'Scrum'), findsOneWidget);
      expect(noCartao('Pergunta 3', 'Scrum'), findsOneWidget);
    });
  });

  group('edição de cartão', () {
    setUp(() {
      topicos = [
        {'id': 't1', 'nome': 'RUP'},
        {'id': 't2', 'nome': 'Scrum'},
      ];
      cartoes = [cartao(1), cartao(2, topico: 't2')];
    });

    Future<void> editarPeloGerenciar(
      WidgetTester tester,
      String pergunta,
    ) async {
      await abrirMateria(tester);
      await tocar(tester, find.byTooltip('Mais opções'));
      await tocar(tester, find.text('Gerenciar cartões'));
      await tocar(tester, find.text(pergunta));
      expect(find.byType(TelaEditarCartao), findsOneWidget);
    }

    testWidgets('sem trocar o tópico, "Salvar" grava só o texto', (
      tester,
    ) async {
      await editarPeloGerenciar(tester, 'Pergunta 2');
      expect(escolhido(tester), 't2');

      await tocar(tester, botao('Salvar'));

      expect(mudancas(), ['PATCH /api/cartoes/c2']);
    });

    testWidgets('trocar o tópico e salvar grava o texto e move o cartão; a '
        'matéria mostra os totais novos', (tester) async {
      await editarPeloGerenciar(tester, 'Pergunta 2');

      await escolher(tester, 'RUP');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pergunta'),
        'Pergunta 2 revista',
      );
      await tocar(tester, botao('Salvar'));

      expect(mudancas(), [
        'PATCH /api/cartoes/c2',
        'PATCH /api/cartoes/c2/topico',
      ]);
      expect(corpoDe('PATCH /api/cartoes/c2/topico'), {'topicoId': 't1'});
      // De volta ao Gerenciar, o cartão mostra o tópico novo.
      Finder noCartao(String texto) => find.descendant(
        of: find.ancestor(
          of: find.text('Pergunta 2 revista'),
          matching: find.byType(Card),
        ),
        matching: find.text(texto),
      );
      expect(noCartao('RUP'), findsOneWidget);
      expect(noCartao('Scrum'), findsNothing);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      Finder resumoDe(String topico) => find.descendant(
        of: find.ancestor(of: find.text(topico), matching: find.byType(Card)),
        matching: find.byType(Text),
      );
      expect(tester.widgetList<Text>(resumoDe('RUP')).last.data, '1 ativo');
      expect(
        tester.widgetList<Text>(resumoDe('Scrum')).last.data,
        'nenhum cartão',
      );
    });

    testWidgets(
      '"Sem tópico" leva o cartão para a matéria, com topicoId null',
      (tester) async {
        await editarPeloGerenciar(tester, 'Pergunta 2');

        await escolher(tester, 'Sem tópico');
        await tocar(tester, botao('Salvar'));

        expect(corpoDe('PATCH /api/cartoes/c2/topico'), {'topicoId': null});
        expect(cartoes.last['topicoId'], isNull);
      },
    );

    testWidgets('na sessão do tópico, o cartão movido para fora sai do '
        'baralho', (tester) async {
      cartoes.add(cartao(3, topico: 't2'));
      await abrirTopico(tester, 'Scrum');
      await tocar(tester, find.text('Estudar cartões'));
      expect(find.text('cartão 1 de 2'), findsOneWidget);

      await tocar(tester, find.byTooltip('Editar cartão'));
      await escolher(tester, 'RUP');
      await tocar(tester, botao('Salvar'));

      expect(find.byType(TelaEstudo), findsOneWidget);
      expect(find.text('Pergunta 2'), findsNothing);
      expect(find.text('Pergunta 3'), findsOneWidget);
      expect(find.text('cartão 1 de 1'), findsOneWidget);
    });

    testWidgets('se mover falha depois de salvar o texto, a tela fica com o '
        'erro, e tentar de novo grava o texto e move', (tester) async {
      var falhas = 1;
      trocas['PATCH /api/cartoes/c2/topico'] = (_) =>
          falhas-- > 0 ? json(500, {'mensagem': 'Erro interno.'}) : null;
      await editarPeloGerenciar(tester, 'Pergunta 2');
      await escolher(tester, 'RUP');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pergunta'),
        'Pergunta 2 revista',
      );

      await tocar(tester, botao('Salvar'));
      expect(find.byType(TelaEditarCartao), findsOneWidget);
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(cartoes.last['pergunta'], 'Pergunta 2 revista');
      expect(cartoes.last['topicoId'], 't2');

      await tocar(tester, botao('Salvar'));
      expect(mudancas(), [
        'PATCH /api/cartoes/c2',
        'PATCH /api/cartoes/c2/topico',
        'PATCH /api/cartoes/c2',
        'PATCH /api/cartoes/c2/topico',
      ]);
      expect(find.byType(TelaEditarCartao), findsNothing);
      expect(cartoes.last['topicoId'], 't1');
    });

    testWidgets('se mover falha (404) e o usuário volta, a lista fica com o '
        'texto salvo e o tópico antigo', (tester) async {
      trocas['PATCH /api/cartoes/c2/topico'] = (_) =>
          json(404, {'mensagem': 'Tópico não encontrado.'});
      await editarPeloGerenciar(tester, 'Pergunta 2');
      await escolher(tester, 'RUP');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pergunta'),
        'Pergunta 2 revista',
      );
      await tocar(tester, botao('Salvar'));
      expect(find.text('Tópico não encontrado.'), findsOneWidget);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      expect(find.byType(TelaEditarCartao), findsNothing);
      final item = find.ancestor(
        of: find.text('Pergunta 2 revista'),
        matching: find.byType(Card),
      );
      expect(item, findsOneWidget);
      expect(
        find.descendant(of: item, matching: find.text('Scrum')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: item, matching: find.text('RUP')),
        findsNothing,
      );
    });

    testWidgets('arquivar com o texto e o tópico mudados grava o texto, move e '
        'arquiva; se arquivar falha, tentar de novo só arquiva', (
      tester,
    ) async {
      var falhas = 1;
      trocas['PATCH /api/cartoes/c2/arquivar'] = (_) =>
          falhas-- > 0 ? json(500, {'mensagem': 'Erro interno.'}) : null;
      await editarPeloGerenciar(tester, 'Pergunta 2');
      await escolher(tester, 'RUP');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pergunta'),
        'Pergunta 2 revista',
      );

      await tocar(tester, find.text('Arquivar cartão'));
      expect(mudancas(), [
        'PATCH /api/cartoes/c2',
        'PATCH /api/cartoes/c2/topico',
        'PATCH /api/cartoes/c2/arquivar',
      ]);
      expect(find.text('Erro interno.'), findsOneWidget);
      expect(find.byType(TelaEditarCartao), findsOneWidget);

      await tocar(tester, find.text('Arquivar cartão'));
      expect(mudancas().skip(3), ['PATCH /api/cartoes/c2/arquivar']);
      expect(find.byType(TelaEditarCartao), findsNothing);
      expect(cartoes.last, containsPair('arquivado', true));
      expect(cartoes.last, containsPair('topicoId', 't1'));
      expect(cartoes.last, containsPair('pergunta', 'Pergunta 2 revista'));
    });

    testWidgets('sem mexer no seletor, salvar o texto não move o cartão, mesmo '
        'que outro aparelho o tenha movido', (tester) async {
      await editarPeloGerenciar(tester, 'Pergunta 1');
      // Em outro aparelho, o cartão foi para Scrum depois que a lista carregou.
      cartoes.first['topicoId'] = 't2';

      await tocar(tester, botao('Salvar'));

      expect(mudancas(), ['PATCH /api/cartoes/c1']);
      expect(cartoes.first['topicoId'], 't2');
    });

    testWidgets('sem tópicos na matéria, a edição não mostra o seletor', (
      tester,
    ) async {
      topicos = [];
      cartoes = [cartao(1)];
      await editarPeloGerenciar(tester, 'Pergunta 1');

      expect(seletor, findsNothing);
      await tocar(tester, botao('Salvar'));
      expect(mudancas(), ['PATCH /api/cartoes/c1']);
    });
  });
}
