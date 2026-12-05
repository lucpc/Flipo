# Fluxos de usuário

As telas nasceram do protótipo interativo feito para a disciplina de PIU (Figma, quadros 01 a
07c, tela de celular 390×844). O código entre parênteses nas seções (ex: 04c) é o nome do quadro no
Figma. Com a disciplina encerrada, o Figma não é mais atualizado: telas novas, como as de tópico,
são descritas só aqui e não têm quadro. O mesmo app Flutter roda em Android, iOS e web (ver `04-arquitetura-tecnica.md`): o layout
é pensado primeiro para o celular e, em telas largas, a coluna de conteúdo fica centralizada. O
cabeçalho acompanha a coluna: o fundo da barra ocupa a largura toda, mas o voltar, o título e as
ações (ex: o menu ⋮) ficam na mesma largura do conteúdo, e não nos cantos da janela.

Princípio que atravessa todas as telas: criar e estudar com poucos toques. O estudante não pode
perder com a ferramenta o tempo que deveria estar estudando.

Nos formulários (login, criar conta, cartão, nome de matéria ou de tópico), o erro de um campo
só aparece na primeira tentativa de confirmar (pelo botão ou, onde o campo aceita, pelo Enter);
a partir daí, some assim que o campo fica válido e volta se deixar de ser, enquanto o usuário
digita. Um erro do servidor ao salvar fica até a próxima tentativa. Os textos do próprio sistema
(a dica "Voltar" da seta, o menu de copiar e colar) ficam em português, como o resto do app.

## Mapa de telas (visão geral)

```
Login ─ Criar conta
  └─ Minhas matérias  (avatar → Conta: chave de IA · Sair · Apagar conta)
       └─ Matéria selecionada  (menu ⋮: Editar matéria · Gerenciar cartões · Apagar matéria)
            ├─ Estudar cartões  (ativos da matéria toda, com e sem tópico)
            ├─ Arquivo          (revisão dos arquivados, com "Desarquivar" por cartão)
            ├─ Tópicos          (opcionais, um nível só)
            │    └─ Tópico selecionado  (menu ⋮: Renomear tópico · Apagar tópico)
            │         ├─ Estudar cartões  (ativos do tópico)
            │         └─ Adicionar cartão (destino: o tópico)
            └─ Adicionar cartão
                 ├─ Criação manual ──┐
                 └─ Gerar com IA ────┼─→ Revisão → Salvo na matéria ou no tópico (ativos)
```

## 1. Login e Criar conta (01)

- Login com e-mail e senha, abaixo do nome "Flipo" e da frase "flashcards livres, no seu ritmo".
- Link "Criar conta" abre o cadastro (nome, e-mail, senha) — `POST /api/auth/registro`. Depois
  de criar a conta, o usuário já entra logado.
- Não há dashboard: depois do login, a primeira tela é "Minhas matérias".

## 2. Minhas matérias (02)

- Cabeçalho "Minhas matérias" com a saudação "Olá, {nome}! O que vamos estudar?" e o avatar
  (inicial do nome), que abre a tela de Conta (seção 8).
- Cada matéria aparece com a inicial do nome como ícone e o total de cartões **ativos**
  (ex: "6 ativos"). Sem nenhum ativo mas com arquivados, mostrar "tudo arquivado"; sem nenhum
  cartão, "nenhum cartão".
- Botão "+ Nova matéria" fixo no rodapé.
- Sem limite artificial de quantidade de matérias (o protótipo original tinha `MAX_MATERIAS = 5`
  por limitação de canvas — essa restrição não se aplica mais).

## 3. Matéria selecionada (03, 03a, 03b)

Ao abrir uma matéria, o usuário vê:
- **Estudar cartões** — entrada principal, com o total de ativos (ex: "6 ativos"). Abre a
  sessão de estudo (ver seção 5).
- **Arquivo** — entrada com o mesmo formato, logo abaixo, com o total de arquivados
  (ex: "2 arquivados"). Abre a revisão dos cartões arquivados (ver seção 7). Sem arquivados,
  a entrada fica desabilitada com texto neutro ("nenhum arquivado").
- Texto de apoio discreto: "Estude no seu ritmo: vire o cartão e avance. Sem notas, sem prazos."
- **Tópicos** — lista dos tópicos da matéria (seção 3a), cada um com o total de ativos, e um link
  discreto "+ Novo tópico" no fim. Sem tópicos, aparece só o link. Os tópicos são opcionais: quem
  não quer dividir a matéria continua usando a tela como antes.
