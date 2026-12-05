import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../widgets/botao_enviar.dart';
import '../widgets/coluna_central.dart';
import '../widgets/mensagem_de_erro.dart';
import '../widgets/seletor_de_topico.dart';
import 'revisao.dart';

/// Limite do texto do `gerar-ia`, em unidades UTF-16 (docs/03-contrato-api.md): o `String.length`
/// do Dart, que conta um emoji como 2, igual ao backend.
const limiteDoTexto = 20000;

/// Maior PDF aceito pelo `extrair-texto`, em bytes (docs/03-contrato-api.md). O app confere antes
/// de enviar: com um arquivo muito maior, o servidor fecha a conexão no meio do envio, e o app só
/// veria um erro de rede.
const tamanhoMaximoDoPdf = 10 * 1024 * 1024;

/// A quantidade de cartões aceita pelo `gerar-ia` (docs/03-contrato-api.md).
const _quantidadeMinima = 1;
const _quantidadeMaxima = 40;

/// Um PDF escolhido pelo usuário: o nome, o tamanho em bytes (null se o sistema não informou) e
/// como ler o conteúdo. O conteúdo só é lido depois de conferido o tamanho.
typedef PdfEscolhido = ({
  String nome,
  int? tamanho,
  Future<List<int>> Function() ler,
});

/// O seletor de arquivos do sistema, só com PDFs. Null se o usuário cancelar.
Future<PdfEscolhido?> _escolherPdfDoAparelho() async {
  final arquivo = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
  );
  if (arquivo == null) return null;
  return (
    nome: arquivo.name,
    // O tamanho que o seletor informou ou o do arquivo no disco (no navegador, o do Blob): não
    // lê o conteúdo.
    tamanho: await arquivo.length(),
    ler: arquivo.readAsBytes,
  );
}

/// O PDF escolhido passa do [tamanhoMaximoDoPdf]: nem é enviado.
class _PdfGrandeDemais implements Exception {
  const _PdfGrandeDemais();
}

/// Gerar com IA (docs/01-fluxos-de-usuario.md, seção 4b, quadros 04c e 04d do Figma): o texto
/// colado ou extraído de um PDF, a quantidade (digitada ou ajustada pelo − e +) e o nível;
/// enquanto a IA gera, a tela de progresso (04d). O texto do PDF vai para o campo, onde o usuário
/// o lê e corta antes de gerar. As sugestões seguem para a Revisão, que só grava (pelo `lote`, um
/// cartão por aceite) o que o usuário aceitar, no destino do seletor "Tópico" (só com tópicos na
/// matéria). Quando a Revisão termina, fecha devolvendo o fim dela para a tela da matéria; se o
/// usuário volta dela sem salvar, encontra este formulário como o deixou. Sair com texto no campo
/// pede confirmação, porque o texto se perde. Quando falta a chave de IA, ou a Anthropic recusa a
/// do usuário, oferece abrir a Conta; ao voltar dela, o formulário está como foi deixado.
class TelaGerarIa extends StatefulWidget {
  const TelaGerarIa({
    super.key,
    required this.api,
    required this.materiaId,
    required this.nomeDaMateria,
    this.topicos = const [],
    this.topicoId,
    required this.abrirConta,
    this.escolherPdf = _escolherPdfDoAparelho,
  });

  final ApiClient api;
  final String materiaId;

  /// A matéria de destino, no texto de apoio abaixo do título.
  final String nomeDaMateria;

  /// Os tópicos da matéria, para o seletor de destino; vazio, o seletor não aparece.
  final List<Topico> topicos;

  /// O destino que já vem escolhido: o tópico de onde o usuário veio, ou null se veio da matéria.
  final String? topicoId;

  /// Abre a Conta por cima, para configurar a chave de IA.
  final Future<void> Function() abrirConta;

  /// Abre o seletor de PDF. Os testes passam o seu, para não depender do plugin.
  final Future<PdfEscolhido?> Function() escolherPdf;

  @override
  State<TelaGerarIa> createState() => _TelaGerarIaState();
}

