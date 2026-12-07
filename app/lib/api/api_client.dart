import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// URL do backend, definida por ambiente: `--dart-define=API_URL=https://...`.
/// No emulador Android, o localhost da máquina é `http://10.0.2.2:8080`.
const apiUrlPadrao = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8080',
);

class ApiException implements Exception {
  ApiException(this.status, this.mensagem, {this.doServidor = false});

  final int status;
  final String mensagem;

  /// A [mensagem] veio do backend (`{ "mensagem": "..." }`), e não do texto padrão do app.
  final bool doServidor;

  @override
  String toString() => 'ApiException($status): $mensagem';
}

/// A resposta não chegou no prazo da chamada, e a requisição foi abortada
/// (docs/04-arquitetura-tecnica.md, "Tempo limite das requisições no app").
class TempoEsgotadoException implements Exception {
  TempoEsgotadoException({required this.podeDuplicar});

  /// Repetir a chamada pode duplicar algo: ela grava, e o servidor pode ter gravado mesmo sem a
  /// resposta chegar. Falso numa chamada que não grava ou que, repetida, não tem efeito novo.
  final bool podeDuplicar;

  @override
  String toString() => 'TempoEsgotadoException(podeDuplicar: $podeDuplicar)';
}

class Materia {
  Materia({
    required this.id,
    required this.nome,
    required this.totalAtivos,
    required this.totalArquivados,
  });

  factory Materia.fromJson(Map<String, dynamic> json) => Materia(
    id: json['id'] as String,
    nome: json['nome'] as String,
    totalAtivos: json['totalAtivos'] as int,
    totalArquivados: json['totalArquivados'] as int,
  );

  final String id;
  final String nome;
  final int totalAtivos;
  final int totalArquivados;
}

/// Uma parte da matéria (docs/01-fluxos-de-usuario.md, seção 3a). Um nível só: não há tópico
/// dentro de tópico.
class Topico {
  Topico({
    required this.id,
    required this.nome,
    required this.totalAtivos,
    required this.totalArquivados,
  });

  factory Topico.fromJson(Map<String, dynamic> json) => Topico(
    id: json['id'] as String,
    nome: json['nome'] as String,
    totalAtivos: json['totalAtivos'] as int,
    totalArquivados: json['totalArquivados'] as int,
  );

  final String id;
  final String nome;
  final int totalAtivos;
  final int totalArquivados;
}

class Cartao {
  Cartao({
    required this.id,
    required this.pergunta,
    required this.resposta,
    required this.origem,
    required this.arquivado,
    this.topicoId,
  });

  factory Cartao.fromJson(Map<String, dynamic> json) => Cartao(
    id: json['id'] as String,
    pergunta: json['pergunta'] as String,
    resposta: json['resposta'] as String,
    origem: json['origem'] as String,
    arquivado: json['arquivado'] as bool,
    topicoId: json['topicoId'] as String?,
  );

  final String id;
  final String pergunta;
  final String resposta;

  /// `manual` ou `ia`.
  final String origem;
  final bool arquivado;

  /// O tópico da matéria onde o cartão está; null se está direto na matéria.
  final String? topicoId;
}

/// Nível das perguntas geradas pela IA. O nome é o valor do campo `nivel` da API.
enum NivelDeCartao {
  /// Definição simples, o padrão.
  definicao,

  /// Aplicação/raciocínio.
  aplicacao,
}

/// Pergunta e resposta ainda sem id: uma sugestão do `gerar-ia` ou um cartão do `lote`.
typedef PerguntaEResposta = ({String pergunta, String resposta});

/// O texto extraído de um PDF pelo `extrair-texto`. Com [truncado], o PDF tinha mais texto e veio
/// só o começo.
typedef TextoDoPdf = ({String texto, int paginas, bool truncado});

/// O dono da conta: a saudação e o avatar de Minhas matérias, e o topo da tela Conta.
class Usuario {
  Usuario({required this.nome, required this.email});

  factory Usuario.fromJson(Map<String, dynamic> json) =>
      Usuario(nome: json['nome'] as String, email: json['email'] as String);

  final String nome;
  final String email;
}

/// Uma chave de IA do usuário (BYOK), como a API a lista: o id e o provedor. A chave em si nunca
/// volta da API.
class ChaveDeIa {
  ChaveDeIa({required this.id, required this.provedor});

