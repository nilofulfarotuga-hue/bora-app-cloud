import 'package:bora_app/utils/travao_posicao.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// [servidor-leve · 07/12/2026] O estafeta parado não escreve a mesma
/// posição de 5 em 5 s; a andar, o cliente continua a vê-lo mexer.
void main() {
  final t0 = DateTime.utc(2026, 12, 7, 10);
  const guarda = LatLng(40.5373, -7.2675);
  // ~0,0002º de latitude ≈ 22 m; ~0,00005º ≈ 5,5 m.
  const andou22m = LatLng(40.5375, -7.2675);
  const andou5m = LatLng(40.53735, -7.2675);

  test('a primeira posição vai sempre', () {
    expect(
        TravaoPosicao.deveEnviar(
            ultimaEm: null, ultimoPonto: null, agora: t0, ponto: guarda),
        isTrue);
  });

  test('menos de 5 s: nunca, mesmo a andar', () {
    expect(
        TravaoPosicao.deveEnviar(
            ultimaEm: t0,
            ultimoPonto: guarda,
            agora: t0.add(const Duration(seconds: 4)),
            ponto: andou22m),
        isFalse);
  });

  test('a andar mais de 15 m depois de 5 s: vai (o carro mexe no mapa)', () {
    expect(
        TravaoPosicao.deveEnviar(
            ultimaEm: t0,
            ultimoPonto: guarda,
            agora: t0.add(const Duration(seconds: 5)),
            ponto: andou22m),
        isTrue);
  });

  test('parado (5 m) entre 5 e 24 s: não escreve', () {
    for (final s in [5, 10, 15, 23]) {
      expect(
          TravaoPosicao.deveEnviar(
              ultimaEm: t0,
              ultimoPonto: guarda,
              agora: t0.add(Duration(seconds: s)),
              ponto: andou5m),
          isFalse,
          reason: '$s s');
    }
  });

  test('parado mas passou o sinal de vida (24 s): escreve para ficar fresco',
      () {
    expect(
        TravaoPosicao.deveEnviar(
            ultimaEm: t0,
            ultimoPonto: guarda,
            agora: t0.add(const Duration(seconds: 24)),
            ponto: guarda),
        isTrue);
  });

  test('objeto: pode → marcarEnviada → parado fica calado', () {
    final travao = TravaoPosicao();
    expect(travao.pode(guarda, agora: t0), isTrue);
    travao.marcarEnviada(guarda, agora: t0);
    expect(travao.pode(andou5m, agora: t0.add(const Duration(seconds: 8))),
        isFalse);
    expect(travao.pode(andou22m, agora: t0.add(const Duration(seconds: 8))),
        isTrue);
    travao.esquecer();
    expect(travao.pode(guarda, agora: t0.add(const Duration(seconds: 1))),
        isTrue);
  });

  test('um minuto de estafeta parado: no máximo 3 escritas (antes eram 12)',
      () {
    final travao = TravaoPosicao();
    var escritas = 0;
    for (var s = 0; s < 60; s += 5) {
      final agora = t0.add(Duration(seconds: s));
      if (travao.pode(guarda, agora: agora)) {
        escritas++;
        travao.marcarEnviada(guarda, agora: agora);
      }
    }
    expect(escritas, lessThanOrEqualTo(3));
  });

  test('um minuto a andar 30 m de 5 em 5 s: as 12 escritas passam', () {
    final travao = TravaoPosicao();
    var escritas = 0;
    for (var i = 0; i < 12; i++) {
      final agora = t0.add(Duration(seconds: i * 5));
      final ponto = LatLng(40.5373 + i * 0.00027, -7.2675); // ~30 m por passo
      if (travao.pode(ponto, agora: agora)) {
        escritas++;
        travao.marcarEnviada(ponto, agora: agora);
      }
    }
    expect(escritas, 12);
  });
}