class _TelaGerarIaState extends State<TelaGerarIa> {
  // Fica aqui, e não no campo, para o texto sobreviver à tela de progresso.
  final _texto = TextEditingController();
  final _quantidade = TextEditingController(text: '10');
  var _nivel = NivelDeCartao.definicao;
  late String? _topicoId = widget.topicoId;
  bool _gerando = false;
  String? _erro;
  // O [_erro] é sobre a chave de IA, e a tela oferece abrir a Conta.
  bool _erroDaChave = false;
  bool _lendoPdf = false;
  String? _erroDoPdf;
  // O último PDF cujo texto foi para o campo.
  ({String nome, int paginas, bool truncado})? _pdfLido;
  // Muda a cada geração e quando o usuário volta durante uma: a resposta de uma geração que não é
  // mais a atual é ignorada.
  var _geracao = 0;

  @override
  void initState() {
    super.initState();
    var textoAnterior = _texto.text;
    // O contador e o botão acompanham o texto.
    _texto.addListener(
      () => setState(() {
        // Só mover o cursor ou focar o campo não conta como edição.
        if (_texto.text == textoAnterior) return;
        textoAnterior = _texto.text;
        _erroDoPdf = null;
        // Cortar o texto do PDF é o uso esperado e mantém a informação; esvaziar o campo, não.
        if (_texto.text.trim().isEmpty) _pdfLido = null;
      }),
    );
  }

  @override
  void dispose() {
    _texto.dispose();
    _quantidade.dispose();
    super.dispose();
  }

  /// O número do campo de quantidade, ou null se vazio (só aceita até dois dígitos).
  int? get _quantidadeDigitada => int.tryParse(_quantidade.text);

  /// A quantidade a pedir, ou null se o campo está fora de 1 a 40 ou vazio.
  int? get _quantidadeValida => switch (_quantidadeDigitada) {
    final n? when n >= _quantidadeMinima && n <= _quantidadeMaxima => n,
    _ => null,
  };

  /// − e +: somam [passo] ao número do campo (vazio conta como 0), sempre para dentro de 1 a 40.
  void _mudarQuantidade(int passo) {
    final n = ((_quantidadeDigitada ?? 0) + passo).clamp(
      _quantidadeMinima,
      _quantidadeMaxima,
    );
    setState(
      () => _quantidade.value = TextEditingValue(
        text: '$n',
        selection: TextSelection.collapsed(offset: '$n'.length),
      ),
    );
  }

  Future<void> _gerar() async {
    final texto = _texto.text.trim();
    final quantidade = _quantidadeValida;
    if (_gerando || _lendoPdf || texto.isEmpty || quantidade == null) return;
    if (_texto.text.length > limiteDoTexto) return;
    final geracao = ++_geracao;
    // O destino de agora: voltar da Revisão e trocá-lo vale para a próxima geração.
    final topicoId = _topicoId;
    setState(() {
      _gerando = true;
      _erro = null;
      _erroDaChave = false;
    });

    final List<PerguntaEResposta> sugestoes;
    try {
      sugestoes = await widget.api.gerarIa(
        widget.materiaId,
        texto,
        quantidade,
        _nivel,
      );
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (!mounted || geracao != _geracao) return;
      setState(() {
        _gerando = false;
        _erro = _textoDoErro(e);
        _erroDaChave = _eDaChave(e);
      });
      return;
    }
    if (!mounted || geracao != _geracao) return;
    setState(() => _gerando = false);

    final fim = await Navigator.of(context).push<FimDaRevisao>(
      MaterialPageRoute(
        builder: (_) => TelaRevisao(
          sugestoes: [
            for (final s in sugestoes)
              SugestaoDeCartao(
                pergunta: s.pergunta,
                resposta: s.resposta,
                origem: 'ia',
              ),
          ],
          salvar: (aceitos) async => [
            for (final c in await widget.api.criarCartoesEmLote(
              widget.materiaId,
              [
                for (final a in aceitos)
                  (pergunta: a.pergunta, resposta: a.resposta),
              ],
              topicoId: topicoId,
            ))
              c.id,
          ],
          apagar: widget.api.excluirCartao,
        ),
      ),
    );
    // A Revisão terminou: volta direto para a matéria. Sem o fim, o usuário voltou dela para cá.
    if (fim != null && mounted) Navigator.of(context).pop(fim);
  }

