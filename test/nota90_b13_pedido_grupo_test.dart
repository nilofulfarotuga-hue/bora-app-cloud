// nota-90-2026-12-05 · B13 — Pedido em grupo.
//
// O que estes testes guardam:
//   - o fecho: os pratos das 3 pessoas entram no carrinho de quem abriu, cada
//     um com o nome de quem o pediu, pelo preço do PricingService;
//   - as recusas chegam ao ecrã com a frase certa e sem perder o que a pessoa
//     tinha no carrinho: prazo passado, limite excedido, grupo fechado, opções
//     obrigatórias em falta;
//   - convidado que sai, anfitrião que cancela, a mesma pessoa em dois
//     telemóveis, loja que fecha a meio;
//   - o link (/#/grupo/CODIGO), o interruptor (desligado na app) e o painel;
//   - a proposta SQL cumpre as regras da casa.
//
// A prova das funções do servidor (3 pessoas até "fechado" e "pago", com as
// recusas) está em docs/propostas/nota-90-2026-12-05/b13/.
import 'dart:async';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/models/pedido_grupo.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_pedidos_grupo_screen.dart';
import 'package:bora_app/screens/client/pedido_grupo/pedido_grupo_criar_screen.dart';
import 'package:bora_app/screens/client/pedido_grupo/pedido_grupo_entrar_screen.dart';
import 'package:bora_app/screens/client/pedido_grupo/pedido_grupo_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pedido_grupo_service.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/pedido_grupo_store.dart';
import 'package:bora_app/widgets/pedido_grupo_faixa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _proposta =
    'supabase/migrations/PROPOSTA_20261205_nota90_b13_pedido_grupo.sql';
const _codigo = 'ABCDEFGHJK';
const _loja = 'r-tasca';

class _Prato {
  _Prato(this.id, this.productId, this.quantidade, this.opcoes, this.nota);
  final String id;
  final String productId;
  final int quantidade;
  final List<SelectedOption> opcoes;
  final String? nota;
}

/// O servidor a fingir: as mesmas regras e as mesmas razões das funções
/// `pedido_grupo_*`, em memória. [eu] é quem está neste telemóvel.
class _Servidor implements PedidoGrupoApi {
  _Servidor({this.eu = 'Ana', this.limiteCents, this.lojaParceira = true});

  String eu;
  final String anfitriao = 'Ana';
  int? limiteCents;
  bool lojaParceira;
  bool lojaAberta = true;
  bool prazoPassado = false;
  String estado = 'aberto';
  String? pedidoId;

  /// Preço de catálogo (cêntimos) e nome de cada produto da loja do grupo.
  final Map<String, (String, int)> catalogo = {
    'p-bife': ('Bife à casa', 950),
    'p-sopa': ('Sopa do dia', 250),
    'p-menu': ('Menu com escolha', 800),
    'p-agua': ('Água', 100),
  };

  /// Produtos com grupo de opções obrigatório.
  final Set<String> comOpcoesObrigatorias = {'p-menu'};

  /// Produtos que saíram do catálogo depois de alguém os pedir.
  final Set<String> indisponiveis = {};

  final Map<String, List<_Prato>> pratos = {'Ana': []};
  final List<String> chamadas = [];
  FalhaPedidoGrupo? falhaAoLer;
  FalhaPedidoGrupo? falhaAoLigar =
      const FalhaPedidoGrupo(RecusaPedidoGrupo.pedidoNaoEncontrado);
  int _seq = 0;

  FalhaPedidoGrupo _recusa(String razao, [Map<String, dynamic> mais = const {}]) =>
      FalhaPedidoGrupo(RecusaPedidoGrupo.daChave(razao),
          dados: {'ok': false, 'reason': razao, ...mais});

  int _totalDe(String nome) => (pratos[nome] ?? const [])
      .fold(0, (s, p) => s + catalogo[p.productId]!.$2 * p.quantidade);

  void porDeFora(String nome, String productId, int quantidade,
      {List<SelectedOption> opcoes = const [], String? nota}) {
    pratos.putIfAbsent(nome, () => []).add(
        _Prato('i${_seq++}', productId, quantidade, opcoes, nota));
  }

  Map<String, dynamic> _vista() {
    if (!pratos.containsKey(eu)) throw _recusa('NAO_ES_DO_GRUPO');
    return {
      'ok': true,
      'codigo': _codigo,
      'estado': estado,
      'restaurant_id': _loja,
      'loja_nome': 'Tasca do Zé',
      'loja_aberta': lojaAberta,
      'anfitriao_nome': anfitriao,
      'sou_anfitriao': eu == anfitriao,
      'prazo': null,
      'prazo_passado': prazoPassado,
      'limite_por_pessoa_cents': limiteCents,
      'meu_total_cents': _totalDe(eu),
      'pedido_id': eu == anfitriao ? pedidoId : null,
      'pessoas': [
        for (final e in pratos.entries)
          {
            'nome': e.key,
            'eu': e.key == eu,
            'anfitriao': e.key == anfitriao,
            'itens': [
              for (final p in e.value)
                {
                  if (e.key == eu) 'id': p.id,
                  'product_id': p.productId,
                  'produto': catalogo[p.productId]!.$1,
                  'quantidade': p.quantidade,
                  'opcoes': p.opcoes.map((o) => o.toJson()).toList(),
                  'nota': p.nota,
                  if (e.key == eu)
                    'preco_unit_cents': catalogo[p.productId]!.$2,
                },
            ],
          },
      ],
    };
  }

  void _soAberto() {
    if (estado == 'fechado') throw _recusa('GRUPO_FECHADO');
    if (estado == 'cancelado') throw _recusa('GRUPO_CANCELADO');
    if (estado == 'pago') throw _recusa('GRUPO_PAGO');
    if (prazoPassado) throw _recusa('PRAZO_PASSADO');
  }

  @override
  Future<EspreitaPedidoGrupo> espreitar(String codigo) async {
    chamadas.add('espreitar');
    if (codigo != _codigo) throw _recusa('NAO_ENCONTRADO');
    return EspreitaPedidoGrupo.doServidor({
      'ok': true,
      'codigo': _codigo,
      'estado': estado,
      'loja_nome': 'Tasca do Zé',
      'anfitriao_nome': anfitriao,
      'prazo_passado': prazoPassado,
      'limite_por_pessoa_cents': limiteCents,
    });
  }

  ({String restaurantId, String nome, int? prazoMinutos, int? limiteCents})?
      criadoCom;
  FalhaPedidoGrupo? falhaAoCriar;

  @override
  Future<PedidoGrupo> criar({
    required String restaurantId,
    required String nome,
    int? prazoMinutos,
    int? limiteCents,
  }) async {
    chamadas.add('criar');
    if (falhaAoCriar != null) throw falhaAoCriar!;
    criadoCom = (
      restaurantId: restaurantId,
      nome: nome,
      prazoMinutos: prazoMinutos,
      limiteCents: limiteCents,
    );
    this.limiteCents = limiteCents;
    return PedidoGrupo.doServidor(_vista());
  }

  @override
  Future<PedidoGrupo> entrar(String codigo, String nome) async {
    chamadas.add('entrar:$nome');
    if (estado != 'aberto') throw _recusa('GRUPO_FECHADO');
    if (prazoPassado) throw _recusa('PRAZO_PASSADO');
    eu = nome;
    pratos.putIfAbsent(nome, () => []);
    return PedidoGrupo.doServidor(_vista());
  }

  @override
  Future<PedidoGrupo> ler(String codigo) async {
    chamadas.add('ler');
    if (falhaAoLer != null) throw falhaAoLer!;
    return PedidoGrupo.doServidor(_vista());
  }

  @override
  Future<PedidoGrupo> porItem(
    String codigo, {
    required String productId,
    required int quantidade,
    List<SelectedOption> opcoes = const [],
    String? nota,
  }) async {
    chamadas.add('porItem:$productId');
    _soAberto();
    final produto = catalogo[productId];
    if (produto == null) throw _recusa('PRODUTO_DE_OUTRA_LOJA');
    if (comOpcoesObrigatorias.contains(productId) && opcoes.isEmpty) {
      throw _recusa('OPCOES_EM_FALTA');
    }
    final limite = limiteCents;
    if (limite != null) {
      final gasto = _totalDe(eu);
      if (gasto + produto.$2 * quantidade > limite) {
        throw _recusa('LIMITE_EXCEDIDO', {
          'limite_cents': limite,
          'gasto_cents': gasto,
          'falta_cents': limite - gasto,
        });
      }
    }
    porDeFora(eu, productId, quantidade, opcoes: opcoes, nota: nota);
    return PedidoGrupo.doServidor(_vista());
  }

  @override
  Future<PedidoGrupo> tirarItem(String codigo, String itemId) async {
    chamadas.add('tirarItem');
    _soAberto();
    final meus = pratos[eu]!;
    if (!meus.any((p) => p.id == itemId)) throw _recusa('ITEM_NAO_E_TEU');
    meus.removeWhere((p) => p.id == itemId);
    return PedidoGrupo.doServidor(_vista());
  }

  @override
  Future<void> sair(String codigo) async {
    chamadas.add('sair');
    if (eu == anfitriao) throw _recusa('ANFITRIAO_NAO_SAI');
    _soAberto();
    pratos.remove(eu);
  }

  @override
  Future<FechoPedidoGrupo> fechar(String codigo) async {
    chamadas.add('fechar');
    if (eu != anfitriao) throw _recusa('SO_O_ANFITRIAO');
    if (estado == 'cancelado') throw _recusa('GRUPO_CANCELADO');
    if (pratos.values.every((l) => l.isEmpty)) throw _recusa('SEM_ITENS');
    final jaEstava = estado == 'fechado';
    estado = 'fechado';
    return FechoPedidoGrupo.doServidor({
      'ok': true,
      'codigo': _codigo,
      'estado': 'fechado',
      'ja_estava_fechado': jaEstava,
      'restaurant_id': _loja,
      'loja_nome': 'Tasca do Zé',
      'loja_parceira': lojaParceira,
      'itens': [
        for (final e in pratos.entries)
          for (final p in e.value)
            {
              'pessoa': e.key,
              'product_id': p.productId,
              'produto': catalogo[p.productId]!.$1,
              'quantidade': p.quantidade,
              'opcoes': p.opcoes.map((o) => o.toJson()).toList(),
              'nota': p.nota,
              'disponivel': !indisponiveis.contains(p.productId),
              'preco_base': catalogo[p.productId]!.$2 / 100,
              'extras': 0,
              'deposit_units': 0,
              'age_restricted': false,
              'variable_weight': false,
            },
      ],
    });
  }

