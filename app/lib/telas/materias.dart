import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../widgets/avatar.dart';
import '../widgets/aviso.dart';
import '../widgets/botao_enviar.dart';
import '../widgets/coluna_central.dart';
import '../widgets/mensagem_de_erro.dart';
import 'adicionar_cartao.dart';
import 'arquivo.dart';
import 'conta.dart';
import 'gerenciar_cartoes.dart';
import 'estudo.dart';

/// Minhas matérias (docs/01-fluxos-de-usuario.md, seção 2, quadro 02 do Figma). Recarrega a lista
/// sempre que uma tela aberta daqui fecha, para os totais nunca ficarem velhos.
class TelaMinhasMaterias extends StatefulWidget {
  const TelaMinhasMaterias({
    super.key,
    required this.api,
    required this.aoSair,
    required this.aoApagarConta,
  });

  final ApiClient api;
  final VoidCallback aoSair;

  /// A conta foi apagada: o app volta ao login com o aviso.
  final VoidCallback aoApagarConta;

  @override
  State<TelaMinhasMaterias> createState() => _TelaMinhasMateriasState();
}

class _TelaMinhasMateriasState extends State<TelaMinhasMaterias> {
  Usuario? _usuario;
  // null enquanto carrega ou depois de uma falha.
  List<Materia>? _materias;
  String? _erro;
  // Só vale a resposta do pedido mais recente: uma mais antiga traria totais velhos.
  var _pedido = 0;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final pedido = ++_pedido;
    if (_erro != null) setState(() => _erro = null);
    try {
      final resultados = await Future.wait<Object>([
        widget.api.buscarUsuarioAtual(),
        widget.api.listarMaterias(),
      ]);
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _usuario = resultados[0] as Usuario;
        _materias = resultados[1] as List<Materia>;
      });
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _materias = null;
        _erro = textoDoErro(e);
      });
    }
  }

  Future<void> _novaMateria() async {
    final materia = await showDialog<Materia>(
      context: context,
      builder: (_) => _DialogoNome(
        titulo: 'Nova matéria',
        rotuloDoCampo: 'Nome da matéria',
        rotuloDoBotao: 'Criar',
        salvar: widget.api.criarMateria,
      ),
    );
    // Sem matéria: o usuário cancelou, ou um 401 fechou o diálogo.
    if (materia == null || !mounted) return;
    setState(() => _materias = [...?_materias, materia]);
    // Uma recarga que saiu antes da criação viria sem a matéria nova; esta a substitui.
    _carregar();
  }

  TelaConta _conta({List<Materia>? materias}) => TelaConta(
    api: widget.api,
    usuario: _usuario,
    materias: materias,
    aoSair: widget.aoSair,
    aoApagarConta: widget.aoApagarConta,
  );

  /// A Conta aberta de dentro de uma matéria (o Gerar com IA, quando falta a chave de IA), por cima
  /// de onde o usuário está. Sem as matérias daqui, que podem estar velhas: a Conta as busca.
  Future<void> _abrirContaPorCima() => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => _conta()));

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final usuario = _usuario;
    return Scaffold(
      body: SafeArea(
        child: ColunaCentral(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Minhas matérias',
                            style: tema.textTheme.headlineSmall,
                          ),
                          if (usuario != null)
                            Text(
                              'Olá, ${usuario.nome}! O que vamos estudar?',
                              style: _textoDeApoio(tema),
                            ),
                        ],
                      ),
                    ),
                    // Fica disponível mesmo se a lista não carregar, para dar para sair.
                    IconButton(
                      tooltip: 'Conta',
                      onPressed: () => _abrirEVoltar(
                        context,
                        widget.api,
                        // O que já carregou aqui vai junto, para a Conta não buscar de novo.
                        _conta(materias: _materias),
                        (_) => _carregar(),
                      ),
                      icon: AvatarDaConta(usuario?.nome),
                    ),
                  ],
                ),
              ),
              Expanded(child: _conteudo(tema)),
              Padding(
                padding: const EdgeInsets.all(24),
                child: FilledButton.icon(
                  onPressed: _materias == null ? null : _novaMateria,
                  icon: const Icon(Icons.add),
                  label: const Text('Nova matéria'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _conteudo(ThemeData tema) {
    final erro = _erro;
    final materias = _materias;
    if (erro != null) return _Falha(mensagem: erro, aoTentarDeNovo: _carregar);
    if (materias == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          if (materias.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Text(
                'Nenhuma matéria ainda',
                textAlign: TextAlign.center,
                style: _textoDeApoio(tema),
              ),
            ),
          for (final materia in materias)
            _Entrada(
              icone: _Inicial(materia.nome),
              titulo: materia.nome,
              resumo: _resumoNaLista(
                materia.totalAtivos,
                materia.totalArquivados,
              ),
              aoTocar: () => _abrirEVoltar(
                context,
                widget.api,
                TelaMateria(
                  api: widget.api,
                  materia: materia,
                  abrirConta: _abrirContaPorCima,
                ),
                (_) => _carregar(),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pede um nome e o [salvar]: cria ou renomeia uma matéria ou um tópico, que têm a mesma
/// validação de nome. Fecha devolvendo o que [salvar] devolveu; fechado de outro jeito (cancelar,
/// ou um 401 que leva ao login), devolve null.
class _DialogoNome<T> extends StatefulWidget {
  const _DialogoNome({
    required this.titulo,
    required this.rotuloDoCampo,
    required this.rotuloDoBotao,
    this.nome,
    required this.salvar,
  });

  final String titulo;
  final String rotuloDoCampo;
  final String rotuloDoBotao;

  /// O nome atual, ao renomear.
  final String? nome;
  final Future<T> Function(String nome) salvar;

  @override
  State<_DialogoNome<T>> createState() => _DialogoNomeState<T>();
}

class _DialogoNomeState<T> extends State<_DialogoNome<T>> {
  // Limite do MateriaRequest do backend, que o do tópico repete.
  static const _tamanhoMaximo = 255;

  late final _nome = TextEditingController(text: widget.nome);
  bool _enviando = false;
  // O erro da validação do nome e o da gravação, separados: digitar só mexe no primeiro, e o da
  // gravação fica até a próxima tentativa (como no formulário do cartão).
  String? _erroDoNome;
  String? _erroAoSalvar;
  // Antes da primeira tentativa com nome inválido, o campo não mostra erro enquanto o usuário
  // digita; depois dela, o erro some e volta conforme o texto.
  bool _validarAoDigitar = false;

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  static String? _validar(String nome) => nome.isEmpty
      ? 'Informe o nome.'
      : nome.length > _tamanhoMaximo
      ? 'O nome pode ter no máximo $_tamanhoMaximo caracteres.'
      : null;

  Future<void> _salvar() async {
    if (_enviando) return;
    final nome = _nome.text.trim();
    final invalido = _validar(nome);
    setState(() {
      _erroDoNome = invalido;
      _erroAoSalvar = null;
      _enviando = invalido == null;
      if (invalido != null) _validarAoDigitar = true;
    });
    if (invalido != null) return;

    try {
      final salvo = await widget.salvar(nome);
      if (mounted) Navigator.of(context).pop(salvo);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erroAoSalvar = textoDoErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Enquanto envia, não fecha: o nome seria salvo sem aparecer na tela.
    return PopScope(
      canPop: !_enviando,
      child: AlertDialog(
        title: Text(widget.titulo),
        content: TextField(
          controller: _nome,
          autofocus: true,
          // Enquanto envia, o nome não muda: é o que está sendo salvo.
          readOnly: _enviando,
          decoration: InputDecoration(
            labelText: widget.rotuloDoCampo,
            errorText: _erroDoNome ?? _erroAoSalvar,
            errorMaxLines: 3,
          ),
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onChanged: _validarAoDigitar
              ? (texto) => setState(() => _erroDoNome = _validar(texto.trim()))
              : null,
          onSubmitted: (_) => _salvar(),
        ),
        actions: [
          TextButton(
            onPressed: _enviando ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          BotaoEnviar(
            rotulo: widget.rotuloDoBotao,
            enviando: _enviando,
            aoPressionar: _salvar,
          ),
        ],
      ),
    );
  }
}

/// Tela da matéria (seção 3, quadros 03 a 03e). Abre com a matéria vinda da lista, busca os
/// tópicos e, sempre que uma tela aberta daqui fecha, busca de novo os totais e os tópicos. A tela
/// que fecha pode devolver um aviso para o topo (ex.: `Navigator.pop(context, '8 cartões salvos
/// em Estudar cartões')`). Sem tópicos, a tela é a de antes, só com o link "Novo tópico".
class TelaMateria extends StatefulWidget {
  const TelaMateria({
    super.key,
    required this.api,
    required this.materia,
    required this.abrirConta,
  });

  final ApiClient api;
  final Materia materia;

  /// Abre a Conta por cima: segue até o Gerar com IA, que a oferece quando falta a chave de IA.
  final Future<void> Function() abrirConta;

  @override
  State<TelaMateria> createState() => _TelaMateriaState();
}

class _TelaMateriaState extends State<TelaMateria> {
  late Materia _materia = widget.materia;
  // null até a primeira busca dar certo.
  List<Topico>? _topicos;
  String? _aviso;
  String? _erro;
  bool _carregando = false;
  var _pedido = 0;

  @override
  void initState() {
    super.initState();
    // Os totais da matéria já vêm da lista; os tópicos, não.
    _carregar(comMateria: false);
  }

  Future<void> _carregar({bool comMateria = true}) async {
    final pedido = ++_pedido;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final resultados = await Future.wait<Object>([
        widget.api.listarTopicos(_materia.id),
        // A API não tem GET de uma matéria só; a lista traz os mesmos totais.
        if (comMateria) widget.api.listarMaterias(),
      ]);
      if (!mounted || pedido != _pedido) return;
      var atual = _materia;
      if (comMateria) {
        final materias = resultados[1] as List<Materia>;
        final achada = materias.where((m) => m.id == _materia.id).firstOrNull;
        if (achada == null) return _voltarParaALista();
        atual = achada;
      }
      setState(() {
        _materia = atual;
        _topicos = resultados[0] as List<Topico>;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted || pedido != _pedido) return;
      // 404 dos tópicos: a matéria não existe mais.
      if (e is ApiException && e.status == 404) return _voltarParaALista();
      // Na primeira busca, só dos tópicos, os totais da matéria já estão certos: a tela fica como
      // era antes dos tópicos, sem a seção deles, em vez de esconder tudo atrás do erro.
      if (!comMateria) return setState(() => _carregando = false);
      setState(() {
        _carregando = false;
        _erro = textoDoErro(e);
      });
    }
  }

  // Apagada em outro aparelho: volta para a lista, que recarrega. Só se esta tela está no topo:
  // se o usuário já está saindo dela, o pop fecharia a lista; se outra tela abriu por cima, a
  // recarga de quando ela fechar passa por aqui de novo.
  void _voltarParaALista() {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
  }

  Future<void> _novoTopico() async {
    final topico = await showDialog<Topico>(
      context: context,
      builder: (_) => _DialogoNome(
        titulo: 'Novo tópico',
        rotuloDoCampo: 'Nome do tópico',
        rotuloDoBotao: 'Criar',
        salvar: (nome) => widget.api.criarTopico(_materia.id, nome),
      ),
    );
    // Sem tópico: o usuário cancelou, ou um 401 fechou o diálogo.
    if (topico == null || !mounted) return;
    setState(() => _topicos = [...?_topicos, topico]);
    // Uma recarga que saiu antes da criação viria sem o tópico novo; esta a substitui.
    _carregar();
  }

  Future<void> _editar() async {
    final materia = await showDialog<Materia>(
      context: context,
      builder: (_) => _DialogoNome(
        titulo: 'Editar matéria',
        rotuloDoCampo: 'Nome da matéria',
        rotuloDoBotao: 'Salvar',
        nome: _materia.nome,
        salvar: (nome) => widget.api.renomearMateria(_materia.id, nome),
      ),
    );
    // Sem matéria: o usuário cancelou, ou um 401 fechou o diálogo.
    if (materia == null || !mounted) return;
    setState(() => _materia = materia);
    // Uma recarga que saiu antes de renomear traria o nome antigo; esta a substitui.
    _carregar();
  }

  Future<void> _apagar() async {
    final materia = _materia;
    final cartoes = materia.totalAtivos + materia.totalArquivados;
    final oQue = switch (cartoes) {
      0 => 'A matéria "${materia.nome}" será apagada.',
      1 => '"${materia.nome}" e seu cartão serão apagados.',
      _ => '"${materia.nome}" e seus $cartoes cartões serão apagados.',
    };
    final apagou = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoApagar(
        titulo: 'Apagar matéria?',
        mensagem: '$oQue Essa ação não pode ser desfeita.',
        apagar: () => widget.api.apagarMateria(materia.id),
      ),
    );
    // A lista recarrega quando esta tela fecha. Sem true: cancelou, ou um 401 já fechou tudo.
    if (apagou == true && mounted) Navigator.of(context).pop();
  }

  void _abrirTela(Widget tela) =>
      _abrirEVoltar(context, widget.api, tela, (aviso) {
        setState(() => _aviso = aviso);
        _carregar();
      });

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ativos = _materia.totalAtivos;
    final arquivados = _materia.totalArquivados;
    final aviso = _aviso;
    final erro = _erro;
    final topicos = _topicos ?? const <Topico>[];
    return Scaffold(
      appBar: CabecalhoCentral(
        AppBar(
          title: Text(_materia.nome),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: 'Mais opções',
              onSelected: (acao) => acao(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _editar,
                  child: const ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Editar matéria'),
                  ),
                ),
                PopupMenuItem(
                  value: () => _abrirTela(
                    TelaGerenciarCartoes(
                      api: widget.api,
                      materia: _materia,
                      topicos: topicos,
                    ),
                  ),
                  child: const ListTile(
                    leading: Icon(Icons.view_list_outlined),
                    title: Text('Gerenciar cartões'),
                  ),
                ),
                // Ação destrutiva, separada das outras (quadro 03a).
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: _apagar,
                  child: ListTile(
                    leading: const Icon(Icons.close),
                    title: const Text('Apagar matéria'),
                    iconColor: tema.colorScheme.error,
                    // O love puro não dá contraste para texto sobre o menu; o do texto de erro dá.
                    textColor:
                        tema.inputDecorationTheme.errorStyle?.color ??
                        tema.colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ColunaCentral(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Altura fixa, para o conteúdo não pular quando a barra aparece.
              SizedBox(
                height: 4,
                child: _carregando ? const LinearProgressIndicator() : null,
              ),
              if (aviso != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Aviso(aviso),
                ),
              Expanded(
                child: erro != null
                    ? _Falha(mensagem: erro, aoTentarDeNovo: _carregar)
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _Entrada(
                            icone: const Icon(Icons.style_outlined),
                            titulo: 'Estudar cartões',
                            resumo: ativos == 0
                                ? 'nenhum ativo'
                                : _contagem(ativos, 'ativo', 'ativos'),
                            aoTocar: () => _abrirTela(
                              TelaEstudo(
                                api: widget.api,
                                materia: _materia,
                                topicos: topicos,
                                abrirConta: widget.abrirConta,
                              ),
                            ),
                          ),
                          _Entrada(
                            icone: const Icon(Icons.inventory_2_outlined),
                            titulo: 'Arquivo',
                            resumo: arquivados == 0
                                ? 'nenhum arquivado'
                                : _contagem(
                                    arquivados,
                                    'arquivado',
                                    'arquivados',
                                  ),
                            aoTocar: arquivados == 0
                                ? null
                                : () => _abrirTela(
                                    TelaArquivo(
                                      api: widget.api,
                                      materia: _materia,
                                      topicos: topicos,
                                    ),
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              'Estude no seu ritmo: vire o cartão e avance. '
                              'Sem notas, sem prazos.',
                              textAlign: TextAlign.center,
                              style: _textoDeApoio(tema),
                            ),
                          ),
                          ..._secaoDeTopicos(tema),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: FilledButton.icon(
                  onPressed: () => _abrirTela(
                    TelaAdicionarCartao(
                      api: widget.api,
                      materiaId: _materia.id,
                      nomeDaMateria: _materia.nome,
                      topicos: topicos,
                      abrirConta: widget.abrirConta,
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar cartão'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A lista "Tópicos" (seção 3a), cada um com os totais, e o link discreto "Novo tópico" no fim.
  /// Sem tópicos, só o link; antes de carregar, nada.
  List<Widget> _secaoDeTopicos(ThemeData tema) {
    final topicos = _topicos;
    if (topicos == null) return const [];
    return [
      if (topicos.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Semantics(
            header: true,
            child: Text('Tópicos', style: tema.textTheme.titleSmall),
          ),
        ),
      for (final topico in topicos)
        _Entrada(
          icone: const Icon(Icons.folder_outlined),
          titulo: topico.nome,
          resumo: _resumoNaLista(topico.totalAtivos, topico.totalArquivados),
          aoTocar: () => _abrirTela(
            TelaTopico(
              api: widget.api,
              materia: _materia,
              topico: topico,
              topicos: topicos,
              abrirConta: widget.abrirConta,
            ),
          ),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: _novoTopico,
          icon: const Icon(Icons.add),
          label: const Text('Novo tópico'),
        ),
      ),
    ];
  }
}

/// Tópico selecionado (docs/01-fluxos-de-usuario.md, seção 3a; não tem quadro no Figma): estudar
/// só os cartões do tópico e adicionar cartão com o destino já no tópico. Não há Arquivo aqui: ele
/// é da matéria. Renomear e apagar ficam no menu ⋮. Como a tela da matéria, busca os totais de
/// novo sempre que uma tela aberta daqui fecha, e mostra no topo o aviso que ela devolver.
class TelaTopico extends StatefulWidget {
  const TelaTopico({
    super.key,
    required this.api,
    required this.materia,
    required this.topico,
    required this.topicos,
    required this.abrirConta,
  });

  final ApiClient api;
  final Materia materia;
  final Topico topico;

  /// Todos os tópicos da matéria, para o seletor de destino e o da edição.
  final List<Topico> topicos;

  /// Abre a Conta por cima, como na tela da matéria.
  final Future<void> Function() abrirConta;

  @override
  State<TelaTopico> createState() => _TelaTopicoState();
}

class _TelaTopicoState extends State<TelaTopico> {
  late Topico _topico = widget.topico;
  late List<Topico> _topicos = widget.topicos;
  String? _aviso;
  String? _erro;
  bool _carregando = false;
  var _pedido = 0;

  Future<void> _carregar() async {
    final pedido = ++_pedido;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      // A API não tem GET de um tópico só; a lista da matéria traz os mesmos totais.
      final topicos = await widget.api.listarTopicos(widget.materia.id);
      if (!mounted || pedido != _pedido) return;
      final atual = topicos.where((t) => t.id == _topico.id).firstOrNull;
      if (atual == null) return _voltarParaAMateria();
      setState(() {
        _topico = atual;
        _topicos = topicos;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted || pedido != _pedido) return;
      // 404: a matéria não existe mais.
      if (e is ApiException && e.status == 404) return _voltarParaAMateria();
      setState(() {
        _carregando = false;
        _erro = textoDoErro(e);
      });
    }
  }

  // Apagado em outro aparelho: volta para a matéria, que recarrega. Só se esta tela está no topo,
  // pelo mesmo motivo da tela da matéria.
  void _voltarParaAMateria() {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
  }

  Future<void> _renomear() async {
    final topico = await showDialog<Topico>(
      context: context,
      builder: (_) => _DialogoNome(
        titulo: 'Renomear tópico',
        rotuloDoCampo: 'Nome do tópico',
        rotuloDoBotao: 'Salvar',
        nome: _topico.nome,
        salvar: (nome) => widget.api.renomearTopico(_topico.id, nome),
      ),
    );
    // Sem tópico: o usuário cancelou, ou um 401 fechou o diálogo.
    if (topico == null || !mounted) return;
    setState(() {
      _topico = topico;
      _topicos = [for (final t in _topicos) t.id == topico.id ? topico : t];
    });
    // Uma recarga que saiu antes de renomear traria o nome antigo; esta a substitui.
    _carregar();
  }

  Future<void> _apagar() async {
    final topico = _topico;
    final materia = widget.materia.nome;
    final cartoes = topico.totalAtivos + topico.totalArquivados;
    // Apagar o tópico nunca apaga cartões: eles voltam para a matéria.
    final mensagem = switch (cartoes) {
      0 => 'O tópico "${topico.nome}" não tem cartões.',
      1 =>
        'O cartão de "${topico.nome}" volta para a matéria "$materia". '
            'Nenhum cartão é apagado.',
      _ =>
        'Os $cartoes cartões de "${topico.nome}" voltam para a matéria '
            '"$materia". Nenhum cartão é apagado.',
    };
    final apagou = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoApagar(
        titulo: 'Apagar tópico?',
        mensagem: mensagem,
        apagar: () => widget.api.apagarTopico(topico.id),
      ),
    );
    // A matéria recarrega quando esta tela fecha. Sem true: cancelou, ou um 401 já fechou tudo.
    if (apagou == true && mounted) Navigator.of(context).pop();
  }

  void _abrirTela(Widget tela) =>
      _abrirEVoltar(context, widget.api, tela, (aviso) {
        setState(() => _aviso = aviso);
        _carregar();
      });

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ativos = _topico.totalAtivos;
    final aviso = _aviso;
    final erro = _erro;
    final estiloTitulo =
        tema.appBarTheme.titleTextStyle ?? tema.textTheme.titleLarge!;
    final estiloMateria = _textoDeApoio(tema)!;
    // Duas linhas no cabeçalho: a barra cresce com a escala do texto, como no baralho.
    final escala = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34);
    double linha(TextStyle estilo) =>
        escala.scale(estilo.fontSize!) * (estilo.height ?? 1.2);
    return Scaffold(
      appBar: CabecalhoCentral(
        AppBar(
          toolbarHeight: math.max(
            kToolbarHeight,
            linha(estiloTitulo) + linha(estiloMateria) + 8,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.materia.nome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estiloMateria,
              ),
              Text(_topico.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: 'Mais opções',
              onSelected: (acao) => acao(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _renomear,
                  child: const ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Renomear tópico'),
                  ),
                ),
                // Ação destrutiva, separada da outra, como na matéria.
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: _apagar,
                  child: ListTile(
                    leading: const Icon(Icons.close),
                    title: const Text('Apagar tópico'),
                    iconColor: tema.colorScheme.error,
                    textColor:
                        tema.inputDecorationTheme.errorStyle?.color ??
                        tema.colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ColunaCentral(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 4,
                child: _carregando ? const LinearProgressIndicator() : null,
              ),
              if (aviso != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Aviso(aviso),
                ),
              Expanded(
                child: erro != null
                    ? _Falha(mensagem: erro, aoTentarDeNovo: _carregar)
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _Entrada(
                            icone: const Icon(Icons.style_outlined),
                            titulo: 'Estudar cartões',
                            resumo: ativos == 0
                                ? 'nenhum ativo'
                                : _contagem(ativos, 'ativo', 'ativos'),
                            aoTocar: () => _abrirTela(
                              TelaEstudo(
                                api: widget.api,
                                materia: widget.materia,
                                topicos: _topicos,
                                topico: _topico,
                                abrirConta: widget.abrirConta,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: FilledButton.icon(
                  onPressed: () => _abrirTela(
                    TelaAdicionarCartao(
                      api: widget.api,
                      materiaId: widget.materia.id,
                      nomeDaMateria: widget.materia.nome,
                      topicos: _topicos,
                      topicoId: _topico.id,
                      abrirConta: widget.abrirConta,
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar cartão'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirma e apaga a matéria (quadro 03b) ou um tópico (seção 3a), com o [apagar]. Fecha
/// devolvendo true depois de apagar, ou se já não existia; num erro, fica aberto mostrando-o.
/// Fechado de outro jeito (cancelar, ou um 401 que leva ao login), devolve null.
class _DialogoApagar extends StatefulWidget {
  const _DialogoApagar({
    required this.titulo,
    required this.mensagem,
    required this.apagar,
  });

  final String titulo;
  final String mensagem;
  final Future<void> Function() apagar;

  @override
  State<_DialogoApagar> createState() => _DialogoApagarState();
}

class _DialogoApagarState extends State<_DialogoApagar> {
  bool _apagando = false;
  String? _erro;

  Future<void> _apagar() async {
    if (_apagando) return;
    setState(() {
      _apagando = true;
      _erro = null;
    });
    try {
      await widget.apagar();
    } catch (e) {
      // 404: já tinha sido apagado (ex.: em outro aparelho), que é o que o usuário queria.
      if (e is! ApiException || e.status != 404) {
        if (!mounted) return;
        setState(() {
          _apagando = false;
          _erro = textoDoErro(e);
        });
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // Enquanto apaga, não fecha: o que foi apagado sumiria com a tela dele ainda aberta.
    return PopScope(
      canPop: !_apagando,
      child: AlertDialog(
        title: Text(widget.titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(widget.mensagem), MensagemDeErro(_erro)],
        ),
        actions: [
          OutlinedButton(
            onPressed: _apagando ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButtonTheme(
            data: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: tema.colorScheme.error,
                foregroundColor: tema.colorScheme.onError,
              ),
            ),
            child: BotaoEnviar(
              rotulo: 'Apagar',
              enviando: _apagando,
              aoPressionar: _apagar,
            ),
          ),
        ],
      ),
    );
  }
}

/// Abre [tela] por cima e, quando ela fecha, chama [aoVoltar] com o que ela devolveu. Não chama se
/// a sessão acabou com a tela aberta (401 ou "Sair"): o app já está voltando ao login, e recarregar
/// só faria uma requisição sem token.
Future<void> _abrirEVoltar(
  BuildContext context,
  ApiClient api,
  Widget tela,
  void Function(String? aviso) aoVoltar,
) async {
  final aviso = await Navigator.of(
    context,
  ).push<String>(MaterialPageRoute(builder: (_) => tela));
  final temSessao = await api.temToken().catchError((Object _) => false);
  if (context.mounted && temSessao) aoVoltar(aviso);
}

String _contagem(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

/// O resumo de uma matéria em Minhas matérias, ou de um tópico na tela da matéria.
String _resumoNaLista(int ativos, int arquivados) {
  if (ativos > 0) return _contagem(ativos, 'ativo', 'ativos');
  return arquivados > 0 ? 'tudo arquivado' : 'nenhum cartão';
}

TextStyle? _textoDeApoio(ThemeData tema) => tema.textTheme.bodyMedium?.copyWith(
  color: tema.colorScheme.onSurfaceVariant,
);

/// Uma linha tocável: matéria na lista, ou entrada da tela da matéria. Sem [aoTocar], fica
/// desabilitada.
class _Entrada extends StatelessWidget {
  const _Entrada({
    required this.icone,
    required this.titulo,
    required this.resumo,
    required this.aoTocar,
  });

  final Widget icone;
  final String titulo;
  final String resumo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: icone,
        title: Text(titulo),
        subtitle: Text(resumo),
        trailing: const Icon(Icons.chevron_right),
        enabled: aoTocar != null,
        onTap: aoTocar,
      ),
    );
  }
}

/// Inicial do nome da matéria num quadrado arredondado, como ícone.
class _Inicial extends StatelessWidget {
  const _Inicial(this.nome);

  final String nome;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tema.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        inicial(nome),
        style: tema.textTheme.titleMedium?.copyWith(
          color: tema.colorScheme.primary,
        ),
      ),
    );
  }
}

/// Conteúdo que não carregou: a mensagem e "Tentar de novo".
class _Falha extends StatelessWidget {
  const _Falha({required this.mensagem, required this.aoTentarDeNovo});

  final String mensagem;
  final VoidCallback aoTentarDeNovo;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MensagemDeErro(mensagem),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: aoTentarDeNovo,
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      ),
    );
  }
}
