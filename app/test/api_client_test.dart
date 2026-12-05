import 'dart:convert';

import 'package:flipo/api/api_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const armazenamento = FlutterSecureStorage();
  late List<http.Request> requisicoes;
  late int sessoesExpiradas;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    requisicoes = [];
    sessoesExpiradas = 0;
  });

  ApiClient clientRespondendo(int status, String corpo) => ApiClient(
    baseUrl: 'http://api.teste',
    aoExpirarSessao: () => sessoesExpiradas++,
    httpClient: MockClient((requisicao) async {
      requisicoes.add(requisicao);
      return http.Response.bytes(
        utf8.encode(corpo),
        status,
        headers: {'content-type': 'application/json'},
      );
    }),
  );

  test('envia o token salvo como Bearer e lê as matérias', () async {
    final api = clientRespondendo(
      200,
      '[{"id":"m1","nome":"Redes de Computação","totalAtivos":6,"totalArquivados":2}]',
    );
    await api.salvarToken('jwt-123');

    final materias = await api.listarMaterias();

    expect(requisicoes.single.url.toString(), 'http://api.teste/api/materias');
    expect(requisicoes.single.headers['Authorization'], 'Bearer jwt-123');
    expect(materias.single.nome, 'Redes de Computação');
    expect(materias.single.totalAtivos, 6);
    expect(materias.single.totalArquivados, 2);
  });

  test(
    'lista os cartões ativos por padrão, e os arquivados quando pedido',
    () async {
      final api = clientRespondendo(
        200,
        '[{"id":"c1","pergunta":"O que é TCP?","resposta":"Um protocolo",'
        '"origem":"ia","arquivado":false}]',
      );

      final cartoes = await api.listarCartoes('m1');
      await api.listarCartoes('m1', arquivados: true);

      expect(
        requisicoes[0].url.toString(),
        'http://api.teste/api/materias/m1/cartoes?arquivado=false',
      );
      expect(
        requisicoes[1].url.toString(),
        'http://api.teste/api/materias/m1/cartoes?arquivado=true',
      );
      final cartao = cartoes.single;
      expect(cartao.id, 'c1');
      expect(cartao.pergunta, 'O que é TCP?');
      expect(cartao.resposta, 'Um protocolo');
      expect(cartao.origem, 'ia');
      expect(cartao.arquivado, isFalse);
    },
  );

  test('edita, arquiva, desarquiva e exclui o cartão pelo id, codificado no '
      'caminho', () async {
    final api = clientRespondendo(
      200,
      '{"id":"c/1","pergunta":"O que é NAT?","resposta":"Tradução",'
      '"origem":"manual","arquivado":true}',
    );

    final editado = await api.editarCartao('c/1', 'O que é NAT?', 'Tradução');
    final arquivado = await api.arquivarCartao('c/1');
    await api.desarquivarCartao('c/1');
    await api.excluirCartao('c/1');

    expect(
      [for (final r in requisicoes) '${r.method} ${r.url}'],
      [
        'PATCH http://api.teste/api/cartoes/c%2F1',
        'PATCH http://api.teste/api/cartoes/c%2F1/arquivar',
        'PATCH http://api.teste/api/cartoes/c%2F1/desarquivar',
        'DELETE http://api.teste/api/cartoes/c%2F1',
      ],
    );
    expect(jsonDecode(requisicoes.first.body), {
      'pergunta': 'O que é NAT?',
      'resposta': 'Tradução',
    });
    expect(requisicoes.skip(1).map((r) => r.body), everyElement(isEmpty));
    expect(editado.pergunta, 'O que é NAT?');
    expect(arquivado.arquivado, isTrue);
  });

  test('gerar-ia envia texto, quantidade inteira e nível canônico, e lê as '
      'sugestões', () async {
    final api = clientRespondendo(
      200,
      '[{"pergunta":"O que é TCP?","resposta":"Um protocolo"},'
      '{"pergunta":"O que é UDP?","resposta":"Outro protocolo"}]',
    );

    final sugestoes = await api.gerarIa(
      'm/1',
      'Texto sobre transporte.',
      12,
      NivelDeCartao.aplicacao,
    );
    await api.gerarIa('m/1', 'Outro texto.', 10, NivelDeCartao.definicao);

    expect(requisicoes[0].method, 'POST');
    expect(
      requisicoes[0].url.toString(),
      'http://api.teste/api/materias/m%2F1/cartoes/gerar-ia',
    );
    expect(
      requisicoes[0].headers['Content-Type'],
      startsWith('application/json'),
    );
    expect(jsonDecode(requisicoes[0].body), {
      'texto': 'Texto sobre transporte.',
      'quantidade': 12,
      'nivel': 'aplicacao',
    });
    expect(jsonDecode(requisicoes[1].body), {
      'texto': 'Outro texto.',
      'quantidade': 10,
      'nivel': 'definicao',
    });
    expect(sugestoes, [
      (pergunta: 'O que é TCP?', resposta: 'Um protocolo'),
      (pergunta: 'O que é UDP?', resposta: 'Outro protocolo'),
    ]);
  });

  test('gerar-ia com 502 lança o erro com o status', () async {
    final api = clientRespondendo(502, '{"mensagem":"Falha ao gerar."}');

    await expectLater(
      api.gerarIa('m1', 'Texto.', 10, NivelDeCartao.definicao),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)),
    );
  });

  test('lote envia só pergunta e resposta de cada cartão, na ordem, e lê os '
      'gravados', () async {
    final api = clientRespondendo(
      201,
      '[{"id":"c1","pergunta":"O que é TCP?","resposta":"Um protocolo",'
      '"origem":"ia","arquivado":false},'
      '{"id":"c2","pergunta":"O que é UDP?","resposta":"Outro",'
      '"origem":"ia","arquivado":false}]',
    );

    final cartoes = await api.criarCartoesEmLote('m/1', [
      (pergunta: 'O que é TCP?', resposta: 'Um protocolo'),
      (pergunta: 'O que é UDP?', resposta: 'Outro'),
    ]);

    expect(requisicoes.single.method, 'POST');
    expect(
      requisicoes.single.url.toString(),
      'http://api.teste/api/materias/m%2F1/cartoes/lote',
    );
    expect(jsonDecode(requisicoes.single.body), {
      'cartoes': [
        {'pergunta': 'O que é TCP?', 'resposta': 'Um protocolo'},
        {'pergunta': 'O que é UDP?', 'resposta': 'Outro'},
      ],
    });
    expect([for (final c in cartoes) c.id], ['c1', 'c2']);
    expect(cartoes.every((c) => c.origem == 'ia' && !c.arquivado), isTrue);
  });

  test('lista, cria, renomeia e apaga tópicos, com os ids codificados no '
      'caminho', () async {
    final api = clientRespondendo(
      200,
      '{"id":"t/1","nome":"Scrum","totalAtivos":3,"totalArquivados":1}',
    );

    final criado = await api.criarTopico('m/1', 'Scrum');
    final renomeado = await api.renomearTopico('t/1', 'XP');
    await api.apagarTopico('t/1');

    expect(
      [for (final r in requisicoes) '${r.method} ${r.url}'],
      [
        'POST http://api.teste/api/materias/m%2F1/topicos',
        'PATCH http://api.teste/api/topicos/t%2F1',
        'DELETE http://api.teste/api/topicos/t%2F1',
      ],
    );
    expect(jsonDecode(requisicoes[0].body), {'nome': 'Scrum'});
    expect(jsonDecode(requisicoes[1].body), {'nome': 'XP'});
    expect(requisicoes[2].body, isEmpty);
    expect(criado.id, 't/1');
    expect(criado.nome, 'Scrum');
    expect(criado.totalAtivos, 3);
    expect(criado.totalArquivados, 1);
    expect(renomeado.nome, 'Scrum');
  });

  test('lista os tópicos da matéria em ordem', () async {
    final api = clientRespondendo(
      200,
      '[{"id":"t1","nome":"RUP","totalAtivos":2,"totalArquivados":0},'
      '{"id":"t2","nome":"XP","totalAtivos":0,"totalArquivados":1}]',
    );

    final topicos = await api.listarTopicos('m/1');

    expect(
      requisicoes.single.url.toString(),
      'http://api.teste/api/materias/m%2F1/topicos',
    );
    expect(requisicoes.single.method, 'GET');
    expect([for (final t in topicos) t.nome], ['RUP', 'XP']);
    expect(topicos[1].totalArquivados, 1);
  });

  test('o cartão traz o topicoId, null quando está direto na matéria', () {
    Cartao ler(String topico) => Cartao.fromJson(
      jsonDecode(
            '{"id":"c1","pergunta":"P","resposta":"R","origem":"manual",'
            '"arquivado":false$topico}',
          )
          as Map<String, dynamic>,
    );

    expect(ler(',"topicoId":"t1"').topicoId, 't1');
    expect(ler(',"topicoId":null').topicoId, isNull);
    expect(ler('').topicoId, isNull);
  });

  test(
    'lista os cartões de um tópico pelo filtro topicoId, codificado',
    () async {
      final api = clientRespondendo(200, '[]');

      await api.listarCartoes('m1', topicoId: 't 1');
      await api.listarCartoes('m1', arquivados: true, topicoId: 't1');

      expect(
        requisicoes[0].url.toString(),
        'http://api.teste/api/materias/m1/cartoes?arquivado=false&topicoId=t+1',
      );
      expect(requisicoes[0].url.queryParameters, {
        'arquivado': 'false',
        'topicoId': 't 1',
      });
      expect(requisicoes[1].url.queryParameters, {
        'arquivado': 'true',
        'topicoId': 't1',
      });
    },
  );

  test('criar um cartão manda o topicoId só quando há tópico', () async {
    final api = clientRespondendo(
      201,
      '{"id":"c1","pergunta":"P","resposta":"R","origem":"manual",'
      '"arquivado":false,"topicoId":"t1"}',
    );

    final cartao = await api.criarCartao('m1', 'P', 'R', topicoId: 't1');
    await api.criarCartao('m1', 'P', 'R');

    expect(jsonDecode(requisicoes[0].body), {
      'pergunta': 'P',
      'resposta': 'R',
      'topicoId': 't1',
    });
    expect(jsonDecode(requisicoes[1].body), {'pergunta': 'P', 'resposta': 'R'});
    expect(cartao.topicoId, 't1');
  });

  test('o lote manda o topicoId no topo do body, valendo para todos', () async {
    final api = clientRespondendo(
      201,
      '[{"id":"c1","pergunta":"P","resposta":"R","origem":"ia",'
      '"arquivado":false,"topicoId":"t1"}]',
    );

    final cartoes = await api.criarCartoesEmLote('m1', [
      (pergunta: 'P', resposta: 'R'),
    ], topicoId: 't1');

    expect(jsonDecode(requisicoes.single.body), {
      'topicoId': 't1',
      'cartoes': [
        {'pergunta': 'P', 'resposta': 'R'},
      ],
    });
    expect(cartoes.single.topicoId, 't1');
  });

  test('mover o cartão manda o topicoId, e null explícito para voltar à '
      'matéria', () async {
    final api = clientRespondendo(
      200,
      '{"id":"c/1","pergunta":"P","resposta":"R","origem":"manual",'
      '"arquivado":true,"topicoId":null}',
    );

    await api.moverCartao('c/1', 't1');
    final movido = await api.moverCartao('c/1', null);

    expect(
      [for (final r in requisicoes) '${r.method} ${r.url}'],
      [
        'PATCH http://api.teste/api/cartoes/c%2F1/topico',
        'PATCH http://api.teste/api/cartoes/c%2F1/topico',
      ],
    );
    expect(jsonDecode(requisicoes[0].body), {'topicoId': 't1'});
    expect(jsonDecode(requisicoes[1].body), {'topicoId': null});
    expect(movido.topicoId, isNull);
    expect(movido.arquivado, isTrue);
  });

  test('login envia e-mail e senha e guarda o token recebido', () async {
    final api = clientRespondendo(200, '{"token":"jwt-novo"}');

    await api.login('ana@exemplo.com', 'segredo123');

    expect(requisicoes.single.method, 'POST');
    expect(requisicoes.single.url.path, '/api/auth/login');
    expect(jsonDecode(requisicoes.single.body), {
      'email': 'ana@exemplo.com',
      'senha': 'segredo123',
    });
    expect(await armazenamento.read(key: 'flipo_token'), 'jwt-novo');
    expect(await api.temToken(), isTrue);
  });

  test('o usuário atual traz nome e e-mail', () async {
    final api = clientRespondendo(
      200,
      '{"id":"u1","nome":"Ana","email":"ana@exemplo.com"}',
    );

    final usuario = await api.buscarUsuarioAtual();

    expect(usuario.nome, 'Ana');
    expect(usuario.email, 'ana@exemplo.com');
  });

  group('apagar conta', () {
    test(
      'manda DELETE com a senha no body, e o 204 não mexe no token',
      () async {
        final api = clientRespondendo(204, '');
        await api.salvarToken('jwt-123');

        await api.apagarConta(' segredo 123 ');

        final requisicao = requisicoes.single;
        expect(requisicao.method, 'DELETE');
        expect(requisicao.url.toString(), 'http://api.teste/api/usuarios/me');
        expect(requisicao.headers['Authorization'], 'Bearer jwt-123');
        expect(
          requisicao.headers['Content-Type'],
          startsWith('application/json'),
        );
        // A senha vai como foi digitada.
        expect(jsonDecode(requisicao.body), {'senha': ' segredo 123 '});
        // Limpar o token é do app, como no "Sair".
        expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');
        expect(sessoesExpiradas, 0);
      },
    );

    test(
      '403 (senha errada) lança o erro do backend e não expira a sessão',
      () async {
        final api = clientRespondendo(403, '{"mensagem":"Senha incorreta."}');
        await api.salvarToken('jwt-123');

        await expectLater(
          api.apagarConta('errada'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.status, 'status', 403)
                .having((e) => e.mensagem, 'mensagem', 'Senha incorreta.')
                .having((e) => e.doServidor, 'doServidor', isTrue),
          ),
        );
        expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');
        expect(sessoesExpiradas, 0);
      },
    );

    test('400 (senha em branco) lança o erro do backend', () async {
      final api = clientRespondendo(
        400,
        '{"mensagem":"senha: não deve estar em branco"}',
      );
      await api.salvarToken('jwt-123');

      await expectLater(
        api.apagarConta(''),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 400)
              .having(
                (e) => e.mensagem,
                'mensagem',
                'senha: não deve estar em branco',
              ),
        ),
      );
      expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');
      expect(sessoesExpiradas, 0);
    });
  });

  group('chaves de IA', () {
    const chave = 'sk-ant-api03-segredo';

    test('lista as chaves com o token, só com id e provedor', () async {
      final api = clientRespondendo(
        200,
        '[{"id":"k1","provedor":"anthropic"}]',
      );
      await api.salvarToken('jwt-123');

      final chaves = await api.listarChaves();

      final requisicao = requisicoes.single;
      expect(requisicao.method, 'GET');
      expect(
        requisicao.url.toString(),
        'http://api.teste/api/usuarios/me/chaves',
      );
      expect(requisicao.headers['Authorization'], 'Bearer jwt-123');
      expect(chaves.single.id, 'k1');
      expect(chaves.single.provedor, 'anthropic');
    });

    test('salvar manda POST com o provedor anthropic e a chave, e lê o que '
        'foi guardado', () async {
      final api = clientRespondendo(201, '{"id":"k1","provedor":"anthropic"}');
      await api.salvarToken('jwt-123');

      final salva = await api.salvarChave(chave);

      final requisicao = requisicoes.single;
      expect(requisicao.method, 'POST');
      expect(
        requisicao.url.toString(),
        'http://api.teste/api/usuarios/me/chaves',
      );
      expect(requisicao.headers['Authorization'], 'Bearer jwt-123');
      expect(
        requisicao.headers['Content-Type'],
        startsWith('application/json'),
      );
      expect(jsonDecode(requisicao.body), {
        'provedor': 'anthropic',
        'chave': chave,
      });
      expect(salva.id, 'k1');
      expect(salva.provedor, 'anthropic');
    });

    test('remover manda DELETE com o id codificado no caminho', () async {
      final api = clientRespondendo(204, '');

      await api.removerChave('k 1/x');

      final requisicao = requisicoes.single;
      expect(requisicao.method, 'DELETE');
      expect(
        requisicao.url.toString(),
        'http://api.teste/api/usuarios/me/chaves/k%201%2Fx',
      );
      expect(requisicao.body, isEmpty);
    });

    for (final (status, corpo, mensagem) in [
      (
        400,
        '{"mensagem":"A chave passa do limite de 500 caracteres."}',
        'A chave passa do limite de 500 caracteres.',
      ),
      (
        422,
        '{"mensagem":"A Anthropic recusou esta chave."}',
        'A Anthropic recusou esta chave.',
      ),
      (
        502,
        '{"mensagem":"Não foi possível falar com a Anthropic para testar a '
            'chave. Tente novamente."}',
        'Não foi possível falar com a Anthropic para testar a chave. Tente '
            'novamente.',
      ),
      (
        503,
        '{"mensagem":"Este servidor não está configurado para guardar chaves '
            'de IA."}',
        'Este servidor não está configurado para guardar chaves de IA.',
      ),
      (500, '<html>erro</html>', 'Falha na requisição (status 500).'),
    ]) {
      test('$status ao salvar lança o erro com o status e a mensagem, sem a '
          'chave, e não expira a sessão', () async {
        final api = clientRespondendo(status, corpo);
        await api.salvarToken('jwt-123');

        final erro = await api
            .salvarChave(chave)
            .then<Object?>((_) => null, onError: (Object e) => e);

        expect(
          erro,
          isA<ApiException>()
              .having((e) => e.status, 'status', status)
              .having((e) => e.mensagem, 'mensagem', mensagem),
        );
        expect(erro.toString(), isNot(contains(chave)));
        expect((erro! as ApiException).mensagem, isNot(contains(chave)));
        expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');
        expect(sessoesExpiradas, 0);
      });
    }

    test('404 ao remover lança o erro com o status', () async {
      final api = clientRespondendo(404, '');

      await expectLater(
        api.removerChave('k1'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });
  });

  test('barra no fim da baseUrl não duplica a barra do caminho', () async {
    final api = ApiClient(
      baseUrl: 'http://api.teste/',
      httpClient: MockClient((requisicao) async {
        requisicoes.add(requisicao);
        return http.Response('[]', 200);
      }),
    );

    await api.listarMaterias();

    expect(requisicoes.single.url.toString(), 'http://api.teste/api/materias');
  });

  test('extrair-texto manda o PDF em multipart, no campo "arquivo", com o '
      'token, e lê o texto', () async {
    final api = clientRespondendo(
      200,
      '{"texto":"Camada de transporte","paginas":3,"truncado":true}',
    );
    await api.salvarToken('jwt-123');
    final pdf = utf8.encode('%PDF-1.7 conteúdo');

    final lido = await api.extrairTextoDePdf(pdf, 'aula 1.pdf');

    final requisicao = requisicoes.single;
    expect(
      '${requisicao.method} ${requisicao.url}',
      'POST http://api.teste/api/pdf/extrair-texto',
    );
    expect(requisicao.headers['Authorization'], 'Bearer jwt-123');
    final tipo = requisicao.headers['content-type']!;
    expect(tipo, startsWith('multipart/form-data; boundary='));
    final limite = tipo.substring(tipo.indexOf('boundary=') + 9);
    // Uma parte só, com o arquivo; o fim do corpo é o delimitador de fechamento.
    final partes = latin1
        .decode(requisicao.bodyBytes)
        .split('--$limite')
        .where((p) => p.isNotEmpty)
        .toList();
    expect(partes, hasLength(2));
    expect(partes.last, '--\r\n');
    final [cabecalhos, conteudo] = partes.first.split('\r\n\r\n');
    expect(
      cabecalhos,
      contains(
        'content-disposition: form-data; name="arquivo"; '
        'filename="aula 1.pdf"',
      ),
    );
    expect(latin1.encode(conteudo), [...pdf, ...'\r\n'.codeUnits]);
    expect(lido.texto, 'Camada de transporte');
    expect(lido.paginas, 3);
    expect(lido.truncado, isTrue);
  });

  test(
    'extrair-texto: um erro vira ApiException, e o 401 expira a sessão',
    () async {
      final api = clientRespondendo(
        422,
        '{"mensagem":"O PDF não tem texto selecionável."}',
      );
      await api.salvarToken('jwt-123');

      await expectLater(
        api.extrairTextoDePdf([1, 2, 3], 'scan.pdf'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 422)
              .having((e) => e.doServidor, 'doServidor', isTrue),
        ),
      );
      expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');

      final expirada = clientRespondendo(401, '');
      await expectLater(
        expirada.extrairTextoDePdf([1, 2, 3], 'aula.pdf'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 401)
              .having((e) => e.doServidor, 'doServidor', isFalse),
        ),
      );
      expect(await armazenamento.read(key: 'flipo_token'), isNull);
      expect(sessoesExpiradas, 1);
    },
  );

  test('401 atrasado não apaga um token salvo depois do envio', () async {
    late ApiClient api;
    api = ApiClient(
      baseUrl: 'http://api.teste',
      aoExpirarSessao: () => sessoesExpiradas++,
      httpClient: MockClient((requisicao) async {
        await api.salvarToken('jwt-novo');
        return http.Response('', 401);
      }),
    );
    await api.salvarToken('jwt-vencido');

    await expectLater(api.listarMaterias(), throwsA(isA<ApiException>()));
    expect(await armazenamento.read(key: 'flipo_token'), 'jwt-novo');
    expect(sessoesExpiradas, 0);
  });

  test('sem token salvo, não envia Authorization', () async {
    final api = clientRespondendo(200, '[]');

    await api.listarMaterias();

    expect(requisicoes.single.headers.containsKey('Authorization'), isFalse);
  });

  test('401 apaga o token e avisa que a sessão expirou', () async {
    final api = clientRespondendo(401, '');
    await api.salvarToken('jwt-vencido');

    await expectLater(
      api.listarMaterias(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 401)
            .having(
              (e) => e.mensagem,
              'mensagem',
              'Sessão expirada. Faça login novamente.',
            ),
      ),
    );
    expect(await armazenamento.read(key: 'flipo_token'), isNull);
    expect(sessoesExpiradas, 1);
  });

  test('401 sem token enviado não avisa sessão expirada', () async {
    final api = clientRespondendo(401, '{"mensagem":"Credenciais inválidas"}');

    await expectLater(
      api.listarMaterias(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.mensagem,
          'mensagem',
          'Credenciais inválidas',
        ),
      ),
    );
    expect(sessoesExpiradas, 0);
  });

  test('outros erros usam a mensagem do backend e mantêm a sessão', () async {
    final api = clientRespondendo(404, '{"mensagem":"Matéria não encontrada"}');
    await api.salvarToken('jwt-123');

    await expectLater(
      api.listarMaterias(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 404)
            .having((e) => e.mensagem, 'mensagem', 'Matéria não encontrada'),
      ),
    );
    expect(await armazenamento.read(key: 'flipo_token'), 'jwt-123');
    expect(sessoesExpiradas, 0);
  });
}