  /// Escolhe um PDF e põe o texto dele no campo, perguntando antes se o campo já tinha texto. Num
  /// erro, ou se o usuário cancela o seletor ou a substituição, o campo fica como estava.
  Future<void> _anexarPdf() async {
    final PdfEscolhido pdf;
    final TextoDoPdf lido;
    try {
      final escolhido = await widget.escolherPdf();
      // Cancelou o seletor: nada muda.
      if (escolhido == null || !mounted) return;
      pdf = escolhido;
      if ((pdf.tamanho ?? 0) > tamanhoMaximoDoPdf) {
        throw const _PdfGrandeDemais();
      }
      setState(() {
        _lendoPdf = true;
        _erroDoPdf = null;
      });
      final bytes = await pdf.ler();
      // Sem o tamanho informado pelo sistema, a conferência fica para depois da leitura.
      if (bytes.length > tamanhoMaximoDoPdf) throw const _PdfGrandeDemais();
      lido = await widget.api.extrairTextoDePdf(bytes, pdf.nome);
    } catch (e) {
      // Num 401 o app já está voltando ao login, e esta tela pode ter saído.
      if (!mounted) return;
      setState(() {
        _lendoPdf = false;
        _erroDoPdf = _textoDoErroDoPdf(e);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _lendoPdf = false);

    if (_texto.text.trim().isNotEmpty && !await _confirmarSubstituicao()) {
      return;
    }
    if (!mounted) return;
    // Definido por código, o texto não passa pelo [_LimiteUtf16]: pode ficar acima do limite,
    // e o usuário o corta no campo.
    _texto.text = lido.texto;
    setState(
      () => _pdfLido = (
        nome: pdf.nome,
        paginas: lido.paginas,
        truncado: lido.truncado,
      ),
    );
  }

  Future<bool> _confirmarSubstituicao() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Substituir o texto atual pelo do PDF?'),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Substituir'),
            ),
          ],
        ),
      ) ??
      false;

  String _textoDoErroDoPdf(Object erro) => switch (erro) {
    // A mensagem do 400 é escrita para o usuário e diz qual é o caso (docs/03-contrato-api.md).
    // Sem ela (corpo vazio, página de erro de um proxy), vale o texto do app.
    ApiException(status: 400, doServidor: true, :final mensagem)
        when mensagem.trim().isNotEmpty =>
      mensagem,
    ApiException(status: 400) =>
      'Não foi possível ler este PDF. Ele pode ser inválido, estar corrompido '
          'ou protegido por senha.',
    _PdfGrandeDemais() || ApiException(status: 413) =>
      'O arquivo passa de 10 MB. Escolha um PDF menor.',
    ApiException(status: 422) =>
      'Este PDF não tem texto selecionável (talvez seja digitalizado). Cole o '
          'texto à mão.',
    ApiException(status: 503) =>
      'O servidor está ocupado lendo outros PDFs. Tente de novo em instantes.',
    _ => textoDoErro(erro),
  };

  /// Voltar durante a geração a cancela: volta ao formulário, e a resposta não tem efeito.
  void _cancelar() => setState(() {
    _geracao++;
    _gerando = false;
  });

  /// Voltar do formulário: com texto no campo, confirma antes, porque o texto se perde.
  Future<void> _sair() async {
    if (_texto.text.trim().isNotEmpty) {
      final sair = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sair sem gerar?'),
          content: const Text('O texto do campo vai se perder.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Continuar editando'),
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
    Navigator.of(context).pop();
  }

  /// Falta a chave de IA (503) ou a Anthropic recusou a do usuário (422). A mensagem do servidor diz
  /// o que fazer na Conta (docs/03-contrato-api.md). Um 503 sem ela vem de outro lugar (um proxy),
  /// e não é sobre a chave.
  static bool _eDaChave(Object erro) => switch (erro) {
    ApiException(status: 422) => true,
    ApiException(status: 503, doServidor: true, :final mensagem) =>
      mensagem.trim().isNotEmpty,
    _ => false,
  };

  String _textoDoErro(Object erro) => switch (erro) {
    ApiException(:final mensagem, doServidor: true)
        when _eDaChave(erro) && mensagem.trim().isNotEmpty =>
      mensagem,
    ApiException(status: 422) =>
      'A Anthropic recusou a sua chave. Confira a chave na Conta.',
    // 504: um proxy na frente do backend pode desistir antes dele (a geração leva até ~2 min).
    ApiException(status: 502 || 504) =>
      'A IA não conseguiu gerar os cartões desta vez. Tente de novo.',
    ApiException(status: 503) =>
      'A geração por IA não está disponível no momento. Tente mais tarde ou '
          'crie o cartão manualmente.',
    ApiException(status: 404) =>
      'Matéria não encontrada. Ela pode ter sido apagada.',
    _ => textoDoErro(erro),
  };

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_gerando && _texto.text.trim().isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_gerando) {
          _cancelar();
        } else {
          _sair();
        }
      },
      child: Scaffold(
        appBar: CabecalhoCentral(
          AppBar(title: Text(_gerando ? 'Gerando sugestões' : 'Gerar com IA')),
        ),
        body: SafeArea(
          child: ColunaCentral(
            child: _gerando ? const _Progresso() : _formulario(context),
          ),
        ),
      ),
    );
  }

  Widget _formulario(BuildContext context) {
    final tema = Theme.of(context);
    final caracteres = _texto.text.length;
    final noLimite = caracteres >= limiteDoTexto;
    final pdfLido = _pdfLido;
    final quantidade = _quantidadeDigitada;
    final quantidadeValida = _quantidadeValida != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.nomeDaMateria} · a partir de um texto colado ou de um '
            'PDF',
            style: _textoDeApoio(tema),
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
          TextField(
            controller: _texto,
            decoration: InputDecoration(
              labelText: 'Texto',
              hintText: 'Cole aqui o material de estudo',
              alignLabelWithHint: true,
              counterText:
                  '${_milhares(caracteres)} / ${_milhares(limiteDoTexto)}',
              counterStyle: noLimite
                  ? tema.inputDecorationTheme.errorStyle
                  : null,
              // Só o texto de um PDF passa do limite: o que é digitado ou colado para nele.
              errorText: caracteres > limiteDoTexto
                  ? 'Corte o texto para até ${_milhares(limiteDoTexto)} '
                        'caracteres'
                  : null,
            ),
            keyboardType: TextInputType.multiline,
            minLines: 6,
            maxLines: 12,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: const [_LimiteUtf16(limiteDoTexto)],
          ),
          const SizedBox(height: 8),
          // O limite fica à vista antes de escolher, como o contador do campo: ao lado do botão
          // ou, sem espaço (tela estreita, texto grande), embaixo dele.
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _lendoPdf ? null : _anexarPdf,
                icon: const Icon(Icons.attach_file),
                label: const Text('Anexar PDF'),
              ),
              Text('PDF de até 10 MB', style: _textoDeApoio(tema)),
            ],
          ),
          if (_lendoPdf)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text('Lendo o PDF…', style: _textoDeApoio(tema)),
                  ),
                ],
              ),
            )
          else if (pdfLido != null) ...[
            const SizedBox(height: 8),
            Text(
              '${pdfLido.nome} · ${pdfLido.paginas} '
              '${pdfLido.paginas == 1 ? 'página' : 'páginas'}',
              style: _textoDeApoio(tema),
            ),
            if (pdfLido.truncado)
              Text(
                'O PDF é longo: só o começo dele foi lido.',
                style: _textoDeApoio(tema),
              ),
          ],
          MensagemDeErro(_erroDoPdf),
          const SizedBox(height: 24),
          // O rótulo fica no próprio campo, como o do texto: à vista e lido junto com o número.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: IconButton.outlined(
                  onPressed:
                      quantidade != null && quantidade > _quantidadeMinima
                      ? () => _mudarQuantidade(-1)
                      : null,
                  tooltip: 'Menos cartões',
                  icon: const Icon(Icons.remove),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _quantidade,
                  decoration: InputDecoration(
                    labelText: 'Quantidade de cartões',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    errorText: quantidadeValida
                        ? null
                        : 'Escolha de $_quantidadeMinima a $_quantidadeMaxima',
                  ),
                  textAlign: TextAlign.center,
                  style: tema.textTheme.titleLarge,
                  keyboardType: TextInputType.number,
                  // Dois dígitos bastam para o máximo, 40.
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: IconButton.outlined(
                  onPressed:
                      quantidade == null || quantidade < _quantidadeMaxima
                      ? () => _mudarQuantidade(1)
                      : null,
                  tooltip: 'Mais cartões',
                  icon: const Icon(Icons.add),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Nível', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<NivelDeCartao>(
            segments: const [
              ButtonSegment(
                value: NivelDeCartao.definicao,
                label: Text('Definição simples'),
              ),
              ButtonSegment(
                value: NivelDeCartao.aplicacao,
                label: Text('Aplicação'),
              ),
            ],
            selected: {_nivel},
            onSelectionChanged: (nivel) =>
                setState(() => _nivel = nivel.single),
          ),
          MensagemDeErro(_erro),
          if (_erroDaChave)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: widget.abrirConta,
                  icon: const Icon(Icons.key_outlined),
                  label: const Text('Abrir Conta'),
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text(
            'Você revisa cada sugestão antes de salvar.',
            textAlign: TextAlign.center,
            style: _textoDeApoio(tema),
          ),
          const SizedBox(height: 12),
          BotaoEnviar(
            rotulo: 'Gerar sugestões',
            icone: Icons.auto_awesome_outlined,
            enviando: false,
            aoPressionar:
                _lendoPdf ||
                    _texto.text.trim().isEmpty ||
                    caracteres > limiteDoTexto ||
                    !quantidadeValida
                ? null
                : _gerar,
          ),
        ],
      ),
    );
  }
}

