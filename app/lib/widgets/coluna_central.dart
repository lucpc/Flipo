import 'package:flutter/material.dart';

/// Coluna de conteúdo do app. O layout é pensado para o celular (referência 390×844); em telas
/// largas (web, tablet) o conteúdo fica centralizado com largura limitada, em vez de esticar.
class ColunaCentral extends StatelessWidget {
  const ColunaCentral({super.key, required this.child});

  static const larguraMaxima = 480.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A largura ocupa a tela toda até o limite; a altura segue o pai.
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(width: larguraMaxima, child: child),
    );
  }
}

/// Cabeçalho que acompanha a [ColunaCentral]: o fundo da barra ocupa a largura toda, mas o
/// voltar, o título e as ações ficam na mesma coluna do conteúdo, perto de onde se está olhando.
/// No celular, a coluna é a tela toda e a barra fica como um [AppBar] comum.
class CabecalhoCentral extends StatelessWidget implements PreferredSizeWidget {
  const CabecalhoCentral(this.appBar, {super.key});

  final AppBar appBar;

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) {
    // O AppBar continua com a largura toda: é o fundo dele, com a cor que muda quando a lista
    // rola por baixo, que ocupa a tela. O conteúdo da barra vai para a coluna pelas margens
    // laterais seguras, que o AppBar já aplica (SafeArea): aqui elas crescem até a coluna, que
    // fica onde a do corpo fica (SafeArea por fora, coluna centralizada dentro).
    return LayoutBuilder(
      builder: (context, restricoes) {
        final dados = MediaQuery.of(context);
        final seguro = dados.padding;
        final livre = restricoes.maxWidth - seguro.left - seguro.right;
        final sobra = livre > ColunaCentral.larguraMaxima
            ? (livre - ColunaCentral.larguraMaxima) / 2
            : 0.0;
        return MediaQuery(
          data: dados.copyWith(
            padding: seguro.copyWith(
              left: seguro.left + sobra,
              right: seguro.right + sobra,
            ),
          ),
          child: appBar,
        );
      },
    );
  }
}
