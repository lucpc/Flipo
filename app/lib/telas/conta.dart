import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../widgets/avatar.dart';
import '../widgets/botao_enviar.dart';
import '../widgets/coluna_central.dart';
import '../widgets/mensagem_de_erro.dart';

/// Conta (docs/01-fluxos-de-usuario.md, seção 8), aberta pelo avatar de Minhas matérias: no topo,
/// de quem é a conta; depois "Sair" e, separado, "Apagar conta". A chave de IA chega no E6.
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

  @override
  void initState() {
    super.initState();
    if (_usuario == null) _carregarUsuario();
    if (_materias == null) _carregarMaterias();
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
