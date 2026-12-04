import 'package:flutter/material.dart';

import '../widgets/coluna_central.dart';
import '../widgets/formulario_cartao.dart';
import '../widgets/mensagem_de_erro.dart';

/// Um cartão ainda não salvo, à espera da revisão: o digitado na criação manual ou uma sugestão
/// da IA.
class SugestaoDeCartao {
  const SugestaoDeCartao({
    required this.pergunta,
    required this.resposta,
    required this.origem,
  });

  final String pergunta;
  final String resposta;

  /// `manual` ou `ia`, como o campo `origem` da API.
  final String origem;
}

/// Grava os [cartoes] (na ordem da tela) de uma vez, tudo ou nada, e devolve os ids deles na
/// mesma ordem. Se falha, lança o erro e nada foi salvo. A criação manual tem sempre um cartão só
/// (`POST .../cartoes`); a da IA usa o `POST .../cartoes/lote`.
typedef SalvarCartoes =
    Future<List<String>> Function(List<SugestaoDeCartao> cartoes);

/// Apaga um cartão que a Revisão salvou (`DELETE /api/cartoes/{id}`): o "Desfazer" do aceite.
typedef ApagarCartao = Future<void> Function(String id);

/// A Revisão terminou: quem a abriu volta à matéria (ou ao tópico) e mostra o [aviso] ("N cartões
/// salvos em Estudar cartões"), null se nada foi salvo.
typedef FimDaRevisao = ({String? aviso});

enum _Estado {
  pendente,

  /// Aceito, com a gravação no ar.
  salvando,
  salvo,

  /// Salvo, com o "Desfazer" (o `DELETE`) no ar.
  desfazendo,
  descartado,
}

class _Item {
  _Item(this.sugestao);

  SugestaoDeCartao sugestao;
  _Estado estado = _Estado.pendente;

  /// O id do cartão, enquanto ele está salvo.
  String? id;

  /// Por que a última gravação deste cartão falhou.
  String? erro;
}

/// Revisão (docs/01-fluxos-de-usuario.md, seção 4c, quadros 04b, 04e e 04f do Figma), comum à
/// criação manual e à geração por IA. Nada é salvo sem uma ação do usuário no cartão: "Aceitar"
/// (ou "Salvar" na edição) grava o cartão na hora, e ele sai da lista; com 2 ou mais pendentes,
/// "Aceitar pendentes (N)" grava todos eles de uma vez. Descartar tira o cartão da lista sem
/// salvar. Cada uma dessas ações mostra um aviso com "Desfazer": o de um aceite apaga o cartão e o
/// devolve à lista como pendente; o de um descarte o devolve como pendente. Nas sugestões da IA,
/// "Restaurar descartados (N)" devolve todos os descartados de uma vez, também pendentes.
///
/// Sem pendentes e sem nada no ar, a Revisão acabou: volta sozinha quando o aviso da última ação
/// sai, para o "Desfazer" dela valer até lá. Fecha com o [FimDaRevisao]. Voltar com pendentes
/// pergunta antes; voltar depois de salvar algo também termina a Revisão, e voltar sem nada salvo
/// fecha com null, devolvendo o usuário ao formulário de onde veio.
///
/// Os padrões são os das sugestões da IA (04e). A criação manual (04b) troca o cabeçalho.
class TelaRevisao extends StatefulWidget {
  const TelaRevisao({
    super.key,
    required this.sugestoes,
    required this.salvar,
    required this.apagar,
    this.titulo = 'Revisar sugestões',
  });

  final List<SugestaoDeCartao> sugestoes;
  final SalvarCartoes salvar;
  final ApagarCartao apagar;

  /// Título do cabeçalho, seguido de quantos cartões chegaram à revisão, contando os salvos e os
  /// descartados (como o resumo do rodapé): "Revisar sugestões (N)".
  final String titulo;

  @override
  State<TelaRevisao> createState() => _TelaRevisaoState();
}

class _TelaRevisaoState extends State<TelaRevisao> {
  late final _itens = [for (final s in widget.sugestoes) _Item(s)];
  // Próprio desta tela: os avisos saem junto com ela, e não aparecem na tela da matéria.
  final _mensageiro = GlobalKey<ScaffoldMessengerState>();
  // O aviso na tela agora; null se não há nenhum.
  Object? _avisoAtual;
  // O aviso do último descarte, enquanto é o da tela ou até outro tomar o lugar dele.
  Object? _avisoDeDescarte;
  // Só as sugestões da IA têm "Restaurar descartados": a criação manual tem um cartão só, e o
  // "Desfazer" do aviso basta.
  late final _dasIa = _itens.every((i) => i.sugestao.origem == 'ia');