- **+ Adicionar cartão** — botão principal, fixo no rodapé. Abre a escolha entre manual e IA
  (ver seção 4).

Os totais refletem o estado atual: ao voltar de qualquer fluxo que cria, arquiva, desarquiva,
move ou apaga cartões, a tela mostra os números atualizados. Os totais da matéria contam todos os
cartões dela, com e sem tópico.

Ações de gestão ficam fora do corpo da tela, num menu de três pontos (⋮) no cabeçalho, longe
das ações principais:
- **Editar matéria** — renomear a matéria.
- **Gerenciar cartões** — lista de todos os cartões da matéria (ativos e arquivados), com o nome
  do tópico de cada um, de onde se abre a edição de cada um (seção 6). Tela de apoio, de acesso
  secundário.
- **Apagar matéria** — ação destrutiva, separada visualmente das demais no menu, sempre com
  confirmação (03b).

Depois de salvar cartões ou de arquivar um cartão, a tela da matéria mostra um aviso discreto
no topo (ex: "8 cartões salvos em Estudar cartões") e os totais já atualizados (03c, 03d, 03e).

## 3a. Tópico selecionado

Divide uma matéria em partes: em "Processos de Software", os tópicos RUP, XP e Scrum. É um nível
só (não existe tópico dentro de tópico) e cada cartão fica num lugar só: direto na matéria ou em
um dos tópicos dela.

- Cabeçalho com o nome do tópico e, acima, o da matéria ("Processos de Software").
- **Estudar cartões** — com o total de ativos do tópico. Abre a sessão de estudo (seção 5) só
  com os cartões dele.
- **+ Adicionar cartão** — fixo no rodapé, como na matéria. O destino já vem preenchido com o
  tópico (seção 4).
- Não há Arquivo no tópico: o Arquivo continua sendo da matéria (seção 7).
- Menu ⋮ no cabeçalho:
  - **Renomear tópico**.
  - **Apagar tópico** — com confirmação: "Os {N} cartões de '{tópico}' voltam para a matéria
    '{matéria}'. Nenhum cartão é apagado." Apagar o tópico nunca apaga cartões.
- "+ Novo tópico" (na tela da matéria) pede só o nome.

## 4. Adicionar cartão (04)

Ponto de entrada único, "Como você quer criar?", com dois caminhos de mesmo peso:
**Criar manualmente** e **Gerar com IA**. Uma nota lembra: "Nos dois caminhos você revisa tudo
antes de salvar — nenhum cartão entra na matéria sem passar pela revisão."

**Destino.** Criação manual e Gerar com IA mostram onde os cartões vão ser salvos. Se a matéria
tem tópicos, um seletor "Tópico" deixa escolher entre "Sem tópico" (direto na matéria) e os
tópicos dela. O padrão é o lugar de onde o usuário veio: a matéria ("Sem tópico") ou o tópico.
Sem tópicos na matéria, o seletor não aparece.

### 4a. Criação manual (04a)
Formulário com campo de pergunta e campo de resposta, com a matéria de destino no texto de apoio
abaixo do título ("Redes de Computadores · criação manual"). Ao confirmar, vai direto para a
tela de Revisão (seção 4c) com um único cartão pré-carregado, pendente (04b): "Aceitar" o salva, e
a Revisão volta para a matéria quando o aviso "Cartão salvo" sai (ou na hora, pelo voltar).

### 4b. Gerar com IA (04c, 04d)
- A matéria de destino aparece no texto de apoio abaixo do título, como na criação manual.
- Usuário cola um texto ou anexa um PDF. Ao lado de "Anexar PDF", um texto de apoio mostra o
  limite antes da escolha: "PDF de até 10 MB". O texto do PDF é extraído e vai para o mesmo campo,
  onde o usuário o lê e corta o que não interessa antes de gerar. Se passar do limite do campo
  (20 000 caracteres), o contador avisa e o botão só ativa depois do corte. PDF digitalizado, sem
  texto selecionável, não tem o que extrair: o app avisa e o usuário pode colar o texto à mão.
- **Quantidade de cartões**: campo numérico entre os botões − e +, padrão 10, de 1 a 40 (como o
  `gerar-ia`). O número pode ser digitado ou ajustado pelos botões. Vazio ou fora do intervalo, o
  campo avisa e "Gerar sugestões" fica desabilitado.
