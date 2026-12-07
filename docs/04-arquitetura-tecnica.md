# Arquitetura técnica

## Stack

| Camada | Escolha | Motivo |
|---|---|---|
| Backend | Java 21 + Spring Boot | Alinhado com a experiência prévia do desenvolvedor (Java/Spring) |
| Persistência | Spring Data JPA + Hibernate | Mapeamento direto das entidades de `02-modelo-de-dados.md` |
| Autenticação | Spring Security + JWT | Protege endpoints; escopa dados por usuário via token |
| Validação | Bean Validation (`@NotBlank`, `@Size`, etc.) nos DTOs | |
| Banco de dados | PostgreSQL | Relacional, modela bem `Usuario → Materia → Cartao` |
| Hospedagem do banco | Neon (Postgres gerenciado) | Free tier, sem manter servidor e sem prazo de validade |
| App (frontend) | Flutter (Dart), um único código para Android, iOS e web | Publicar nas lojas de aplicativos atrai mais usuários; um código só evita implementar cada tela duas vezes |
| Deploy backend | Render (Docker, `render.yaml`) | Deploy direto do GitHub; o plano gratuito dorme sem uso e leva cerca de 1 min para acordar |
| Distribuição do app | Google Play e App Store; versão web (build web do Flutter) no GitHub Pages (`deploy-web.yml`), em https://lucpc.github.io/Flipo/ | O build e a publicação para iOS exigem macOS — feitos em CI na nuvem (runner macOS do GitHub Actions ou Codemagic), já que o desenvolvimento é em Linux |
| Testes do app | `flutter test` (testes de widget) | Priorizar a lógica de interação: sessão de estudo, Arquivo, tela de revisão |
| Testes backend | JUnit 5 + Mockito | Priorizar testes da camada de serviço (regras de arquivar/gerar-ia) |
| Migrations | Flyway | Versionadas, em vez de `ddl-auto: update` em produção |

O app Flutter substituiu um primeiro frontend em React + Vite + TypeScript, aposentado quando o
produto passou a mirar as lojas de aplicativos. O backend não mudou: a API REST com JWT atende o
app em qualquer plataforma.

**Rust foi cogitado e descartado** para um microsserviço de pré-processamento de texto — decisão
do dono do produto, não reabrir sem justificativa nova.

## Estratégia de IA

### Abstração de geração de cartões

Toda chamada de geração de cartões passa por uma interface, nunca é chamada diretamente pelos
controllers ou serviços de negócio:

```java
public interface GeradorDeCartoes {
    List<CartaoSugerido> gerar(String texto, int quantidade, NivelCartao nivel);
}
```

Isso permite trocar a implementação por configuração/perfil Spring, sem alterar nenhuma outra
parte do sistema.

### Fase de concepção (API estabelecida)

Para validar o fluxo completo (colar texto → gerar → revisar → salvar) rapidamente, sem perder
tempo depurando saída malformada de modelo pequeno, a primeira implementação usa uma API já
estabelecida, em camada barata:

- **Anthropic** (ex: Claude Haiku) e/ou **Gemini** (ex: Gemini Flash) — saída estruturada em JSON
  confiável, latência baixa. Custo por chamada é irrelevante no volume de desenvolvimento.

`GeradorAnthropic` (e, se usado, `GeradorGemini`) `implements GeradorDeCartoes` — chamada sempre
feita a partir do backend (nunca do cliente, para não expor a chave), solicitando saída
estruturada em JSON. Essa mesma implementação cobre também a cota padrão em produção — não há uma
implementação de "fase de produção" separada a escrever depois.

**Como ligar o `GeradorAnthropic`:** definir variáveis de ambiente no processo do backend.

| Variável | Obrigatória | Padrão | Efeito |
|---|---|---|---|
| `ANTHROPIC_API_KEY` | não | vazia | Chave do servidor (cota padrão). Vazia ou ausente, só gera quem configurou a própria chave (BYOK); quem não configurou recebe 503 no `gerar-ia` |
| `FLIPO_CHAVES_SEGREDO` | sim, para BYOK | vazia | Segredo de 32 bytes em Base64 que criptografa as chaves dos usuários (AES-256-GCM). Vazio, o BYOK fica desligado: `POST /usuarios/me/chaves` responde 503. Trocar ou perder o segredo torna ilegíveis as chaves já gravadas: elas passam a ser tratadas como ausentes e o usuário precisa configurar de novo |
| `ANTHROPIC_MODEL` | não | `claude-haiku-5-5` | Id do modelo usado na geração |

As variáveis alimentam `flipo.ia.anthropic.api-key` e `flipo.ia.anthropic.modelo`
(`application.properties`). A chave é lida só dessa propriedade: o cliente do SDK não procura
credenciais no ambiente por conta própria. Ela não aparece em log, resposta nem mensagem de erro.
Os testes fixam a chave vazia (`src/test/resources/config/application.properties`), então rodam
sem chamar a API mesmo com `ANTHROPIC_API_KEY` exportada.