  int _contar(bool Function(_Estado) teste) =>
      _itens.where((i) => teste(i.estado)).length;

  int get _salvos =>
      _contar((e) => e == _Estado.salvo || e == _Estado.desfazendo);

  bool get _algoNoAr => _itens.any(
    (i) => i.estado == _Estado.salvando || i.estado == _Estado.desfazendo,
  );

  Future<void> _editar(_Item item) async {
    final editado = await Navigator.of(context).push<SugestaoDeCartao>(
      MaterialPageRoute(builder: (_) => _TelaEditarSugestao(item.sugestao)),
    );
    if (editado == null || !mounted || item.estado != _Estado.pendente) return;
    setState(() => item.sugestao = editado);
    await _salvar([item]);
  }

  Future<void> _aceitarPendentes() => _salvar([
    for (final i in _itens)
      if (i.estado == _Estado.pendente) i,
  ]);

  /// Grava os [itens], todos pendentes, de uma vez. Salvos, eles saem da lista, e o aviso oferece
  /// "Desfazer". Se a gravação falha, voltam a pendentes, prontos para tentar de novo, com o erro
  /// no cartão (ou num aviso, se eram vários).
  Future<void> _salvar(List<_Item> itens) async {
    // Um segundo toque antes de a tela redesenhar acha o cartão já salvando: não grava de novo.
    if (itens.isEmpty || itens.any((i) => i.estado != _Estado.pendente)) return;
    setState(() {
      for (final i in itens) {
        i.estado = _Estado.salvando;
        i.erro = null;
      }
    });

    final List<String> ids;
    try {
      ids = await widget.salvar([for (final i in itens) i.sugestao]);
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (!mounted) return;
      final erro = textoDoErro(e);
      setState(() {
        for (final i in itens) {
          i.estado = _Estado.pendente;
        }
        if (itens.length == 1) itens.single.erro = erro;
      });
      if (itens.length > 1) _avisar(erro);
      return;
    }
    if (!mounted) return;
    setState(() {
      for (final (n, i) in itens.indexed) {
        i.estado = _Estado.salvo;
        i.id = ids[n];
      }
    });
    _avisar(
      itens.length == 1 ? 'Cartão salvo' : '${itens.length} cartões salvos',
      desfazer: () => _desfazerAceite(itens),
    );
  }

  /// Apaga os cartões que um aceite salvou e os devolve à lista, no mesmo lugar, como pendentes.
  /// O que não for apagado continua salvo, e o erro aparece num aviso cujo "Desfazer" tenta de
  /// novo com esses cartões.
  Future<void> _desfazerAceite(List<_Item> itens) async {
    final salvos = [
      for (final i in itens)
        if (i.estado == _Estado.salvo) i,
    ];
    if (salvos.isEmpty) return;
    setState(() {
      for (final i in salvos) {
        i.estado = _Estado.desfazendo;
      }
    });

    final falhas = await Future.wait([
      for (final i in salvos)
        widget
            .apagar(i.id!)
            .then<Object?>((_) => null, onError: (Object e) => e),
    ]);
    // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
    if (!mounted) return;
    setState(() {
      for (final (n, i) in salvos.indexed) {
        if (falhas[n] == null) {
          i.estado = _Estado.pendente;
          i.id = null;
        } else {
          i.estado = _Estado.salvo;
        }
      }
    });
    if (falhas.nonNulls.firstOrNull case final falha?) {
      _avisar(textoDoErro(falha), desfazer: () => _desfazerAceite(itens));
    }
  }

  /// Tira o cartão da lista (ele segue no resumo, como descartado) e mostra o aviso, cujo
  /// "Desfazer" o devolve ao mesmo lugar, pendente.
  void _descartar(_Item item) {
    if (item.estado != _Estado.pendente) return;
    setState(() => item.estado = _Estado.descartado);
    _avisoDeDescarte = _avisar(
      item.sugestao.origem == 'ia'
          ? 'Sugestão descartada'
          : 'Cartão descartado',
      desfazer: () {
        if (mounted && item.estado == _Estado.descartado) {
          setState(() => item.estado = _Estado.pendente);
        }
      },
    );
  }

