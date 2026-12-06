// nota-90-2026-12-05 · B6 — Avaliações que os clientes leem.
//
// O que estes testes guardam:
//   · o servidor (PROPOSTA SQL) nunca deixa sair uma avaliação privada,
//     escondida ou denunciada — contrato lido da fonte, mais a saída literal da
//     prova corrida num Postgres a sério
//     (docs/propostas/nota-90-2026-12-05/b6/saida_prova.txt);
//   · a página do cliente: nota da comida separada da entrega, lista, resumo
//     por IA só quando o servidor o manda, "Mais gostado", denunciar com o erro
//     dentro da folha;
//   · polegar por prato no ecrã de avaliar;
//   · a entrada (nota tocável no cartão da loja) e o painel admin.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/models/avaliacao_loja.dart';
import 'package:bora_app/screens/admin/admin_avaliacoes_lojas_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_notifications_inbox_screen.dart';
import 'package:bora_app/screens/avaliacoes_loja_screen.dart';
import 'package:bora_app/services/avaliacoes_loja_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/stores/avaliacoes_loja_store.dart';
import 'package:bora_app/widgets/avaliacoes/etiqueta_mais_gostado.dart';
import 'package:bora_app/widgets/avaliacoes/nota_loja_avaliacoes.dart';
import 'package:bora_app/widgets/avaliacoes/votos_pratos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _proposta =
    'supabase/migrations/PROPOSTA_20261205_nota90_b6_avaliacoes_cliente.sql';
const _saidaDaProva = 'docs/propostas/nota-90-2026-12-05/b6/saida_prova.txt';

/// Corpo de uma função da PROPOSTA, do `create or replace` até ao `$$;`.
String _corpo(String sql, String funcao) {
  final i = sql.indexOf('create or replace function public.$funcao(');
  expect(i, greaterThanOrEqualTo(0), reason: 'falta a função $funcao');
  final fim = sql.indexOf(RegExp(r'\$(function)?\$;'), i);
  expect(fim, greaterThan(i), reason: 'a função $funcao não fecha');
  // inclui as linhas de revoke/grant que vêm logo a seguir
  final seguinte = sql.indexOf('create ', fim);
  return sql.substring(i, seguinte < 0 ? sql.length : seguinte);
}

// ── Servidor de brincar (HTTP) para a porta a sério e o painel admin ─────────
final List<({String caminho, Map<String, dynamic> corpo})> _pedidos = [];
final Map<String, Object? Function(Map<String, dynamic> corpo)> _respostas = {};
int _estadoHttp = 200;

http.Response _responder(http.Request req) {
  final caminho = req.url.path;
  Map<String, dynamic> corpo = const {};
  if (req.body.isNotEmpty) {
    try {
      final d = jsonDecode(req.body);
      if (d is Map) corpo = Map<String, dynamic>.from(d);
    } catch (_) {/* corpo que não é JSON */}
  }
  _pedidos.add((caminho: caminho, corpo: corpo));
  const cabecalhos = {'content-type': 'application/json; charset=utf-8'};
  if (_estadoHttp != 200) {
    return http.Response(jsonEncode({'message': 'erro de brincar'}), _estadoHttp,
        request: req, headers: cabecalhos);
  }
  for (final e in _respostas.entries) {
    if (caminho.endsWith(e.key)) {
      return http.Response(jsonEncode(e.value(corpo)), 200,
          request: req, headers: cabecalhos);
    }
  }
  if (caminho.contains('/storage/v1/object/sign/')) {
    return http.Response(
        jsonEncode({'signedURL': '/object/sign/order-photos/u/x.jpg?token=t'}),
        200,
        request: req,
        headers: cabecalhos);
  }
  final querObjeto = (req.headers['Accept'] ?? req.headers['accept'] ?? '')
      .contains('pgrst.object');
  return http.Response(
      (caminho.contains('/rpc/') || querObjeto) ? 'null' : '[]', 200,
      request: req, headers: cabecalhos);
}

List<Map<String, dynamic>> _chamadas(String funcao) => [
      for (final p in _pedidos)
        if (p.caminho.endsWith('/rpc/$funcao')) p.corpo,
    ];

// ── Porta de brincar (store, ecrã e widgets) ─────────────────────────────────
class _PortaDeBrincar implements AvaliacoesLojaPorta {
  AvaliacoesLoja Function(int limite, int offset) aoCarregar =
      (_, __) => const AvaliacoesLoja(ligado: true);
  Object? erroAoCarregar;
  int chamadasCarregar = 0;

  ResultadoAvaliacao respostaDenuncia = const ResultadoAvaliacao.ok();
  final denuncias = <({String id, MotivoDenuncia motivo, String? detalhe})>[];

  ResultadoAvaliacao respostaVoto = const ResultadoAvaliacao.ok();
  final votos = <({String pedido, String prato, VotoPrato? voto})>[];
  Map<String, VotoPrato> meus = {};
  List<PratoMaisGostado> gostados = const [];
  int chamadasGostados = 0;

  @override
  Future<AvaliacoesLoja> carregar(String restaurantId,
      {int limite = 20, int offset = 0}) async {
    chamadasCarregar++;
    final erro = erroAoCarregar;
    if (erro != null) throw erro;
    return aoCarregar(limite, offset);
  }

  @override
  Future<ResultadoAvaliacao> denunciar(String ratingId, MotivoDenuncia motivo,
      {String? detalhe}) async {
    denuncias.add((id: ratingId, motivo: motivo, detalhe: detalhe));
    return respostaDenuncia;
  }

  @override
  Future<ResultadoAvaliacao> votarPrato({
    required String orderId,
    required String productId,
    required VotoPrato? voto,
  }) async {
    votos.add((pedido: orderId, prato: productId, voto: voto));
    return respostaVoto;
  }

  bool aplicavel = true;
  final perguntasAplicavel = <String>[];
  int chamadasMeusVotos = 0;

  @override
  Future<bool> polegarAplicavel(String orderId) async {
    perguntasAplicavel.add(orderId);
    return aplicavel;
  }

  @override
  Future<Map<String, VotoPrato>> meusVotos(List<String> productIds) async {
    chamadasMeusVotos++;
    return meus;
  }

  @override
  Future<List<PratoMaisGostado>> maisGostados(String restaurantId) async {
    chamadasGostados++;
    return gostados;
  }
}

/// A resposta de `avaliacoes_loja_cliente`, com a forma que a prova SQL produz.
Map<String, dynamic> _respostaDoServidor({
  bool temMais = false,
  String? resumoIa,
  List<Map<String, dynamic>>? avaliacoes,
}) =>
    {
      'ligado': true,
      'total': 2,
      'media_comida': 4.0,
      'distribuicao': {'5': 1, '4': 0, '3': 1, '2': 0, '1': 0},
      'entrega': {'total': 2, 'media': 4.5},
      'tem_mais': temMais,
      if (resumoIa != null) 'resumo_ia': resumoIa,
      if (resumoIa != null) 'resumo_data': '04/12/2026',
      'mais_gostados': [
        {'product_id': 'bitoque', 'nome': 'Bitoque', 'gostos': 3, 'nao_gostos': 1},
      ],
      'avaliacoes': avaliacoes ??
          [
            {
              'id': 'r4',
              'estrelas': 3,
              'comentario': 'Chegou morno.',
              'etiquetas': <String>[],
              'data': '03/12/2026',
              'autor': null,
              'foto': null,
              'resposta': 'Pedimos desculpa, vamos melhorar.',
              'resposta_data': '04/12/2026',
              'minha': false,
            },
            {
              'id': 'r1',
              'estrelas': 5,
              'comentario': 'Bitoque no ponto.',
              'etiquetas': ['Rápido'],
              'data': '01/12/2026',
              'autor': 'Ana',
              'foto': null,
              'resposta': null,
              'resposta_data': null,
              'minha': true,
            },
          ],
    };

/// Igual à de brincar, mas a página seguinte (offset > 0) só chega quando o
/// teste a soltar.
class _PortaComPaginaLenta extends _PortaDeBrincar {
  _PortaComPaginaLenta(this.pagina2);
  final Completer<AvaliacoesLoja> pagina2;

  @override
  Future<AvaliacoesLoja> carregar(String restaurantId,
      {int limite = 20, int offset = 0}) {
    if (offset > 0) return pagina2.future;
    return super.carregar(restaurantId, limite: limite, offset: offset);
  }
}

AvaliacoesLojaStore _store(_PortaDeBrincar porta, {bool ligado = true}) =>
    AvaliacoesLojaStore(
      restaurantId: 'loja-1',
      porta: porta,
      interruptor: () async => ligado,
    );

