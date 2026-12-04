import 'package:flipo/api/api_client.dart';
import 'package:flipo/theme.dart';
import 'package:flipo/widgets/baralho.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Cartao cartao(String id) => Cartao(
    id: id,
    pergunta: 'Pergunta $id',
    resposta: 'Resposta $id',
    origem: 'manual',
    arquivado: true,
  );

  final rotulo = find.text('pergunta');
  final rotuloResposta = find.text('resposta');
  final proximo = find.text('Próximo cartão');
  final anterior = find.text('Cartão anterior');
  final estudarDeNovo = find.text('Estudar de novo');
  final fim = find.text('Fim do Arquivo');

  /// O Baralho dentro de um dono que guarda a lista, como a revisão do Arquivo (#23) vai fazer.
  /// Com [comAcao], "Desarquivar este cartão" tira o cartão atual da lista; com [mudar], "Mudar a
  /// lista" troca a lista pelo que ele devolver.
  Future<void> abrirBaralho(
    WidgetTester tester,
    List<Cartao> cartoes, {
    bool comAcao = false,
    List<Cartao> Function(List<Cartao> lista)? mudar,
    String titulo = 'Arquivo',
    String materia = 'Redes',
    Widget Function(Cartao)? canto,
    Color? Function(ColorScheme)? borda,
    bool animacoesReduzidas = false,
  }) async {
    var lista = cartoes;
    await tester.pumpWidget(
      MaterialApp(
        theme: temaFlipo,
        builder: (context, filho) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: animacoesReduzidas),
          child: filho!,
        ),
        home: StatefulBuilder(
          builder: (context, setState) => Baralho(
            cartoes: lista,
            titulo: titulo,
            posicao: (n, total) => '$materia · cartão $n de $total',
            tituloDoFim: 'Fim do Arquivo',
            apoioDoFim: 'Sem nota.',
            corDaBorda: borda?.call(Theme.of(context).colorScheme),
            cantoDoCartao: canto,
            acaoDoCartao: comAcao
                ? (atual) => OutlinedButton(
                    onPressed: () =>
                        setState(() => lista = [...lista]..remove(atual)),
                    child: const Text('Desarquivar este cartão'),
                  )
                : mudar != null
                ? (_) => OutlinedButton(
                    onPressed: () => setState(() => lista = mudar(lista)),
                    child: const Text('Mudar a lista'),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Future<void> tocar(WidgetTester tester, Finder alvo) async {
    await tester.tap(alvo);
    await tester.pumpAndSettle();
  }

  // O Material que desenha o cartão (e a borda dele).
  Material materialDoCartao(WidgetTester tester) => tester.widget<Material>(
    find
        .ancestor(
          of: find.text('toque para virar'),
          matching: find.byType(Material),
        )
        .first,
  );

  testWidgets('tirar o cartão atual da lista mostra o próximo pela pergunta, '
      'na mesma posição', (tester) async {
    await abrirBaralho(tester, [
      cartao('a'),
      cartao('b'),
      cartao('c'),
    ], comAcao: true);
    await tocar(tester, find.text('Pergunta a'));
    expect(rotuloResposta, findsOneWidget);

    await tocar(tester, find.text('Desarquivar este cartão'));

    expect(find.text('Redes · cartão 1 de 2'), findsOneWidget);
    expect(find.text('Pergunta b'), findsOneWidget);
    expect(rotulo, findsOneWidget);
    expect(find.textContaining('Resposta'), findsNothing);
  });

  testWidgets('tirar da lista um cartão anterior mantém o mesmo cartão na '
      'tela, e o seguinte não é pulado', (tester) async {
    await abrirBaralho(tester, [
      cartao('a'),
      cartao('b'),
      cartao('c'),
    ], mudar: (lista) => [...lista]..removeAt(0));
    await tocar(tester, proximo);
    await tocar(tester, find.text('Pergunta b'));

    await tocar(tester, find.text('Mudar a lista'));

    expect(find.text('Redes · cartão 1 de 2'), findsOneWidget);
    expect(find.text('Resposta b'), findsOneWidget);
    await tocar(tester, proximo);
    expect(find.text('Redes · cartão 2 de 2'), findsOneWidget);
    expect(find.text('Pergunta c'), findsOneWidget);
  });

  testWidgets('a lista volta em outra ordem: o mesmo cartão continua na '
      'tela', (tester) async {
    await abrirBaralho(tester, [
      cartao('a'),
      cartao('b'),
      cartao('c'),
    ], mudar: (lista) => [lista[1], lista[2], lista[0]]);
    await tocar(tester, proximo);

    await tocar(tester, find.text('Mudar a lista'));

    expect(find.text('Redes · cartão 1 de 3'), findsOneWidget);
    expect(find.text('Pergunta b'), findsOneWidget);
  });

  testWidgets('o cartão seguinte nunca mostra a resposta, nem durante a '
      'troca', (tester) async {
    await abrirBaralho(tester, [cartao('a'), cartao('b')]);
    await tocar(tester, find.text('Pergunta a'));
    expect(find.text('Resposta a'), findsOneWidget);

    await tester.tap(proximo);
    for (var quadro = 0; quadro < 20; quadro++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Resposta b'), findsNothing, reason: 'quadro $quadro');
    }
    expect(find.text('Pergunta b'), findsOneWidget);
  });

  testWidgets('o cabeçalho cabe com fonte grande e nomes longos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const nome = 'Redes de Computadores e Sistemas Distribuídos Avançados';
    for (final escala in [1.0, 1.34, 2.0, 3.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = escala;
      await abrirBaralho(
        tester,
        [cartao('a')],
        titulo: nome,
        materia: nome,
        comAcao: true,
      );
      expect(tester.takeException(), isNull, reason: 'escala $escala');
      // O AppBar não acusa transbordo no título: as linhas só saem da barra.
      final barra = tester.getRect(find.byType(AppBar));
      expect(
        tester.getRect(find.text(nome)).top,
        greaterThanOrEqualTo(barra.top),
        reason: 'escala $escala',
      );
      expect(
        tester.getRect(find.text('$nome · cartão 1 de 1')).bottom,
        lessThanOrEqualTo(barra.bottom),
        reason: 'escala $escala',
      );
      for (final texto in [nome, '$nome · cartão 1 de 1']) {
        final linha = tester.widget<Text>(find.text(texto));
        expect(linha.maxLines, 1);
        expect(linha.overflow, TextOverflow.ellipsis);
      }
    }
  });

  testWidgets('tirar o último cartão da lista leva ao fim, que ainda deixa '
      'recomeçar', (tester) async {
    await abrirBaralho(tester, [cartao('a'), cartao('b')], comAcao: true);
    await tocar(tester, proximo);
    expect(find.text('Redes · cartão 2 de 2'), findsOneWidget);

    await tocar(tester, find.text('Desarquivar este cartão'));

    expect(fim, findsOneWidget);
    expect(find.textContaining('cartão 1 de'), findsNothing);
    await tocar(tester, estudarDeNovo);
    expect(find.text('Redes · cartão 1 de 1'), findsOneWidget);
    expect(find.text('Pergunta a'), findsOneWidget);
  });

  testWidgets('com a lista vazia, o fim não oferece "Estudar de novo"', (
    tester,
  ) async {
    await abrirBaralho(tester, [cartao('a')], comAcao: true);

    await tocar(tester, find.text('Desarquivar este cartão'));

    expect(fim, findsOneWidget);
    expect(find.text('Sem nota.'), findsOneWidget);
    expect(estudarDeNovo, findsNothing);
    expect(find.text('Voltar para a matéria'), findsOneWidget);
  });

  testWidgets('a ação abaixo do cartão fica entre o cartão e "Próximo '
      'cartão"', (tester) async {
    await abrirBaralho(tester, [cartao('a')], comAcao: true);

    final acao = tester.getRect(find.text('Desarquivar este cartão'));
    expect(
      acao.top,
      greaterThan(tester.getRect(find.text('toque para virar')).bottom),
    );
    expect(acao.bottom, lessThan(tester.getRect(proximo).top));
  });

  testWidgets('o canto do cartão recebe o cartão atual, fica no alto à '
      'direita, e tocar nele não vira', (tester) async {
    final tocados = <String>[];
    await abrirBaralho(
      tester,
      [cartao('a'), cartao('b')],
      canto: (atual) => IconButton(
        tooltip: 'Editar ${atual.pergunta}',
        onPressed: () => tocados.add(atual.id),
        icon: const Icon(Icons.edit_outlined),
      ),
    );
    final cartaoNaTela = tester.getRect(
      find.ancestor(of: rotulo, matching: find.byType(Material)).first,
    );
    final canto = tester.getRect(find.byIcon(Icons.edit_outlined));
    expect(cartaoNaTela.contains(canto.topLeft), isTrue);
    expect(canto.left, greaterThan(cartaoNaTela.center.dx));
    expect(canto.bottom, lessThan(cartaoNaTela.center.dy));

    await tocar(tester, find.byTooltip('Editar Pergunta a'));

    expect(tocados, ['a']);
    expect(rotulo, findsOneWidget);
    await tocar(tester, proximo);
    expect(find.byTooltip('Editar Pergunta b'), findsOneWidget);
  });

  bool habilitado(WidgetTester tester, Finder rotulo) =>
      tester
          .widget<ButtonStyleButton>(
            find.ancestor(
              of: rotulo,
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .onPressed !=
      null;

  testWidgets('"Cartão anterior" fica ao lado de "Próximo cartão", '
      'desabilitado no primeiro cartão', (tester) async {
    await abrirBaralho(tester, [cartao('a'), cartao('b')]);

    expect(habilitado(tester, anterior), isFalse);
    expect(habilitado(tester, proximo), isTrue);
    final ladoA = tester.getRect(anterior);
    final ladoB = tester.getRect(proximo);
    expect(ladoA.right, lessThan(ladoB.left));
    expect(ladoA.center.dy, moreOrLessEquals(ladoB.center.dy));

    await tester.tap(anterior, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Redes · cartão 1 de 2'), findsOneWidget);

    await tocar(tester, proximo);
    expect(habilitado(tester, anterior), isTrue);
  });

  testWidgets('"Cartão anterior" volta ao cartão de antes, pela pergunta, '
      'mesmo se ele foi virado', (tester) async {
    await abrirBaralho(tester, [cartao('a'), cartao('b'), cartao('c')]);
    await tocar(tester, find.text('Pergunta a'));
    await tocar(tester, proximo);
    await tocar(tester, find.text('Pergunta b'));

    await tocar(tester, anterior);

    expect(find.text('Redes · cartão 1 de 3'), findsOneWidget);
    expect(rotulo, findsOneWidget);
    expect(find.text('Pergunta a'), findsOneWidget);
    expect(habilitado(tester, anterior), isFalse);
    // E avançar de novo também chega pela pergunta.
    await tocar(tester, proximo);
    expect(find.text('Redes · cartão 2 de 3'), findsOneWidget);
    expect(rotulo, findsOneWidget);
    expect(find.text('Pergunta b'), findsOneWidget);
  });

  testWidgets('depois de tirar o cartão atual da lista, "Cartão anterior" '
      'volta ao de antes na lista que restou', (tester) async {
    await abrirBaralho(tester, [
      cartao('a'),
      cartao('b'),
      cartao('c'),
    ], comAcao: true);
    await tocar(tester, proximo);

    await tocar(tester, find.text('Desarquivar este cartão'));
    expect(find.text('Redes · cartão 2 de 2'), findsOneWidget);
    expect(find.text('Pergunta c'), findsOneWidget);

    await tocar(tester, anterior);
    expect(find.text('Redes · cartão 1 de 2'), findsOneWidget);
    expect(find.text('Pergunta a'), findsOneWidget);
    expect(habilitado(tester, anterior), isFalse);
  });

  testWidgets('tirar o primeiro cartão da lista deixa "Cartão anterior" '
      'desabilitado no que veio para o lugar dele', (tester) async {
    await abrirBaralho(tester, [cartao('a'), cartao('b')], comAcao: true);

    await tocar(tester, find.text('Desarquivar este cartão'));

    expect(find.text('Redes · cartão 1 de 1'), findsOneWidget);
    expect(find.text('Pergunta b'), findsOneWidget);
    expect(habilitado(tester, anterior), isFalse);
  });

  testWidgets('com fonte grande em tela estreita, "Cartão anterior" fica só '
      'com a seta, e o rótulo vai para a dica', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final dica = find.byTooltip('Cartão anterior');

    // No celular de referência, com fonte em dobro, o botão mantém o rótulo (a fonte
    // dos testes é mais larga que a real: aqui só se confere que não estoura).
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await abrirBaralho(tester, [cartao('a'), cartao('b')]);
    expect(tester.takeException(), isNull);
    expect(anterior, findsOneWidget);
    expect(dica, findsNothing);

    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    await abrirBaralho(tester, [cartao('a'), cartao('b')]);
    expect(tester.takeException(), isNull);
    expect(anterior, findsNothing);
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).onPressed,
      isNull,
    );

    await tocar(tester, proximo);
    await tocar(tester, dica);
    expect(find.text('Redes · cartão 1 de 2'), findsOneWidget);
  });

  testWidgets('"Estudar de novo" volta à pergunta mesmo se o cartão estava '
      'virado', (tester) async {
    await abrirBaralho(tester, [cartao('a')]);
    await tocar(tester, find.text('Pergunta a'));
    await tocar(tester, proximo);

    await tocar(tester, estudarDeNovo);

    expect(rotulo, findsOneWidget);
    expect(find.text('Pergunta a'), findsOneWidget);
  });

  testWidgets('a borda é a discreta do tema, ou a cor pedida', (tester) async {
    await abrirBaralho(tester, [cartao('a')]);
    expect(
      (materialDoCartao(tester).shape! as RoundedRectangleBorder).side.color,
      temaFlipo.colorScheme.outlineVariant,
    );

    await abrirBaralho(tester, [cartao('a')], borda: (cores) => cores.tertiary);
    expect(
      (materialDoCartao(tester).shape! as RoundedRectangleBorder).side.color,
      temaFlipo.colorScheme.tertiary,
    );
  });

  testWidgets('o cartão é um botão, e o rótulo dele muda ao virar', (
    tester,
  ) async {
    final semantica = tester.ensureSemantics();
    await abrirBaralho(tester, [cartao('a')]);

    expect(
      tester.getSemantics(rotulo),
      isSemantics(
        label: 'pergunta\nPergunta a\ntoque para virar',
        isButton: true,
        isLiveRegion: true,
        hasTapAction: true,
      ),
    );
    await tocar(tester, rotulo);
    expect(
      tester.getSemantics(rotuloResposta),
      isSemantics(
        label: 'resposta\nResposta a\ntoque para virar',
        isButton: true,
        isLiveRegion: true,
      ),
    );
    semantica.dispose();
  });

  testWidgets('vira com animação; com animações reduzidas, vira de uma vez', (
    tester,
  ) async {
    await abrirBaralho(tester, [cartao('a')]);
    await tester.tap(rotulo);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // No meio do giro, ainda na pergunta.
    expect(rotulo, findsOneWidget);
    await tester.pumpAndSettle();
    expect(rotuloResposta, findsOneWidget);

    await abrirBaralho(tester, [cartao('b')], animacoesReduzidas: true);
    await tester.tap(rotulo);
    await tester.pump();
    expect(rotuloResposta, findsOneWidget);
  });

  testWidgets('sem avaliação de nenhum tipo, nem no cartão nem no fim', (
    tester,
  ) async {
    final avaliacao = find.textContaining(
      RegExp('acertei|errei|como você se saiu', caseSensitive: false),
    );
    await abrirBaralho(tester, [cartao('a'), cartao('b')], comAcao: true);
    expect(avaliacao, findsNothing);
    await tocar(tester, rotulo);
    expect(avaliacao, findsNothing);
    await tocar(tester, proximo);
    await tocar(tester, anterior);
    expect(avaliacao, findsNothing);
    await tocar(tester, proximo);
    await tocar(tester, proximo);
    expect(fim, findsOneWidget);
    expect(avaliacao, findsNothing);
  });
}