  @override
  Future<void> cancelar(String codigo) async {
    chamadas.add('cancelar');
    if (eu != anfitriao) throw _recusa('SO_O_ANFITRIAO');
    estado = 'cancelado';
  }

  @override
  Future<String?> ligarPedido(String codigo) async {
    chamadas.add('ligarPedido');
    if (falhaAoLigar != null) throw falhaAoLigar!;
    estado = 'pago';
    return pedidoId = 'pedido-1';
  }

  int vezes(String chamada) => chamadas.where((c) => c == chamada).length;
}

CartStore _carrinho({
  String? loja = _loja,
  bool parceira = true,
  bool fechada = false,
}) =>
    CartStore()
      ..configureSession(
        serviceType: OrderServiceType.restaurant,
        isPartnerStore: parceira,
        vendorName: 'Tasca do Zé',
        vendorRestaurantId: loja,
        vendorFechada: fechada,
        distanceKm: 2.0,
      );

CartItem _linha(String productId, String nome, double preco,
        {int quantidade = 1, List<SelectedOption> opcoes = const []}) =>
    CartItem(
      productId: productId,
      name: nome,
      price: preco,
      basePrice: preco,
      quantity: quantidade,
      selectedOptions: opcoes,
    );

String? _para(CartItem i) {
  for (final o in i.selectedOptions) {
    if (o.group == PedidoGrupo.grupoPara) return o.items.single;
  }
  return null;
}

/// Um grupo com pratos de três pessoas: a Ana (abriu), o Bruno e a Carla.
_Servidor _grupoDeTres({bool lojaParceira = true}) =>
    _Servidor(lojaParceira: lojaParceira)
      ..porDeFora('Ana', 'p-bife', 1)
      ..porDeFora('Bruno', 'p-sopa', 2, nota: 'sem sal')
      ..porDeFora('Carla', 'p-bife', 1)
      ..porDeFora('Carla', 'p-menu', 1, opcoes: const [
        SelectedOption(group: 'Bebida', items: ['Sumo']),
      ]);

