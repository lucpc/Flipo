# Contrato de API

Convenções: JSON em request/response. Todos os endpoints abaixo de `/api/materias`,
`/api/topicos` e `/api/cartoes` exigem autenticação (`Authorization: Bearer <token>`) e são implicitamente
escopados ao usuário autenticado — o `usuarioId` vem do token, nunca de parâmetro de URL/body,
para impedir que um usuário acesse dados de outro trocando um ID.

## Autenticação

```
POST /api/auth/registro
Body: { "nome", "email", "senha" }
201 → { "id", "nome", "email" }

POST /api/auth/login
Body: { "email", "senha" }
200 → { "token" }
```

## Usuário

```
GET /api/usuarios/me
200 → { "id", "nome", "email" }
// saudação "Olá, {nome}!" em Minhas matérias e inicial do avatar

DELETE /api/usuarios/me
Body: { "senha" }
204
// "Apagar conta" (tela Conta): apaga o usuário e, em cascata, matérias, tópicos, cartões e chaves.
// Exigência das lojas de aplicativos para apps que permitem criar conta.
// A senha atual confirma o pedido: um token válido sozinho (celular desbloqueado, token vazado)
// não basta para apagar tudo.
400 → { "mensagem" } senha ausente ou em branco
403 → { "mensagem": "Senha incorreta." } nada é apagado
```

A senha errada responde 403, não 401: no app, um 401 encerra a sessão e volta para o login, e
errar a senha ao apagar a conta não deve deslogar ninguém. O body num `DELETE` é aceito pelo
Spring e pelo `fetch` do navegador; mantém o mesmo endpoint em vez de criar um só para isso.

## Matérias

```
GET /api/materias
200 → [{ "id", "nome", "totalAtivos", "totalArquivados" }]

POST /api/materias
Body: { "nome" }
201 → { "id", "nome", "totalAtivos", "totalArquivados" }
// totais sempre 0 — matéria recém-criada ainda não tem cartões. Mesmo DTO do GET, por
// simplicidade (um único formato de matéria na API em vez de um schema reduzido só pro POST).

PATCH /api/materias/{id}
Body: { "nome" }
200 → { "id", "nome", "totalAtivos", "totalArquivados" }
// "Editar matéria" (menu ⋮ da tela da matéria) — por ora só renomeia.

DELETE /api/materias/{id}
204
```

Os totais da matéria contam todos os cartões dela, com ou sem tópico.

## Tópicos

```
GET /api/materias/{materiaId}/topicos
200 → [{ "id", "nome", "totalAtivos", "totalArquivados" }]
// em ordem de criação (mais antigo primeiro), com o id como desempate
404 → matéria inexistente ou de outro usuário

POST /api/materias/{materiaId}/topicos
Body: { "nome" }
201 → { "id", "nome", "totalAtivos", "totalArquivados" }
// nome com a mesma validação do nome da matéria
404 → matéria inexistente ou de outro usuário

PATCH /api/topicos/{id}
Body: { "nome" }
200 → { "id", "nome", "totalAtivos", "totalArquivados" }
// "Renomear tópico"

DELETE /api/topicos/{id}
204
// apaga só o tópico: os cartões dele voltam para a matéria (topicoId null), na mesma transação.
// Nenhum cartão é apagado.

// os três por id → 404 se o tópico não existe ou é de outro usuário
```

Um nível só: não há tópico dentro de tópico, e um cartão fica em um tópico no máximo.

## Cartões