- **Nível**: "definição simples" (padrão) ou "aplicação" (aplicação/raciocínio).
- Botão "Gerar sugestões". Enquanto a IA trabalha, uma tela de progresso avisa: "A IA está
  lendo o seu texto. Nada será salvo até você revisar cada cartão." (04d)
- A IA retorna uma lista de sugestões (pergunta/resposta) — **nada é salvo ainda**.
- Se a geração por IA estiver indisponível no servidor, o app avisa: "A geração por IA não está
  disponível no momento. Tente mais tarde ou crie o cartão manualmente."
- Sair da tela com texto no campo pede confirmação ("Sair sem gerar?"), porque o texto se perde.

### 4c. Revisão (tela comum aos dois caminhos, 04b, 04e, 04f)
- Cabeçalho "Revisar sugestões (N)", onde N é o total de sugestões, contando as salvas e as
  descartadas, com o texto de apoio "Nada é salvo sem o seu Aceitar".
- Cada cartão mostra o selo de origem (IA ou manual), o estado (pendente, ou salvando enquanto a
  gravação está no ar) e três ações rápidas: aceitar, editar, descartar. Enquanto o cartão está
  sendo salvo, as ações dele ficam desabilitadas.
- **Aceitar** grava o cartão na hora, sempre na lista de **ativos** da matéria (no tópico escolhido
  como destino, se houver): o Gerar com IA pelo `lote` com esse cartão, a criação manual pelo
  `POST .../cartoes`, com o campo `origem` marcado como `ia` ou `manual` conforme o caso. O cartão
  sai da lista e aparece o aviso "Cartão salvo", com "Desfazer", que apaga o cartão e o devolve à
  lista, no mesmo lugar, como pendente. O "Desfazer" não pede confirmação: só desfaz a gravação
  que o usuário acabou de fazer.
- **Editar** abre o mesmo formulário de edição (04f); "Salvar" grava o cartão editado na hora,
  como o aceitar.
