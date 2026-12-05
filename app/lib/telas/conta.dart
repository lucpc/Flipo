import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../widgets/avatar.dart';
import '../widgets/botao_enviar.dart';
import '../widgets/coluna_central.dart';
import '../widgets/mensagem_de_erro.dart';

/// Conta (docs/01-fluxos-de-usuario.md, seção 8), aberta pelo avatar de Minhas matérias ou pelo
/// Gerar com IA, quando falta a chave de IA: no topo, de quem é a conta; depois a chave de IA,
/// "Sair" e, separado, "Apagar conta".
///
/// O [usuario] e as [materias] vêm de Minhas matérias, se já carregaram lá; o que faltar, a tela
/// busca. As matérias só servem para dizer, na confirmação, quanto vai ser apagado.
class TelaConta extends StatefulWidget {
  const TelaConta({
    super.key,
    required this.api,
    this.usuario,
    this.materias,
    required this.aoSair,
    required this.aoApagarConta,
  });

  final ApiClient api;
  final Usuario? usuario;
  final List<Materia>? materias;
  final VoidCallback aoSair;

  /// A conta foi apagada no backend; falta o app sair dela, como no [aoSair].
  final VoidCallback aoApagarConta;

  @override
  State<TelaConta> createState() => _TelaContaState();
}

class _TelaContaState extends State<TelaConta> {
  late Usuario? _usuario = widget.usuario;
  late List<Materia>? _materias = widget.materias;
  String? _erroDoUsuario;
  // null enquanto carrega ou depois de uma falha.
  List<ChaveDeIa>? _chaves;
  String? _erroDasChaves;

  @override
  void initState() {
    super.initState();
    if (_usuario == null) _carregarUsuario();
    if (_materias == null) _carregarMaterias();
    _carregarChaves();
  }

  Future<void> _carregarUsuario() async {
    if (_erroDoUsuario != null) setState(() => _erroDoUsuario = null);
    try {
      final usuario = await widget.api.buscarUsuarioAtual();
      if (mounted) setState(() => _usuario = usuario);
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (mounted) setState(() => _erroDoUsuario = textoDoErro(e));
    }
  }

  Future<void> _carregarMaterias() async {
    try {
      final materias = await widget.api.listarMaterias();
      if (mounted) setState(() => _materias = materias);
    } catch (_) {
      // Sem as matérias, a confirmação de apagar só não diz os números.
    }
  }

  Future<void> _carregarChaves() async {
    if (_erroDasChaves != null) setState(() => _erroDasChaves = null);
    try {
      final chaves = await widget.api.listarChaves();
      if (mounted) setState(() => _chaves = chaves);
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (mounted) setState(() => _erroDasChaves = textoDoErro(e));
    }
  }

  Future<void> _usarChave() async {
    final salva = await showDialog<ChaveDeIa>(
      context: context,
      builder: (_) => _DialogoUsarChave(salvar: widget.api.salvarChave),
    );
    // Sem chave: cancelou, ou um 401 já levou ao login.
    if (salva == null || !mounted) return;
    setState(
      () => _chaves = [
        // Uma por provedor: a nova substitui a anterior.
        ...?_chaves?.where((c) => c.provedor != salva.provedor),
        salva,
      ],
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Chave salva.')));
  }

  Future<void> _removerChave(ChaveDeIa chave) async {
    final removeu = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoRemoverChave(
        remover: () => widget.api.removerChave(chave.id),
      ),
    );
    // Sem true: cancelou, ou um 401 já levou ao login.
    if (removeu != true || !mounted) return;
    setState(() => _chaves = [...?_chaves?.where((c) => c.id != chave.id)]);
  }