A chamada usa saída estruturada (JSON schema derivado do record de resposta), timeout de 60 s e
uma retentativa (o SDK repete também em timeout), então o pior caso do `gerar-ia` é ~2 min antes do
502. O log do SDK fica desligado (`ANTHROPIC_LOG` é ignorado), porque em `debug` ele registraria o
texto do usuário; as falhas são registradas pelo gerador com mensagem sem chave nem texto. Recusa do modelo, corte por `max_tokens`, JSON fora do formato
ou erro HTTP viram 502 no `gerar-ia`. As instruções fixas vão no `system`; nível, quantidade e
texto vão na mensagem do usuário, com o texto entre `<texto>` e `</texto>`.

### Redução de custo (depois de validado, opcional)

Uma vez o fluxo validado, avaliar mover a cota padrão (não-BYOK) para uma opção gratuita ou de
baixíssimo custo, se o volume de uso justificar:

- **Ollama + modelo local** (Llama 3.1/3.2, Mistral, Gemma 2) — roda na própria máquina, custo
  zero, mas exige hospedar o modelo e tem qualidade/confiabilidade de JSON inferiores a uma API
  estabelecida.
- **Groq API** — serve modelos open-source (Llama, Mixtral) com camada gratuita generosa e baixa
  latência, sem exigir hardware local.

Modelos menores são menos confiáveis para devolver JSON bem formado — se essa fase for adotada, a
camada de parsing precisa ficar tolerante a erro (ex: nova tentativa em caso de JSON malformado).
Isso não é necessário enquanto a cota padrão usa Anthropic/Gemini.

### BYOK (bring your own key)

Para não deixar o custo de produção recair sobre o desenvolvedor indefinidamente, o app suporta
que cada usuário configure sua própria chave de API (tabela `ChaveApi`, ver
`02-modelo-de-dados.md`). Quando uma chave de usuário está configurada, ela é usada nas chamadas
daquele usuário; caso contrário, cai para a cota padrão (Anthropic/Gemini em camada barata, ou o
gerador de baixo custo da fase de redução de custo, se essa fase já tiver sido adotada).

Por ora o único provedor é a Anthropic. Chaves nunca são armazenadas em texto puro: são
criptografadas com AES-256-GCM (IV aleatório por chave, segredo em `FLIPO_CHAVES_SEGREDO`, fora do
banco) antes de persistir, testadas no provedor antes de gravar, nunca aparecem em log e nunca são
retornadas pela API (ver contrato em `03-contrato-api.md`, endpoint `GET /usuarios/me/chaves`
devolve só o provedor, nunca a chave).

## Segurança

- JWT em todos os endpoints exceto `/api/auth/*`.
- Toda consulta a `Materia`/`Cartao` filtra implicitamente por `usuario_id` extraído do token —
  nunca confiar em um ID de matéria/cartão vindo do path sem checar que pertence ao usuário
  autenticado.
- Chaves de API de terceiros criptografadas em repouso.
- Senha armazenada como hash (ex: BCrypt via Spring Security), nunca em texto puro.
- No app, o JWT fica em armazenamento seguro do sistema (`flutter_secure_storage`: Keychain no
  iOS, Keystore no Android), nunca em preferências comuns.
- Apagar a conta apaga de fato todos os dados do usuário, inclusive as chaves de API.
- CORS liberado só para as origens da configuração (`flipo.cors.allowed-origin-patterns`, variável
  de ambiente `CORS_ALLOWED_ORIGIN_PATTERNS`): `http://localhost:[*]` em desenvolvimento (`[*]`
  aceita qualquer porta, mas não origens parecidas como `http://localhost:1@evil.com`) e, em
  produção, o domínio exato do deploy web do app. Nunca um curinga como `https://*.vercel.app`,
  que aceitaria qualquer site hospedado na Vercel. Sem `allowCredentials`, porque o JWT vai no
  cabeçalho.

## Tempo limite das requisições no app

Numa conexão móvel que cai sem fechar o socket, uma requisição sem prazo fica pendurada por
minutos, e as telas que travam o voltar enquanto salvam deixam o usuário preso. Por isso toda
requisição do `ApiClient` tem um prazo e, ao estourar, é abortada (o `http` aborta a conexão se
ela já tiver aberto; de todo jeito, uma resposta atrasada é descartada e não mexe na sessão):

| Chamada | Prazo | Por quê |
|---|---|---|
| padrão (todas as outras) | 90 s | as operações são curtas, mas o plano gratuito do Render dorme sem uso e leva ~1 min para acordar (ver Stack): com um prazo menor, a primeira requisição depois de um tempo parado sempre falharia |
| `gerar-ia` | 150 s | o pior caso no servidor é ~2 min (60 s de timeout + uma retentativa, ver acima) |
| `pdf/extrair-texto` | 150 s | no Render, até 15 s esperando a vaga de extração + até 60 s de extração, e o resto para enviar até 10 MB numa conexão lenta |