- **Descartar** tira o cartão da lista sem salvar e mostra o aviso "Sugestão descartada" ("Cartão
  descartado" na criação manual), com "Desfazer", que devolve o cartão ao mesmo lugar, pendente.
- Com 2 ou mais pendentes, o botão "Aceitar pendentes (N)" acima da lista grava todos os
  pendentes num `lote` só, com o aviso "{N} cartões salvos" e "Desfazer", que apaga esses N e os
  devolve pendentes. Editar e descartar continuam cartão a cartão.
- Nas sugestões da IA, com 1 ou mais descartadas, o botão "Restaurar descartados (N)", ao lado de
  "Aceitar pendentes", devolve todas as descartadas à lista, no mesmo lugar, como pendentes (com
  o texto editado, se tinham sido editadas), sem pedir confirmação e sem requisição: nada delas
  foi salvo. O aviso de um descarte na tela sai junto, porque o "Desfazer" dele não teria mais o
  que desfazer. Na criação manual o botão não aparece: com um cartão só, o "Desfazer" do aviso
  basta. Os dois botões quebram a linha quando não cabem lado a lado.
- Os avisos somem sozinhos (com leitor de tela, o aviso com "Desfazer" fica até ser fechado), e
  um aviso novo troca o anterior: o que ele oferecia desfazer fica como está.
- Rodapé com o resumo ("2 salvos · 1 descartado · 2 pendentes"), que continua contando os
  salvos e os descartados.
- Falha ao salvar: o cartão volta a pendente, com a mensagem de erro, e dá para tentar de novo.
  No "Aceitar pendentes", todos voltam a pendentes e a mensagem aparece num aviso. Falha ao
  desfazer: o erro aparece num aviso, com "Desfazer" para tentar de novo, e o cartão continua
  salvo (num "Desfazer" de vários, só os que falharam).
- Quando não sobra nenhum pendente nem gravação no ar, a tela volta sozinha para a matéria (ou o
  tópico) assim que o aviso da última ação sai: até lá, o "Desfazer" dela continua valendo. A
  tela de origem mostra o aviso "N cartões salvos em Estudar cartões"; se nada foi salvo, volta
  sem aviso. Na criação manual, "Aceitar" salva e volta para a matéria, com o mesmo número de
  toques de antes.
- Sair com pendentes pergunta antes: "N sugestões pendentes não serão salvas." (no singular,
  "1 sugestão pendente não será salva."; na criação manual, "1 cartão pendente não será salvo."),
  com "Continuar revisando" e "Sair". O que já foi salvo fica salvo. Sem pendentes, sai direto.
  Depois de salvar algum cartão, sair também termina na matéria (ou no tópico), com o aviso; sem
  nada salvo, volta ao formulário de onde veio, como estava. Com uma gravação ou um "Desfazer" no
  ar, voltar espera a resposta.
- Pendentes e descartados nunca são salvos: cada cartão gravado vem de um "Aceitar", de um
  "Salvar" na edição ou do "Aceitar pendentes" do próprio usuário.
- Esta tela reaproveita o mesmo componente de edição de cartão usado em outras partes do app
  (evita duplicar lógica de validação entre os fluxos manual e IA).

## 5. Estudar cartões (05a–05e)

- A sessão usa **apenas os cartões ativos** (arquivados nunca aparecem aqui): da matéria toda,
  com e sem tópico, quando aberta pela matéria; só os do tópico, quando aberta pelo tópico.
- Cabeçalho com o nome da matéria (e do tópico, se aberta por ele: "Processos de Software ·
  Scrum") e a posição: "cartão 1 de 6". É só posição, não placar.
- Na sessão da matéria toda, o cartão de um tópico mostra o nome do tópico, discreto, acima da
  pergunta.
- Interação: tocar no cartão vira ele (pergunta ↔ resposta), com o rótulo "pergunta" ou
  "resposta" e a dica "toque para virar"; o botão "Próximo cartão" avança e, ao lado dele,
  "Cartão anterior" volta (desabilitado no primeiro cartão). O cartão sempre chega pela pergunta.
- Atalhos de teclado, em qualquer plataforma com teclado físico: **Espaço** vira o cartão, **seta
  para a direita** é "Próximo cartão" e **seta para a esquerda** é "Cartão anterior" (no primeiro
  cartão, não faz nada). Fazem só o que os botões fazem: no fim, nenhum deles age, e segurar a
  tecla não repete. Num botão focado pelo Tab, Espaço e Enter acionam o botão; as setas continuam
  valendo. Com Alt, Ctrl ou Shift, as teclas ficam com o sistema (Alt+seta é o voltar do
  navegador), e uma tela aberta por cima (a edição, um diálogo) fica com as próprias teclas.
- **Não há avaliação obrigatória por cartão.** O fluxo é passivo — ver e avançar, sem fricção.
- Um ícone discreto de lápis no canto do cartão abre a edição (seção 6) sem perder o lugar na
  sessão.
- Fim da sessão (05e): "Você passou pelos cartões ativos — Sem nota, sem placar. Volte quando
  quiser.", com "Estudar de novo" (recomeça do primeiro cartão) e "Voltar para a matéria".

## 6. Edição de cartão (06a, 06b, 06c)

Acessível da sessão de estudo e da revisão do Arquivo (ícone de lápis no cartão) e da lista
"Gerenciar cartões" (seção 3).

Tela de edição contém:
- Campo de pergunta e campo de resposta (editáveis)
- Seletor "Tópico" ("Sem tópico" ou um dos tópicos da matéria), só quando a matéria tem tópicos.
  É por ele que o cartão muda de tópico; "Salvar" grava a troca junto com o texto. Não dá para
  mover o cartão para outra matéria.
- Botão principal "Salvar" — grava as alterações de conteúdo
- Botão "Arquivar cartão" ou "Desarquivar cartão" (dependendo do estado atual), com o texto de
  apoio "Arquivados saem do estudo e ficam no Arquivo da matéria. Dá para desarquivar quando
  quiser." Se a pergunta ou a resposta foram alteradas e ainda não salvas, o mesmo toque salva o
  texto antes de arquivar ou desarquivar.
- Link discreto "Apagar cartão" — remove o cartão permanentemente, sempre com confirmação. A
  confirmação sugere arquivar como alternativa: "'{pergunta}' será apagado de vez. Se você só
  quer tirá-lo do estudo, use 'Arquivar cartão'." (06b)

## 7. Arquivo (revisão dos cartões arquivados, 07a–07d)

- Acessado pela entrada "Arquivo" na tela da matéria (seção 3), do mesmo jeito que "Estudar
  cartões".
- Cabeçalho "Arquivo" com a matéria e a posição ("Redes de Computadores · cartão 1 de 2"). O
  cartão usa a borda no acento íris, para diferenciar visualmente da sessão de estudo.
- O Arquivo é da matéria toda, com e sem tópico. O cartão de um tópico mostra o nome do tópico,
  como na sessão de estudo, e desarquivado volta para o mesmo tópico.
- Usa apenas os cartões com `arquivado = true` e funciona como a sessão de estudo: tocar vira
  o cartão, "Próximo cartão" avança, "Cartão anterior" volta, sem avaliação obrigatória. Os
  atalhos de teclado são os mesmos (seção 5): Espaço vira, as setas avançam e voltam.
- Abaixo do cartão, logo acima de "Próximo cartão", o botão **"Desarquivar este cartão"**
  devolve o cartão para os ativos. O cartão sai do Arquivo e a revisão segue para o próximo,
  com o aviso "Cartão devolvido para os ativos" entre o cabeçalho e o cartão, que some sozinho
  em alguns segundos (07c). Se era o último, a revisão termina. Dali, "Cartão anterior" volta
  ao cartão que vinha antes do desarquivado.
- Fim da revisão: "Você passou pelos cartões arquivados — Sem nota, sem placar. Volte quando
  quiser.", com "Revisar de novo" (recomeça do primeiro cartão) e "Voltar para a matéria". Se o
  Arquivo ficou vazio (o último cartão foi desarquivado ou apagado), "Nenhum cartão no Arquivo —
  Os cartões desarquivados voltam para 'Estudar cartões'.", só com "Voltar para a matéria".
- O ícone de lápis de edição (seção 6) também está disponível aqui — é por ele que se apaga um
  cartão arquivado.
- O Arquivo serve para relembrar de vez em quando o que já foi dominado e trazer de volta o que
  foi esquecido; o foco do dia a dia continua sendo "Estudar cartões".

## 8. Conta

Aberta pelo avatar em "Minhas matérias":
- No topo, só para leitura: o avatar (inicial do nome), o nome e o e-mail da conta, para saber em
  qual conta se está antes de sair ou apagar.
- **Chave de IA** — "Chave da Anthropic: configurada" com "Remover", ou "Usar minha chave" para
  configurar. A tela só mostra o provedor configurado, nunca a chave. Configurar abre um diálogo
  com o campo da chave (oculto, como senha), uma linha dizendo onde criar a chave
  (console.anthropic.com) e que os cartões gerados passam a ser cobrados na conta dela; ao salvar,
  o servidor testa a chave, e uma chave recusada mostra o erro no campo sem gravar. Remover pede
  confirmação. Sem chave própria, a geração usa a chave do servidor, quando ele tem uma; quando
  não tem, "Gerar com IA" avisa que é preciso configurar a chave na Conta e oferece abrir a Conta.
- **Sair**.
- **Apagar conta** — link discreto, na cor de erro e separado das demais ações. Apaga a conta e
  todos os dados do usuário (matérias, tópicos, cartões, chaves). Exigência das lojas de
  aplicativos para apps que permitem criar conta. A confirmação diz o que vai ser apagado
  ("Isto apaga para sempre sua conta, {N} matérias e {M} cartões. Não dá para desfazer.") e pede
  a senha atual; "Apagar conta" só ativa com a senha preenchida. Senha errada mostra "Senha
  incorreta." no campo, sem fechar o diálogo nem deslogar. Depois de apagar, o app volta para o
  login com o aviso "Conta apagada."

## Decisões de UX que não devem ser reabertas sem justificativa

- Nenhuma tela pede ao usuário para avaliar sua confiança/desempenho em um cartão, e nenhuma
  mostra placar, streak ou "atrasados".
- Arquivar nunca é automático nem sugerido pelo sistema — é sempre uma ação deliberada do
  usuário, disparada a partir da edição do cartão. Desarquivar também é sempre deliberado,
  mas pode ser feito direto na revisão do Arquivo (seção 7), cartão a cartão.
- Ações de gestão da matéria (editar, gerenciar cartões, apagar) e do tópico (renomear, apagar)
  ficam no menu ⋮, nunca como botão de destaque.
- Ação destrutiva (apagar matéria, apagar tópico, apagar cartão, apagar conta) sempre pede
  confirmação.
- Um nível de tópico só, e cada cartão num lugar só. Apagar um tópico devolve os cartões para a
  matéria, nunca os apaga.
- "Arquivar" se refere ao **cartão**, nunca à matéria (evitar reintroduzir essa ambiguidade
  em nomes de botão ou de endpoint).
