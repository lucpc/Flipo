import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import 'coluna_central.dart';

/// Baralho passivo (docs/01-fluxos-de-usuario.md, seções 5 e 7, quadros 05a–05e e 07a–07d):
/// tocar no cartão vira entre pergunta e resposta, "Próximo cartão" avança, "Cartão anterior"
/// volta (desabilitado no primeiro) e, depois do último, vem o fim. Sem avaliação de nenhum tipo:
/// é decisão de produto fechada.
///
/// Serve à sessão de estudo e à revisão do Arquivo (#23), que troca o cabeçalho e a borda e põe
/// "Desarquivar este cartão" em [acaoDoCartao]. A lista é do dono da tela: se ele tirar dela o
/// cartão atual (ao desarquivar, arquivar ou excluir), a mesma posição passa a mostrar o próximo,
/// pela pergunta; se era o último, vem o fim; com a lista vazia, o fim não oferece recomeçar.
/// "Cartão anterior" volta sempre ao cartão antes deste na lista como ela está.
/// O Arquivo também usa [aviso], para confirmar o desarquivar (quadro 07c), e [rotuloDeRecomecar].
/// Os dois, quando têm a matéria toda, usam [topicoDoCartao] para mostrar de que tópico é o cartão.
///
/// Com teclado físico (#98), Espaço vira o cartão e as setas para a direita e para a esquerda são
/// "Próximo cartão" e "Cartão anterior", com o mesmo efeito dos botões.
class Baralho extends StatefulWidget {
  const Baralho({
    super.key,
    required this.cartoes,
    required this.titulo,
    required this.posicao,
    required this.tituloDoFim,
    required this.apoioDoFim,
    this.corDaBorda,
    this.cantoDoCartao,
    this.acaoDoCartao,
    this.aviso,
    this.rotuloDeRecomecar = 'Estudar de novo',
    this.rotuloDeVoltar = 'Voltar para a matéria',
    this.topicoDoCartao,
  });

  final List<Cartao> cartoes;

  /// Primeira linha do cabeçalho, ex.: o nome da matéria, ou "Arquivo".
  final String titulo;

  /// Segunda linha do cabeçalho: a posição, que não é placar. Ex.: "cartão 1 de 6".
  final String Function(int numero, int total) posicao;

  final String tituloDoFim;
  final String apoioDoFim;

  /// Borda do cartão; sem ela, a discreta do tema. O Arquivo usa a terciária (íris).
  final Color? corDaBorda;

  /// Canto superior direito do cartão, para o lápis de edição (#13). Tocar nele não vira o cartão.
  final Widget Function(Cartao cartao)? cantoDoCartao;

  /// Ação logo abaixo do cartão, acima de "Próximo cartão". Ex.: "Desarquivar este cartão".
  final Widget Function(Cartao cartao)? acaoDoCartao;

  /// Aviso entre o cabeçalho e o cartão, ex.: "Cartão devolvido para os ativos". Quando ele some
  /// é decisão do dono; no fim, não aparece.
  final Widget? aviso;

  /// O botão do fim que recomeça do primeiro cartão.
  final String rotuloDeRecomecar;

  /// O botão do fim que fecha a sessão. A de um tópico volta para o tópico.
  final String rotuloDeVoltar;

  /// O nome do tópico do cartão, discreto, acima do texto (seções 5 e 7); null se ele está direto
  /// na matéria.
  final String? Function(Cartao cartao)? topicoDoCartao;

  @override
  State<Baralho> createState() => _BaralhoState();
}

class _BaralhoState extends State<Baralho> {
  var _indice = 0;
  // O cartão na tela (null no fim), para segui-lo quando a lista muda.
  String? _atualId;
  // O id, e não um bool: o cartão que chega à posição (avançando, voltando, ou porque o atual saiu
  // da lista) começa sempre pela pergunta.
  String? _viradoId;

  @override
  void initState() {
    super.initState();
    _irPara(0);
  }

  // A lista mudou: se o cartão na tela continua nela (outro saiu antes dele, ou a ordem mudou),
  // segue com ele; se saiu, a mesma posição mostra o que veio para ela.
  @override
  void didUpdateWidget(Baralho antigo) {
    super.didUpdateWidget(antigo);
    final novo = widget.cartoes.indexWhere((c) => c.id == _atualId);
    _irPara(novo >= 0 ? novo : _indice);
  }