  /// Devolve todos os descartados à lista, no mesmo lugar, pendentes. Nada foi salvo, então não
  /// há requisição. O aviso de um descarte sai junto: o "Desfazer" dele não teria mais o que
  /// desfazer.
  void _restaurarDescartados() {
    setState(() {
      for (final i in _itens) {
        if (i.estado == _Estado.descartado) i.estado = _Estado.pendente;
      }
    });
    if (_avisoAtual != null && _avisoAtual == _avisoDeDescarte) {
      _mensageiro.currentState?.hideCurrentSnackBar();
    }
  }

  /// Mostra o aviso [texto], com "Desfazer" se houver [desfazer], e o devolve. O aviso anterior é
  /// substituído, mesmo se ainda estiver saindo (senão fica na fila), e o que ele oferecia desfazer
  /// fica como está. Quando o aviso sai, a Revisão pode ter acabado.
  Object? _avisar(String texto, {VoidCallback? desfazer}) {
    final mensageiro = _mensageiro.currentState;
    if (mensageiro == null) return null;
    mensageiro.clearSnackBars();
    final aviso = mensageiro.showSnackBar(
      SnackBar(
        content: Text(texto),
        action: desfazer == null
            ? null
            : SnackBarAction(label: 'Desfazer', onPressed: desfazer),
        // Com ação, o aviso fica até ser fechado; aqui some sozinho, para a Revisão poder acabar.
        // Com leitor de tela, fica, para dar tempo de chegar ao "Desfazer".
        persist: desfazer != null && MediaQuery.accessibleNavigationOf(context),
      ),
    );
    _avisoAtual = aviso;
    aviso.closed.then((_) {
      if (_avisoAtual != aviso) return;
      _avisoAtual = null;
      _voltarSeAcabou();
    });
    return aviso;
  }

  /// Sem pendentes, sem nada no ar e sem aviso na tela, volta sozinha para a origem. Por cima
  /// dela (a edição, um diálogo), não fecha: o `pop` fecharia a outra tela.
  void _voltarSeAcabou() {
    if (!mounted || _avisoAtual != null || _algoNoAr) return;
    if (_contar((e) => e == _Estado.pendente) > 0) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop<FimDaRevisao>(_fim());
  }

  FimDaRevisao _fim() {
    final salvos = _salvos;
    return (
      aviso: salvos == 0
          ? null
          : '${_contagem(salvos, 'cartão salvo', 'cartões salvos')} '
                'em Estudar cartões',
    );
  }