  Future<void> _apagarConta() async {
    final apagou = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoApagarConta(
        mensagem: _oQueSeraApagado(_materias),
        apagar: widget.api.apagarConta,
      ),
    );
    // Sem true: cancelou, ou um 401 já levou ao login. Com true, a conta não existe mais: o app
    // sai dela mesmo que esta tela já tenha fechado.
    if (apagou == true) widget.aoApagarConta();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: CabecalhoCentral(AppBar(title: const Text('Conta'))),
      body: SafeArea(
        child: ColunaCentral(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _cabecalho(tema),
              const SizedBox(height: 24),
              Text('Chave de IA', style: tema.textTheme.titleSmall),
              const SizedBox(height: 8),
              _chaveDeIa(tema),
              const SizedBox(height: 24),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sair'),
                  onTap: widget.aoSair,
                ),
              ),
              // Ação destrutiva, longe das outras.
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _apagarConta,
                  // O tom de erro para texto, que tem contraste para letra pequena.
                  style: TextButton.styleFrom(
                    foregroundColor:
                        tema.inputDecorationTheme.errorStyle?.color ??
                        tema.colorScheme.error,
                  ),
                  child: const Text('Apagar conta'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Avatar, nome e e-mail, só para leitura. Enquanto carrega ou se falhar, o resto da tela
  /// continua disponível.
  Widget _cabecalho(ThemeData tema) {
    final usuario = _usuario;
    final erro = _erroDoUsuario;
    if (usuario == null) {
      if (erro == null) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Column(
        children: [
          MensagemDeErro(erro),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _carregarUsuario,
            child: const Text('Tentar de novo'),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        children: [
          AvatarDaConta(usuario.nome, raio: 32),
          const SizedBox(height: 12),
          Text(
            usuario.nome,
            textAlign: TextAlign.center,
            style: tema.textTheme.titleLarge,
          ),
          Text(
            usuario.email,
            textAlign: TextAlign.center,
            style: tema.textTheme.bodyMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// A chave de IA do usuário (BYOK): só diz se há uma chave da Anthropic, nunca a mostra.
  /// Enquanto carrega ou se falhar, o resto da tela continua disponível.
  Widget _chaveDeIa(ThemeData tema) {
    final chaves = _chaves;
    final erro = _erroDasChaves;
    if (chaves == null) {
      if (erro == null) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Column(
        children: [
          MensagemDeErro(erro),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _carregarChaves,
            child: const Text('Tentar de novo'),
          ),
        ],
      );
    }
    final daAnthropic = chaves
        .where((c) => c.provedor == 'anthropic')
        .firstOrNull;
    if (daAnthropic != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.key_outlined),
          title: const Text('Chave da Anthropic: configurada'),
          trailing: TextButton(
            onPressed: () => _removerChave(daAnthropic),
            child: const Text('Remover'),
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gere cartões com IA usando a sua própria conta da Anthropic.',
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _usarChave,
              icon: const Icon(Icons.key_outlined),
              label: const Text('Usar minha chave'),
            ),
          ],
        ),
      ),
    );
  }
}

/// O texto da confirmação, com o que vai ser apagado. Sem as [materias] (não carregaram), sem os
/// números.
String _oQueSeraApagado(List<Materia>? materias) {
  const fim = 'Não dá para desfazer.';
  if (materias == null) {
    return 'Isto apaga para sempre sua conta e todas as suas matérias e '
        'cartões. $fim';
  }
  final cartoes = materias.fold(
    0,
    (total, m) => total + m.totalAtivos + m.totalArquivados,
  );
  final nMaterias = _contagem(materias.length, 'matéria', 'matérias');
  final oQue = materias.isEmpty
      ? 'sua conta'
      : cartoes == 0
      ? 'sua conta e $nMaterias'
      : 'sua conta, $nMaterias e ${_contagem(cartoes, 'cartão', 'cartões')}';
  return 'Isto apaga para sempre $oQue. $fim';
}

String _contagem(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

/// Confirmação de apagar a conta, com a senha atual. Fecha devolvendo true depois de apagar;
/// senha errada fica no campo, com o diálogo aberto e a sessão intacta.
class _DialogoApagarConta extends StatefulWidget {
  const _DialogoApagarConta({required this.mensagem, required this.apagar});

  final String mensagem;
  final Future<void> Function(String senha) apagar;

  @override
  State<_DialogoApagarConta> createState() => _DialogoApagarContaState();
}

class _DialogoApagarContaState extends State<_DialogoApagarConta> {
  final _senha = TextEditingController();
  bool _apagando = false;
  // Como no diálogo de nome, os erros ficam até a próxima tentativa.
  String? _erroDaSenha;
  String? _erro;

  @override
  void dispose() {
    _senha.dispose();
    super.dispose();
  }

  bool get _preenchida => _senha.text.trim().isNotEmpty;

  Future<void> _apagar() async {
    if (_apagando || !_preenchida) return;
    setState(() {
      _apagando = true;
      _erroDaSenha = null;
      _erro = null;
    });
    try {
      await widget.apagar(_senha.text);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _apagando = false;
        if (e is ApiException && e.status == 403) {
          _erroDaSenha = e.doServidor ? e.mensagem : 'Senha incorreta.';
        } else {
          _erro = textoDoErro(e);
        }
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // Enquanto apaga, não fecha: a resposta decide se o app sai da conta.
    return PopScope(
      canPop: !_apagando,
      child: AlertDialog(
        title: const Text('Apagar conta?'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.mensagem),
            const SizedBox(height: 16),
            TextField(
              controller: _senha,
              autofocus: true,
              readOnly: _apagando,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Senha',
                errorText: _erroDaSenha,
              ),
              textInputAction: TextInputAction.done,
              // Só para ligar e desligar o botão.
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _apagar(),
            ),
            MensagemDeErro(_erro),
          ],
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
              rotulo: 'Apagar conta',
              enviando: _apagando,
              aoPressionar: _preenchida ? _apagar : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pede a chave da Anthropic e a [salvar]. O servidor a testa antes de gravar: recusada, ou sem
/// como testar, o erro fica no campo, com o diálogo aberto. Fecha devolvendo o que [salvar]
/// devolveu; fechado de outro jeito (cancelar, ou um 401 que leva ao login), devolve null.
///
/// A chave só existe no campo deste diálogo: sai da memória do app com ele, e não vai para log.
class _DialogoUsarChave extends StatefulWidget {
  const _DialogoUsarChave({required this.salvar});

  final Future<ChaveDeIa> Function(String chave) salvar;

  @override
  State<_DialogoUsarChave> createState() => _DialogoUsarChaveState();
}

class _DialogoUsarChaveState extends State<_DialogoUsarChave> {
  final _chave = TextEditingController();
  bool _salvando = false;
  bool _mostrar = false;
  // Como no diálogo de apagar a conta, os erros ficam até a próxima tentativa.
  String? _erroDaChave;
  String? _erro;

  @override
  void dispose() {
    _chave.dispose();
    super.dispose();
  }

  bool get _preenchida => _chave.text.trim().isNotEmpty;

  Future<void> _salvar() async {
    // O teste no provedor leva alguns segundos; dois envios juntos dariam erro no servidor.
    if (_salvando || !_preenchida) return;
    setState(() {
      _salvando = true;
      _erroDaChave = null;
      _erro = null;
    });
    final ChaveDeIa salva;
    try {
      salva = await widget.salvar(_chave.text.trim());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _salvando = false;
        // O que é sobre a chave (em branco, longa, recusada, sem como testar ou guardar) fica no
        // campo; o resto (rede, erro interno), abaixo dele.
        if (e is ApiException &&
            const {400, 422, 502, 503}.contains(e.status)) {
          _erroDaChave = e.mensagem;
        } else {
          _erro = textoDoErro(e);
        }
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(salva);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // Enquanto o servidor testa a chave, não fecha: a resposta diz se ela foi guardada.
    return PopScope(
      canPop: !_salvando,
      child: AlertDialog(
        title: const Text('Usar minha chave'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Crie a chave em console.anthropic.com. Os cartões que você '
              'gerar passam a ser cobrados na sua conta da Anthropic.',
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _chave,
              autofocus: true,
              readOnly: _salvando,
              obscureText: !_mostrar,
              // Nada de gerenciador de senhas, sugestões ou correção: o teclado não guarda nem
              // altera a chave, nem quando ela está à mostra.
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              decoration: InputDecoration(
                labelText: 'Chave da Anthropic',
                errorText: _erroDaChave,
                errorMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: _mostrar ? 'Ocultar a chave' : 'Mostrar a chave',
                  onPressed: () => setState(() => _mostrar = !_mostrar),
                  icon: Icon(
                    _mostrar
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
              textInputAction: TextInputAction.done,
              // Só para ligar e desligar o botão.
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _salvar(),
            ),
            MensagemDeErro(_erro),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: _salvando ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          BotaoEnviar(
            rotulo: 'Salvar',
            enviando: _salvando,
            aoPressionar: _preenchida ? _salvar : null,
          ),
        ],
      ),
    );
  }
}

/// Confirma e remove a chave de IA, com o [remover]. Fecha devolvendo true depois de remover, ou se
/// ela já não existia; num erro, fica aberto mostrando-o. Fechado de outro jeito (cancelar, ou um
/// 401 que leva ao login), devolve null.
class _DialogoRemoverChave extends StatefulWidget {
  const _DialogoRemoverChave({required this.remover});

  final Future<void> Function() remover;

  @override
  State<_DialogoRemoverChave> createState() => _DialogoRemoverChaveState();
}

class _DialogoRemoverChaveState extends State<_DialogoRemoverChave> {
  bool _removendo = false;
  String? _erro;

  Future<void> _remover() async {
    if (_removendo) return;
    setState(() {
      _removendo = true;
      _erro = null;
    });
    try {
      await widget.remover();
    } catch (e) {
      // 404: já tinha sido removida (ex.: em outro aparelho), que é o que o usuário queria.
      if (e is! ApiException || e.status != 404) {
        if (!mounted) return;
        setState(() {
          _removendo = false;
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
    // Enquanto remove, não fecha: a resposta diz se a chave ainda está guardada.
    return PopScope(
      canPop: !_removendo,
      child: AlertDialog(
        title: const Text('Remover a chave?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sem a sua chave, a geração por IA passa a usar a do servidor, '
              'se ele tiver uma; se não tiver, deixa de funcionar até você '
              'configurar outra.',
            ),
            MensagemDeErro(_erro),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: _removendo ? null : () => Navigator.of(context).pop(),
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
              rotulo: 'Remover',
              enviando: _removendo,
              aoPressionar: _remover,
            ),
          ),
        ],
      ),
    );
  }
}