```
GET /api/materias/{materiaId}/cartoes?arquivado=false&topicoId={topicoId}
// arquivado é opcional, default false (sessão de estudo). arquivado=true alimenta a revisão do Arquivo.
// topicoId é opcional: sem ele vêm os cartões da matéria toda (com e sem tópico); com ele, só os
// do tópico. topicoId de outra matéria ou de outro usuário → 404.
200 → [{ "id", "pergunta", "resposta", "origem", "arquivado", "topicoId" }]
// em ordem de criação (mais antigo primeiro), com o id como desempate. Editar, arquivar ou
// desarquivar não muda a posição do cartão.

POST /api/materias/{materiaId}/cartoes
Body: { "pergunta", "resposta", "topicoId" }
// topicoId opcional: ausente ou null = direto na matéria. Tópico de outra matéria → 404.
201 → { "id", "pergunta", "resposta", "origem": "manual", "arquivado": false, "topicoId" }

PATCH /api/cartoes/{id}
Body: { "pergunta", "resposta" }
200 → { "id", "pergunta", "resposta", "origem", "arquivado", "topicoId" }
// edição de conteúdo apenas — não altera o campo arquivado

PATCH /api/cartoes/{id}/arquivar
200 → { "id", "pergunta", "resposta", "origem", "arquivado": true, "topicoId" }

PATCH /api/cartoes/{id}/desarquivar
200 → { "id", "pergunta", "resposta", "origem", "arquivado": false, "topicoId" }

PATCH /api/cartoes/{id}/topico
Body: { "topicoId" }
// move o cartão para um tópico da mesma matéria, ou para a matéria (topicoId null; um body sem
// a chave topicoId, como {}, conta como null e também leva para a matéria). Não muda
// conteúdo, arquivado nem a posição do cartão. Tópico de outra matéria → 404.
200 → { "id", "pergunta", "resposta", "origem", "arquivado", "topicoId" }

DELETE /api/cartoes/{id}
204
```

`arquivar`/`desarquivar` são endpoints próprios, separados do `PATCH` genérico de conteúdo —
mantém a edição de texto semanticamente separada da ação de arquivar, o que facilita registrar
essas ações como eventos distintos se um histórico de atividade for adicionado no futuro. Os três
devolvem o mesmo `CartaoResponse` completo do `GET`/`POST` (em vez de um schema reduzido só pra
`arquivar`/`desarquivar`) pelo mesmo critério já adotado em `POST /api/materias`: um único formato
de recurso na API é mais simples do que um schema mínimo por endpoint. Todo `CartaoResponse` traz
`topicoId` (null quando o cartão está direto na matéria).

Mover de tópico também é um endpoint próprio, e não um campo do `PATCH` de conteúdo: num `PATCH`,
um app antigo que não manda `topicoId` teria o campo lido como null e tiraria o cartão do tópico
a cada edição de texto.

## Geração de cartões por IA