  void _irPara(int indice) {
    _indice = indice;
    _atualId = indice < widget.cartoes.length
        ? widget.cartoes[indice].id
        : null;
  }

  // O cartão na tela; null no fim.
  Cartao? get _atual =>
      _indice < widget.cartoes.length ? widget.cartoes[_indice] : null;

  // Avançar, voltar ou recomeçar: o cartão que chega começa pela pergunta, mesmo se já foi virado.
  void _navegar(int indice) => setState(() {
    _irPara(indice);
    _viradoId = null;
  });

  void _virar(Cartao atual) =>
      setState(() => _viradoId = _viradoId == atual.id ? null : atual.id);

  static const _teclaDeVirar = SingleActivator(LogicalKeyboardKey.space);
  static const _teclaDoProximo = SingleActivator(LogicalKeyboardKey.arrowRight);
  static const _teclaDoAnterior = SingleActivator(LogicalKeyboardKey.arrowLeft);

  // Os atalhos fazem só o que os botões fariam: no fim, nada; no primeiro cartão, a seta para a
  // esquerda não volta. Chegam pelo foco do baralho, então a edição ou um diálogo aberto por cima
  // fica com as próprias teclas. Espaço só vira com o foco no próprio baralho: num botão focado
  // pelo Tab, Espaço e Enter continuam sendo do botão. As setas valem com o foco em qualquer
  // ponto do baralho (não há campo de texto nele). Segurar a tecla não repete: os botões também
  // não repetem.
  KeyEventResult _atalho(FocusNode foco, KeyEvent evento) {
    final teclado = HardwareKeyboard.instance;
    final virar =
        foco.hasPrimaryFocus && _teclaDeVirar.accepts(evento, teclado);
    final proximo = _teclaDoProximo.accepts(evento, teclado);
    final anterior = _teclaDoAnterior.accepts(evento, teclado);
    if (!virar && !proximo && !anterior) return KeyEventResult.ignored;
    final atual = _atual;
    if (evento is KeyDownEvent && atual != null) {
      if (virar) {
        _virar(atual);
      } else if (proximo) {
        _navegar(_indice + 1);
      } else if (_indice > 0) {
        _navegar(_indice - 1);
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final cartoes = widget.cartoes;
    final atual = _atual;
    final tema = Theme.of(context);
    final estiloTitulo =
        tema.appBarTheme.titleTextStyle ?? tema.textTheme.titleLarge!;
    final estiloPosicao = tema.textTheme.bodyMedium!.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    // O AppBar limita a escala do texto do título a 1,34; com ela, as duas linhas não cabem na
    // altura padrão, então a barra cresce junto.
    final escala = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34);
    double linha(TextStyle estilo) =>
        escala.scale(estilo.fontSize!) * (estilo.height ?? 1.2);
    // Sem entrar no Tab nem no leitor de tela: só recebe as teclas que sobem pelo baralho.
    return Focus(
      debugLabel: 'Baralho',
      autofocus: true,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _atalho,
      child: Scaffold(
        appBar: CabecalhoCentral(
          AppBar(
            toolbarHeight: math.max(
              kToolbarHeight,
              linha(estiloTitulo) + linha(estiloPosicao) + 8,
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (atual != null)
                  Text(
                    widget.posicao(_indice + 1, cartoes.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: estiloPosicao,
                  ),
              ],
            ),
          ),
        ),
        body: SafeArea(
          child: ColunaCentral(
            child: atual == null ? _fim(tema) : _cartao(atual),
          ),
        ),
      ),
    );
  }

  Widget _cartao(Cartao atual) {
    final virado = _viradoId == atual.id;
    final canto = widget.cantoDoCartao;
    final acao = widget.acaoDoCartao;
    final aviso = widget.aviso;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (aviso != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: aviso,
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Stack(
              children: [
                Positioned.fill(
                  // Um cartão novo não herda o giro do anterior.
                  child: _CartaoQueVira(
                    key: ValueKey(atual.id),
                    cartao: atual,
                    topico: widget.topicoDoCartao?.call(atual),
                    virado: virado,
                    corDaBorda: widget.corDaBorda,
                    aoTocar: () => _virar(atual),
                  ),
                ),
                if (canto != null)
                  Positioned(top: 4, right: 4, child: canto(atual)),
              ],
            ),
          ),
        ),
        if (acao != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: acao(atual),
          ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: LayoutBuilder(
            builder: (context, limites) {
              final voltar = _indice == 0 ? null : () => _navegar(_indice - 1);
              // Lado a lado, cada botão fica com metade da largura. Com fonte grande em tela
              // estreita, os rótulos quebrariam no meio das palavras e empurrariam o cartão para
              // fora da tela: "Cartão anterior" fica só com a seta, e o rótulo vai para a dica
              // (e o leitor de tela).
              final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
              final compacto = limites.maxWidth / escala < 160;
              return Row(
                children: [
                  if (compacto)
                    IconButton(
                      tooltip: 'Cartão anterior',
                      onPressed: voltar,
                      icon: const Icon(Icons.chevron_left),
                    )
                  else
                    Expanded(
                      child: TextButton.icon(
                        onPressed: voltar,
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Cartão anterior'),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _navegar(_indice + 1),
                      icon: const Icon(Icons.chevron_right),
                      iconAlignment: IconAlignment.end,
                      label: const Text('Próximo cartão'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _fim(ThemeData tema) {
    final temCartoes = widget.cartoes.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            // Rola em tela baixa (paisagem, fonte grande), em vez de transbordar.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: tema.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.tituloDoFim,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.apoioDoFim,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodyLarge?.copyWith(
                      color: tema.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (temCartoes) ...[
                FilledButton(
                  onPressed: () => _navegar(0),
                  child: Text(widget.rotuloDeRecomecar),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton(
                // Como o voltar do AppBar: passa pelo PopScope do dono, que pode fechar com um
                // resultado (ex.: o aviso de um cartão arquivado na sessão).
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(widget.rotuloDeVoltar),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// O cartão, um botão que vira. O giro é um meio giro no eixo vertical: o cartão estreita até a
/// metade e alarga já com a outra face. Com animações reduzidas no sistema, troca de face direto.
class _CartaoQueVira extends StatelessWidget {
  const _CartaoQueVira({
    super.key,
    required this.cartao,
    required this.topico,
    required this.virado,
    required this.corDaBorda,
    required this.aoTocar,
  });

  final Cartao cartao;
  final String? topico;
  final bool virado;
  final Color? corDaBorda;
  final VoidCallback aoTocar;

  static const _dica = 'toque para virar';

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return TweenAnimationBuilder<double>(
      // Sem início, o primeiro quadro já está na face certa; depois, anima de onde estiver.
      tween: Tween(end: virado ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      builder: (context, giro, _) {
        final resposta = giro >= 0.5;
        final rotulo = resposta ? 'resposta' : 'pergunta';
        final texto = resposta ? cartao.resposta : cartao.pergunta;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(
            math.cos(giro * math.pi).abs(),
            1,
            1,
          ),
          // Um nó só, que muda de rótulo ao virar: o leitor de tela anuncia a face nova.
          child: MergeSemantics(
            child: Semantics(
              button: true,
              liveRegion: true,
              child: Material(
                color: tema.colorScheme.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: corDaBorda ?? tema.colorScheme.outlineVariant,
                    width: 1.5,
                  ),
                ),
                child: InkWell(
                  onTap: aoTocar,
                  // O rótulo do botão é a face inteira. Sem o rótulo explícito, a rolagem
                  // criaria um nó à parte e o texto ficaria fora do que é anunciado.
                  child: Semantics(
                    label: [rotulo, ?topico, texto, _dica].join('\n'),
                    child: ExcludeSemantics(
                      // Rola a face toda quando não cabe (texto longo, tela baixa, fonte grande).
                      child: LayoutBuilder(
                        builder: (context, limites) => SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: math.max(0, limites.maxHeight - 48),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  rotulo,
                                  style: tema.textTheme.labelLarge?.copyWith(
                                    color: tema.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (topico case final topico?) ...[
                                        Text(
                                          topico,
                                          textAlign: TextAlign.center,
                                          style: tema.textTheme.labelMedium
                                              ?.copyWith(
                                                color: tema
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      Text(
                                        texto,
                                        textAlign: TextAlign.center,
                                        style: tema.textTheme.titleLarge,
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _dica,
                                  textAlign: TextAlign.center,
                                  style: tema.textTheme.bodySmall?.copyWith(
                                    color: tema.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
