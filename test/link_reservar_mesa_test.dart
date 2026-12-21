// 21/12/2026: o botão "Reservar mesa" do site de um parceiro abre a reserva.
import 'package:bora_app/services/link_carrinho.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reservar=1 é lido do link, com e sem a chave da demonstração', () {
    expect(LinkCarrinho.ler('reservar=1').reservar, isTrue);
    final l = LinkCarrinho.ler('?reservar=1&demo=abc12345');
    expect(l.reservar, isTrue);
    expect(l.chaveDemo, 'abc12345');
    expect(l.vazio, isTrue);
  });

  test('sem reservar, ou com outro valor, o link não pede reserva', () {
    expect(LinkCarrinho.ler(null).reservar, isFalse);
    expect(LinkCarrinho.ler('demo=abc12345').reservar, isFalse);
    expect(LinkCarrinho.ler('reservar=0').reservar, isFalse);
    expect(LinkCarrinho.ler('add=p1&qtd=2').reservar, isFalse);
  });

  bool abre({
    bool pedido = true,
    bool parceira = true,
    bool reservas = true,
    bool emBreve = false,
    bool demo = false,
  }) =>
      linkAbreReserva(
        pedido: pedido,
        parceira: parceira,
        reservasLigadas: reservas,
        emBreve: emBreve,
        demonstracao: demo,
      );

  test('só abre a reserva quando a loja aceita reservas', () {
    expect(abre(), isTrue);
    expect(abre(pedido: false), isFalse);
    expect(abre(reservas: false), isFalse);
    expect(abre(parceira: false), isFalse);
  });

  test('loja "Abre em breve": só com a demonstração', () {
    expect(abre(emBreve: true), isFalse);
    expect(abre(emBreve: true, demo: true), isTrue);
  });
}