```
POST /api/materias/{materiaId}/cartoes/gerar-ia
Body: { "texto": "...", "quantidade": 10, "nivel": "definicao" }
// só JSON. O PDF não vem aqui: o app extrai o texto antes, pelo POST /api/pdf/extrair-texto
// (abaixo), e o usuário revisa e corta esse texto no campo antes de gerar.
// texto: obrigatório, não pode ser em branco, no máximo 20 000 caracteres (contados como
// unidades UTF-16, como o String.length() do Java: um emoji conta 2).
// quantidade: opcional, inteiro de 1 a 40, padrão 10. nivel: opcional, "definicao" (definição
// simples, padrão) ou "aplicacao" (aplicação/raciocínio).
// A validação vale para o valor já convertido do JSON: texto em branco ou longo demais,
// quantidade fora de 1 a 40 e nivel com outro texto → 400. A conversão do JSON é tolerante com
// formas não canônicas (ex: "quantidade": "5" ou 1.9, "nivel": 1), que podem ser aceitas
// convertidas em vez de dar 400. O app manda sempre a forma canônica: número inteiro e
// "definicao"/"aplicacao".
200 → [{ "pergunta", "resposta" }]
// não persiste nada — apenas sugestões para a tela de revisão. Pode vir com menos sugestões que
// o pedido, nunca com mais: o gerador faz menos cartões quando o texto não tem conceitos para
// tantos (no experimento da #72, 60 pedidos de um texto de ~1.500 caracteres renderam 6). O
// máximo de 40 vem do mesmo experimento: com 60, a geração de aplicação de um texto longo chegou
// a 57 s, perto do timeout de 60 s.
404 → matéria inexistente ou de outro usuário
502 → { "mensagem" } o gerador falhou ou devolveu sugestões inutilizáveis (lista vazia, pergunta
//     ou resposta em branco). Mensagem genérica, sem detalhe do provedor; dá para tentar de novo.
422 → { "mensagem" } o provedor recusou a chave do próprio usuário (BYOK); conferir na Conta
503 → { "mensagem" } nem o usuário nem o servidor têm chave de IA: a mensagem pede para
//     configurar a chave na Conta

POST /api/materias/{materiaId}/cartoes/lote
Body: { "topicoId", "cartoes": [{ "pergunta", "resposta" }] }
// topicoId opcional, vale para o lote todo: ausente ou null = direto na matéria. Tópico de outra
// matéria → 404. O gerar-ia não recebe tópico: não grava nada, e o destino só importa no lote.
// os cartões que o usuário aceitou/editou na tela de revisão: de 1 a 40 (o máximo de um
// gerar-ia), cada um com a mesma validação do POST .../cartoes. Fora disso → 400. O app chama
// o lote a cada aceite: com um cartão no "Aceitar" (ou no "Salvar" da edição), com os pendentes
// no "Aceitar pendentes".
201 → [{ "id", "pergunta", "resposta", "origem": "ia", "arquivado": false, "topicoId" }]
// na mesma ordem do body
404 → matéria inexistente ou de outro usuário
```

```
POST /api/pdf/extrair-texto
Body: multipart/form-data com o campo "arquivo" (um PDF)
// Só extrai o texto: não gera cartões, não grava nada e não guarda o arquivo (é lido em memória
// ou em arquivo temporário e descartado ao fim da requisição). Exige login, como o resto da API.
// O arquivo é reconhecido pelo conteúdo (assinatura "%PDF-"), não pelo nome nem pelo
// Content-Type enviado.
200 → { "texto", "paginas", "truncado" }
// texto: o texto do PDF na ordem das páginas, com espaços repetidos reduzidos a um e quebras de
// linha preservadas entre parágrafos, sem espaços nas pontas. No máximo 100 000 caracteres
// (unidades UTF-16): se o PDF tiver mais, vem o começo e "truncado": true. Também vem
// "truncado": true, com o texto lido até ali, quando a extração para num dos limites de trabalho
// do servidor (volume descomprimido ou tempo) depois de já ter extraído algum texto. O texto pode
// passar dos 20 000 do gerar-ia: quem corta é o usuário, no campo do app, antes de gerar.
// paginas: o número de páginas do PDF.
400 → { "mensagem" } sem o campo "arquivo", arquivo vazio, arquivo que não é PDF, PDF corrompido
//     ou protegido por senha, ou PDF pesado demais para extrair (passa dos limites de trabalho
//     antes de sair qualquer texto, ou esgota a memória ou o prazo do processo que extrai o
//     texto). A mensagem é escrita para o usuário final e diz qual é o
//     caso; o cliente pode mostrá-la como veio.
413 → { "mensagem" } arquivo acima de 10 MB (10 × 1024 × 1024 bytes)
//     O cliente deve conferir o tamanho antes de enviar: com um arquivo muito maior (acima de
//     ~32 MB, o max-swallow-size do servidor), o servidor responde 413 cedo e fecha a conexão,
//     e um cliente que ainda está enviando vê só um erro de rede.
422 → { "mensagem" } PDF sem texto selecionável (ex: digitalizado, só com imagens): não há o que
//     extrair; o usuário pode colar o texto à mão
503 → { "mensagem" } servidor ocupado: o número de extrações simultâneas é limitado, e esta
//     esperou demais por uma vaga. Dá para tentar de novo.
```

