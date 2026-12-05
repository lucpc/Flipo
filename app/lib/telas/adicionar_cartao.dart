import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../widgets/coluna_central.dart';
import '../widgets/formulario_cartao.dart';
import '../widgets/seletor_de_topico.dart';
import 'gerar_ia.dart';
import 'revisao.dart';

/// Adicionar cartão (docs/01-fluxos-de-usuario.md, seção 4, quadro 04 do Figma): os dois caminhos
/// de criação, que terminam na Revisão. Quando a Revisão termina, fecha devolvendo o aviso dela
/// para a tela da matéria, ou null se nada foi salvo.
class TelaAdicionarCartao extends StatelessWidget {
  const TelaAdicionarCartao({
    super.key,
    required this.api,
    required this.materiaId,
    required this.nomeDaMateria,
    this.topicos = const [],
    this.topicoId,
    required this.abrirConta,
  });

  final ApiClient api;
  final String materiaId;

  /// A matéria de destino, no texto de apoio abaixo do título da criação manual e da IA.
  final String nomeDaMateria;

  /// Os tópicos da matéria, para o seletor de destino; vazio, o seletor não aparece.
  final List<Topico> topicos;

  /// O destino que já vem escolhido: o tópico de onde o usuário veio, ou null se veio da matéria.
  final String? topicoId;

  /// Abre a Conta por cima, para o Gerar com IA oferecer quando falta a chave de IA.
  final Future<void> Function() abrirConta;

  /// Abre o caminho [tela] e, se ela devolver o fim da Revisão, fecha com o aviso dele.
  Future<void> _abrir(BuildContext context, Widget tela) async {
    final fim = await Navigator.of(
      context,
    ).push<FimDaRevisao>(MaterialPageRoute(builder: (_) => tela));
    // A Revisão terminou: volta direto para a matéria. Sem o fim, o usuário voltou por conta
    // própria (ou um 401 já fechou tudo).
    if (fim != null && context.mounted) Navigator.of(context).pop(fim.aviso);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: CabecalhoCentral(AppBar(title: const Text('Adicionar cartão'))),
      body: SafeArea(
        child: ColunaCentral(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                child: Text(
                  'Como você quer criar?',
                  style: tema.textTheme.titleLarge,
                ),
              ),
              _Caminho(
                icone: Icons.edit_note,
                titulo: 'Criar manualmente',
                descricao: 'Digite a pergunta e a resposta',
                aoTocar: () => _abrir(
                  context,
                  _TelaCriarManual(
                    api: api,
                    materiaId: materiaId,
                    nomeDaMateria: nomeDaMateria,
                    topicos: topicos,
                    topicoId: topicoId,
                  ),
                ),
              ),
              _Caminho(
                icone: Icons.auto_awesome_outlined,
                titulo: 'Gerar com IA',
                descricao: 'A partir de um texto colado ou de um PDF',
                aoTocar: () => _abrir(
                  context,
                  TelaGerarIa(
                    api: api,
                    materiaId: materiaId,
                    nomeDaMateria: nomeDaMateria,
                    topicos: topicos,
                    topicoId: topicoId,
                    abrirConta: abrirConta,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Nos dois caminhos você revisa tudo antes de salvar — '
                  'nenhum cartão entra na matéria sem passar pela revisão.',
                  textAlign: TextAlign.center,
                  style: tema.textTheme.bodyMedium?.copyWith(
                    color: tema.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Um dos dois caminhos, com o mesmo peso visual.
class _Caminho extends StatelessWidget {
  const _Caminho({
    required this.icone,
    required this.titulo,
    required this.descricao,
    required this.aoTocar,
  });

  final IconData icone;
  final String titulo;
  final String descricao;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Icon(icone),
        title: Text(titulo),
        subtitle: Text(descricao),
        trailing: const Icon(Icons.chevron_right),
        onTap: aoTocar,
      ),
    );
  }
}

/// Criação manual (quadro 04a): pergunta e resposta, que seguem para a Revisão como um cartão só,
/// pendente (04b), que o "Aceitar" salva. Com tópicos na matéria, o seletor "Tópico" escolhe o
/// destino. Voltar da Revisão sem salvar devolve o formulário como estava.
class _TelaCriarManual extends StatefulWidget {
  const _TelaCriarManual({
    required this.api,
    required this.materiaId,
    required this.nomeDaMateria,
    required this.topicos,
    required this.topicoId,
  });

  final ApiClient api;
  final String materiaId;
  final String nomeDaMateria;
  final List<Topico> topicos;
  final String? topicoId;

  @override
  State<_TelaCriarManual> createState() => _TelaCriarManualState();
}

class _TelaCriarManualState extends State<_TelaCriarManual> {
  late String? _topicoId = widget.topicoId;

  Future<void> _revisar(String pergunta, String resposta) async {
    // O destino de agora: voltar da Revisão e trocá-lo vale para a próxima.
    final topicoId = _topicoId;
    final fim = await Navigator.of(context).push<FimDaRevisao>(
      MaterialPageRoute(
        builder: (_) => TelaRevisao(
          sugestoes: [
            SugestaoDeCartao(
              pergunta: pergunta,
              resposta: resposta,
              origem: 'manual',
            ),
          ],
          salvar: (cartoes) async => [
            (await widget.api.criarCartao(
              widget.materiaId,
              cartoes.single.pergunta,
              cartoes.single.resposta,
              topicoId: topicoId,
            )).id,
          ],
          apagar: widget.api.excluirCartao,
          titulo: 'Revisar cartão',
        ),
      ),
    );
    if (fim != null && mounted) Navigator.of(context).pop(fim);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: CabecalhoCentral(AppBar(title: const Text('Novo cartão'))),
      body: SafeArea(
        child: ColunaCentral(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${widget.nomeDaMateria} · criação manual',
                  style: tema.textTheme.bodyMedium?.copyWith(
                    color: tema.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.topicos.isNotEmpty) ...[
                  SeletorDeTopico(
                    topicos: widget.topicos,
                    topicoId: _topicoId,
                    aoMudar: (id) => setState(() => _topicoId = id),
                  ),
                  const SizedBox(height: 16),
                ],
                FormularioCartao(
                  rotulo: 'Ir para revisão',
                  icone: Icons.chevron_right,
                  ajuda: 'Você confere o cartão na revisão antes de salvar.',
                  aoConfirmar: _revisar,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