A mensagem depende de repetir a chamada poder duplicar algo. Numa chamada que não grava (leituras,
login, `gerar-ia`, extrair texto) ou que pode ser repetida sem efeito novo (criar conta: a segunda
tentativa diz que o e-mail já está cadastrado; salvar a chave de IA: substitui a anterior): "O
servidor demorou para responder. Tente de novo." Nas demais escritas, o servidor pode ter gravado
mesmo sem a resposta chegar, e repetir criaria duplicatas (ex: aceitar duas vezes o mesmo cartão na
revisão): "O servidor demorou para responder. Confira se a alteração foi salva antes de tentar de
novo."

## Extração de PDF em processo separado

O `POST /api/pdf/extrair-texto` não lê o PDF no processo do backend. Para cada PDF, o backend abre
um processo Java filho (`ProcessoDeExtracaoPdf`), manda o arquivo pela entrada padrão e recebe o
texto pela saída padrão. Um PDF montado para esgotar a memória do PDFBox derruba só esse processo, e
o usuário recebe 400. O filho usa o mesmo `java` do backend, não herda nenhuma variável de ambiente
(onde ficam a chave da Anthropic, a senha do banco e o segredo do JWT) nem propriedade, exceto a
pasta temporária, e não abre o contexto do Spring. No Linux, o filho é o primeiro que o kernel
encerra se a máquina ficar sem memória (`oom_score_adj` 1000); encerrado assim, o PDF também é
recusado como pesado demais.

| Propriedade | Padrão | Efeito |
|---|---|---|
| `flipo.pdf.processo.heap` | `256m` | Heap máximo do filho. Passou dele, o filho sai e o PDF é recusado como pesado demais |
| `flipo.pdf.extracao.prazo` | `10s` | Tempo máximo da extração dentro do filho. Passou dele, volta o texto lido até ali, marcado como truncado |
| `flipo.pdf.processo.prazo` | `15s` | Tempo máximo do filho (partida, extração e folga); precisa ser pelo menos o prazo da extração mais 2 s. Passou dele, é encerrado à força |
| `flipo.pdf.vagas` | `2` | Filhos ao mesmo tempo. Quem espera mais de 15 s por uma vaga recebe 503 |

**Custo:** cada PDF paga a partida de uma JVM, uns 0,4 s com o jar extraído e 0,6 s com o jar
executável (`java -jar`), medidos com um PDF pequeno.

**Memória:** cada filho ocupa até o heap dele mais uns 60 MB da própria JVM (medido: ~315 MB com
heap de 256 MB, de 100 a 150 MB com um PDF comum). A RAM do plano precisa cobrir a memória do
backend mais vagas × (heap do filho + 60 MB): com os padrões, até ~640 MB só para as extrações. Num
plano menor, reduzir as vagas ou o heap do filho, e fixar o heap do backend (`-Xmx`), que sem isso a
JVM calcula pela RAM da máquina.

**Deploy (Render, `backend/Dockerfile`):** a imagem precisa de uma JRE completa,
com o `java` em `bin/`, porque o backend abre o filho com ele. Funciona com o jar executável e com o
jar extraído (`java -Djarmode=tools -jar backend.jar extract`, o layout recomendado para Docker),
que parte mais rápido. O `Dockerfile` usa o jar extraído. No plano gratuito do Render (512 MB), o
`render.yaml` fixa o heap do backend em 256 MB e deixa uma vaga de extração com heap de 128 MB no
filho: medido com limite de 512 MB, o contêiner ficou em ~315 MB extraindo um PDF de 32 páginas.
O plano também tem só 0,1 de CPU, e os prazos contam tempo de relógio: lá, a extração e o processo
filho têm 45 s e 60 s, contra os 10 s e 15 s do padrão. O backend redeploya só quando `backend/` muda
(`buildFilter`).

Variáveis do serviço no Render: `SPRING_DATASOURCE_URL` (`jdbc:postgresql://<host>/<banco>?sslmode=require`),
`SPRING_DATASOURCE_USERNAME`, `SPRING_DATASOURCE_PASSWORD`, `ANTHROPIC_API_KEY`, e `JWT_SECRET` e
`FLIPO_CHAVES_SEGREDO` (gerados pelo Render; o segundo nunca pode ser regenerado, ou as chaves de IA
dos usuários ficam ilegíveis), além de `CORS_ALLOWED_ORIGIN_PATTERNS=https://lucpc.github.io`. O build web lê o endereço
do backend da variável de repositório `API_URL` do GitHub, e o GitHub Pages precisa estar com a
origem "GitHub Actions" (Settings > Pages). O backend não limita o uso da IA por
usuário (Épico 7): com a chave do servidor exposta num endereço público, o limite de gastos fica no
console da Anthropic.
