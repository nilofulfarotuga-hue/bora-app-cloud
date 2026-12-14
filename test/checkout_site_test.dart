// Checkout vindo do site do clube (14/12/2026): o código de uso único troca-se
// pelo carrinho, o contacto e a entrega — sem dados pessoais no link.
import 'dart:io';

import 'package:bora_app/services/checkout_site.dart';
import 'package:bora_app/services/link_carrinho.dart';
import 'package:flutter_test/flutter_test.dart';

const codigo = '0123456789abcdef0123456789abcdef';

void main() {
  tearDown(() => CheckoutSite.instance.repor());

  test('o link lê o código do site e não traz dados pessoais', () {
    final l = LinkCarrinho.ler('checkout=$codigo&demo=abc');
    expect(l.codigoCheckout, codigo);
    expect(l.linhas, isEmpty);
  });

  test('deItens monta as linhas validadas pelo servidor', () {
    final l = LinkCarrinho.deItens([
      {'add': 'gfc-camisola-principal-2026-27', 'kit': 'principal', 'tam': 'M', 'nome': 'SILVA', 'num': '7', 'qtd': 2},
      {'sem_add': true},
      'lixo',
    ]);
    expect(l.linhas, hasLength(1));
    final x = l.linhas.single;
    expect(x.productId, 'gfc-camisola-principal-2026-27');
    expect([x.kit, x.tam, x.nome, x.num, x.qtd], ['principal', 'M', 'SILVA', '7', '2']);
  });

  test('ler: devolve carrinho, contacto e entrega; não guarda nada sozinho', () async {
    String? fn;
    Map<String, dynamic>? params;
    CheckoutSite.instance.chamarParaTeste = (f, p) async {
      fn = f;
      params = p;
      return {
        'ok': true,
        'restaurant_id': 'guarda-fc-loja',
        'itens': [
          {'add': 'gfc-camisola-principal-2026-27', 'tam': 'M', 'qtd': 1}
        ],
        'contacto': {
          'nome': 'Ana Silva',
          'email': 'ana@exemplo.pt',
          'telefone': '912345678',
          'morada': 'Rua do Estádio 1, Guarda',
          'codigo_postal': '6300-000',
        },
        'entrega': {'modo': 'terca', 'data': '2026-12-22', 'janela': 'tarde'},
      };
    };
    final p = await CheckoutSite.instance.ler(codigo);
    expect(fn, 'site_checkout_ler');
    expect(params, {'p_codigo': codigo});
    expect(p.lojaId, 'guarda-fc-loja');
    expect(p.link.linhas.single.tam, 'M');
    expect(p.contacto!.nome, 'Ana Silva');
    expect(p.contacto!.codigoPostal, '6300-000');
    expect(p.entrega!.data, '2026-12-22');
    expect(p.entrega!.janelaId, 'tarde');
    expect(CheckoutSite.instance.contacto, isNull);

    CheckoutSite.instance.guardar('guarda-fc-loja', p.contacto);
    expect(CheckoutSite.instance.veioDoSite('guarda-fc-loja'), isTrue);
    expect(CheckoutSite.instance.veioDoSite('outra'), isFalse);
    CheckoutSite.instance.limpar();
    expect(CheckoutSite.instance.contacto, isNull);
  });

  test('ler: código com formato errado nem chega ao servidor', () async {
    var chamou = false;
    CheckoutSite.instance.chamarParaTeste = (f, p) async {
      chamou = true;
      return null;
    };
    await expectLater(CheckoutSite.instance.ler('ABC'),
        throwsA(isA<ErroCheckoutSite>().having((e) => e.codigo, 'codigo', 'codigo_invalido')));
    expect(chamou, isFalse);
  });

  test('ler: expirado, rede e limite viram frases claras', () async {
    CheckoutSite.instance.chamarParaTeste = (f, p) async => {'ok': false, 'error': 'codigo_expirado'};
    await expectLater(CheckoutSite.instance.ler(codigo),
        throwsA(isA<ErroCheckoutSite>().having((e) => e.codigo, 'codigo', 'codigo_expirado')));
    CheckoutSite.instance.chamarParaTeste = (f, p) async => throw Exception('sem rede');
    await expectLater(CheckoutSite.instance.ler(codigo),
        throwsA(isA<ErroCheckoutSite>().having((e) => e.codigo, 'codigo', 'rede')));
    expect(CheckoutSite.mensagem('codigo_expirado'), contains('Pagar na Bora'));
    expect(CheckoutSite.mensagem('demasiados_pedidos'), contains('minuto'));
    expect(CheckoutSite.mensagem('outra_coisa'), 'Não foi possível abrir o pedido do site.');
  });

  test('a migração: anon chama, tabela fechada, código de uso único, preço nunca do site', () {
    final sql = File('supabase/migrations/20261214060000_site_checkout.sql').readAsStringSync();
    expect(sql, contains('enable row level security'));
    expect(sql, contains('revoke all on public.site_checkout from anon, authenticated'));
    expect(sql, contains("interval '30 minutes'"));
    expect(sql, contains('usado_em is null'));
    expect(sql, contains('to anon, authenticated'));
    expect(sql, contains('demasiados_pedidos'));
    expect(sql.toLowerCase(), isNot(contains("p_itens->>'price'")));
  });
}
