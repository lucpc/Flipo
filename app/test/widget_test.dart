import 'package:flipo/main.dart';
import 'package:flipo/widgets/coluna_central.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> abrirNaTela(WidgetTester tester, Size tamanho) async {
    tester.view.physicalSize = tamanho;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Sem token salvo, o app abre no login.
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const FlipoApp());
    await tester.pumpAndSettle();
  }

  // Conteúdo logo abaixo da coluna (a própria ColunaCentral ocupa a tela toda para centralizar).
  final conteudo = find
      .descendant(
        of: find.byType(ColunaCentral),
        matching: find.byType(Padding),
      )
      .first;

  testWidgets('no celular, a coluna ocupa a largura toda', (tester) async {
    await abrirNaTela(tester, const Size(390, 844));

    expect(find.text('Flipo'), findsOneWidget);
    expect(find.text('flashcards livres, no seu ritmo'), findsOneWidget);
    expect(tester.getSize(conteudo).width, 390);
  });

  testWidgets(
    'em tela larga, a coluna fica centralizada com largura limitada',
    (tester) async {
      await abrirNaTela(tester, const Size(1280, 800));

      expect(tester.getSize(conteudo).width, ColunaCentral.larguraMaxima);
      expect(tester.getCenter(conteudo).dx, 640);
    },
  );

  testWidgets('os textos do Flutter vêm em português: a dica da seta é '
      '"Voltar"', (tester) async {
    await abrirNaTela(tester, const Size(390, 844));
    await tester.tap(find.widgetWithText(TextButton, 'Criar conta'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Voltar'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    // O menu de copiar e colar usa as mesmas traduções.
    final textos = MaterialLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    );
    expect(textos.pasteButtonLabel, 'Colar');
    expect(textos.copyButtonLabel, 'Copiar');
  });
}
