import 'package:flutter/material.dart';

import 'botao_enviar.dart';
import 'mensagem_de_erro.dart';

/// Campos de pergunta e resposta de um cartão e o botão que os confirma. É o mesmo formulário na
/// criação manual (quadro 04a do Figma), na edição de uma sugestão da Revisão (04f) e na edição
/// de um cartão salvo (seção 6 de docs/01-fluxos-de-usuario.md), para a validação não divergir
/// entre os fluxos. Quem usa põe o formulário numa área que rola. Quando confirmar grava na hora
/// (a edição de um cartão salvo), quem usa passa [enviando], [bloqueado] e [erro].
class FormularioCartao extends StatefulWidget {
  const FormularioCartao({
    super.key,
    this.pergunta = '',
    this.resposta = '',
    required this.rotulo,
    this.icone,
    this.ajuda,
    this.enviando = false,
    this.bloqueado = false,
    this.erro,
    required this.aoConfirmar,
  });

  /// Valores iniciais dos campos.
  final String pergunta;
  final String resposta;

  /// Texto do botão e, se houver, o ícone depois dele.
  final String rotulo;
  final IconData? icone;

  /// Texto de apoio discreto logo acima do botão.
  final String? ajuda;

  /// Enquanto true, o botão mostra o carregamento e os campos não mudam.
  final bool enviando;

  /// Enquanto true, o botão fica desabilitado e os campos não mudam, sem carregamento: outra
  /// ação da tela está sendo enviada.
  final bool bloqueado;

  /// Mensagem de erro logo abaixo dos campos (ex.: a falha ao salvar).
  final String? erro;

  /// Recebe os dois textos já sem espaços nas pontas, só quando ambos estão preenchidos.
  final void Function(String pergunta, String resposta) aoConfirmar;

  @override
  State<FormularioCartao> createState() => FormularioCartaoState();
}

/// Público para quem precisa dos textos fora do botão do formulário (ex.: arquivar na edição, que
/// salva antes o texto mudado), por uma `GlobalKey<FormularioCartaoState>`.
class FormularioCartaoState extends State<FormularioCartao> {
  final _formulario = GlobalKey<FormState>();
  late final _pergunta = TextEditingController(text: widget.pergunta);
  late final _resposta = TextEditingController(text: widget.resposta);
  // Antes da primeira tentativa que falha, os campos não mostram erro enquanto o usuário digita;
  // depois dela, o erro some e volta conforme o texto.
  var _validarAoDigitar = false;

  @override
  void dispose() {
    _pergunta.dispose();
    _resposta.dispose();
    super.dispose();
  }

  /// Valida os campos e devolve os textos sem espaços nas pontas; se falta algum, mostra o erro
  /// no campo e devolve null.
  ({String pergunta, String resposta})? validar() {
    if (!_formulario.currentState!.validate()) {
      setState(() => _validarAoDigitar = true);
      return null;
    }
    return (pergunta: _pergunta.text.trim(), resposta: _resposta.text.trim());
  }

  void _confirmar() {
    if (validar() case final valores?) {
      widget.aoConfirmar(valores.pergunta, valores.resposta);
    }
  }

  // O CartaoRequest do backend só exige os dois preenchidos (@NotBlank): as colunas são `text`,
  // sem limite de tamanho.
  static String? Function(String?) _obrigatorio(String mensagem) =>
      (valor) => (valor == null || valor.trim().isEmpty) ? mensagem : null;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ajuda = widget.ajuda;
    return Form(
      key: _formulario,
      autovalidateMode: _validarAoDigitar
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _pergunta,
            readOnly: widget.enviando || widget.bloqueado,
            decoration: const InputDecoration(labelText: 'Pergunta'),
            keyboardType: TextInputType.multiline,
            minLines: 2,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            validator: _obrigatorio('Informe a pergunta.'),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _resposta,
            readOnly: widget.enviando || widget.bloqueado,
            decoration: const InputDecoration(labelText: 'Resposta'),
            keyboardType: TextInputType.multiline,
            minLines: 3,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            validator: _obrigatorio('Informe a resposta.'),
          ),
          MensagemDeErro(widget.erro),
          const SizedBox(height: 24),
          if (ajuda case final ajuda?) ...[
            Text(
              ajuda,
              textAlign: TextAlign.center,
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
          ],
          BotaoEnviar(
            rotulo: widget.rotulo,
            icone: widget.icone,
            enviando: widget.enviando,
            aoPressionar: widget.bloqueado ? null : _confirmar,
          ),
        ],
      ),
    );
  }
}