  factory ChaveDeIa.fromJson(Map<String, dynamic> json) =>
      ChaveDeIa(id: json['id'] as String, provedor: json['provedor'] as String);

  final String id;

  /// Por ora, só `anthropic`.
  final String provedor;
}

/// Client da API REST (docs/03-contrato-api.md). Guarda o JWT no armazenamento seguro do sistema
/// e o envia como `Authorization: Bearer`. Um 401 numa requisição autenticada apaga o token e
/// chama [aoExpirarSessao], para o app voltar ao login.
class ApiClient {
  ApiClient({
    http.Client? httpClient,
    this._armazenamento = const FlutterSecureStorage(),
    String baseUrl = apiUrlPadrao,
    this.aoExpirarSessao,
  }) : _http = httpClient ?? http.Client(),
       // Sem a barra final: `$baseUrl$caminho` geraria `//api/...`, que o Spring recusa.
       baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

  static const _chaveToken = 'flipo_token';

  // Prazos das requisições (docs/04-arquitetura-tecnica.md, "Tempo limite das requisições no
  // app"): o padrão, que dá tempo de o Render gratuito acordar (~1 min), o do `gerar-ia` (~2 min no
  // pior caso do servidor) e o do envio e extração do PDF.
  static const _prazoPadrao = Duration(seconds: 90);
  static const _prazoDaGeracao = Duration(seconds: 150);
  static const _prazoDoPdf = Duration(seconds: 150);

  final http.Client _http;
  final FlutterSecureStorage _armazenamento;
  final String baseUrl;
  final VoidCallback? aoExpirarSessao;

  Future<void> salvarToken(String token) =>
      _armazenamento.write(key: _chaveToken, value: token);

  Future<void> limparToken() => _armazenamento.delete(key: _chaveToken);

  Future<bool> temToken() async =>
      await _armazenamento.read(key: _chaveToken) != null;

  /// Entra com e-mail e senha e guarda o token recebido.
  Future<void> login(String email, String senha) async {
    final corpo =
        await _requisitar(
              'POST',
              '/api/auth/login',
              corpo: {'email': email, 'senha': senha},
              podeDuplicar: false,
            )
            as Map<String, dynamic>;
    await salvarToken(corpo['token'] as String);
  }

  /// Cria a conta. Não entra: o token vem só do [login].
  Future<void> registrar(String nome, String email, String senha) async {
    await _requisitar(
      'POST',
      '/api/auth/registro',
      corpo: {'nome': nome, 'email': email, 'senha': senha},
      podeDuplicar: false,
    );
  }

  /// O usuário dono do token salvo.
  Future<Usuario> buscarUsuarioAtual() async => Usuario.fromJson(
    await _requisitar('GET', '/api/usuarios/me', podeDuplicar: false)
        as Map<String, dynamic>,
  );

  /// Apaga a conta e todos os dados dela. A [senha] atual confirma o pedido: errada, vem um 403
  /// ("Senha incorreta."), que não expira a sessão. Não apaga o token salvo: isso fica com quem
  /// chamou, como no "Sair".
  Future<void> apagarConta(String senha) async {
    await _requisitar(
      'DELETE',
      '/api/usuarios/me',
      corpo: {'senha': senha},
      podeDuplicar: true,
    );
  }