**Limites da extração de PDF.** O PDF vem de qualquer usuário cadastrado, e um arquivo pequeno
pode ser montado para descomprimir para gigabytes ou esgotar a memória do leitor de PDF. A extração
roda num processo separado do backend, com memória e prazo próprios, e tem tetos de volume
descomprimido, de tempo e de extrações simultâneas. Se o PDF esgota a memória desse processo ou
passa do prazo, só o processo é encerrado: a resposta é o 400 de PDF pesado demais, e o backend
continua atendendo as outras requisições ([#75](https://github.com/lucpc/Flipo/issues/75)). Um PDF
legítimo com uma tabela de caracteres (`ToUnicode`) gigante, de milhões de entradas, também passa do
limite de memória padrão e é recusado como pesado demais.

A separação em duas chamadas (`gerar-ia` sugere, `lote` persiste) é o que garante que a IA nunca
grava nada diretamente no banco — sempre passa pela aprovação explícita do usuário. O `gerar-ia`
não grava nada em caso algum, nem quando o gerador falha.

O `lote` é tudo ou nada: grava todos os cartões numa transação só. Se um cartão é inválido (400)
ou o banco recusa algum deles, nenhum fica gravado. O "Desfazer" de um aceite na Revisão apaga
cada cartão gravado pelo `DELETE /api/cartoes/{id}`, com os ids que o `lote` (ou o
`POST .../cartoes`) devolveu.

**Origem no `lote`:** o cliente não manda `origem`. Todo cartão do `lote` é gravado com
`origem: "ia"`, inclusive a sugestão que o usuário editou antes de aceitar, e sempre ativo; um
`origem` ou `arquivado` enviado no body é ignorado. O cartão criado à mão não passa pelo `lote`: a
Revisão da criação manual grava pelo `POST .../cartoes`, que marca `origem: "manual"`. Assim o
cliente nunca escolhe a origem, e uma Revisão nunca mistura as duas.

## Chaves de API (BYOK)

```
GET /api/usuarios/me/chaves
200 → [{ "id", "provedor" }]
// nunca devolve a chave em si, nem parte dela, só o provedor configurado

POST /api/usuarios/me/chaves
Body: { "provedor": "anthropic", "chave": "sk-ant-..." }
201 → { "id", "provedor" }
// provedor: por ora só "anthropic" (o único gerador que existe). Outros entram junto com o
// gerador deles, sem mudar este contrato.
// chave: obrigatória, sem espaços nas pontas (o servidor tira), no máximo 500 caracteres.
// Antes de gravar, o servidor testa a chave numa chamada gratuita ao provedor (listar modelos).
// Já havendo chave do mesmo provedor, a nova substitui a anterior (uma por provedor).
// A chave é criptografada antes de persistir e nunca aparece em log nem em resposta.
400 → { "mensagem" } provedor ausente ou não suportado, chave em branco ou longa demais
422 → { "mensagem": "A Anthropic recusou esta chave." } nada é gravado
502 → { "mensagem" } não deu para falar com o provedor para testar a chave; nada é gravado
503 → { "mensagem" } o servidor não tem o segredo de criptografia configurado (sem BYOK)

DELETE /api/usuarios/me/chaves/{id}
204
404 → chave inexistente ou de outro usuário
```

**Qual chave o `gerar-ia` usa:** a do próprio usuário, se ele configurou uma; senão, a do
servidor (`ANTHROPIC_API_KEY`), se houver; senão, 503 pedindo para configurar a chave na Conta.
Se o provedor recusar a chave do usuário na hora de gerar (ex: revogada), o `gerar-ia`
responde 422 dizendo para conferir a chave na Conta; não cai para a chave do servidor. "Recusar"
é o provedor responder 401, 402 ou 403. Conta sem crédito a Anthropic costuma responder com 400,
que não dá para distinguir de outros erros sem depender do texto da mensagem: nesse caso o
`gerar-ia` responde o 502 genérico.
