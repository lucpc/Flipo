import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../widgets/baralho.dart';
import '../widgets/coluna_central.dart';
import '../widgets/mensagem_de_erro.dart';
import 'adicionar_cartao.dart';
import 'editar_cartao.dart';

/// Sessão de estudo (docs/01-fluxos-de-usuario.md, seção 5, quadros 05a–05e): busca só os cartões
/// ativos e entrega a lista ao [Baralho]. Aberta pela matéria, tem os cartões dela toda, com e sem
/// tópico, e o de um tópico mostra o nome dele; aberta por um [topico], só os dele, com
/// "Matéria · Tópico" no cabeçalho. A sessão em si não grava nada: o lápis do cartão abre a edição
/// (seção 6), e é ela que grava.
///
/// Fecha devolvendo o aviso de um cartão arquivado na sessão para a tela da matéria, ou null se
/// nenhum foi arquivado.
class TelaEstudo extends StatefulWidget {
  const TelaEstudo({
    super.key,
    required this.api,
    required this.materia,
    this.topicos = const [],
    this.topico,
    required this.abrirConta,
  });

  final ApiClient api;
  final Materia materia;

  /// Os tópicos da matéria: os nomes nos cartões e o seletor da edição.
  final List<Topico> topicos;

  /// O tópico da sessão; null na sessão da matéria toda.
  final Topico? topico;

  /// Abre a Conta por cima: segue para o Adicionar cartão da sessão vazia.
  final Future<void> Function() abrirConta;

  @override
  State<TelaEstudo> createState() => _TelaEstudoState();
}

class _TelaEstudoState extends State<TelaEstudo> {
  // null enquanto carrega ou depois de uma falha.
  List<Cartao>? _cartoes;
  String? _erro;
  // Alguma edição já voltou para a sessão, ou seja, o baralho já estava na tela. Só conta com a
  // lista vazia: aí a edição tirou o último cartão, e o baralho fica, com o fim, em vez da sessão
  // vazia, que é só para quando a matéria abre sem cartões ativos.
  var _editou = false;
  // Só arquivar deixa aviso. O cartão arquivado sai do baralho e não dá para desarquivá-lo daqui,
  // então nada depois o desfaz.
  String? _aviso;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (_erro != null) setState(() => _erro = null);
    try {
      final cartoes = await widget.api.listarCartoes(
        widget.materia.id,
        topicoId: widget.topico?.id,
      );
      if (!mounted) return;
      setState(() => _cartoes = cartoes);
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (!mounted) return;
      setState(() => _erro = textoDoErro(e));
    }
  }

  // Atalho da sessão vazia: adiciona e, se algo foi salvo, recarrega para já estudar o cartão novo.
  Future<void> _adicionarCartao() async {
    final aviso = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => TelaAdicionarCartao(
          api: widget.api,
          materiaId: widget.materia.id,
          nomeDaMateria: widget.materia.nome,
          topicos: widget.topicos,
          topicoId: widget.topico?.id,
          abrirConta: widget.abrirConta,
        ),
      ),
    );
    if (!mounted || aviso == null) return;
    setState(() => _cartoes = null);
    await _carregar();
  }

  // O baralho segue o cartão atual pelo id: editado, fica no lugar; arquivado ou excluído, sai, e
  // a mesma posição mostra o próximo.
  Future<void> _editar(Cartao cartao) async {
    final resultado = await Navigator.of(context).push<ResultadoDaEdicao>(
      MaterialPageRoute(
        builder: (_) => TelaEditarCartao(
          api: widget.api,
          nomeDaMateria: widget.materia.nome,
          cartao: cartao,
          topicos: widget.topicos,
        ),
      ),
    );
    // Sem resultado: voltou sem gravar, ou um 401 fechou tudo.
    final cartoes = _cartoes;
    if (resultado == null || cartoes == null || !mounted) return;
    setState(() {
      // Na sessão de um tópico, o cartão que foi para outro lugar também sai.
      _cartoes = resultado.aplicarEm(
        cartoes,
        arquivados: false,
        topicoId: widget.topico?.id,
      );
      _editou = true;
      _aviso = resultado.aviso ?? _aviso;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Com aviso, qualquer saída (o voltar, "Voltar para a matéria" ou o do sistema) o leva junto.
    return PopScope<String>(
      canPop: _aviso == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_aviso);
      },
      child: _conteudo(context),
    );
  }

  String get _titulo => switch (widget.topico) {
    null => widget.materia.nome,
    final topico => '${widget.materia.nome} · ${topico.nome}',
  };

  Widget _conteudo(BuildContext context) {
    final cartoes = _cartoes;
    if (cartoes != null && (cartoes.isNotEmpty || _editou)) {
      final cores = Theme.of(context).colorScheme;
      final nomes = {for (final t in widget.topicos) t.id: t.nome};
      return Baralho(
        cartoes: cartoes,
        titulo: _titulo,
        posicao: (numero, total) => 'cartão $numero de $total',
        tituloDoFim: 'Você passou pelos cartões ativos',
        apoioDoFim: 'Sem nota, sem placar. Volte quando quiser.',
        // Na sessão do tópico, o nome já está no cabeçalho.
        rotuloDeVoltar: widget.topico == null
            ? 'Voltar para a matéria'
            : 'Voltar para o tópico',
        topicoDoCartao: widget.topico == null
            ? (cartao) => nomes[cartao.topicoId]
            : null,
        cantoDoCartao: (cartao) => IconButton(
          tooltip: 'Editar cartão',
          onPressed: () => _editar(cartao),
          style: IconButton.styleFrom(
            backgroundColor: cores.surfaceContainerHighest,
            foregroundColor: cores.onSurfaceVariant,
          ),
          icon: const Icon(Icons.edit_outlined),
        ),
      );
    }
    final tema = Theme.of(context);
    final erro = _erro;
    return Scaffold(
      appBar: CabecalhoCentral(AppBar(title: Text(_titulo))),
      body: SafeArea(
        child: ColunaCentral(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: erro != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MensagemDeErro(erro),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: _carregar,
                          child: const Text('Tentar de novo'),
                        ),
                      ],
                    )
                  : cartoes == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.topico == null
                              ? 'Nenhum cartão ativo nesta matéria'
                              : 'Nenhum cartão ativo neste tópico',
                          textAlign: TextAlign.center,
                          style: tema.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Adicione cartões para começar a estudar.',
                          textAlign: TextAlign.center,
                          style: tema.textTheme.bodyMedium?.copyWith(
                            color: tema.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: _adicionarCartao,
                          icon: const Icon(Icons.add),
                          label: const Text('Adicionar cartão'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