/// Gerando sugestões (quadro 04d).
class _Progresso extends StatelessWidget {
  const _Progresso();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Semantics(
              liveRegion: true,
              child: Text(
                'A IA está lendo o seu texto. Nada será salvo até você '
                'revisar cada cartão.',
                textAlign: TextAlign.center,
                style: tema.textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Impede o texto de passar de [limite] unidades UTF-16. O `maxLength` do Flutter conta
/// caracteres visíveis (um emoji conta 1), e o backend recusaria um texto que ele deixa passar.
/// O que excede sai do fim do trecho colado ou digitado, recuando até o início de um caractere
/// visível (emoji, bandeira, sequência com ZWJ) para não deixar um pedaço solto; o resto do texto
/// fica como estava. A composição do IME em andamento é mantida, recortada no mesmo ponto.
///
/// O texto de um PDF entra por código e pode deixar o campo acima do limite. Aí, o que não
/// aumenta o texto passa sempre (apagar, mover o cursor), e o que aumenta é recusado: cortar
/// pelo cursor removeria texto que o usuário não apagou.
class _LimiteUtf16 extends TextInputFormatter {
  const _LimiteUtf16(this.limite);

  final int limite;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue antigo,
    TextEditingValue novo,
  ) {
    final texto = novo.text;
    if (texto.length <= limite || texto.length <= antigo.text.length) {
      return novo;
    }
    if (antigo.text.length > limite) return antigo;
    // O trecho inserido termina no cursor.
    final cursor = novo.selection.isValid ? novo.selection.end : texto.length;
    final maximo = cursor - (texto.length - limite);
    if (maximo < 0) return antigo;
    var corte = 0;
    for (final caractere in texto.substring(0, cursor).characters) {
      if (corte + caractere.length > maximo) break;
      corte += caractere.length;
    }
    final composicao = novo.composing;
    return TextEditingValue(
      text: texto.substring(0, corte) + texto.substring(cursor),
      selection: TextSelection.collapsed(offset: corte),
      composing: composicao.isValid && composicao.start < corte
          ? TextRange(
              start: composicao.start,
              end: composicao.end < corte ? composicao.end : corte,
            )
          : TextRange.empty,
    );
  }
}

/// 20000 → "20.000".
String _milhares(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '.');

TextStyle? _textoDeApoio(ThemeData tema) => tema.textTheme.bodyMedium?.copyWith(
  color: tema.colorScheme.onSurfaceVariant,
);