Future<void> _abrirPagina(WidgetTester t, AvaliacoesLojaStore store) async {
  // Ecrã alto: a lista é preguiçosa e os botões têm de estar montados.
  t.view.physicalSize = const Size(1080, 4200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: AvaliacoesLojaScreen(
      restaurantId: 'loja-1',
      restaurantName: 'Tasca da Prova',
      store: store,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

/// Espera (em tempo real) até [pronto] dar verdadeiro; para widgets que falam
/// com o servidor de brincar por HTTP.
Future<void> _esperar(WidgetTester t, bool Function() pronto) async {
  for (var i = 0; i < 40 && !pronto(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await t.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async => _responder(req)),
    );
  });

  setUp(() {
    _pedidos.clear();
    _respostas.clear();
    _estadoHttp = 200;
    InterruptoresApp.instance
        .definirParaTeste({InterruptoresApp.avaliacoesCliente: true});
    MaisGostadosDaLoja.esquecer();
    MaisGostadosDaLoja.portaParaTeste = null;
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('servidor: privada, escondida ou denunciada NUNCA aparece', () {
    final sql = File(_proposta).readAsStringSync();

    test('a regra vive num sítio só e a página do cliente lê-a', () {
      final regra = _corpo(sql, '_avaliacoes_loja_visiveis');
      expect(regra, contains('r.is_private is not true'));
      expect(regra, contains('r.flagged_inappropriate is not true'));
      expect(regra, contains('not public.avaliacao_denunciada(r.id)'));
      // só quem recebeu o pedido: o pedido é dessa loja, de quem avaliou e foi entregue
      expect(regra, contains('o.restaurant_id = r.subject_id'));
      expect(regra, contains('o.user_id = r.rater_user_id'));
      expect(regra, contains("o.status = 'delivered'"));
      expect(regra, contains('o.is_test_order is not true'));
      // do autor só o primeiro nome
      expect(regra, contains('public._primeiro_nome_publico(o.customer_name)'));
      expect(regra,
          contains('revoke all on function public._avaliacoes_loja_visiveis(text) from public, anon, authenticated'));

      final pagina = _corpo(sql, 'avaliacoes_loja_cliente');
      expect(pagina, contains('public._avaliacoes_loja_visiveis(p_restaurant_id)'));
      expect(pagina, isNot(contains('customer_name')),
          reason: 'a página nunca toca no nome completo');
      expect(pagina, isNot(contains('customer_phone')));
      expect(pagina, isNot(contains("'rater_user_id'")),
          reason: 'o id de quem avaliou não sai como campo');
      expect(pagina, contains("at time zone 'Europe/Lisbon'"));
    });

    test('os outros caminhos públicos também deixam de mostrar a denunciada', () {
      // leitura direta da tabela
      final i = sql.indexOf('create policy ratings_public_read');
      expect(i, greaterThan(0));
      final politica = sql.substring(i, sql.indexOf(';', i));
      expect(politica, contains('is_private is not true'));
      expect(politica, contains('flagged_inappropriate is not true'));
      expect(politica, contains('not public.avaliacao_denunciada(id)'));
      // foto do prato
      final j = sql.indexOf('create policy order_photos_select_avaliacao');
      final foto = sql.substring(j, sql.indexOf(';', j));
      expect(foto, contains('not public.avaliacao_denunciada(r.id)'));
      // lista antiga
      expect(_corpo(sql, 'get_restaurant_ratings_summary'),
          contains('NOT public.avaliacao_denunciada(id)'));
    });

    test('o resumo já escrito deixa de ir ao cliente quando uma avaliação sai da vista',
        () {
      // Revisão B6: o resumo podia continuar a citar uma avaliação denunciada,
      // escondida ou tornada privada depois de ele ser escrito.
      final gatilho = _corpo(sql, '_resumo_ia_deixa_de_ser_publico');
      expect(gatilho, contains('set so_publicas = false'));
      expect(gatilho, contains('new.is_private is true and old.is_private is not true'));
      expect(gatilho,
          contains('new.flagged_inappropriate is true and old.flagged_inappropriate is not true'));
      expect(
          sql,
          contains(
              'after delete or update of is_private, flagged_inappropriate on public.ratings'));
      expect(sql, contains('drop trigger if exists trg_resumo_ia_so_publicas on public.ratings;'));
      expect(_corpo(sql, 'denunciar_avaliacao'), contains('set so_publicas = false'));
    });

    test('achado-32: a denúncia do dono e a de avaliação já reposta não escondem; cada denúncia avisa o painel',
        () {
      // só esconde a denúncia por analisar que o servidor marcou "esconde"
      expect(sql, contains('esconde          boolean not null default true'));
      expect(sql, contains('do_dono          boolean not null default false'));
      expect(_corpo(sql, 'avaliacao_denunciada'),
          contains("d.estado = 'pendente' and d.esconde"));

      final denunciar = _corpo(sql, 'denunciar_avaliacao');
      // restaurants tem DUAS colunas de dono: leem-se as duas
      expect(denunciar, contains('(x.user_ = v_uid or x.user_id = v_uid)'));
      // já reposta = existe denúncia improcedente para essa avaliação
      expect(denunciar, contains("d.rating_id = p_rating_id and d.estado = 'improcedente'"));
      expect(denunciar, contains('v_esconde := not v_do_dono and not v_reposta;'));
      // o resumo por IA só sai quando a avaliação sai mesmo da vista
      expect(
          denunciar.indexOf('if v_esconde then'),
          allOf(greaterThan(0), lessThan(denunciar.indexOf('set so_publicas = false'))));
      // a resposta a quem denuncia é uma só (não revela se escondeu)
      expect(
          "return jsonb_build_object('ok', true, 'ja_denunciada', false);"
              .allMatches(denunciar)
              .length,
          1);
      expect(denunciar, isNot(contains("'esconde', v_esconde")),
          reason: 'a resposta não pode dizer se escondeu');
      // aviso no painel, com o atalho do ecrã de moderação
      expect(denunciar, contains('insert into public.admin_notifications'));
      expect(denunciar,
          contains('(event_type, severity, entity_type, entity_id, summary, payload, deep_link)'));
      expect(denunciar, contains("'avaliacao_denunciada',"));
      expect(denunciar, contains("case when v_esconde then 'medium' else 'low' end"));
      expect(denunciar, contains("'/admin/avaliacoes-lojas'"));
      // o aviso nunca leva quem denunciou nem o texto livre
      final aviso = denunciar.substring(
          denunciar.indexOf('insert into public.admin_notifications'),
          denunciar.indexOf('exception when others then'));
      expect(aviso, isNot(contains('v_uid')));
      expect(aviso, isNot(contains('p_detalhe')));
      expect(aviso, isNot(contains('v_autor')));
      // se o aviso falhar a denúncia fica: a falha vai para o registo, nunca calada
      expect(denunciar, contains('exception when others then\n    raise warning'));

      // o admin vê quais não esconderam, e repor deixa a marca de "já reposta"
      final painel = _corpo(sql, 'admin_avaliacoes_moderacao');
      expect(painel, contains("'esconde', x.esconde"));
      expect(painel, contains("'do_dono', x.do_dono"));
      expect(painel, contains("when 'denunciadas' then d.pendentes > 0"));
      final moderar = _corpo(sql, 'admin_moderar_avaliacao');
      expect(moderar, contains("and d.estado = 'procedente'"));

      // o atalho do aviso abre mesmo o ecrã de moderação
      expect(
          File('lib/main.dart').readAsStringSync(),
          contains(
              "'/admin/avaliacoes-lojas': (_) => const AdminAvaliacoesLojasScreen()"));
      expect(
          AdminNotificationsInboxScreen.rotaDoAviso(
              'avaliacao_denunciada', '/admin/avaliacoes-lojas'),
          '/admin/avaliacoes-lojas');
      expect(AdminNotificationsInboxScreen.rotuloDoTipo('avaliacao_denunciada'),
          'Avaliação de loja denunciada');
    });

    test('achado-33: sem polegar em farmácias nem em pedidos de teste; indisponível sem "Mais gostado"',
        () {
      // como a categoria está gravada em produção: restaurants.category = 'pharmacy'
      final farmacia = _corpo(sql, '_loja_e_farmacia');
      expect(farmacia, contains("x.id = p_restaurant_id and x.category = 'pharmacy'"));
      expect(farmacia,
          contains('revoke all on function public._loja_e_farmacia(text) from public, anon, authenticated;'));

      // a regra do pedido num sítio só
      final regra = _corpo(sql, '_pedido_sem_polegar');
      expect(regra, contains('o.user_id is distinct from p_uid'));
      expect(regra, contains("o.status is distinct from 'delivered' then 'pedido_nao_entregue'"));
      expect(regra, contains("when o.is_test_order is true then 'nao_aplicavel'"));
      expect(regra,
          contains("when public._loja_e_farmacia(o.restaurant_id) then 'nao_aplicavel'"));
      expect(
          regra,
          contains(
              'revoke all on function public._pedido_sem_polegar(text, uuid) from public, anon, authenticated;'));
      expect(regra, isNot(contains('security definer')),
          reason: 'função interna: corre com a permissão de quem a chama por dentro');

      final votar = _corpo(sql, 'votar_prato');
      expect(votar, contains('v_motivo := public._pedido_sem_polegar(p_order_id, v_uid);'));
      expect(votar, contains("return jsonb_build_object('ok', false, 'error', v_motivo);"));
      // a recusa vem ANTES de gravar
      expect(votar.indexOf('_pedido_sem_polegar'),
          lessThan(votar.indexOf('insert into public.product_votes')));

      final aplicavel = _corpo(sql, 'polegar_pratos_aplicavel');
      expect(aplicavel, contains('auth.uid()'));
      expect(aplicavel, contains("raise exception 'not_authenticated'"));
      expect(aplicavel, contains('public._pedido_sem_polegar(p_order_id, v_uid) is null'));
      expect(aplicavel,
          contains('revoke all on function public.polegar_pratos_aplicavel(text) from public, anon;'));
      expect(aplicavel,
          contains('grant execute on function public.polegar_pratos_aplicavel(text) to authenticated;'));

      final gostados = _corpo(sql, 'pratos_mais_gostados');
      expect(gostados, contains('if public._loja_e_farmacia(p_restaurant_id) then\n    return;'));
      expect(gostados, contains('and p.is_available is not false'));
    });

    test('o resumo por IA só vai ao cliente se foi escrito só com públicas', () {
      final pagina = _corpo(sql, 'avaliacoes_loja_cliente');
      expect(pagina, contains("_definicao_ligada('feature_resumo_avaliacoes_ia', false)"));
      expect(pagina, contains('rs.so_publicas is true'));
      final edge =
          File('supabase/functions/resumo-avaliacoes/index.ts').readAsStringSync();
      expect(edge, contains('so_publicas: true'));
      // achado-34: a IA lê as avaliações pela MESMA regra da página do cliente,
      // em vez de repetir (pior) a regra à mão. É a regra que fecha a porta às
      // privadas, às escondidas e às denunciadas.
      expect(edge, contains(".rpc('_avaliacoes_loja_visiveis', { p_restaurant_id: lojaId })"),
          reason: 'a IA só pode ler o que o cliente vê');
      final regra = _corpo(sql, '_avaliacoes_loja_visiveis');
      expect(regra, contains('r.is_private is not true'),
          reason: 'a IA não pode ler avaliações privadas');
      expect(regra, contains('r.flagged_inappropriate is not true'));
      expect(regra, contains('not public.avaliacao_denunciada(r.id)'));
    });

    test('achado-34: o resumo por IA lê a mesma regra da página (pedido da loja, do próprio, entregue, não de teste)',
        () {
      final edge =
          File('supabase/functions/resumo-avaliacoes/index.ts').readAsStringSync();
      final semComentarios = edge
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      // uma regra só: a Edge já não lê a tabela nem as denúncias à mão
      expect(semComentarios, isNot(contains("from('ratings')")));
      expect(semComentarios, isNot(contains("from('rating_reports')")));
      expect(".rpc('_avaliacoes_loja_visiveis'".allMatches(semComentarios).length, 1);
      // pede só o que precisa, com os nomes das colunas que a função devolve
      expect(semComentarios, contains(".not('comment', 'is', null)"));
      expect(semComentarios, contains(".select('stars, comment, created_at')"));
      expect(semComentarios, contains(".order('created_at', { ascending: false })"));
      expect(semComentarios, contains('.limit(MAX_COMENTARIOS)'));
      expect(semComentarios, isNot(contains('rater_user_id')),
          reason: 'quem avaliou não entra no pedido à IA');
      expect(semComentarios, isNot(contains('autor')));
      expect(semComentarios, isNot(contains('customer_name')));
      final devolve = RegExp(r'returns table \(([^)]*)\)', dotAll: true)
          .firstMatch(_corpo(sql, '_avaliacoes_loja_visiveis'))!
          .group(1)!;
      for (final coluna in ['stars smallint', 'comment text', 'created_at timestamptz']) {
        expect(devolve, contains(coluna));
      }
      // se a leitura falhar não se escreve resumo nenhum
      expect(semComentarios,
          contains("if (erroLer) return json({ ok: false, error: 'ler_avaliacoes' }, 500)"));
      // a regra do pedido, que a leitura antiga não tinha
      final regra = _corpo(sql, '_avaliacoes_loja_visiveis');
      for (final condicao in [
        'o.restaurant_id = r.subject_id',
        'o.user_id = r.rater_user_id',
        "o.status = 'delivered'",
        'o.is_test_order is not true',
      ]) {
        expect(regra, contains(condicao));
      }
      // a chave de serviço da Edge chama a função; anon e quem tem sessão não
      expect(sql,
          contains('grant execute on function public._avaliacoes_loja_visiveis(text) to service_role;'));
      // o que NÃO mudou: interruptor, porteiro (via _shared/ia_visao.ts), robô, prioridade, privado
      expect(semComentarios, contains("import { pedirIa } from '../_shared/ia_visao.ts'"));
      expect(semComentarios, contains(".eq('key', 'feature_resumo_avaliacoes_ia')"));
      expect(semComentarios, contains("robo: 'edge-resumo-avaliacoes'"));
      expect(semComentarios, contains('prioridade: 3'));
      expect(semComentarios, contains('privado: true'));
      final claude = File('supabase/functions/_shared/claude.ts').readAsStringSync();
      expect(claude, contains('/rest/v1/rpc/ia_claude_pode'));
      expect(File('supabase/functions/_shared/ia_visao.ts').readAsStringSync(),
          contains('claudePrimeiro('));
    });

    test('tabelas novas com RLS; funções novas fechadas a anon; guardas certas', () {
      for (final t in ['rating_reports', 'product_votes']) {
        expect(sql, contains('alter table public.$t enable row level security'));
        expect(sql, contains('revoke all on table public.$t from anon, authenticated'));
      }
      for (final f in [
        'avaliacoes_loja_cliente(text, integer, integer)',
        'denunciar_avaliacao(uuid, text, text)',
        'votar_prato(text, text, integer)',
        'pratos_mais_gostados(text)',
        'admin_avaliacoes_moderacao(text, integer)',
        'admin_moderar_avaliacao(uuid, boolean)',
      ]) {
        expect(sql, contains('revoke all on function public.$f from public, anon;'),
            reason: '$f tem de nascer fechada a anónimos');
        expect(sql, contains('grant execute on function public.$f to authenticated;'));
      }
      for (final f in ['admin_avaliacoes_moderacao', 'admin_moderar_avaliacao']) {
        expect(_corpo(sql, f), contains('if not public.is_admin() then'));
      }
      for (final f in ['avaliacoes_loja_cliente', 'denunciar_avaliacao', 'votar_prato']) {
        expect(_corpo(sql, f), contains('auth.uid()'));
        expect(_corpo(sql, f), contains("raise exception 'not_authenticated'"));
      }
      // regras da casa
      final semComentarios = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      expect(semComentarios, isNot(contains('current_user')));
      expect(semComentarios.toLowerCase(), isNot(contains('when others then null')));
      expect(RegExp(r"set search_path to 'public'").allMatches(sql).length,
          greaterThanOrEqualTo(11));
      expect(sql, contains('on conflict (key) do nothing'));
      for (final proibida in [
        'orders',
        'drivers',
        'wallets',
        'client_wallets',
        'ledger_entries',
        'bora_tokens',
      ]) {
        expect(
            RegExp('(update|insert into|delete from)\\s+public\\.$proibida\\b',
                    caseSensitive: false)
                .hasMatch(semComentarios),
            isFalse,
            reason: 'a PROPOSTA não pode escrever em $proibida');
      }
    });

    test('a prova correu num Postgres a sério e passou (saída literal guardada)', () {
      final saida = File(_saidaDaProva).readAsStringSync();
      for (final linha in [
        'OK  a avaliação PRIVADA não aparece',
        'OK  a avaliação ESCONDIDA não aparece',
        'OK  DENUNCIADA: a R4 sai da página do cliente (total 2 -> 1)',
        'OK  DENUNCIADA: a R4 sai da leitura direta da tabela (RLS)',
        'OK  DENUNCIADA: a foto da R4 deixa de se poder abrir',
        'OK  DENUNCIADA: a R4 sai da lista antiga (get_restaurant_ratings_summary)',
        'OK  nunca o apelido nem o segundo nome',
        'OK  nunca telefone nem morada',
        'OK  anon: avaliacoes_loja_cliente dá 42501 (sem permissão)',
        'OK  cliente não esconde avaliações (42501)',
        'OK  resumo antigo (so_publicas=false) NÃO vai ao cliente',
        // revisão B6: o resumo por IA não sobrevive a uma avaliação que saiu da vista
        'OK  DENUNCIADA: o resumo por IA da loja (que a pode citar) deixa de ir ao cliente',
        'OK  ESCONDIDA (painel novo): o resumo por IA deixa de ir ao cliente',
        'OK  ESCONDIDA (painel antigo): o resumo por IA deixa de ir ao cliente',
        'OK  PRIVADA depois de escrita: o resumo por IA deixa de ir ao cliente',
        'OK  APAGADA: o resumo por IA deixa de ir ao cliente',
        // revisão B6: o apelido não sai por um espaço esquisito
        'OK  nome separado por tabulação, mudança de linha ou espaço que não parte: sai só o primeiro nome',
        // achado-32: trava de abuso da denúncia
        'OK  DONO: a denúncia do dono NÃO esconde a avaliação (página do cliente, leitura da tabela e regra)',
        'OK  DONO: a denúncia fica registada (pendente, esconde = false, do_dono = true)',
        'OK  DONO (coluna user_id): também não esconde',
        'OK  denúncia normal continua a esconder logo, mesmo depois de o dono ter denunciado (denunciada não aparece)',
        'OK  REPOSTA (depois de escondida): a denúncia nova NÃO a volta a esconder',
        'OK  REPOSTA: a R10 NÃO volta a esconder-se com a denúncia nova',
        'OK  REPOSTA: a denúncia nova fica pendente na lista do admin (esconde = false, do_dono = false)',
        'OK  AVISO no painel: um só (a 2.ª tentativa não repete), gravidade média, com a loja, o motivo, "ficou escondida" e o atalho da moderação',
        'OK  DONO: AVISO no painel com gravidade baixa, a dizer que é do dono e que não foi escondida',
        'OK  AVISO AVARIADO: a denúncia ficou gravada e escondeu; só o aviso não entrou (a falha fica no registo do servidor)',
        'OK  nenhum aviso leva dados pessoais: nem quem denunciou, nem o texto livre, nem o cliente, nem o comentário',
        // achado-33: polegar por prato
        'OK  PEDIDO DE TESTE: votar_prato recusa (nao_aplicavel) e não grava nada',
        'OK  PEDIDO DE TESTE: o bloco dos polegares não se aplica',
        'OK  FARMÁCIA: votar_prato recusa (nao_aplicavel) e não grava nada',
        'OK  FARMÁCIA: o bloco dos polegares não se aplica',
        'OK  FARMÁCIA: pratos_mais_gostados devolve vazio (e a página da loja também)',
        'OK  INDISPONÍVEL: o bitoque sai dos "Mais gostado" e o lugar passa ao prato seguinte',
        'OK  pedido normal de restaurante: o bloco aplica-se e o voto entra',
        // achado-34: o resumo por IA lê a mesma regra da página
        'OK  RESUMO: são exatamente as mesmas avaliações que a página do cliente mostra',
        'OK  RESUMO: fora o pedido de teste, o pedido de outra loja, a privada e a escondida',
        'OK  RESUMO: a avaliação com denúncia que esconde (R9, loja-3) não entra',
        'OK  a regra (_avaliacoes_loja_visiveis) lê-se com a chave de serviço e continua fechada a anon e a quem tem sessão',
        'FIM: todas as afirmações passaram',
      ]) {
        expect(saida, contains(linha));
      }
      expect(saida, isNot(contains('FALHOU')));
      expect(saida, isNot(contains('ERROR')));
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('modelo', () {
    test('lê a resposta do servidor', () {
      final a = AvaliacoesLoja.fromMap(
          _respostaDoServidor(resumoIa: 'Elogiam o bitoque.', temMais: true));
      expect(a.ligado, isTrue);
      expect(a.total, 2);
      expect(a.mediaComida, 4.0);
      expect(a.mediaEntrega, 4.5);
      expect(a.totalEntrega, 2);
      expect(a.distribuicao, {5: 1, 4: 0, 3: 1, 2: 0, 1: 0});
      expect(a.resumoIa, 'Elogiam o bitoque.');
      expect(a.resumoData, '04/12/2026');
      expect(a.temMais, isTrue);
      expect(a.maisGostados.single.nome, 'Bitoque');
      expect(a.maisGostados.single.percentagem, 75);
      expect(a.maisGostados.single.votos, 4);
      expect(a.avaliacoes.map((e) => e.id), ['r4', 'r1']);
      expect(a.avaliacoes.first.autor, isNull);
      expect(a.avaliacoes.first.resposta, 'Pedimos desculpa, vamos melhorar.');
      expect(a.avaliacoes.last.autor, 'Ana');
      expect(a.avaliacoes.last.minha, isTrue);
      expect(a.avaliacoes.last.etiquetas, ['Rápido']);
    });

    test('desligado, vazio ou lixo nunca rebenta', () {
      expect(AvaliacoesLoja.fromMap({'ligado': false}).ligado, isFalse);
      expect(AvaliacoesLoja.fromMap(null).ligado, isFalse);
      expect(AvaliacoesLoja.fromMap('x').ligado, isFalse);
      final vazio = AvaliacoesLoja.fromMap({'ligado': true});
      expect(vazio.ligado, isTrue);
      expect(vazio.total, 0);
      expect(vazio.mediaComida, isNull);
      expect(vazio.avaliacoes, isEmpty);
      expect(vazio.resumoIa, isNull);
    });

    test('motivos e votos falam a língua do servidor', () {
      expect(MotivoDenuncia.values.map((m) => m.dbName),
          ['ofensiva', 'falsa', 'spam', 'dados_pessoais', 'outro']);
      expect(VotoPrato.gostei.valor, 1);
      expect(VotoPrato.naoGostei.valor, -1);
      expect(VotoPrato.deValor(1), VotoPrato.gostei);
      expect(VotoPrato.deValor(-1), VotoPrato.naoGostei);
      expect(VotoPrato.deValor(0), isNull);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('porta a sério (funções do servidor)', () {
    test('carregar chama avaliacoes_loja_cliente e lê a resposta', () async {
      _respostas['/rpc/avaliacoes_loja_cliente'] = (_) => _respostaDoServidor();
      final r = await AvaliacoesLojaServidor()
          .carregar('loja-1', limite: 20, offset: 40);
      expect(r.total, 2);
      expect(_chamadas('avaliacoes_loja_cliente').single,
          {'p_restaurant_id': 'loja-1', 'p_limite': 20, 'p_offset': 40});
    });

    test('carregar lança quando o servidor falha (o ecrã mostra "tentar outra vez")',
        () async {
      _estadoHttp = 500;
      expect(() => AvaliacoesLojaServidor().carregar('loja-1'), throwsA(anything));
    });

    test('denunciar manda o motivo e o detalhe, e devolve o erro do servidor',
        () async {
      _respostas['/rpc/denunciar_avaliacao'] =
          (_) => {'ok': true, 'ja_denunciada': false};
      final ok = await AvaliacoesLojaServidor()
          .denunciar('r4', MotivoDenuncia.dadosPessoais, detalhe: '  tem um telefone ');
      expect(ok.ok, isTrue);
      expect(_chamadas('denunciar_avaliacao').single, {
        'p_rating_id': 'r4',
        'p_motivo': 'dados_pessoais',
        'p_detalhe': 'tem um telefone',
      });

      _respostas['/rpc/denunciar_avaliacao'] =
          (_) => {'ok': false, 'error': 'limite_diario'};
      final nao = await AvaliacoesLojaServidor().denunciar('r4', MotivoDenuncia.spam);
      expect(nao.ok, isFalse);
      expect(nao.codigo, 'limite_diario');

      _estadoHttp = 500;
      final caiu = await AvaliacoesLojaServidor().denunciar('r4', MotivoDenuncia.spam);
      expect(caiu.ok, isFalse);
      expect(caiu.codigo, 'falha');
    });

    test('votar: gostei = 1, não gostei = -1, retirar = 0', () async {
      _respostas['/rpc/votar_prato'] = (c) => {'ok': true, 'voto': c['p_voto']};
      final porta = AvaliacoesLojaServidor();
      await porta.votarPrato(orderId: 'p1', productId: 'bitoque', voto: VotoPrato.gostei);
      await porta.votarPrato(orderId: 'p1', productId: 'sopa', voto: VotoPrato.naoGostei);
      await porta.votarPrato(orderId: 'p1', productId: 'bitoque', voto: null);
      expect(_chamadas('votar_prato').map((c) => c['p_voto']), [1, -1, 0]);
      expect(_chamadas('votar_prato').first,
          {'p_order_id': 'p1', 'p_product_id': 'bitoque', 'p_voto': 1});
    });

    test('achado-33: polegarAplicavel pergunta ao servidor; sem resposta clara o bloco não aparece',
        () async {
      final porta = AvaliacoesLojaServidor();
      _respostas['/rpc/polegar_pratos_aplicavel'] = (_) => true;
      expect(await porta.polegarAplicavel('p1'), isTrue);
      expect(_chamadas('polegar_pratos_aplicavel').single, {'p_order_id': 'p1'});
      _respostas['/rpc/polegar_pratos_aplicavel'] = (_) => false; // farmácia, teste
      expect(await porta.polegarAplicavel('p1'), isFalse);
      _respostas.remove('/rpc/polegar_pratos_aplicavel'); // o servidor responde null
      expect(await porta.polegarAplicavel('p1'), isFalse);
      _estadoHttp = 500;
      expect(await porta.polegarAplicavel('p1'), isFalse);
    });

    test('mais gostados: lê a lista; se o servidor falhar devolve vazio', () async {
      _respostas['/rpc/pratos_mais_gostados'] = (_) => [
            {'product_id': 'bitoque', 'nome': 'Bitoque', 'gostos': 6, 'nao_gostos': 1},
          ];
      final l = await AvaliacoesLojaServidor().maisGostados('loja-1');
      expect(l.single.productId, 'bitoque');
      _estadoHttp = 500;
      expect(await AvaliacoesLojaServidor().maisGostados('loja-1'), isEmpty);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('interruptor feature_avaliacoes_cliente', () {
    test('existe e, sem resposta do servidor, fica DESLIGADO', () async {
      expect(InterruptoresApp.avaliacoesCliente, 'feature_avaliacoes_cliente');
      InterruptoresApp.instance.esquecer();
      // o servidor de brincar devolve [] e null: a chave ainda não existe
      expect(
          await InterruptoresApp.instance.ligado(InterruptoresApp.avaliacoesCliente),
          isFalse);
    });

    test('ligado no painel, a app apanha', () async {
      InterruptoresApp.instance.esquecer();
      _respostas['/rest/v1/platform_settings'] = (_) => [
            {'key': 'feature_avaliacoes_cliente', 'value': true},
          ];
      expect(
          await InterruptoresApp.instance.ligado(InterruptoresApp.avaliacoesCliente),
          isTrue);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('store', () {
    test('com o interruptor desligado não chama o servidor', () async {
      final porta = _PortaDeBrincar();
      final s = _store(porta, ligado: false);
      await s.carregar();
      expect(s.estado, EstadoAvaliacoesLoja.desligado);
      expect(porta.chamadasCarregar, 0);
    });

    test('servidor diz desligado -> desligado', () async {
      final porta = _PortaDeBrincar()..aoCarregar = (_, __) => AvaliacoesLoja.desligado;
      final s = _store(porta);
      await s.carregar();
      expect(s.estado, EstadoAvaliacoesLoja.desligado);
    });

    test('erro e demora ficam com o motivo certo', () async {
      final porta = _PortaDeBrincar()..erroAoCarregar = Exception('caiu');
      final s = _store(porta);
      await s.carregar();
      expect(s.estado, EstadoAvaliacoesLoja.erro);
      expect(s.erro, ErroAvaliacoesLoja.falha);
      porta.erroAoCarregar = TimeoutException('demorou');
      await s.carregar();
      expect(s.erro, ErroAvaliacoesLoja.tempo);
      porta.erroAoCarregar = null;
      await s.carregar();
      expect(s.estado, EstadoAvaliacoesLoja.pronto);
      expect(s.erro, isNull);
    });

    test('carregar mais junta a página seguinte sem repetir (compara por id)',
        () async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (limite, offset) => AvaliacoesLoja.fromMap(offset == 0
            ? _respostaDoServidor(temMais: true)
            : _respostaDoServidor(avaliacoes: [
                // a r1 repete-se (entrou uma avaliação nova entretanto)
                {'id': 'r1', 'estrelas': 5, 'data': '01/12/2026'},
                {'id': 'r0', 'estrelas': 4, 'data': '30/11/2026'},
              ]));
      final s = _store(porta);
      await s.carregar();
      expect(s.temMais, isTrue);
      await s.carregarMais();
      expect(s.avaliacoes.map((a) => a.id), ['r4', 'r1', 'r0']);
      expect(s.temMais, isFalse);
    });

    test('puxar para atualizar a meio de "ver mais": a página antiga deita-se fora',
        () async {
      // Revisão B6: a página 2 pedida ANTES de recarregar chegava depois e
      // colava-se à lista nova (itens da lista velha misturados com a nova).
      final pagina2 = Completer<AvaliacoesLoja>();
      final porta = _PortaComPaginaLenta(pagina2)
        ..aoCarregar =
            (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor(temMais: true));
      final s = _store(porta);
      await s.carregar();
      final aMeio = s.carregarMais(); // fica à espera da página 2
      expect(s.aCarregarMais, isTrue);
      porta.aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor(
            temMais: true,
            avaliacoes: [
              {'id': 'nova', 'estrelas': 5, 'data': '05/12/2026'},
            ],
          ));
      await s.carregar(); // o cliente puxou para atualizar
      expect(s.avaliacoes.map((a) => a.id), ['nova']);
      expect(s.aCarregarMais, isFalse,
          reason: 'recarregar liberta o botão "Ver mais"');
      pagina2.complete(AvaliacoesLoja.fromMap(_respostaDoServidor(avaliacoes: [
        {'id': 'velha', 'estrelas': 1, 'data': '01/11/2026'},
      ])));
      await aMeio;
      expect(s.avaliacoes.map((a) => a.id), ['nova'],
          reason: 'a página da lista antiga não entra na nova');
      expect(s.temMais, isTrue, reason: 'vale o que a lista nova disse');
      expect(s.estado, EstadoAvaliacoesLoja.pronto);
    });

    test('denúncia aceite tira a avaliação da lista; recusada deixa-a', () async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      final s = _store(porta);
      await s.carregar();
      porta.respostaDenuncia = const ResultadoAvaliacao.falhou('limite_diario');
      final nao = await s.denunciar('r4', MotivoDenuncia.ofensiva);
      expect(nao.ok, isFalse);
      expect(s.avaliacoes.map((a) => a.id), ['r4', 'r1']);
      porta.respostaDenuncia = const ResultadoAvaliacao.ok();
      final sim = await s.denunciar('r4', MotivoDenuncia.ofensiva, detalhe: 'x');
      expect(sim.ok, isTrue);
      expect(s.avaliacoes.map((a) => a.id), ['r1']);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('página do cliente', () {
    testWidgets('nota da comida separada da entrega, lista, resposta e "Mais gostado"',
        (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      await _abrirPagina(t, _store(porta));

      expect(find.text('Tasca da Prova'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('nota_comida')), matching: find.text('4,0')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('nota_comida')),
              matching: find.text('Comida e produtos')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('nota_entrega')), matching: find.text('4,5')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('nota_entrega')),
              matching: find.text('Entrega')),
          findsOneWidget);

      // avaliações: primeiro nome (ou "Cliente"), data, comentário, resposta
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('Cliente'), findsOneWidget);
      expect(find.text('01/12/2026'), findsOneWidget);
      expect(find.text('Bitoque no ponto.'), findsOneWidget);
      expect(find.text('Chegou morno.'), findsOneWidget);
      expect(find.text('Resposta da loja · 04/12/2026'), findsOneWidget);
      expect(find.text('Pedimos desculpa, vamos melhorar.'), findsOneWidget);
      expect(find.text('Rápido'), findsOneWidget);

      // "Mais gostado"
      expect(find.text('Bitoque'), findsOneWidget);
      expect(find.text('75% gostaram (4)'), findsOneWidget);
      expect(find.byType(EtiquetaMaisGostado), findsOneWidget);
      expect(find.text('Mais gostado'), findsOneWidget);

      // sem resumo no servidor, sem cartão de resumo
      expect(find.byKey(const Key('avaliacoes_loja_resumo_ia')), findsNothing);

      // a própria avaliação não se denuncia; a dos outros sim
      expect(find.byKey(const Key('denunciar_r1')), findsNothing);
      expect(find.text('A tua avaliação'), findsOneWidget);
      expect(find.byKey(const Key('denunciar_r4')), findsOneWidget);
    });

    testWidgets('resumo por IA aparece quando o servidor o manda', (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(
            _respostaDoServidor(resumoIa: 'Elogiam o bitoque e a rapidez.'));
      await _abrirPagina(t, _store(porta));
      expect(find.byKey(const Key('avaliacoes_loja_resumo_ia')), findsOneWidget);
      expect(find.text('Elogiam o bitoque e a rapidez.'), findsOneWidget);
      expect(
          find.text(
              'Resumo escrito por IA a partir das avaliações públicas, em 04/12/2026.'),
          findsOneWidget);
    });

    testWidgets('denunciar: escolhe o motivo, envia, a avaliação sai e agradece-se',
        (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      await _abrirPagina(t, _store(porta));

      await t.tap(find.byKey(const Key('denunciar_r4')));
      await t.pumpAndSettle();
      expect(find.text('Denunciar avaliação'), findsOneWidget);
      // sem motivo, o botão não envia
      await t.tap(find.byKey(const Key('denuncia_enviar')));
      await t.pump();
      expect(porta.denuncias, isEmpty);

      await t.tap(find.byKey(const Key('motivo_ofensiva')));
      await t.pump();
      await t.enterText(find.byKey(const Key('denuncia_detalhe')), 'insultos');
      await t.tap(find.byKey(const Key('denuncia_enviar')));
      await t.pumpAndSettle();

      expect(porta.denuncias.single.id, 'r4');
      expect(porta.denuncias.single.motivo, MotivoDenuncia.ofensiva);
      expect(porta.denuncias.single.detalhe, 'insultos');
      expect(find.text('Denunciar avaliação'), findsNothing);
      expect(find.text('Chegou morno.'), findsNothing,
          reason: 'a avaliação denunciada sai logo da lista');
      expect(find.text('Bitoque no ponto.'), findsOneWidget);
      expect(
          find.text(
              'Obrigado. A avaliação fica escondida até a nossa equipa a analisar.'),
          findsOneWidget);
    });

    testWidgets('denúncia recusada: o erro aparece DENTRO da folha e nada some',
        (t) async {
      final porta = _PortaDeBrincar()
        ..respostaDenuncia = const ResultadoAvaliacao.falhou('limite_diario')
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      await _abrirPagina(t, _store(porta));
      await t.tap(find.byKey(const Key('denunciar_r4')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('motivo_spam')));
      await t.pump();
      await t.tap(find.byKey(const Key('denuncia_enviar')));
      await t.pumpAndSettle();

      expect(find.text('Denunciar avaliação'), findsOneWidget,
          reason: 'a folha continua aberta');
      expect(
          find.descendant(
              of: find.byKey(const Key('denuncia_erro')),
              matching:
                  find.text('Já fizeste muitas denúncias hoje. Tenta amanhã.')),
          findsNothing);
      expect(find.byKey(const Key('denuncia_erro')), findsOneWidget);
      expect(find.text('Já fizeste muitas denúncias hoje. Tenta amanhã.'),
          findsOneWidget);

      // demora da rede tem frase própria
      porta.respostaDenuncia = const ResultadoAvaliacao.falhou('tempo');
      await t.tap(find.byKey(const Key('denuncia_enviar')));
      await t.pumpAndSettle();
      expect(
          find.text(
              'A denúncia está a demorar a seguir. Verifica a ligação e tenta outra vez.'),
          findsOneWidget);
    });

    testWidgets('loja sem avaliações: diz que ainda não há e quem pode avaliar',
        (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap({
              'ligado': true,
              'total': 0,
              'entrega': {'total': 0, 'media': null},
              'avaliacoes': <dynamic>[],
              'mais_gostados': <dynamic>[],
            });
      await _abrirPagina(t, _store(porta));
      expect(find.byKey(const Key('avaliacoes_loja_vazio')), findsOneWidget);
      expect(find.text('Ainda sem avaliações públicas.'), findsOneWidget);
      expect(find.text('Só avalia quem recebeu um pedido desta loja.'), findsOneWidget);
      expect(find.text('Ainda sem nota'), findsNWidgets(2));
      expect(find.text('Os pratos mais gostados'), findsNothing);
    });

    testWidgets('erro a carregar: mensagem clara e "Tentar outra vez" volta a pedir',
        (t) async {
      final porta = _PortaDeBrincar()..erroAoCarregar = TimeoutException('x');
      await _abrirPagina(t, _store(porta));
      expect(
          find.text(
              'As avaliações estão a demorar a chegar. Verifica a ligação e tenta outra vez.'),
          findsOneWidget);
      porta
        ..erroAoCarregar = null
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      await t.tap(find.text('Tentar outra vez'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Bitoque no ponto.'), findsOneWidget);
      expect(porta.chamadasCarregar, 2);
    });

    testWidgets('interruptor desligado: a página não mostra avaliações nenhumas',
        (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor());
      await _abrirPagina(t, _store(porta, ligado: false));
      expect(find.text('As avaliações ainda não estão disponíveis.'), findsOneWidget);
      expect(find.text('Bitoque no ponto.'), findsNothing);
      expect(porta.chamadasCarregar, 0);
    });

    testWidgets('"Ver mais avaliações" traz a página seguinte', (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (limite, offset) => AvaliacoesLoja.fromMap(offset == 0
            ? _respostaDoServidor(temMais: true)
            : _respostaDoServidor(avaliacoes: [
                {
                  'id': 'r0',
                  'estrelas': 4,
                  'comentario': 'Boa sopa.',
                  'data': '30/11/2026',
                  'autor': 'Rui',
                },
              ]));
      await _abrirPagina(t, _store(porta));
      expect(find.text('Boa sopa.'), findsNothing);
      await t.tap(find.byKey(const Key('avaliacoes_loja_ver_mais')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Boa sopa.'), findsOneWidget);
      expect(find.text('Rui'), findsOneWidget);
      expect(find.byKey(const Key('avaliacoes_loja_ver_mais')), findsNothing);
    });

    testWidgets('a foto do cliente aparece na avaliação (balde privado)', (t) async {
      final porta = _PortaDeBrincar()
        ..aoCarregar = (_, __) => AvaliacoesLoja.fromMap(_respostaDoServidor(avaliacoes: [
              {
                'id': 'r1',
                'estrelas': 5,
                'data': '01/12/2026',
                'autor': 'Ana',
                'foto':
                    'https://x.supabase.co/storage/v1/object/public/order-photos/u/avaliacao_p1_1.jpg',
              },
            ]));
      await t.runAsync(() async {
        await _abrirPagina(t, _store(porta));
        await _esperar(
            t, () => find.byKey(const Key('avaliacao_foto_r1')).evaluate().isNotEmpty);
      });
      expect(find.byKey(const Key('avaliacao_foto_r1')), findsOneWidget);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('polegar por prato (ecrã de avaliar)', () {
    Future<void> montar(WidgetTester t, _PortaDeBrincar porta) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: VotosPratos(
            orderId: 'p1',
            porta: porta,
            pratos: const [
              (productId: 'bitoque', nome: 'Bitoque'),
              (productId: 'sopa', nome: 'Sopa'),
              (productId: 'bitoque', nome: 'Bitoque'), // segunda linha do mesmo prato
            ],
          ),
        ),
      ));
      await t.pump();
      await t.pump();
    }

    testWidgets('um prato por linha, com o voto que já tinha dado', (t) async {
      final porta = _PortaDeBrincar()..meus = {'sopa': VotoPrato.naoGostei};
      await montar(t, porta);
      expect(find.text('Gostaste de cada prato?'), findsOneWidget);
      expect(find.text('Bitoque'), findsOneWidget, reason: 'prato repetido aparece uma vez');
      expect(find.text('Sopa'), findsOneWidget);
      final naoGosteiSopa =
          t.widget<IconButton>(find.descendant(
              of: find.byKey(const Key('voto_nao_gostei_sopa')),
              matching: find.byType(IconButton)));
      expect(naoGosteiSopa.isSelected, isTrue);
    });

    testWidgets('tocar grava; tocar outra vez no mesmo retira', (t) async {
      final porta = _PortaDeBrincar();
      await montar(t, porta);
      await t.tap(find.byKey(const Key('voto_gostei_bitoque')));
      await t.pump();
      await t.pump();
      expect(porta.votos.single,
          (pedido: 'p1', prato: 'bitoque', voto: VotoPrato.gostei));
      await t.tap(find.byKey(const Key('voto_gostei_bitoque')));
      await t.pump();
      await t.pump();
      expect(porta.votos.last, (pedido: 'p1', prato: 'bitoque', voto: null));
      await t.tap(find.byKey(const Key('voto_nao_gostei_sopa')));
      await t.pump();
      await t.pump();
      expect(porta.votos.last,
          (pedido: 'p1', prato: 'sopa', voto: VotoPrato.naoGostei));
    });

    testWidgets('se o servidor recusar, o polegar volta atrás e diz porquê ali mesmo',
        (t) async {
      final porta = _PortaDeBrincar()
        ..respostaVoto = const ResultadoAvaliacao.falhou('pedido_nao_entregue');
      await montar(t, porta);
      await t.tap(find.byKey(const Key('voto_gostei_bitoque')));
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('votos_pratos_erro')), findsOneWidget);
      expect(
          find.text('Só podes votar nos pratos de um pedido que já recebeste.'),
          findsOneWidget);
      final gostei = t.widget<IconButton>(find.descendant(
          of: find.byKey(const Key('voto_gostei_bitoque')),
          matching: find.byType(IconButton)));
      expect(gostei.isSelected, isFalse);
    });

    testWidgets('com o interruptor desligado não aparece', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.avaliacoesCliente: false});
      await montar(t, _PortaDeBrincar());
      expect(find.byKey(const Key('votos_pratos')), findsNothing);
    });

    testWidgets('achado-33: farmácia ou pedido de teste — o bloco nem aparece, sem erro',
        (t) async {
      final porta = _PortaDeBrincar()..aplicavel = false;
      await montar(t, porta);
      expect(porta.perguntasAplicavel, ['p1'],
          reason: 'pergunta ao servidor pelo pedido que está a ser avaliado');
      expect(find.byKey(const Key('votos_pratos')), findsNothing);
      expect(find.text('Gostaste de cada prato?'), findsNothing);
      expect(find.byKey(const Key('voto_gostei_bitoque')), findsNothing);
      expect(find.byKey(const Key('votos_pratos_erro')), findsNothing);
      expect(porta.chamadasMeusVotos, 0, reason: 'nem vai buscar os votos');
    });

    testWidgets('achado-33: pedido normal — pergunta ao servidor e mostra os polegares',
        (t) async {
      final porta = _PortaDeBrincar();
      await montar(t, porta);
      expect(porta.perguntasAplicavel, ['p1']);
      expect(find.byKey(const Key('votos_pratos')), findsOneWidget);
      expect(porta.chamadasMeusVotos, 1);
    });

    testWidgets('achado-33: se o servidor só disser nao_aplicavel ao votar, o bloco esconde-se sem erro',
        (t) async {
      final porta = _PortaDeBrincar()
        ..respostaVoto = const ResultadoAvaliacao.falhou('nao_aplicavel');
      await montar(t, porta);
      expect(find.byKey(const Key('votos_pratos')), findsOneWidget);
      await t.tap(find.byKey(const Key('voto_gostei_bitoque')));
      await t.pump();
      await t.pump();
      expect(porta.votos, hasLength(1));
      expect(find.byKey(const Key('votos_pratos')), findsNothing);
      expect(find.byKey(const Key('votos_pratos_erro')), findsNothing);
      expect(find.textContaining('Não foi possível'), findsNothing);
    });

    test('o ecrã de avaliar a loja mostra os polegares dos pratos do pedido', () {
      final fonte = File('lib/screens/rating_screen.dart').readAsStringSync();
      expect(fonte, contains('VotosPratos('));
      expect(fonte, contains('if (_avaliaLoja) ...['));
      expect(fonte, contains('(productId: i.productId, nome: i.name)'));
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('etiqueta "Mais gostado" (dado e widget prontos para o menu)', () {
    testWidgets('só o prato que é dos mais gostados leva a etiqueta', (t) async {
      final porta = _PortaDeBrincar()
        ..gostados = const [
          PratoMaisGostado(productId: 'bitoque', nome: 'Bitoque', gostos: 6, naoGostos: 1),
        ];
      MaisGostadosDaLoja.portaParaTeste = porta;
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Column(children: [
            EtiquetaMaisGostadoSe(restaurantId: 'loja-1', productId: 'bitoque'),
            EtiquetaMaisGostadoSe(restaurantId: 'loja-1', productId: 'sopa'),
          ]),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.byType(EtiquetaMaisGostado), findsOneWidget);
      expect(find.text('Mais gostado'), findsOneWidget);
      expect(porta.chamadasGostados, 1,
          reason: 'dois pratos da mesma loja = uma ida ao servidor');
    });

    test('com o interruptor desligado nem se pergunta ao servidor', () async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.avaliacoesCliente: false});
      final porta = _PortaDeBrincar();
      MaisGostadosDaLoja.portaParaTeste = porta;
      expect(await MaisGostadosDaLoja.ids('loja-1'), isEmpty);
      expect(porta.chamadasGostados, 0);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('entrada: a nota da loja abre as avaliações', () {
    Widget nota() => const MaterialApp(
          home: Scaffold(
            body: Center(
              child: NotaLojaAvaliacoes(
                restaurantId: 'loja-1',
                restaurantName: 'Tasca da Prova',
                media: 5.0,
                total: 3,
              ),
            ),
          ),
        );

    testWidgets('desligado: só a nota, sem toque', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.avaliacoesCliente: false});
      await t.pumpWidget(nota());
      await t.pump();
      expect(find.text('5,0 (3)'), findsOneWidget);
      expect(find.byKey(const Key('nota_loja_loja-1')), findsNothing);
    });

    testWidgets('ligado: tocar abre a página de avaliações dessa loja', (t) async {
      // Ecrã alto: a lista da página é preguiçosa.
      t.view.physicalSize = const Size(1080, 4200);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      _respostas['/rpc/avaliacoes_loja_cliente'] = (_) => _respostaDoServidor();
      await t.runAsync(() async {
        await t.pumpWidget(nota());
        await _esperar(
            t, () => find.byKey(const Key('nota_loja_loja-1')).evaluate().isNotEmpty);
        await t.tap(find.byKey(const Key('nota_loja_loja-1')));
        await _esperar(
            t, () => find.text('Bitoque no ponto.').evaluate().isNotEmpty);
      });
      expect(find.byType(AvaliacoesLojaScreen), findsOneWidget);
      expect(find.text('Bitoque no ponto.'), findsOneWidget);
      expect(_chamadas('avaliacoes_loja_cliente').first['p_restaurant_id'], 'loja-1');
    });

    testWidgets('sem nota não desenha nada', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: NotaLojaAvaliacoes(
              restaurantId: 'x', restaurantName: 'X', media: null),
        ),
      ));
      await t.pump();
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets('detalhes do pedido: a ligação só aparece ligada e com loja',
        (t) async {
      Widget ligacao(String? id, {bool parceira = true}) => MaterialApp(
            home: Scaffold(
              body: LigacaoAvaliacoesLoja(
                  restaurantId: id,
                  restaurantName: 'Tasca',
                  lojaParceira: parceira),
            ),
          );
      await t.pumpWidget(ligacao('loja-1'));
      await t.pump();
      expect(find.text('Ver avaliações da loja'), findsOneWidget);
      await t.pumpWidget(ligacao(null));
      await t.pump();
      expect(find.text('Ver avaliações da loja'), findsNothing);
      // Revisão B6: loja não parceira nunca é avaliada -> a ligação levava a
      // uma página sempre vazia.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ligacao('loja-1', parceira: false));
      await t.pump();
      expect(find.text('Ver avaliações da loja'), findsNothing);
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.avaliacoesCliente: false});
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ligacao('loja-1'));
      await t.pump();
      expect(find.text('Ver avaliações da loja'), findsNothing);
    });

    test('os dois pontos de entrada estão ligados nos ecrãs', () {
      final lista = File('lib/screens/restaurants_screen.dart').readAsStringSync();
      expect(lista, contains('NotaLojaAvaliacoes('));
      expect(lista, contains('store.avgRatingFor(business.id) ?? business.avgRating'));
      final detalhes = File('lib/screens/order_details_screen.dart').readAsStringSync();
      expect(detalhes, contains('LigacaoAvaliacoesLoja('));
      expect(detalhes, contains('lojaParceira: order.isPartnerStore'));
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('painel admin (PT-BR): moderação', () {
    final denunciada = {
      'id': 'r4',
      'loja_id': 'loja-1',
      'loja': 'Tasca da Prova',
      'estrelas': 3,
      'comentario': 'Texto denunciado.',
      'etiquetas': <String>[],
      'foto': null,
      'resposta': null,
      'data': '03/12/2026 12:00',
      'cliente': 'Duarte Reis',
      'pedido': 'd1',
      'privada': false,
      'escondida': false,
      'denuncias_pendentes': 1,
      'denuncias': [
        {
          'motivo': 'ofensiva',
          'detalhe': 'insultos',
          'estado': 'pendente',
          'data': '04/12/2026 09:30',
        },
      ],
    };

    void servidorAdmin() {
      _respostas['/rest/v1/platform_settings'] = (_) => [
            {'key': 'feature_avaliacoes_cliente', 'value': true},
            {'key': 'avaliacoes_mais_gostado_min_votos', 'value': 5},
          ];
      _respostas['/rpc/admin_avaliacoes_moderacao'] = (c) =>
          c['p_filtro'] == 'denunciadas' ? [denunciada] : <dynamic>[];
      _respostas['/rpc/admin_moderar_avaliacao'] =
          (c) => {'ok': true, 'escondida': c['p_esconder'], 'denuncias_fechadas': 1};
      _respostas['/rpc/admin_update_setting'] = (c) => {'key': c['p_key'], 'value': c['p_value']};
    }

    Future<void> abrir(WidgetTester t) async {
      t.view.physicalSize = const Size(1080, 3000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(home: AdminAvaliacoesLojasScreen()));
      await _esperar(
          t, () => find.byKey(const Key('admin_avaliacao_r4')).evaluate().isNotEmpty);
    }

    testWidgets('vê as denúncias com loja, cliente, motivo e detalhe', (t) async {
      servidorAdmin();
      await t.runAsync(() => abrir(t));
      expect(find.text('Avaliações das lojas'), findsOneWidget);
      expect(find.text('Tasca da Prova'), findsOneWidget);
      expect(find.text('Cliente: Duarte Reis'), findsOneWidget);
      expect(find.text('Texto denunciado.'), findsOneWidget);
      expect(find.text('1 denúncia por analisar'), findsOneWidget);
      expect(
          find.text(
              '• Linguagem ofensiva: "insultos" — 04/12/2026 09:30 (por analisar)'),
          findsOneWidget);
      expect(_chamadas('admin_avaliacoes_moderacao').first['p_filtro'], 'denunciadas');
      // interruptor e mínimo de votos lidos do servidor
      expect(
          t.widget<SwitchListTile>(find.byKey(const Key('admin_avaliacoes_interruptor'))).value,
          isTrue);
      expect(find.byKey(const Key('admin_avaliacoes_min_valor')), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('achado-32: denúncia do dono da loja aparece marcada e a avaliação continua visível',
        (t) async {
      servidorAdmin();
      final doDono = Map<String, dynamic>.from(denunciada)
        ..['denuncias'] = [
          {
            'motivo': 'falsa',
            'detalhe': null,
            'estado': 'pendente',
            'esconde': false,
            'do_dono': true,
            'data': '04/12/2026 09:30',
          },
        ];
      final jaReposta = Map<String, dynamic>.from(denunciada)
        ..['id'] = 'r10'
        ..['denuncias'] = [
          {
            'motivo': 'spam',
            'detalhe': null,
            'estado': 'pendente',
            'esconde': false,
            'do_dono': false,
            'data': '05/12/2026 10:00',
          },
          {
            'motivo': 'ofensiva',
            'detalhe': null,
            'estado': 'improcedente',
            'esconde': true,
            'do_dono': false,
            'data': '04/12/2026 08:00',
          },
        ];
      _respostas['/rpc/admin_avaliacoes_moderacao'] = (_) => [doDono, jaReposta];
      await t.runAsync(() => abrir(t));
      // continua na lista das denunciadas, com a denúncia por analisar
      expect(find.text('1 denúncia por analisar'), findsNWidgets(2));
      expect(find.text('Denúncia do dono da loja — não escondeu'), findsOneWidget);
      expect(find.text('Avaliação já reposta por você — não escondeu de novo'),
          findsOneWidget);
      expect(find.text('Continua visível para os clientes'), findsNWidgets(2));
      // não escondeu: o botão recusa a denúncia, não há nada para "repor"
      expect(find.text('Recusar denúncia'), findsNWidgets(2));
      expect(find.text('Recusar denúncia e repor'), findsNothing);
      expect(find.byKey(const Key('admin_avaliacao_esconder_r4')), findsOneWidget);
    });

    testWidgets('denúncia que esconde: não diz "continua visível"', (t) async {
      servidorAdmin();
      await t.runAsync(() => abrir(t));
      expect(find.text('Continua visível para os clientes'), findsNothing);
      expect(find.text('Visível para os clientes'), findsNothing);
      expect(find.text('Denúncia do dono da loja — não escondeu'), findsNothing);
    });

    testWidgets('esconder pede confirmação e chama admin_moderar_avaliacao', (t) async {
      servidorAdmin();
      await t.runAsync(() async {
        await abrir(t);
        await t.tap(find.byKey(const Key('admin_avaliacao_esconder_r4')));
        await _esperar(
            t, () => find.text('Esconder esta avaliação?').evaluate().isNotEmpty);
        expect(_chamadas('admin_moderar_avaliacao'), isEmpty,
            reason: 'sem confirmar não se esconde nada');
        await t.tap(find.byKey(const Key('admin_avaliacao_confirmar')));
        await _esperar(t, () => _chamadas('admin_moderar_avaliacao').isNotEmpty);
        await _esperar(
            t,
            () => find
                .text('Avaliação escondida dos clientes.')
                .evaluate()
                .isNotEmpty);
      });
      expect(_chamadas('admin_moderar_avaliacao').single,
          {'p_rating_id': 'r4', 'p_esconder': true});
      expect(find.text('Avaliação escondida dos clientes.'), findsOneWidget);
    });

    testWidgets('repor (recusar a denúncia) manda p_esconder = false', (t) async {
      servidorAdmin();
      await t.runAsync(() async {
        await abrir(t);
        expect(find.text('Recusar denúncia e repor'), findsOneWidget);
        await t.tap(find.byKey(const Key('admin_avaliacao_repor_r4')));
        await _esperar(
            t, () => find.text('Repor esta avaliação?').evaluate().isNotEmpty);
        await t.tap(find.byKey(const Key('admin_avaliacao_confirmar')));
        await _esperar(t, () => _chamadas('admin_moderar_avaliacao').isNotEmpty);
        await _esperar(
            t,
            () => find
                .text('Avaliação reposta: os clientes voltam a vê-la.')
                .evaluate()
                .isNotEmpty);
      });
      expect(_chamadas('admin_moderar_avaliacao').single,
          {'p_rating_id': 'r4', 'p_esconder': false});
    });

    testWidgets('liga/desliga a página e muda os votos mínimos pelo admin_update_setting',
        (t) async {
      servidorAdmin();
      await t.runAsync(() async {
        await abrir(t);
        await t.tap(find.byKey(const Key('admin_avaliacoes_interruptor')));
        await _esperar(t, () => _chamadas('admin_update_setting').isNotEmpty);
        await _esperar(
            t,
            () => !t
                .widget<SwitchListTile>(
                    find.byKey(const Key('admin_avaliacoes_interruptor')))
                .value);
        await t.tap(find.byKey(const Key('admin_avaliacoes_min_mais')));
        await _esperar(t, () => _chamadas('admin_update_setting').length >= 2);
        await _esperar(t, () => find.text('6').evaluate().isNotEmpty);
      });
      expect(_chamadas('admin_update_setting'), [
        {'p_key': 'feature_avaliacoes_cliente', 'p_value': false},
        {'p_key': 'avaliacoes_mais_gostado_min_votos', 'p_value': 6},
      ]);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('servidor em baixo: o erro aparece na tela, com "Tentar de novo"',
        (t) async {
      _estadoHttp = 500;
      await t.runAsync(() async {
        await t.pumpWidget(const MaterialApp(home: AdminAvaliacoesLojasScreen()));
        await _esperar(
            t, () => find.byKey(const Key('admin_avaliacoes_erro')).evaluate().isNotEmpty);
      });
      expect(find.byKey(const Key('admin_avaliacoes_erro')), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
    });

    test('está no menu do admin, na secção dos clientes, fora do arquivo', () {
      final seccao = adminMenuSections()
          .where((s) => !s.archived)
          .firstWhere((s) => s.items.any((i) => i.id == 'clientes_avaliacoes_lojas_moderacao'));
      final item =
          seccao.items.firstWhere((i) => i.id == 'clientes_avaliacoes_lojas_moderacao');
      expect(seccao.id, 'clientes');
      expect(item.title, 'Avaliações das lojas (moderação)');
      expect(item.builder(), isA<AdminAvaliacoesLojasScreen>());
      expect(item.matches('denuncias'), isTrue);
      expect(item.matches('moderação'), isTrue);
    });
  });
  test('B6: a página da loja abre as avaliações pela nota e mostra o "Mais gostado" no prato', () {
    final menu = File('lib/screens/restaurant_menu_screen.dart').readAsStringSync();
    // A nota do cabeçalho é o widget que abre a página (com o interruptor
    // desligado desenha só a nota), não o chip mudo de antes.
    expect(menu, contains('NotaLojaAvaliacoes('));
    expect(menu, contains('total: model!.ratingsCount'));
    expect(menu, isNot(contains('icon: Icons.star_rounded,\n                  label: rating.toStringAsFixed(1)')));
    // Sem avaliações carregadas, a média que já vem com a loja.
    expect(menu, contains('store.avgRatingFor(model!.id) ?? model!.avgRating'));
    // A etiqueta vai no cartão do prato, com a loja do próprio produto.
    expect(menu, contains('EtiquetaMaisGostadoSe('));
    expect(menu, contains('restaurantId: product.restaurantId,\n                          productId: product.id'));
  });
}