  /// Voltar: com pendentes, pergunta antes, porque eles se perdem; o que já foi salvo fica.
  /// Depois de salvar algo, a Revisão termina (volta à origem); sem nada salvo, volta ao
  /// formulário de onde veio.
  Future<void> _sair() async {
    // Com uma gravação ou um "Desfazer" no ar, espera a resposta.
    if (_algoNoAr) return;
    final pendentes = [
      for (final i in _itens)
        if (i.estado == _Estado.pendente) i,
    ];
    if (pendentes.isNotEmpty) {
      final n = pendentes.length;
      final sair = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(
            pendentes.every((i) => i.sugestao.origem == 'manual')
                ? (n == 1
                      ? '1 cartão pendente não será salvo.'
                      : '$n cartões pendentes não serão salvos.')
                : (n == 1
                      ? '1 sugestão pendente não será salva.'
                      : '$n sugestões pendentes não serão salvas.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Continuar revisando'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sair'),
            ),
          ],
        ),
      );
      // null: fechou o diálogo tocando fora, ou um 401 fechou tudo.
      if (sair != true || !mounted) return;
    }
    Navigator.of(context).pop<FimDaRevisao>(_salvos == 0 ? null : _fim());
  }

  String _resumo() => [
    (_salvos, 'salvo', 'salvos'),
    (_contar((e) => e == _Estado.descartado), 'descartado', 'descartados'),
    (
      _contar((e) => e == _Estado.pendente || e == _Estado.salvando),
      'pendente',
      'pendentes',
    ),
  ].where((p) => p.$1 > 0).map((p) => _contagem(p.$1, p.$2, p.$3)).join(' · ');

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final pendentes = _contar((e) => e == _Estado.pendente);
    final descartados = _dasIa ? _contar((e) => e == _Estado.descartado) : 0;
    return PopScope<FimDaRevisao>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _sair();
      },
      child: ScaffoldMessenger(
        key: _mensageiro,
        child: Scaffold(
          appBar: CabecalhoCentral(
            AppBar(title: Text('${widget.titulo} (${_itens.length})')),
          ),
          body: SafeArea(
            child: ColunaCentral(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Text(
                      'Nada é salvo sem o seu Aceitar',
                      style: _textoDeApoio(tema),
                    ),
                  ),
                  if (pendentes >= 2 || descartados >= 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      // Quebra a linha quando os dois não cabem (celular estreito, texto grande).
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (pendentes >= 2)
                            OutlinedButton.icon(
                              onPressed: _aceitarPendentes,
                              icon: const Icon(Icons.done_all),
                              label: Text('Aceitar pendentes ($pendentes)'),
                            ),
                          if (descartados >= 1)
                            OutlinedButton.icon(
                              onPressed: _restaurarDescartados,
                              icon: const Icon(Icons.restore),
                              label: Text(
                                'Restaurar descartados ($descartados)',
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final item in _itens)
                          if (item.estado == _Estado.pendente ||
                              item.estado == _Estado.salvando)
                            _CartaoSugestao(
                              key: ObjectKey(item),
                              item: item,
                              aoAceitar: () => _salvar([item]),
                              aoEditar: () => _editar(item),
                              aoDescartar: () => _descartar(item),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // No rodapé do Scaffold, e não no corpo, para os avisos aparecerem acima do resumo em vez
          // de cobri-lo.
          bottomNavigationBar: SafeArea(
            child: Align(
              heightFactor: 1,
              child: SizedBox(
                width: ColunaCentral.larguraMaxima,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Text(
                    _resumo(),
                    textAlign: TextAlign.center,
                    style: _textoDeApoio(tema),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Um cartão da Revisão: origem, estado, pergunta, resposta, o erro da última gravação e as três
/// ações, desabilitadas enquanto o cartão está sendo salvo. Salvos e descartados não aparecem.
class _CartaoSugestao extends StatelessWidget {
  const _CartaoSugestao({
    super.key,
    required this.item,
    required this.aoAceitar,
    required this.aoEditar,
    required this.aoDescartar,
  });

  final _Item item;
  final VoidCallback aoAceitar;
  final VoidCallback aoEditar;
  final VoidCallback aoDescartar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final sugestao = item.sugestao;
    final pendente = item.estado == _Estado.pendente;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Etiqueta(
                  sugestao.origem == 'ia' ? 'IA' : 'manual',
                  cor: cores.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                _Etiqueta(
                  pendente ? 'pendente' : 'salvando',
                  cor: cores.onSurfaceVariant,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sugestao.pergunta, style: tema.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(sugestao.resposta, style: tema.textTheme.bodyMedium),
                  MensagemDeErro(item.erro),
                ],
              ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: pendente ? aoAceitar : null,
                  icon: const Icon(Icons.check),
                  label: const Text('Aceitar'),
                ),
                TextButton.icon(
                  onPressed: pendente ? aoEditar : null,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
                TextButton.icon(
                  onPressed: pendente ? aoDescartar : null,
                  icon: const Icon(Icons.close),
                  label: const Text('Descartar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Selo pequeno com borda: a origem e o estado de cada cartão.
class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {required this.cor});

  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: cor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        texto,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cor),
      ),
    );
  }
}

/// Edição de uma sugestão (quadro 04f), com o mesmo formulário da criação manual. Fecha devolvendo
/// a sugestão com o texto novo, que a Revisão grava em seguida, como num "Aceitar".
class _TelaEditarSugestao extends StatelessWidget {
  const _TelaEditarSugestao(this.sugestao);

  final SugestaoDeCartao sugestao;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CabecalhoCentral(AppBar(title: const Text('Editar cartão'))),
      body: SafeArea(
        child: ColunaCentral(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: FormularioCartao(
              pergunta: sugestao.pergunta,
              resposta: sugestao.resposta,
              rotulo: 'Salvar',
              aoConfirmar: (pergunta, resposta) => Navigator.of(context).pop(
                SugestaoDeCartao(
                  pergunta: pergunta,
                  resposta: resposta,
                  origem: sugestao.origem,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _contagem(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

TextStyle? _textoDeApoio(ThemeData tema) => tema.textTheme.bodyMedium?.copyWith(
  color: tema.colorScheme.onSurfaceVariant,
);
