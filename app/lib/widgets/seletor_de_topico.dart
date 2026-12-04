import 'package:flutter/material.dart';

import '../api/api_client.dart';

/// Seletor "Tópico" (docs/01-fluxos-de-usuario.md, seções 4 e 6): "Sem tópico" (direto na
/// matéria) ou um dos [topicos] da matéria. É o mesmo na criação manual, no Gerar com IA, onde
/// escolhe o destino, e na edição de um cartão salvo, onde o move. Quem usa só o mostra quando a
/// matéria tem tópicos. Sem [aoMudar], fica desabilitado.
class SeletorDeTopico extends StatelessWidget {
  const SeletorDeTopico({
    super.key,
    required this.topicos,
    required this.topicoId,
    required this.aoMudar,
  });

  final List<Topico> topicos;

  /// O tópico escolhido; null é "Sem tópico".
  final String? topicoId;

  final ValueChanged<String?>? aoMudar;

  @override
  Widget build(BuildContext context) {
    // Um id fora da lista (ex.: o tópico foi apagado em outro aparelho) apareceria como valor
    // inválido do campo; mostra "Sem tópico", e o valor de quem usa só muda se o usuário escolher.
    final conhecido = topicos.any((t) => t.id == topicoId) ? topicoId : null;
    // O valor só muda por este campo, então basta o inicial.
    return DropdownButtonFormField<String?>(
      initialValue: conhecido,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Tópico'),
      items: [
        const DropdownMenuItem(value: null, child: Text('Sem tópico')),
        for (final topico in topicos)
          DropdownMenuItem(
            value: topico.id,
            child: Text(topico.nome, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: aoMudar,
    );
  }
}