Future<PedidoGrupoStore> _aberto(_Servidor s) async {
  final store = PedidoGrupoStore(api: s);
  await store.abrir(_codigo);
  expect(store.estado, EstadoEcraPedidoGrupo.pronto);
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PedidoGrupoAtivo.instance.esquecerParaTeste();
    VigiaPedidoGrupoPago.instance.parar();
  });

  group('modelo', () {
    test('lê o grupo do servidor: pessoas, pratos, limite e quem sou', () {
      final s = _grupoDeTres()..limiteCents = 2000;
      s.eu = 'Carla';
      final g = PedidoGrupo.doServidor(s._vista());
      expect(g.codigo, _codigo);
      expect(g.estado, EstadoPedidoGrupo.aberto);
      expect(g.souAnfitriao, isFalse);
      expect(g.pessoas.map((p) => p.nome), ['Ana', 'Bruno', 'Carla']);
      expect(g.eu!.nome, 'Carla');
      expect(g.totalArtigos, 5);
      expect(g.meuTotalCents, 1750);
      expect(g.faltaDoLimiteCents, 250);
      // os pratos dos outros vêm sem id nem preço: não são meus para tirar
      expect(g.pessoas.first.itens.single.id, isNull);
      expect(g.pessoas.first.itens.single.precoUnitCents, isNull);
      expect(g.eu!.itens.first.id, isNotNull);
      expect(g.pessoas[1].itens.single.nota, 'sem sal');
    });

    test('estado que a app não conhece trata-se como fechado (lado seguro)', () {
      expect(EstadoPedidoGrupo.daChave('xpto'), EstadoPedidoGrupo.fechado);
      expect(EstadoPedidoGrupo.daChave(null), EstadoPedidoGrupo.fechado);
      expect(EstadoPedidoGrupo.daChave('expirado'), EstadoPedidoGrupo.expirado);
      expect(EstadoPedidoGrupo.expirado.acabou, isTrue);
      expect(EstadoPedidoGrupo.fechado.acabou, isFalse);
    });

    test('com o prazo passado já não se juntam pratos, mesmo com o grupo aberto', () {
      final s = _Servidor()..prazoPassado = true;
      expect(PedidoGrupo.doServidor(s._vista()).aceitaPratos, isFalse);
      s.prazoPassado = false;
      expect(PedidoGrupo.doServidor(s._vista()).aceitaPratos, isTrue);
      s.estado = 'fechado';
      expect(PedidoGrupo.doServidor(s._vista()).aceitaPratos, isFalse);
    });

    test('toda a recusa tem frase própria; razão desconhecida não rebenta', () {
      for (final r in RecusaPedidoGrupo.values) {
        expect(FalhaPedidoGrupo(r).mensagem.trim(), isNotEmpty, reason: r.chave);
      }
      expect(RecusaPedidoGrupo.daChave('RAZAO_NOVA'), RecusaPedidoGrupo.outra);
      expect(RecusaPedidoGrupo.daChave('LIMITE_EXCEDIDO'),
          RecusaPedidoGrupo.limiteExcedido);
    });

    test('limite excedido diz o limite e quanto ainda cabe', () {
      final m = const FalhaPedidoGrupo(RecusaPedidoGrupo.limiteExcedido,
          dados: {'limite_cents': 1000, 'gasto_cents': 750, 'falta_cents': 250}).mensagem;
      expect(m, contains('10,00'));
      expect(m, contains('2,50'));
    });

    test('resposta do servidor: ok=true passa; o resto é recusa com a razão', () {
      expect(PedidoGrupoService.interpretar({'ok': true, 'codigo': 'X'})['codigo'], 'X');
      for (final (resposta, recusa) in <(Object?, RecusaPedidoGrupo)>[
        ({'ok': false, 'reason': 'PRAZO_PASSADO'}, RecusaPedidoGrupo.prazoPassado),
        ({'ok': false, 'reason': 'DESLIGADO'}, RecusaPedidoGrupo.desligado),
        ({'reason': 'GRUPO_FECHADO'}, RecusaPedidoGrupo.grupoFechado),
        ({'ok': 'true'}, RecusaPedidoGrupo.outra),
        (null, RecusaPedidoGrupo.outra),
        ('lixo', RecusaPedidoGrupo.outra),
      ]) {
        expect(
            () => PedidoGrupoService.interpretar(resposta),
            throwsA(isA<FalhaPedidoGrupo>()
                .having((f) => f.recusa, 'recusa', recusa)),
            reason: '$resposta');
      }
    });
  });

  group('link do grupo', () {
    test('o link é /#/grupo/CODIGO no endereço da app', () {
      final url = PedidoGrupoLink.url(_codigo);
      expect(url, endsWith('/#/grupo/$_codigo'));
      expect(url, startsWith('https://'));
      expect(PedidoGrupoLink.codigoDe(url), _codigo);
    });

    test('aceita o link colado, a rota e o código à mão; recusa o resto', () {
      expect(PedidoGrupoLink.codigoDe('/grupo/$_codigo'), _codigo);
      expect(PedidoGrupoLink.codigoDe('/grupo/$_codigo?utm=x'), _codigo);
      expect(PedidoGrupoLink.codigoDe('  abcdefghjk '), _codigo);
      expect(
          PedidoGrupoLink.codigoDe(
              'Vamos pedir juntos? https://exemplo.pt/#/grupo/$_codigo'),
          _codigo);
      for (final mau in [null, '', 'ola', '/grupo/', '/grupo/ABC', 'ABCDEFGHJ1', '/loja/$_codigo-x']) {
        expect(PedidoGrupoLink.codigoDe(mau), isNull, reason: '$mau');
      }
    });

    test('o convite leva a loja e o link', () {
      final texto =
          PedidoGrupoLink.convite(lojaNome: 'Tasca do Zé', codigo: _codigo);
      expect(texto, contains('Tasca do Zé'));
      expect(texto, contains(PedidoGrupoLink.url(_codigo)));
    });

    test('a app reconhece a rota do link e o regresso depois de criar conta', () {
      final principal = File('lib/main.dart').readAsStringSync();
      expect(principal, contains('name.startsWith(PedidoGrupoLink.prefixo)'));
      expect(principal, contains('PedidoGrupoEntrarScreen(codigo: codigo)'));
      final destino =
          File('lib/screens/deep_link_store_screen.dart').readAsStringSync();
      expect(destino,
          contains("if (widget.tipo == 'grupo') return PedidoGrupoEntrarScreen(codigo: widget.id);"));
      // e o carrinho tem a faixa (uma peça sem quem a chame não está feita)
      expect(File('lib/screens/cart_screen.dart').readAsStringSync(),
          contains('const PedidoGrupoFaixa(),'));
    });
  });

  group('juntar os meus pratos ao grupo', () {
    test('o que escolhi na loja segue para o grupo e sai do meu carrinho', () async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final store = await _aberto(s);
      final cart = _carrinho()
        ..addItem(_linha('p-sopa', 'Sopa do dia', 2.5, quantidade: 2))
        ..addItem(_linha('p-menu', 'Menu com escolha', 8, opcoes: const [
          SelectedOption(group: 'Bebida', items: ['Água']),
        ]));
      final notas = {cart.items.first.lineKey: 'sem sal'};

      final r = await store.juntarDoCarrinho(cart, notas: notas);

      expect(r.enviados, 2);
      expect(r.falha, isNull);
      expect(cart.items, isEmpty);
      final meus = store.grupo!.eu!.itens;
      expect(meus.map((i) => i.produto), ['Sopa do dia', 'Menu com escolha']);
      expect(meus.first.quantidade, 2);
      expect(meus.first.nota, 'sem sal');
      expect(meus.last.opcoes.single.items, ['Água']);
      expect(store.aviso, isNull);
      store.dispose();
    });

    test('limite excedido: pára aí, diz quanto cabe e o prato fica no carrinho', () async {
      final s = _Servidor(eu: 'Bruno', limiteCents: 1000)..pratos['Bruno'] = [];
      final store = await _aberto(s);
      final cart = _carrinho()
        ..addItem(_linha('p-sopa', 'Sopa do dia', 2.5))
        ..addItem(_linha('p-bife', 'Bife à casa', 9.5))
        ..addItem(_linha('p-agua', 'Água', 1));

      final r = await store.juntarDoCarrinho(cart);

      expect(r.enviados, 1);
      expect(r.falha!.recusa, RecusaPedidoGrupo.limiteExcedido);
      expect(r.produtoDaFalha, 'Bife à casa');
      expect(cart.items.map((i) => i.name), ['Bife à casa', 'Água']);
      expect(store.aviso, contains('Bife à casa'));
      expect(store.aviso, contains('10,00'));
      expect(store.aviso, contains('7,50'));
      expect(store.grupo!.meuTotalCents, 250);
      expect(s.vezes('porItem:p-agua'), 0, reason: 'parou na primeira recusa');
      store.dispose();
    });

    test('prazo passado: o servidor recusa, nada entra e nada se perde', () async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final store = await _aberto(s);
      s.prazoPassado = true; // passou entre abrir o ecrã e tocar em juntar
      final cart = _carrinho()..addItem(_linha('p-sopa', 'Sopa do dia', 2.5));

      final r = await store.juntarDoCarrinho(cart);

      expect(r.enviados, 0);
      expect(r.falha!.recusa, RecusaPedidoGrupo.prazoPassado);
      expect(cart.items, hasLength(1));
      expect(store.aviso, contains('prazo'));
      expect(s.pratos['Bruno'], isEmpty);
      store.dispose();
    });

    test('grupo fechado entretanto: recusa com a frase do grupo fechado', () async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final store = await _aberto(s);
      s.estado = 'fechado';
      final cart = _carrinho()..addItem(_linha('p-sopa', 'Sopa do dia', 2.5));

      final r = await store.juntarDoCarrinho(cart);

      expect(r.falha!.recusa, RecusaPedidoGrupo.grupoFechado);
      expect(cart.items, hasLength(1));
      expect(store.aviso, contains('já foi fechado'));
      store.dispose();
    });

    test('produto com opções obrigatórias sem escolha: recusa e manda escolher na loja', () async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final store = await _aberto(s);
      final cart = _carrinho()..addItem(_linha('p-menu', 'Menu com escolha', 8));

      final r = await store.juntarDoCarrinho(cart);

      expect(r.falha!.recusa, RecusaPedidoGrupo.opcoesEmFalta);
      expect(store.aviso, contains('Menu com escolha'));
      expect(store.aviso, contains('escolhas obrigatórias'));
      expect(cart.items, hasLength(1));
      store.dispose();
    });

    test('só junta o carrinho da loja do grupo, e nunca pratos que já são de alguém', () {
      final outraLoja = _carrinho(loja: 'r-outra')
        ..addItem(_linha('x', 'Pizza', 7));
      expect(PedidoGrupoStore.linhasParaJuntar(outraLoja, _loja), isEmpty);

      final cart = _carrinho()
        ..addItem(_linha('p-sopa', 'Sopa do dia', 2.5))
        ..addItem(_linha('p-bife', 'Bife à casa', 9.5, opcoes: const [
          SelectedOption(group: PedidoGrupo.grupoPara, items: ['Carla']),
        ]));
      expect(
          PedidoGrupoStore.linhasParaJuntar(cart, _loja).map((i) => i.name),
          ['Sopa do dia']);
    });

    test('tirar um prato meu', () async {
      final s = _Servidor(eu: 'Bruno')..porDeFora('Bruno', 'p-sopa', 1);
      final store = await _aberto(s);
      expect(await store.tirar(store.grupo!.eu!.itens.single), isTrue);
      expect(store.grupo!.eu!.itens, isEmpty);
      // prato de outra pessoa não traz id: nem chega ao servidor
      s.eu = 'Ana';
      s.porDeFora('Bruno', 'p-agua', 1);
      await store.atualizar();
      final doBruno =
          store.grupo!.pessoas.firstWhere((p) => p.nome == 'Bruno').itens.single;
      expect(await store.tirar(doBruno), isFalse);
      expect(s.vezes('tirarItem'), 1);
      store.dispose();
    });
  });

  group('fecho: os pratos de todos no carrinho de quem abriu', () {
    test('os itens das 3 pessoas entram no carrinho do anfitrião com os nomes', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho();

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.desfecho, DesfechoFechoPedidoGrupo.feito);
      expect(r.entraram, 4);
      expect(r.deFora, isEmpty);
      expect(
        cart.items.map((i) => '${_para(i)}: ${i.quantity}× ${i.name}').toList(),
        [
          'Ana: 1× Bife à casa',
          'Bruno: 2× Sopa do dia',
          'Carla: 1× Bife à casa',
          'Carla: 1× Menu com escolha',
        ],
      );
      // o mesmo prato de duas pessoas fica em duas linhas (uma por nome)
      expect(cart.items.where((i) => i.productId == 'p-bife'), hasLength(2));
      // a nota do Bruno e a escolha da Carla seguem com o prato
      final sopa = cart.items[1];
      expect(
          sopa.selectedOptions
              .firstWhere((o) => o.group == PedidoGrupo.grupoNota)
              .items,
          ['sem sal']);
      final menu = cart.items[3];
      expect(menu.selectedOptions.first.group, 'Bebida');
      expect(menu.selectedOptions.first.items, ['Sumo']);
      // o nome vai no pedido tal como o carrinho o grava
      final gravado = menu.toJson()['selected_options'] as List;
      expect(gravado.last, {'group': 'Para', 'items': ['Carla']});
      expect(store.grupo!.estado, EstadoPedidoGrupo.fechado);
      store.dispose();
    });

    test('preço de cada linha é o do PricingService; o de catálogo vai em basePrice', () async {
      for (final parceira in [true, false]) {
        // cada volta com o telemóvel limpo: o carrinho novo não repõe o da volta anterior
        SharedPreferences.setMockInitialValues({});
        final s = _grupoDeTres(lojaParceira: parceira);
        final store = await _aberto(s);
        final cart = _carrinho(parceira: parceira);
        await store.fecharParaOCarrinho(cart);
        final bife = cart.items.first;
        expect(bife.basePrice, 9.5);
        expect(bife.price, PricingService.applyMarkup(9.5, parceira),
            reason: 'parceira=$parceira');
        store.dispose();
      }
    });

    test('prato que saiu do catálogo fica de fora e o ecrã fica a saber de quem era', () async {
      final s = _grupoDeTres()..indisponiveis.add('p-sopa');
      final store = await _aberto(s);
      final cart = _carrinho();

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.entraram, 3);
      expect(r.deFora.single.produto, 'Sopa do dia');
      expect(r.deFora.single.pessoa, 'Bruno');
      expect(cart.items.any((i) => i.productId == 'p-sopa'), isFalse);
      store.dispose();
    });

    test('pedir o fecho outra vez não duplica o que já está no carrinho', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho();
      await store.fecharParaOCarrinho(cart);
      cart.removeItem(cart.items.first); // o anfitrião tirou um sem querer

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.desfecho, DesfechoFechoPedidoGrupo.feito);
      expect(r.entraram, 1);
      expect(cart.items, hasLength(4));
      expect(cart.items.fold(0, (s, i) => s + i.quantity), 5);
      store.dispose();
    });

    test('loja que fecha a meio: não fecha o grupo, fica à espera', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho(fechada: true);

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.desfecho, DesfechoFechoPedidoGrupo.lojaFechada);
      expect(s.vezes('fechar'), 0);
      expect(s.estado, 'aberto');
      expect(cart.items, isEmpty);
      store.dispose();
    });

    test('servidor diz que a loja fechou e o carrinho ainda não sabe: também espera', () async {
      final s = _grupoDeTres()..lojaAberta = false;
      final store = await _aberto(s);
      final cart = _carrinho();
      expect(cart.agendamentoDisponivel, isFalse);

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.desfecho, DesfechoFechoPedidoGrupo.lojaFechada);
      expect(s.vezes('fechar'), 0);
      store.dispose();
    });

    test('carrinho noutra loja: não fecha (os pratos não podem cair na loja errada)', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho(loja: 'r-outra')..addItem(_linha('x', 'Pizza', 7));

      final r = await store.fecharParaOCarrinho(cart);

      expect(r.desfecho, DesfechoFechoPedidoGrupo.lojaErrada);
      expect(s.vezes('fechar'), 0);
      expect(cart.items.single.name, 'Pizza');
      store.dispose();
    });

    test('grupo sem pratos: o servidor recusa e a frase fica no ecrã', () async {
      final s = _Servidor();
      final store = await _aberto(s);
      final r = await store.fecharParaOCarrinho(_carrinho());
      expect(r.desfecho, DesfechoFechoPedidoGrupo.recusado);
      expect(store.aviso, contains('ninguém juntou pratos'));
      store.dispose();
    });

    test('convidado não fecha: só quem abriu', () async {
      final s = _grupoDeTres()..eu = 'Bruno';
      final store = await _aberto(s);
      final r = await store.fecharParaOCarrinho(_carrinho());
      expect(r.desfecho, DesfechoFechoPedidoGrupo.recusado);
      expect(store.aviso, contains('Só quem abriu'));
      expect(s.estado, 'aberto');
      store.dispose();
    });
  });

  group('sair, cancelar e dois telemóveis', () {
    test('convidado que sai: os pratos dele saem com ele e o telemóvel esquece o grupo', () async {
      final s = _grupoDeTres()..eu = 'Bruno';
      final store = await _aberto(s);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);

      expect(await store.sair(), isTrue);

      expect(s.pratos.containsKey('Bruno'), isFalse);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      // quem abriu deixa de o ver na lista
      s.eu = 'Ana';
      final daAna = await _aberto(s);
      expect(daAna.grupo!.pessoas.map((p) => p.nome), ['Ana', 'Carla']);
      store.dispose();
      daAna.dispose();
    });

    test('quem abriu não sai: tem de cancelar', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      expect(await store.sair(), isFalse);
      expect(store.aviso, contains('cancela-o'));
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      store.dispose();
    });

    test('anfitrião que cancela: o convidado vê "cancelado" e deixa de poder juntar', () async {
      final s = _grupoDeTres();
      final daAna = await _aberto(s);
      s.eu = 'Bruno';
      final doBruno = await _aberto(s);

      s.eu = 'Ana';
      expect(await daAna.cancelar(), isTrue);
      expect(s.estado, 'cancelado');

      s.eu = 'Bruno';
      await doBruno.atualizar();
      expect(doBruno.grupo!.estado, EstadoPedidoGrupo.cancelado);
      expect(doBruno.grupo!.aceitaPratos, isFalse);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      // se mesmo assim tentar juntar, o servidor recusa e o prato fica no carrinho
      final cart = _carrinho()..addItem(_linha('p-agua', 'Água', 1));
      final r = await doBruno.juntarDoCarrinho(cart);
      expect(r.falha!.recusa, RecusaPedidoGrupo.grupoCancelado);
      expect(cart.items, hasLength(1));
      daAna.dispose();
      doBruno.dispose();
    });

    test('a mesma pessoa em dois telemóveis vê e mexe nos mesmos pratos', () async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final telemovel1 = await _aberto(s);
      final telemovel2 = await _aberto(s);
      final cart1 = _carrinho()..addItem(_linha('p-sopa', 'Sopa do dia', 2.5));

      await telemovel1.juntarDoCarrinho(cart1);
      await telemovel2.atualizar();

      expect(telemovel2.grupo!.pessoas.where((p) => p.eu), hasLength(1),
          reason: 'é uma pessoa só, não duas');
      final prato = telemovel2.grupo!.eu!.itens.single;
      expect(prato.produto, 'Sopa do dia');
      // tira no segundo telemóvel; o primeiro vê-o sair
      expect(await telemovel2.tirar(prato), isTrue);
      await telemovel1.atualizar();
      expect(telemovel1.grupo!.eu!.itens, isEmpty);
      telemovel1.dispose();
      telemovel2.dispose();
    });

    test('fui tirado do grupo (ou ele deixou de existir): o ecrã diz e pára de reler', () async {
      final s = _grupoDeTres()..eu = 'Bruno';
      final store = await _aberto(s);
      s.pratos.remove('Bruno');
      await store.atualizar();
      expect(store.estado, EstadoEcraPedidoGrupo.erro);
      expect(store.falha!.recusa, RecusaPedidoGrupo.naoEsDoGrupo);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      store.dispose();
    });

    test('sem rede a reler: fica o que estava no ecrã e avisa', () async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      s.falhaAoLer = const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
      await store.atualizar();
      expect(store.estado, EstadoEcraPedidoGrupo.pronto);
      expect(store.semLigacao, isTrue);
      expect(store.grupo!.pessoas, hasLength(3));
      s.falhaAoLer = null;
      await store.atualizar();
      expect(store.semLigacao, isFalse);
      store.dispose();
    });
  });

  group('depois de pagar: o grupo fica ligado ao pedido', () {
    // testWidgets só pelo relógio a fingir: `t.pump(duração)` faz passar o tempo.
    testWidgets('o carrinho esvazia (pedido feito) e o servidor confirma: grupo pago', (t) async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho();
      await store.fecharParaOCarrinho(cart);
      expect(cart.items, hasLength(4));
      expect(s.vezes('ligarPedido'), 0);

      // o pedido por cartão nasce uns segundos depois: a primeira não encontra
      cart.limparDepoisDoPedido();
      await t.pump();
      expect(s.vezes('ligarPedido'), 1);
      expect(s.estado, 'fechado');

      s.falhaAoLigar = null;
      await t.pump(const Duration(seconds: 6));
      expect(s.vezes('ligarPedido'), 2);
      expect(s.estado, 'pago');
      await t.pump();
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);

      // já ligou: não volta a perguntar
      await t.pump(const Duration(minutes: 5));
      expect(s.vezes('ligarPedido'), 2);
      store.dispose();
    });

    testWidgets('carrinho esvaziado à mão, sem pedido: tenta umas vezes e desiste, nada muda', (t) async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho();
      await store.fecharParaOCarrinho(cart);
      for (final i in cart.items.toList()) {
        cart.removeItem(i);
      }
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(minutes: 2));
      }
      expect(s.vezes('ligarPedido'), 1 + VigiaPedidoGrupoPago.esperas.length);
      expect(s.estado, 'fechado');
      store.dispose();
    });
  });

  group('ecrã do grupo', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    Future<({PedidoGrupoStore store, CartStore cart, List<String> eventos})>
        abrir(WidgetTester t, _Servidor s, {CartStore? cart}) async {
      final carrinho = cart ?? _carrinho();
      final store = PedidoGrupoStore(api: s, intervalo: const Duration(hours: 1));
      final eventos = <String>[];
      await t.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: carrinho,
        child: MaterialApp(
          home: PedidoGrupoScreen(
            codigo: _codigo,
            store: store,
            abrirLoja: (_, id) async => eventos.add('loja:$id'),
            abrirCarrinho: (_) => eventos.add('carrinho'),
            partilhar: (texto) async => eventos.add('partilha:$texto'),
          ),
        ),
      ));
      await t.pumpAndSettle();
      addTearDown(store.dispose);
      return (store: store, cart: carrinho, eventos: eventos);
    }

    testWidgets('convidado: vê os pratos de todos com o nome de cada um e pode sair', (t) async {
      final s = _grupoDeTres()..eu = 'Bruno';
      await abrir(t, s);
      expect(find.text('Tasca do Zé'), findsOneWidget);
      expect(find.text('Grupo aberto por Ana'), findsOneWidget);
      expect(find.text('Ana (abriu o grupo)'), findsOneWidget);
      expect(find.text('Bruno (tu)'), findsOneWidget);
      expect(find.text('Carla'), findsOneWidget);
      expect(find.text('1× Bife à casa'), findsNWidgets(2));
      expect(find.text('2× Sopa do dia'), findsOneWidget);
      expect(find.text('Nota: sem sal'), findsOneWidget);
      expect(find.text('Bebida: Sumo'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_sair')), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_fechar')), findsNothing);
      expect(find.byKey(const Key('pedido_grupo_cancelar')), findsNothing);
      // só os meus pratos têm o botão de tirar
      expect(find.byTooltip('Tirar este prato'), findsOneWidget);
    });

    testWidgets('o que tenho no carrinho aparece para juntar, com nota para a cozinha', (t) async {
      final s = _Servidor(eu: 'Bruno')..pratos['Bruno'] = [];
      final cart = _carrinho()..addItem(_linha('p-sopa', 'Sopa do dia', 2.5));
      final e = await abrir(t, s, cart: cart);
      expect(find.byKey(const Key('pedido_grupo_por_juntar')), findsOneWidget);
      await t.enterText(
          find.descendant(
              of: find.byKey(const Key('pedido_grupo_por_juntar')),
              matching: find.byType(TextField)),
          'bem quente');
      await t.tap(find.byKey(const Key('pedido_grupo_juntar')));
      await t.pumpAndSettle();
      expect(e.cart.items, isEmpty);
      expect(find.byKey(const Key('pedido_grupo_por_juntar')), findsNothing);
      expect(find.text('Nota: bem quente'), findsOneWidget);
      expect(s.pratos['Bruno']!.single.nota, 'bem quente');
    });

    testWidgets('limite excedido: a recusa aparece dentro do ecrã', (t) async {
      final s = _Servidor(eu: 'Bruno', limiteCents: 500)..pratos['Bruno'] = [];
      final cart = _carrinho()..addItem(_linha('p-bife', 'Bife à casa', 9.5));
      await abrir(t, s, cart: cart);
      expect(find.byKey(const Key('pedido_grupo_limite')), findsOneWidget);
      await t.tap(find.byKey(const Key('pedido_grupo_juntar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pedido_grupo_aviso')), findsOneWidget);
      expect(find.textContaining('Passa o limite de'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_por_juntar')), findsOneWidget);
    });

    testWidgets('prazo passado: diz que passou e já não deixa escolher nem juntar', (t) async {
      final s = _grupoDeTres()
        ..eu = 'Bruno'
        ..prazoPassado = true;
      final cart = _carrinho()..addItem(_linha('p-agua', 'Água', 1));
      await abrir(t, s, cart: cart);
      expect(find.text('O prazo para juntar pratos já passou.'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_escolher')), findsNothing);
      expect(find.byKey(const Key('pedido_grupo_por_juntar')), findsNothing);
    });

    testWidgets('anfitrião: fecha e os pratos de todos vão para o carrinho dele', (t) async {
      final s = _grupoDeTres();
      final e = await abrir(t, s);
      expect(find.byKey(const Key('pedido_grupo_sair')), findsNothing);
      await t.tap(find.byKey(const Key('pedido_grupo_fechar')));
      await t.pumpAndSettle();
      expect(e.eventos, ['carrinho']);
      expect(e.cart.items.map(_para), ['Ana', 'Bruno', 'Carla', 'Carla']);
      expect(find.byKey(const Key('pedido_grupo_ver_carrinho')), findsOneWidget);
      expect(find.textContaining('revê e paga'), findsOneWidget);
      VigiaPedidoGrupoPago.instance.parar();
    });

    testWidgets('anfitrião com prato que saiu do catálogo: avisa qual e de quem antes do carrinho', (t) async {
      final s = _grupoDeTres()..indisponiveis.add('p-sopa');
      final e = await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_fechar')));
      await t.pumpAndSettle();
      expect(find.text('Alguns pratos ficaram de fora'), findsOneWidget);
      expect(find.textContaining('2× Sopa do dia (Bruno)'), findsOneWidget);
      expect(e.eventos, isEmpty);
      await t.tap(find.text('Percebi'));
      await t.pumpAndSettle();
      expect(e.eventos, ['carrinho']);
      VigiaPedidoGrupoPago.instance.parar();
    });

    testWidgets('loja que fecha a meio: avisa e, ao fechar, o grupo fica à espera', (t) async {
      final s = _grupoDeTres()..lojaAberta = false;
      final e = await abrir(t, s);
      expect(find.byKey(const Key('pedido_grupo_loja_fechada')), findsOneWidget);
      await t.tap(find.byKey(const Key('pedido_grupo_fechar')));
      await t.pumpAndSettle();
      expect(find.textContaining('O grupo fica guardado'), findsOneWidget);
      expect(s.estado, 'aberto');
      expect(e.cart.items, isEmpty);
      expect(e.eventos, isEmpty);
    });

    testWidgets('grupo fechado, visto pelo convidado: sem botões de mexer', (t) async {
      final s = _grupoDeTres()
        ..eu = 'Carla'
        ..estado = 'fechado';
      await abrir(t, s);
      expect(find.text('Fechado. Ana está a tratar do pagamento.'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_escolher')), findsNothing);
      expect(find.byKey(const Key('pedido_grupo_sair')), findsNothing);
      expect(find.byTooltip('Tirar este prato'), findsNothing);
      expect(find.byKey(const Key('pedido_grupo_partilhar')), findsNothing);
    });

    testWidgets('partilhar manda o convite com o link; escolher abre a loja do grupo', (t) async {
      final e = await abrir(t, _grupoDeTres());
      await t.tap(find.byKey(const Key('pedido_grupo_partilhar')));
      await t.pump();
      expect(e.eventos.single, contains('/#/grupo/$_codigo'));
      expect(e.eventos.single, contains('Tasca do Zé'));
      await t.tap(find.byKey(const Key('pedido_grupo_escolher')));
      await t.pumpAndSettle();
      expect(e.eventos.last, 'loja:$_loja');
    });

    testWidgets('anfitrião cancela: pede confirmação antes', (t) async {
      final s = _grupoDeTres();
      await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_cancelar')));
      await t.pumpAndSettle();
      expect(find.text('Cancelar o grupo?'), findsOneWidget);
      await t.tap(find.text('Voltar'));
      await t.pumpAndSettle();
      expect(s.estado, 'aberto');
      await t.tap(find.byKey(const Key('pedido_grupo_cancelar')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Cancelar o grupo').last);
      await t.pumpAndSettle();
      expect(s.estado, 'cancelado');
    });

    testWidgets('não abre: diz porquê e deixa tentar outra vez', (t) async {
      final s = _grupoDeTres()
        ..falhaAoLer = const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
      await abrir(t, s);
      expect(find.textContaining('O servidor demorou a responder'), findsOneWidget);
      s.falhaAoLer = null;
      await t.tap(find.text('Tentar outra vez'));
      await t.pumpAndSettle();
      expect(find.text('Quem está no grupo'), findsOneWidget);
    });

    testWidgets('em inglês aparece em inglês', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await abrir(t, _grupoDeTres()..eu = 'Bruno');
      expect(find.text('Group order'), findsOneWidget);
      expect(find.text("Who's in the group"), findsOneWidget);
      expect(find.text('Leave the group'), findsOneWidget);
    });
  });

  group('abrir o link', () {
    Future<void> abrir(WidgetTester t, _Servidor s,
        {String codigo = _codigo,
        bool sessao = true,
        Future<bool> Function()? pedirLogin}) async {
      await t.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: _carrinho(),
        child: MaterialApp(
          home: PedidoGrupoEntrarScreen(
            codigo: codigo,
            api: s,
            temSessao: () => sessao,
            nomeInicial: 'Bruno',
            pedirLogin: pedirLogin,
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('diz quem convidou e a loja; a pessoa confirma o nome e entra', (t) async {
      final s = _grupoDeTres()..eu = 'Daniel'; // ainda não é do grupo
      await abrir(t, s);
      expect(find.text('Ana convidou-te para pedir em grupo'), findsOneWidget);
      expect(find.text('Tasca do Zé'), findsOneWidget);
      // o nome da conta já vem escrito; a pessoa pode mudá-lo
      await t.enterText(
          find.byKey(const Key('pedido_grupo_entrar_nome')), 'Dani');
      await t.tap(find.byKey(const Key('pedido_grupo_entrar_botao')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(s.chamadas, contains('entrar:Dani'));
      expect(find.byType(PedidoGrupoScreen), findsOneWidget);
      expect(find.text('Dani (tu)'), findsOneWidget);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sem nome não entra: o erro fica no campo', (t) async {
      final s = _grupoDeTres()..eu = 'Daniel';
      await abrir(t, s);
      await t.enterText(find.byKey(const Key('pedido_grupo_entrar_nome')), '  ');
      await t.tap(find.byKey(const Key('pedido_grupo_entrar_botao')));
      await t.pumpAndSettle();
      expect(find.textContaining('Escreve o teu nome'), findsOneWidget);
      expect(s.chamadas.any((c) => c.startsWith('entrar')), isFalse);
    });

    testWidgets('quem já é do grupo (outro telemóvel) vai direto, sem dizer o nome outra vez', (t) async {
      final s = _grupoDeTres()..eu = 'Bruno';
      await t.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: _carrinho(),
        child: MaterialApp(
          home: PedidoGrupoEntrarScreen(
              codigo: _codigo, api: s, temSessao: () => true, nomeInicial: 'Bruno'),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      expect(find.byType(PedidoGrupoScreen), findsOneWidget);
      expect(find.text('Bruno (tu)'), findsOneWidget);
      expect(s.chamadas.any((c) => c.startsWith('entrar')), isFalse);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sem conta: pede para entrar ou criar conta e depois continua', (t) async {
      final s = _grupoDeTres()..eu = 'Daniel';
      var sessao = false;
      await t.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
        home: PedidoGrupoEntrarScreen(
          codigo: _codigo,
          api: s,
          temSessao: () => sessao,
          nomeInicial: 'Daniel',
          pedirLogin: () async => sessao = true,
        ),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pedido_grupo_entrar_nome')), findsNothing);
      expect(s.vezes('ler'), 0, reason: 'sem sessão não se pergunta pelo grupo');
      await t.tap(find.byKey(const Key('pedido_grupo_entrar_conta')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pedido_grupo_entrar_nome')), findsOneWidget);
    });

    testWidgets('grupo já fechado: diz que já não dá para entrar', (t) async {
      final s = _grupoDeTres()
        ..eu = 'Daniel'
        ..estado = 'fechado';
      await abrir(t, s);
      expect(find.byKey(const Key('pedido_grupo_entrar_fechado')), findsOneWidget);
      expect(find.textContaining('Já não dá para entrar'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_entrar_botao')), findsNothing);
    });

    testWidgets('prazo passado: diz que o prazo passou', (t) async {
      final s = _grupoDeTres()
        ..eu = 'Daniel'
        ..prazoPassado = true;
      await abrir(t, s);
      expect(find.text('O prazo para juntar pratos já passou.'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_entrar_botao')), findsNothing);
    });

    testWidgets('link que não existe: diz para confirmar o link', (t) async {
      await abrir(t, _grupoDeTres(), codigo: 'ZZZZZZZZZZ');
      expect(find.textContaining('Não encontrámos este grupo'), findsOneWidget);
    });
  });

  group('abrir um grupo', () {
    Future<void> abrir(WidgetTester t, _Servidor s) async {
      await t.binding.setSurfaceSize(const Size(420, 1800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: _carrinho(),
        child: MaterialApp(
          home: PedidoGrupoCriarScreen(
            restaurantId: _loja,
            lojaNome: 'Tasca do Zé',
            api: s,
            nomeInicial: 'Ana',
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('prazo e limite são opcionais e seguem para o servidor tal como escolhidos', (t) async {
      final s = _Servidor();
      await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_prazo_30')));
      await t.tap(find.byKey(const Key('pedido_grupo_limite_1500')));
      await t.pump();
      await t.tap(find.byKey(const Key('pedido_grupo_criar_botao')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(s.criadoCom, (
        restaurantId: _loja,
        nome: 'Ana',
        prazoMinutos: 30,
        limiteCents: 1500,
      ));
      expect(find.byType(PedidoGrupoScreen), findsOneWidget);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sem escolher nada: sem prazo e sem limite', (t) async {
      final s = _Servidor();
      await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_criar_botao')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(s.criadoCom!.prazoMinutos, isNull);
      expect(s.criadoCom!.limiteCents, isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('já tenho um grupo aberto: diz onde e leva-me a ele', (t) async {
      final s = _Servidor()
        ..falhaAoCriar = const FalhaPedidoGrupo(RecusaPedidoGrupo.jaTensGrupo,
            dados: {'codigo': _codigo, 'loja_nome': 'Pizzaria Roma'});
      await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_criar_botao')));
      await t.pumpAndSettle();
      expect(find.textContaining('em Pizzaria Roma'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_criar_ver_o_meu')), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_criar_botao')), findsNothing);
    });

    testWidgets('loja que não aceita: o erro aparece no ecrã', (t) async {
      final s = _Servidor()
        ..falhaAoCriar =
            const FalhaPedidoGrupo(RecusaPedidoGrupo.lojaIndisponivel);
      await abrir(t, s);
      await t.tap(find.byKey(const Key('pedido_grupo_criar_botao')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pedido_grupo_criar_erro')), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_criar_botao')), findsOneWidget);
    });
  });

  group('interruptor e faixa do carrinho', () {
    tearDown(InterruptoresApp.instance.esquecer);

    Future<List<Widget>> faixa(WidgetTester t, CartStore cart) async {
      final abertos = <Widget>[];
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: cart,
        child: MaterialApp(
          home: Scaffold(body: PedidoGrupoFaixa(abrir: abertos.add)),
        ),
      ));
      await t.pumpAndSettle();
      return abertos;
    }

    test('chave do painel; sem resposta do servidor fica desligado', () async {
      expect(InterruptoresApp.pedidoGrupo, 'feature_pedido_grupo');
      InterruptoresApp.instance.esquecer();
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.pedidoGrupo),
          isFalse);
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.pedidoGrupo),
          isTrue);
    });

    testWidgets('desligado: a faixa não existe', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: false});
      final cart = _carrinho()..addItem(_linha('p-agua', 'Água', 1));
      await faixa(t, cart);
      expect(find.byKey(const Key('pedido_grupo_faixa')), findsNothing);
      expect(find.text('Pedir em grupo'), findsNothing);
    });

    testWidgets('ligado, com carrinho numa loja: "Pedir em grupo" abre o grupo nessa loja', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      final cart = _carrinho()..addItem(_linha('p-agua', 'Água', 1));
      final abertos = await faixa(t, cart);
      await t.tap(find.byKey(const Key('pedido_grupo_faixa_criar')));
      final ecra = abertos.single as PedidoGrupoCriarScreen;
      expect(ecra.restaurantId, _loja);
      expect(ecra.lojaNome, 'Tasca do Zé');
    });

    testWidgets('carrinho vazio: só "Tenho um link"; link mau fica com o erro na janela', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      final abertos = await faixa(t, _carrinho());
      expect(find.byKey(const Key('pedido_grupo_faixa_criar')), findsNothing);
      await t.tap(find.byKey(const Key('pedido_grupo_faixa_link')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pedido_grupo_link_campo')), 'ola');
      await t.tap(find.byKey(const Key('pedido_grupo_link_continuar')));
      await t.pumpAndSettle();
      expect(find.textContaining('Não parece um link de grupo'), findsOneWidget);
      expect(abertos, isEmpty);
      await t.enterText(find.byKey(const Key('pedido_grupo_link_campo')),
          PedidoGrupoLink.url(_codigo));
      await t.tap(find.byKey(const Key('pedido_grupo_link_continuar')));
      await t.pumpAndSettle();
      expect((abertos.single as PedidoGrupoEntrarScreen).codigo, _codigo);
    });

    testWidgets('com um grupo a decorrer: leva de volta a ele', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      final abertos = await faixa(t, _carrinho());
      expect(find.byKey(const Key('pedido_grupo_faixa_criar')), findsNothing);
      await t.tap(find.byKey(const Key('pedido_grupo_faixa_ver')));
      expect((abertos.single as PedidoGrupoScreen).codigo, _codigo);
    });

    test('o telemóvel lembra-se do grupo entre arranques e esquece quando acaba', () async {
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      PedidoGrupoAtivo.instance.esquecerParaTeste(); // a app fechou e abriu
      expect(await PedidoGrupoAtivo.instance.ler(), _codigo);
      await PedidoGrupoAtivo.instance.limpar(so: 'OUTROCODIG');
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      await PedidoGrupoAtivo.instance.limpar(so: _codigo);
      PedidoGrupoAtivo.instance.esquecerParaTeste();
      expect(await PedidoGrupoAtivo.instance.ler(), isNull);
    });
  });

  group('painel admin (PT-BR)', () {
    Map<String, dynamic> resposta({bool ligado = true, String estadoDoPrimeiro = 'aberto'}) => {
          'ok': true,
          'ligado': ligado,
          'max_pessoas': 10,
          'validade_horas': 24,
          'grupos': [
            {
              'id': 'g1',
              'codigo': _codigo,
              'loja': 'Tasca do Zé',
              'anfitriao': 'Ana',
              'pessoas': 3,
              'itens': 5,
              'estado': estadoDoPrimeiro,
              'pedido_id': null,
              'pedido_estado': null,
              'criado_em': '05/12/2026 13:05',
              'prazo': '05/12 13:35',
              'limite_por_pessoa_cents': 1500,
            },
            {
              'id': 'g2',
              'codigo': 'ZZZZZZZZZZ',
              'loja': 'Pizzaria Roma',
              'anfitriao': 'Rui',
              'pessoas': 2,
              'itens': 3,
              'estado': 'pago',
              'pedido_id': 'ped-77',
              'pedido_estado': 'delivered',
              'criado_em': '04/12/2026 20:10',
              'prazo': null,
              'limite_por_pessoa_cents': null,
            },
          ],
        };

    Future<void> abrir(
      WidgetTester t, {
      Future<Map<String, dynamic>> Function()? carregar,
      Future<Map<String, dynamic>> Function(bool)? configurar,
      Future<Map<String, dynamic>> Function(String)? cancelar,
      void Function(String)? abrirPedido,
      Future<void> Function(String, List<String>, List<List<dynamic>>)? exportar,
    }) async {
      await t.binding.setSurfaceSize(const Size(480, 2000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
        home: AdminPedidosGrupoScreen(
          carregar: carregar ?? () async => resposta(),
          configurar: configurar,
          cancelar: cancelar,
          abrirPedido: abrirPedido,
          exportar: exportar,
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('exporta a lista em CSV: uma linha por grupo, estado em palavras', (t) async {
      String? nome;
      List<String>? colunas;
      List<List<dynamic>>? linhas;
      await abrir(t, exportar: (n, c, l) async {
        nome = n;
        colunas = c;
        linhas = l;
      });
      await t.tap(find.byKey(const Key('admin_grupo_exportar')));
      await t.pumpAndSettle();
      expect(nome, startsWith('bora_pedidos_grupo_'));
      expect(nome, endsWith('.csv'));
      expect(colunas, containsAll(['loja', 'anfitriao', 'pessoas', 'estado', 'pedido_id']));
      expect(colunas!.last, 'estado_em_palavras');
      expect(linhas, hasLength(2));
      final l0 = linhas![0];
      expect(l0[colunas!.indexOf('loja')], 'Tasca do Zé');
      expect(l0[colunas!.indexOf('pessoas')], 3);
      expect(l0.last, startsWith('Aberto'));
      final l1 = linhas![1];
      expect(l1[colunas!.indexOf('pedido_id')], 'ped-77');
      expect(l1[colunas!.indexOf('prazo')], '');
      expect(l1.last, 'Pedido feito');
    });

    testWidgets('sem grupos o exportar fica apagado', (t) async {
      await abrir(t, carregar: () async => {'ok': true, 'ligado': false, 'grupos': []});
      final b = t.widget<IconButton>(find.byKey(const Key('admin_grupo_exportar')));
      expect(b.onPressed, isNull);
    });

    testWidgets('lista: loja, quem abriu, pessoas, estado e o pedido que gerou', (t) async {
      final pedidos = <String>[];
      await abrir(t, abrirPedido: pedidos.add);
      expect(find.text('Tasca do Zé'), findsOneWidget);
      expect(find.text('Aberto por Ana em 05/12/2026 13:05'), findsOneWidget);
      expect(find.textContaining('3 pessoas · 5 itens'), findsOneWidget);
      expect(find.textContaining('Aberto (as pessoas ainda estão juntando pratos)'),
          findsOneWidget);
      expect(find.text('Limite por pessoa: 15,00 €'), findsOneWidget);
      expect(find.text('Ainda não gerou pedido.'), findsOneWidget);
      expect(find.text('Pizzaria Roma'), findsOneWidget);
      expect(find.text('Pedido feito'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_grupo_pedido_g2')));
      expect(pedidos, ['ped-77']);
      // grupo já pago não se cancela
      expect(find.byKey(const Key('admin_grupo_cancelar_g2')), findsNothing);
      expect(find.byKey(const Key('admin_grupo_cancelar_g1')), findsOneWidget);
    });

    testWidgets('liga e desliga a função; se falhar, o erro fica na tela', (t) async {
      final pedidos = <bool>[];
      var falhar = false;
      await abrir(t, configurar: (v) async {
        pedidos.add(v);
        if (falhar) throw TimeoutException('x');
        return resposta(ligado: v);
      });
      SwitchListTile interruptor() => t.widget<SwitchListTile>(
          find.byKey(const Key('admin_grupo_interruptor')));
      expect(interruptor().value, isTrue);
      await t.tap(find.byKey(const Key('admin_grupo_interruptor')));
      await t.pumpAndSettle();
      expect(pedidos, [false]);
      expect(interruptor().value, isFalse);
      falhar = true;
      await t.tap(find.byKey(const Key('admin_grupo_interruptor')));
      await t.pumpAndSettle();
      expect(interruptor().value, isFalse, reason: 'não mostra o que o servidor não confirmou');
      expect(find.byKey(const Key('admin_grupo_erro')), findsOneWidget);
      expect(find.textContaining('o servidor demorou demais'), findsOneWidget);
    });

    testWidgets('cancelar um grupo preso: confirma antes e mostra o novo estado', (t) async {
      final cancelados = <String>[];
      await abrir(t, cancelar: (id) async {
        cancelados.add(id);
        return resposta(estadoDoPrimeiro: 'cancelado');
      });
      await t.tap(find.byKey(const Key('admin_grupo_cancelar_g1')));
      await t.pumpAndSettle();
      expect(find.textContaining('nenhum dinheiro se mexe'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_grupo_confirmar_cancelar')));
      await t.pumpAndSettle();
      expect(cancelados, ['g1']);
      expect(find.text('Cancelado'), findsOneWidget);
      expect(find.byKey(const Key('admin_grupo_cancelar_g1')), findsNothing);
    });

    testWidgets('não carrega: diz porquê e deixa tentar de novo', (t) async {
      var falhar = true;
      await abrir(t, carregar: () async {
        if (falhar) throw TimeoutException('x');
        return resposta()..['grupos'] = [];
      });
      expect(find.textContaining('Não deu para carregar'), findsOneWidget);
      falhar = false;
      await t.tap(find.text('Tentar de novo'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('admin_grupo_vazio')), findsOneWidget);
    });

    test('cada estado do servidor tem nome em palavras (os menos óbvios com explicação)', () {
      for (final e in EstadoPedidoGrupo.values) {
        final texto = AdminPedidosGrupoScreen.estadoEmTexto(e.name);
        expect(texto, isNot(e.name), reason: e.name);
        expect(texto[0], texto[0].toUpperCase());
      }
      expect(AdminPedidosGrupoScreen.estadoEmTexto('expirado'), contains('('));
      expect(AdminPedidosGrupoScreen.estadoEmTexto('novo_estado'), 'novo_estado');
      expect(AdminPedidosGrupoScreen.estadoEmTexto(null), '—');
    });

    test('está no menu do painel, na secção Clientes', () {
      final clientes = adminMenuSections().firstWhere((s) => s.id == 'clientes');
      final item =
          clientes.items.firstWhere((i) => i.id == 'clientes_pedidos_grupo');
      expect(item.title, 'Pedidos em grupo');
      expect(item.builder(), isA<AdminPedidosGrupoScreen>());
      expect(item.matches('grupo'), isTrue);
      expect(item.matches('convite'), isTrue);
    });
  });

  group('proposta SQL cumpre as regras da casa', () {
    late String sql;
    late String codigo; // sem as linhas de comentário
    setUpAll(() {
      sql = File(_proposta).readAsStringSync();
      codigo = sql.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
    });

    // 06/12/2026: o preço do grupo só serve para o limite por pessoa. A
    // proposta não mexe no checkout (create_order) nem repete a troca do preço
    // que só a migração autorizada c4 tem; vê a promoção pelo id do argumento.
    test('o preço do limite lê a promoção sem tocar no checkout', () {
      expect(codigo, isNot(contains('product_promocao_ativa(p.id)')));
      expect(RegExp(r'create or replace function public\.create_order').hasMatch(codigo),
          isFalse);
      final preco = RegExp(
              r'create or replace function public\._pedido_grupo_preco_cents[\s\S]*?\$fn\$;')
          .firstMatch(codigo)!
          .group(0)!;
      expect(preco, contains('public.product_promocao_ativa(p_product_id)'));
      expect(preco, contains('round(p.discount_price::numeric, 2)'));
      expect(preco, contains('stable'));
      expect(preco, isNot(matches(RegExp(r'\b(insert|update|delete)\b'))));
      expect(codigo,
          contains('revoke all on function public._pedido_grupo_preco_cents(text, jsonb, boolean) from public, anon, authenticated;'));
    });

    test('as três tabelas nascem com RLS e fechadas: só as funções lhes mexem', () {
      for (final tabela in ['pedido_grupo', 'pedido_grupo_pessoas', 'pedido_grupo_itens']) {
        expect(
            RegExp('alter table public\\.$tabela\\s+enable row level security;')
                .hasMatch(codigo),
            isTrue,
            reason: tabela);
        expect(RegExp('create policy [a-z_]+ on public\\.$tabela\\b').hasMatch(codigo), isTrue,
            reason: '$tabela sem política');
      }
      // três políticas, todas só de leitura e só para o admin: ninguém escreve
      // nas tabelas a não ser pelas funções com guarda
      expect(RegExp(r'create policy').allMatches(codigo).length, 3);
      expect(
          RegExp(r'create policy [a-z_]+ on public\.[a-z_]+\s+for select to authenticated using \(public\.is_admin\(\)\);')
              .allMatches(codigo)
              .length,
          3);
      expect(codigo, contains(
          'revoke all on table public.pedido_grupo, public.pedido_grupo_pessoas, public.pedido_grupo_itens'));
    });

    test('todas as funções nascem fechadas a anónimos, com search_path fixo', () {
      final funcoes = RegExp(r'create or replace function (public\.[a-z_]+)\(')
          .allMatches(codigo)
          .map((m) => m.group(1)!)
          .toSet();
      expect(funcoes.length, greaterThanOrEqualTo(21));
      for (final f in funcoes) {
        expect(
            RegExp('revoke all on function ${RegExp.escape(f)}\\([^;]*\\) from public, anon')
                .hasMatch(codigo),
            isTrue,
            reason: '$f sem revoke');
      }
      expect(RegExp(r"set search_path to 'public'").allMatches(codigo).length,
          RegExp(r'create or replace function').allMatches(codigo).length);
    });

    test('ao visitante sem conta só se abre a espreitadela do link', () {
      final abertasAAnon = RegExp(
              r'grant execute on function (public\.[a-z_]+)\([^;]*\) to ([a-z_, ]+);')
          .allMatches(codigo)
          .where((m) => m.group(2)!.split(',').map((s) => s.trim()).contains('anon'))
          .map((m) => m.group(1)!)
          .toSet();
      expect(abertasAAnon, {'public.pedido_grupo_espreitar'});
    });

    test('as dez funções da app e as três do painel existem com o nome que a app chama', () {
      final servico = File('lib/services/pedido_grupo_service.dart').readAsStringSync();
      final painel =
          File('lib/screens/admin/admin_pedidos_grupo_screen.dart').readAsStringSync();
      final chamadas = RegExp(r"'((?:admin_)?pedido_grupo_[a-z_]+)'")
          .allMatches('$servico\n$painel')
          .map((m) => m.group(1)!)
          .toSet();
      expect(chamadas, hasLength(13));
      for (final f in chamadas) {
        expect(codigo, contains('create or replace function public.$f('), reason: f);
        expect(RegExp('grant execute on function public\\.$f\\(').hasMatch(codigo), isTrue,
            reason: '$f sem grant');
      }
    });

    test('guardas com auth.uid() / is_admin(), nunca current_user; erros nunca engolidos', () {
      expect(codigo.toLowerCase().contains('current_user'), isFalse);
      expect(RegExp(r'when others then\s+null', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'if not public\.is_admin\(\) then').allMatches(codigo).length, 3);
      expect(codigo, contains('auth.uid()'));
    });

    test('não escreve em pedidos, estafetas, carteiras nem tokens; preços só se leem', () {
      final escritas = RegExp(r'\b(?:update|insert into|delete from)\s+(public\.[a-z_]+)',
              caseSensitive: false)
          .allMatches(codigo)
          .map((m) => m.group(1)!)
          .toSet();
      expect(escritas, {
        'public.platform_settings',
        'public.pedido_grupo',
        'public.pedido_grupo_pessoas',
        'public.pedido_grupo_itens',
      });
      // em platform_settings só o interruptor do bloco muda de valor
      expect(RegExp(r'update public\.platform_settings').allMatches(codigo).length, 1);
      expect(codigo, contains("where key = 'feature_pedido_grupo';"));
    });

    test('interruptor em platform_settings, sem pisar um valor que já exista', () {
      // nasce DESLIGADO no servidor: só se liga no painel depois da prova real
      expect(codigo, contains("('feature_pedido_grupo', 'false'::jsonb,"));
      expect(codigo, isNot(contains("('feature_pedido_grupo', 'true'::jsonb,")));
      expect(codigo, contains('on conflict (key) do nothing;'));
    });

    test('o cabeçalho diz o que faz e como se reverte; a prova local está no repo', () {
      expect(sql, contains('drop function if exists public.admin_pedido_grupo_listar(integer);'));
      final prova = File('docs/propostas/nota-90-2026-12-05/b13/saida_prova.txt')
          .readAsStringSync();
      expect(prova, contains('FIM: todas as afirmações passaram'));
      expect(prova.contains('FALHOU'), isFalse);
    });
  });

  group('grupo que acaba sem ninguém abrir o ecrã: o telemóvel esquece-o', () {
    tearDown(InterruptoresApp.instance.esquecer);

    test('recusas que querem dizer "o grupo acabou para mim" (falta de rede não conta)', () {
      final acabou = RecusaPedidoGrupo.values.where((r) => r.grupoAcabou).toSet();
      expect(acabou, {
        RecusaPedidoGrupo.naoEncontrado,
        RecusaPedidoGrupo.naoEsDoGrupo,
        RecusaPedidoGrupo.grupoCancelado,
        RecusaPedidoGrupo.grupoExpirado,
        RecusaPedidoGrupo.grupoPago,
      });
      expect(RecusaPedidoGrupo.tempoEsgotado.grupoAcabou, isFalse);
      expect(RecusaPedidoGrupo.outra.grupoAcabou, isFalse);
      expect(RecusaPedidoGrupo.pedidoNaoEncontrado.grupoAcabou, isFalse);
      expect(EstadoPedidoGrupo.daChave('expirado').acabou, isTrue);
      expect(EstadoPedidoGrupo.daChave('fechado').acabou, isFalse);
    });

    test('anfitrião com o grupo fechado que expirou (ninguém pagou): a releitura esquece-o', () async {
      final s = _grupoDeTres()..estado = 'fechado';
      final store = await _aberto(s);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      s.estado = 'expirado'; // passaram 2 horas desde o fecho
      await store.atualizar();
      expect(store.grupo!.estado, EstadoPedidoGrupo.expirado);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      store.dispose();
    });

    test('convidado de um grupo fechado que expirou: também o esquece', () async {
      final s = _grupoDeTres()
        ..estado = 'fechado'
        ..eu = 'Bruno';
      final store = await _aberto(s);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      s.estado = 'expirado';
      await store.atualizar();
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      expect(s.vezes('ligarPedido'), 0, reason: 'só o anfitrião liga o pedido');
      store.dispose();
    });

    // Revisão de 06/12/2026: o anfitrião pagou dentro da janela, mas a app
    // (fechada, sem rede) só volta depois das 2 horas. Antes de esquecer o
    // grupo "expirado", tenta uma vez ligá-lo ao pedido.
    test('anfitrião que pagou na janela e volta depois das 2 h: liga o pedido e o grupo fica pago', () async {
      final s = _grupoDeTres()..estado = 'expirado';
      s.falhaAoLigar = null; // o servidor encontra o pedido feito na janela
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      final store = await _aberto(s);
      expect(s.vezes('ligarPedido'), 1);
      expect(s.estado, 'pago');
      expect(store.grupo!.estado, EstadoPedidoGrupo.pago);
      expect(store.grupo!.pedidoId, 'pedido-1');
      await Future<void>.delayed(Duration.zero);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      store.dispose();
    });

    test('anfitrião com o grupo expirado e sem pedido: tenta ligar uma só vez e esquece', () async {
      final s = _grupoDeTres()..estado = 'fechado';
      final store = await _aberto(s);
      s.estado = 'expirado';
      s.falhaAoLigar = const FalhaPedidoGrupo(RecusaPedidoGrupo.grupoExpirado);
      await store.atualizar();
      expect(s.vezes('ligarPedido'), 1);
      expect(store.grupo!.estado, EstadoPedidoGrupo.expirado);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      await store.atualizar();
      await store.atualizar();
      expect(s.vezes('ligarPedido'), 1, reason: 'não insiste a cada releitura');
      store.dispose();
    });

    test('anfitrião com o grupo expirado e sem rede ao ligar: mostra o que o servidor disse', () async {
      final s = _grupoDeTres()..estado = 'expirado';
      s.falhaAoLigar = const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
      final store = await _aberto(s);
      expect(s.vezes('ligarPedido'), 1);
      expect(store.grupo!.estado, EstadoPedidoGrupo.expirado);
      store.dispose();
    });

    test('conferir: anfitrião com grupo expirado liga o pedido antes de esquecer; sem rede guarda', () async {
      final pagou = _grupoDeTres()..estado = 'expirado';
      pagou.falhaAoLigar = null;
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(pagou);
      expect(pagou.vezes('ligarPedido'), 1);
      expect(pagou.estado, 'pago');
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);

      final semRede = _grupoDeTres()..estado = 'expirado';
      semRede.falhaAoLigar = const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(semRede);
      expect(semRede.vezes('ligarPedido'), 1);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo,
          reason: 'sem rede não se esquece: pode ainda ligar-se');

      final convidado = _grupoDeTres()
        ..estado = 'expirado'
        ..eu = 'Bruno';
      convidado.falhaAoLigar = null;
      await PedidoGrupoAtivo.instance.conferir(convidado);
      expect(convidado.vezes('ligarPedido'), 0);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
    });

    // Revisão de 06/12/2026 (2.ª): o servidor dá "fechado" (não "expirado") a
    // um grupo pago na janela e ainda por ligar. O conferir do anfitrião tenta
    // ligá-lo, para a faixa do carrinho não dizer "a decorrer" a um grupo pago.
    test('conferir: anfitrião com grupo "fechado" já pago liga o pedido e esquece; sem pedido fica', () async {
      final pago = _grupoDeTres()..estado = 'fechado';
      pago.falhaAoLigar = null; // o servidor encontra o pedido feito na janela
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(pago);
      expect(pago.vezes('ligarPedido'), 1);
      expect(pago.estado, 'pago');
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);

      final semPedido = _grupoDeTres()..estado = 'fechado';
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(semPedido);
      expect(semPedido.vezes('ligarPedido'), 1);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo,
          reason: 'ainda dentro da janela: o grupo continua a decorrer');

      final semRede = _grupoDeTres()..estado = 'fechado';
      semRede.falhaAoLigar =
          const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
      await PedidoGrupoAtivo.instance.conferir(semRede);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);

      final convidado = _grupoDeTres()
        ..estado = 'fechado'
        ..eu = 'Bruno';
      convidado.falhaAoLigar = null;
      await PedidoGrupoAtivo.instance.conferir(convidado);
      expect(convidado.vezes('ligarPedido'), 0,
          reason: 'só o anfitrião liga o pedido');
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
    });

    testWidgets('vigia do carrinho: o servidor diz GRUPO_EXPIRADO, pára e esquece o grupo', (t) async {
      final s = _grupoDeTres();
      final store = await _aberto(s);
      final cart = _carrinho();
      await store.fecharParaOCarrinho(cart);
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      s.falhaAoLigar = const FalhaPedidoGrupo(RecusaPedidoGrupo.grupoExpirado);
      cart.limparDepoisDoPedido();
      await t.pump();
      expect(s.vezes('ligarPedido'), 1);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      // não volta a perguntar
      await t.pump(const Duration(minutes: 5));
      expect(s.vezes('ligarPedido'), 1);
      store.dispose();
    });

    test('conferir: grupo pago, cancelado ou expirado esquece-se; sem rede fica', () async {
      for (final estado in ['pago', 'cancelado', 'expirado']) {
        await PedidoGrupoAtivo.instance.guardar(_codigo);
        await PedidoGrupoAtivo.instance.conferir(_grupoDeTres()..estado = estado);
        expect(PedidoGrupoAtivo.instance.codigo.value, isNull, reason: estado);
      }
      // já não é do grupo (saiu noutro telemóvel)
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(_grupoDeTres()..eu = 'Zé');
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
      // sem rede: fica tudo como está
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      await PedidoGrupoAtivo.instance.conferir(_grupoDeTres()
        ..falhaAoLer = const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado));
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
      // ainda a decorrer (fechado dentro da janela): fica
      await PedidoGrupoAtivo.instance.conferir(_grupoDeTres()..estado = 'fechado');
      expect(PedidoGrupoAtivo.instance.codigo.value, _codigo);
    });

    Future<void> faixa(WidgetTester t, _Servidor s) async {
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: _carrinho(),
        child: MaterialApp(
          home: Scaffold(body: PedidoGrupoFaixa(abrir: (_) {}, api: s)),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('faixa do carrinho: grupo guardado que expirou já não diz "a decorrer"', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      final s = _grupoDeTres()..estado = 'expirado';
      await faixa(t, s);
      expect(s.vezes('ler'), 1);
      expect(find.text('Tens um pedido em grupo a decorrer.'), findsNothing);
      expect(find.byKey(const Key('pedido_grupo_faixa_link')), findsOneWidget);
      expect(PedidoGrupoAtivo.instance.codigo.value, isNull);
    });

    testWidgets('faixa do carrinho: grupo ainda aberto continua a levar de volta a ele', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: true});
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      final s = _grupoDeTres();
      await faixa(t, s);
      expect(find.text('Tens um pedido em grupo a decorrer.'), findsOneWidget);
      expect(find.byKey(const Key('pedido_grupo_faixa_ver')), findsOneWidget);
    });

    testWidgets('faixa desligada: não pergunta nada ao servidor', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoGrupo: false});
      await PedidoGrupoAtivo.instance.guardar(_codigo);
      final s = _grupoDeTres()..estado = 'expirado';
      await faixa(t, s);
      expect(s.vezes('ler'), 0);
    });

    test('proposta SQL: fechado sem pedido na janela expira; pedido feito na janela liga-se mesmo depois das 2 horas', () {
      final codigo = File(_proposta)
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      expect(codigo, contains("select interval '2 hours';"));
      // fechado expira passada a janela SÓ se não houver pedido feito nela
      expect(
          RegExp(r"when p_estado = 'fechado'\s+and now\(\) > coalesce\(p_fechado_em, p_criado_em\) \+ public\._pedido_grupo_janela_pagar\(\)\s+and public\._pedido_grupo_pedido_na_janela\(p_anfitriao, p_restaurant_id,\s+coalesce\(p_fechado_em, p_criado_em\)\) is null\s+then 'expirado'")
              .hasMatch(codigo),
          isTrue);
      // o pedido da janela conta pela hora a que foi feito, nunca por now()
      final janela = RegExp(
              r'create or replace function public\._pedido_grupo_pedido_na_janela[\s\S]*?\$fn\$;')
          .firstMatch(codigo)!
          .group(0)!;
      expect(janela, contains('and o.created_at >= p_fechado_em'));
      expect(janela, contains('and o.created_at <= p_fechado_em + public._pedido_grupo_janela_pagar()'));
      expect(janela, isNot(contains('now()')));
      final ligar = codigo.substring(
          codigo.indexOf('create or replace function public.pedido_grupo_ligar_pedido('),
          codigo.indexOf('revoke all on function public.pedido_grupo_criar('));
      // revisão de 06/12/2026: procura o pedido ANTES de dar o grupo fechado
      // como expirado; GRUPO_EXPIRADO só sem pedido e com a janela passada
      final procura = ligar.indexOf('v_pedido := public._pedido_grupo_pedido_na_janela(');
      expect(procura, greaterThan(0));
      expect(ligar.lastIndexOf("'GRUPO_EXPIRADO'"), greaterThan(procura));
      expect(
          RegExp(r"if v_pedido is null then\s+if now\(\) > coalesce\(g\.fechado_em, g\.criado_em\) \+ public\._pedido_grupo_janela_pagar\(\) then\s+return jsonb_build_object\('ok', false, 'reason', 'GRUPO_EXPIRADO'\);")
              .hasMatch(ligar),
          isTrue);
      // o estado que todos veem passa sempre pelo fecho, pelo anfitrião e pela loja
      expect(RegExp(r'_pedido_grupo_estado\(g\.estado, g\.criado_em\)').hasMatch(codigo), isFalse);
      expect(RegExp(r'_pedido_grupo_estado\(g\.estado, g\.criado_em, g\.fechado_em\)').hasMatch(codigo), isFalse);
      expect(
          RegExp(r'_pedido_grupo_estado\(g\.estado, g\.criado_em, g\.fechado_em, g\.anfitriao_user_id, g\.restaurant_id\)')
              .allMatches(codigo)
              .length,
          7);
      final prova = File('docs/propostas/nota-90-2026-12-05/b13/saida_prova.txt')
          .readAsStringSync();
      expect(prova, contains('FECHADO SEM PEDIDO EXPIRA'));
      expect(prova, contains('JANELA DE 2 HORAS'));
      expect(prova, contains('COM PEDIDO NA JANELA NÃO EXPIRA'));
      expect(prova, contains('PEDIDO AOS 1 h 50, LIGADO DEPOIS DAS 2 h'));
      expect(prova, contains('FIM: todas as afirmações passaram'));
    });
  });
}