  /// As chaves de IA do usuário: só o id e o provedor de cada uma.
  Future<List<ChaveDeIa>> listarChaves() async {
    final corpo =
        await _requisitar('GET', '/api/usuarios/me/chaves', podeDuplicar: false)
            as List<dynamic>;
    return corpo
        .map((json) => ChaveDeIa.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// Guarda a [chave] da Anthropic do usuário, no lugar da que houver. O servidor a testa na
  /// Anthropic antes de gravar, o que pode levar alguns segundos; recusada, vem um 422 e nada é
  /// gravado. A chave só vai no corpo da requisição: o client não a guarda, e nenhum erro a cita.
  Future<ChaveDeIa> salvarChave(String chave) async => ChaveDeIa.fromJson(
    await _requisitar(
          'POST',
          '/api/usuarios/me/chaves',
          corpo: {'provedor': 'anthropic', 'chave': chave},
          podeDuplicar: false,
        )
        as Map<String, dynamic>,
  );

  /// Remove a chave de IA [id]: a geração volta a usar a chave do servidor, se ele tiver uma.
  Future<void> removerChave(String id) async {
    await _requisitar(
      'DELETE',
      '/api/usuarios/me/chaves/${Uri.encodeComponent(id)}',
      podeDuplicar: true,
    );
  }

  Future<List<Materia>> listarMaterias() async {
    final corpo =
        await _requisitar('GET', '/api/materias', podeDuplicar: false)
            as List<dynamic>;
    return corpo
        .map((json) => Materia.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  Future<Materia> criarMateria(String nome) async => Materia.fromJson(
    await _requisitar(
          'POST',
          '/api/materias',
          corpo: {'nome': nome},
          podeDuplicar: true,
        )
        as Map<String, dynamic>,
  );

  /// Devolve a matéria renomeada, com os totais atuais.
  Future<Materia> renomearMateria(String id, String nome) async =>
      Materia.fromJson(
        await _requisitar(
              'PATCH',
              '/api/materias/${Uri.encodeComponent(id)}',
              corpo: {'nome': nome},
              podeDuplicar: true,
            )
            as Map<String, dynamic>,
      );

  /// Apaga a matéria e, com ela, todos os seus cartões.
  Future<void> apagarMateria(String id) async {
    await _requisitar(
      'DELETE',
      '/api/materias/${Uri.encodeComponent(id)}',
      podeDuplicar: true,
    );
  }

  /// Os tópicos da matéria, em ordem de criação, com os totais de cada um.
  Future<List<Topico>> listarTopicos(String materiaId) async {
    final corpo =
        await _requisitar(
              'GET',
              '/api/materias/${Uri.encodeComponent(materiaId)}/topicos',
              podeDuplicar: false,
            )
            as List<dynamic>;
    return corpo
        .map((json) => Topico.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  Future<Topico> criarTopico(String materiaId, String nome) async =>
      Topico.fromJson(
        await _requisitar(
              'POST',
              '/api/materias/${Uri.encodeComponent(materiaId)}/topicos',
              corpo: {'nome': nome},
              podeDuplicar: true,
            )
            as Map<String, dynamic>,
      );

  /// Devolve o tópico renomeado, com os totais atuais.
  Future<Topico> renomearTopico(String id, String nome) async =>
      Topico.fromJson(
        await _requisitar(
              'PATCH',
              '/api/topicos/${Uri.encodeComponent(id)}',
              corpo: {'nome': nome},
              podeDuplicar: true,
            )
            as Map<String, dynamic>,
      );

  /// Apaga só o tópico: os cartões dele voltam para a matéria. Nenhum cartão é apagado.
  Future<void> apagarTopico(String id) async {
    await _requisitar(
      'DELETE',
      '/api/topicos/${Uri.encodeComponent(id)}',
      podeDuplicar: true,
    );
  }

  /// Cria um cartão manual, ativo, na matéria ou, com [topicoId], num tópico dela.
  Future<Cartao> criarCartao(
    String materiaId,
    String pergunta,
    String resposta, {
    String? topicoId,
  }) async => Cartao.fromJson(
    await _requisitar(
          'POST',
          '/api/materias/$materiaId/cartoes',
          corpo: {
            'pergunta': pergunta,
            'resposta': resposta,
            'topicoId': ?topicoId,
          },
          podeDuplicar: true,
        )
        as Map<String, dynamic>,
  );

  /// Sugestões de cartões geradas pela IA a partir do [texto]. Não grava nada: o que o usuário
  /// aceitar na Revisão vai depois para o [criarCartoesEmLote]. Pode vir com menos sugestões que
  /// a [quantidade], nunca com mais. Leva de segundos a cerca de dois minutos.
  Future<List<PerguntaEResposta>> gerarIa(
    String materiaId,
    String texto,
    int quantidade,
    NivelDeCartao nivel,
  ) async {
    final corpo =
        await _requisitar(
              'POST',
              '/api/materias/${Uri.encodeComponent(materiaId)}/cartoes/gerar-ia',
              corpo: {
                'texto': texto,
                'quantidade': quantidade,
                'nivel': nivel.name,
              },
              podeDuplicar: false,
              prazo: _prazoDaGeracao,
            )
            as List<dynamic>;
    return [
      for (final json in corpo.cast<Map<String, dynamic>>())
        (
          pergunta: json['pergunta'] as String,
          resposta: json['resposta'] as String,
        ),
    ];
  }

  /// Grava os [cartoes] aceitos na Revisão da IA, todos ou nenhum, na matéria ou, com
  /// [topicoId], num tópico dela. O backend os marca com `origem: "ia"` e ativos, e os devolve na
  /// mesma ordem.
  Future<List<Cartao>> criarCartoesEmLote(
    String materiaId,
    List<PerguntaEResposta> cartoes, {
    String? topicoId,
  }) async {
    final corpo =
        await _requisitar(
              'POST',
              '/api/materias/${Uri.encodeComponent(materiaId)}/cartoes/lote',
              corpo: {
                'topicoId': ?topicoId,
                'cartoes': [
                  for (final c in cartoes)
                    {'pergunta': c.pergunta, 'resposta': c.resposta},
                ],
              },
              podeDuplicar: true,
            )
            as List<dynamic>;
    return corpo
        .map((json) => Cartao.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// Extrai o texto do PDF ([bytes]), para o usuário revisar e cortar no campo do Gerar com IA.
  /// Não gera cartões nem grava nada. O backend reconhece o PDF pelo conteúdo, não pelo nome.
  Future<TextoDoPdf> extrairTextoDePdf(
    List<int> bytes,
    String nomeDoArquivo,
  ) async {
    http.BaseRequest criar(Future<void> abortar) {
      final requisicao = http.AbortableMultipartRequest(
        'POST',
        Uri.parse('$baseUrl/api/pdf/extrair-texto'),
        abortTrigger: abortar,
      );
      requisicao.files.add(
        http.MultipartFile.fromBytes('arquivo', bytes, filename: nomeDoArquivo),
      );
      return requisicao;
    }

    final corpo =
        await _enviar(criar, podeDuplicar: false, prazo: _prazoDoPdf)
            as Map<String, dynamic>;
    return (
      texto: corpo['texto'] as String,
      paginas: corpo['paginas'] as int,
      truncado: corpo['truncado'] as bool,
    );
  }

  /// Os cartões ativos da matéria (sessão de estudo) ou, com [arquivados], os do Arquivo. Sem
  /// [topicoId], vêm os da matéria toda, com e sem tópico; com ele, só os do tópico.
  Future<List<Cartao>> listarCartoes(
    String materiaId, {
    bool arquivados = false,
    String? topicoId,
  }) async {
    final filtroDoTopico = topicoId == null
        ? ''
        : '&topicoId=${Uri.encodeQueryComponent(topicoId)}';
    final corpo =
        await _requisitar(
              'GET',
              '/api/materias/${Uri.encodeComponent(materiaId)}/cartoes'
                  '?arquivado=$arquivados$filtroDoTopico',
              podeDuplicar: false,
            )
            as List<dynamic>;
    return corpo
        .map((json) => Cartao.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// Troca a pergunta e a resposta. Não mexe em `arquivado`.
  Future<Cartao> editarCartao(
    String id,
    String pergunta,
    String resposta,
  ) async => Cartao.fromJson(
    await _requisitar(
          'PATCH',
          '/api/cartoes/${Uri.encodeComponent(id)}',
          corpo: {'pergunta': pergunta, 'resposta': resposta},
          podeDuplicar: true,
        )
        as Map<String, dynamic>,
  );

  /// Leva o cartão para o tópico [topicoId], da mesma matéria, ou, com null, direto para a
  /// matéria. Não muda o conteúdo nem o estado de arquivado.
  Future<Cartao> moverCartao(String id, String? topicoId) async =>
      Cartao.fromJson(
        await _requisitar(
              'PATCH',
              '/api/cartoes/${Uri.encodeComponent(id)}/topico',
              corpo: {'topicoId': topicoId},
              podeDuplicar: true,
            )
            as Map<String, dynamic>,
      );

  /// Tira o cartão do estudo e o põe no Arquivo. Só por ação deliberada do usuário, na edição do
  /// cartão: nunca automaticamente, nem durante o estudo.
  Future<Cartao> arquivarCartao(String id) async => Cartao.fromJson(
    await _requisitar(
          'PATCH',
          '/api/cartoes/${Uri.encodeComponent(id)}/arquivar',
          podeDuplicar: true,
        )
        as Map<String, dynamic>,
  );

  /// Devolve o cartão aos ativos.
  Future<Cartao> desarquivarCartao(String id) async => Cartao.fromJson(
    await _requisitar(
          'PATCH',
          '/api/cartoes/${Uri.encodeComponent(id)}/desarquivar',
          podeDuplicar: true,
        )
        as Map<String, dynamic>,
  );

  /// Apaga o cartão de vez.
  Future<void> excluirCartao(String id) async {
    await _requisitar(
      'DELETE',
      '/api/cartoes/${Uri.encodeComponent(id)}',
      podeDuplicar: true,
    );
  }

  /// [podeDuplicar] diz se repetir a chamada pode duplicar algo, o que muda a mensagem quando o
  /// prazo estoura. Não vale pelo método HTTP: o login e o `gerar-ia` são POSTs que não gravam, e
  /// criar a conta e salvar a chave gravam, mas repetidos não têm efeito novo.
  Future<Object?> _requisitar(
    String metodo,
    String caminho, {
    Object? corpo,
    required bool podeDuplicar,
    Duration prazo = _prazoPadrao,
  }) => _enviar(
    (abortar) {
      final requisicao = http.AbortableRequest(
        metodo,
        Uri.parse('$baseUrl$caminho'),
        abortTrigger: abortar,
      );
      if (corpo != null) {
        requisicao.headers['Content-Type'] = 'application/json';
        requisicao.body = jsonEncode(corpo);
      }
      return requisicao;
    },
    podeDuplicar: podeDuplicar,
    prazo: prazo,
  );

  /// Envia a requisição de [criar] com o token salvo e trata a resposta: um 401 expira a sessão,
  /// outro status fora de 2xx vira [ApiException], e o corpo vem decodificado do JSON. Se a
  /// resposta, com o corpo todo, não chega em [prazo], a requisição é abortada (o futuro passado a
  /// [criar] completa) e vem [TempoEsgotadoException]; o que chegar depois é descartado, sem mexer
  /// na sessão.
  Future<Object?> _enviar(
    http.BaseRequest Function(Future<void> abortar) criar, {
    required bool podeDuplicar,
    required Duration prazo,
  }) async {
    final token = await _armazenamento.read(key: _chaveToken);
    final abortar = Completer<void>();
    final requisicao = criar(abortar.future);
    if (token != null) {
      requisicao.headers['Authorization'] = 'Bearer $token';
    }

    final resposta = await _http
        .send(requisicao)
        .then(http.Response.fromStream)
        .timeout(
          prazo,
          onTimeout: () {
            // O client aborta a requisição se puder (o IOClient, só depois de a conexão abrir);
            // o erro do aborto, ou uma resposta que chegue mesmo assim, fica com o `timeout`, que
            // a descarta.
            abortar.complete();
            throw TempoEsgotadoException(podeDuplicar: podeDuplicar);
          },
        );
    final texto = resposta.body;

    // Sem token enviado (ex.: login com senha errada) não havia sessão para expirar. Se o token
    // salvo mudou enquanto a requisição voltava (novo login, ou outro 401 já tratou), o 401 é de
    // uma sessão que não existe mais e não mexe na atual.
    if (resposta.statusCode == 401 &&
        token != null &&
        await _armazenamento.read(key: _chaveToken) == token) {
      await limparToken();
      aoExpirarSessao?.call();
    }
    if (resposta.statusCode < 200 || resposta.statusCode >= 300) {
      final doServidor = _mensagemDoServidor(texto);
      throw ApiException(
        resposta.statusCode,
        doServidor ?? _mensagemPadrao(resposta.statusCode),
        doServidor: doServidor != null,
      );
    }
    return texto.isEmpty ? null : jsonDecode(texto);
  }

  // Mesmo formato do GlobalExceptionHandler do backend: `{ "mensagem": "..." }`. O 401 do filtro
  // de JWT vem sem esse campo, daí o texto padrão.
  String? _mensagemDoServidor(String texto) {
    try {
      final corpo = jsonDecode(texto);
      if (corpo is Map && corpo['mensagem'] is String) {
        return corpo['mensagem'] as String;
      }
    } on FormatException {
      // corpo vazio ou não-JSON
    }
    return null;
  }

  String _mensagemPadrao(int status) => status == 401
      ? 'Sessão expirada. Faça login novamente.'
      : 'Falha na requisição (status $status).';
}
