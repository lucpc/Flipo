import 'package:flutter/material.dart';

/// A inicial de um nome, em maiúscula; "?" se o nome está em branco.
String inicial(String nome) {
  final texto = nome.trim();
  return texto.isEmpty ? '?' : texto.characters.first.toUpperCase();
}

/// O avatar da conta: a inicial do [nome] sobre a cor primária, no topo de Minhas matérias e da
/// tela Conta. Sem nome (ainda não carregou), um ícone de pessoa.
class AvatarDaConta extends StatelessWidget {
  const AvatarDaConta(this.nome, {super.key, this.raio});

  final String? nome;

  /// O raio do círculo; sem ele, o padrão do [CircleAvatar]. A letra cresce junto.
  final double? raio;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final nome = this.nome;
    final raio = this.raio;
    return CircleAvatar(
      radius: raio,
      backgroundColor: cores.primary,
      foregroundColor: cores.onPrimary,
      child: nome == null
          ? Icon(Icons.person, size: raio)
          : Text(
              inicial(nome),
              style: raio == null ? null : TextStyle(fontSize: raio),
            ),
    );
  }
}
