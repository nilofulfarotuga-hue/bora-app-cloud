// fecho-20-12, bloco 3 — a Casa no "Quero trabalhar no Bora" e em "Ir trabalhar em".
// Causa (20/12, telemóvel do Danilo): `my_roles_summary` não traz a Casa; o estado vem de
// `casa_meu_perfil`. Sem isso a Casa dizia "Candidatar-me" e não entrava em "Ir trabalhar em".
import 'package:bora_app/services/roles_service.dart';
import 'package:bora_app/services/trabalho_em_curso.dart';
import 'package:flutter_test/flutter_test.dart';

RolesSummary _danilo() => RolesSummary(
      hasDriver: true,
      driverStatus: 'approved',
      hasCleaner: true,
      cleanerStatus: 'approved',
      hasWasher: true,
      washerStatus: 'approved',
      driverProfile: const {'name': 'Danilo'},
      cleanerProfile: const {'name': 'Danilo'},
      washerProfile: const {'name': 'Danilo'},
    );

void main() {
  test('sem a Casa no resumo, a Casa diz "Candidatar-me" (o defeito)', () {
    final a = atividadesDisponiveis(_danilo()).firstWhere((x) => x.papel == 'handyman');
    expect(a.jaFaz, isFalse);
  });

  test('comCasa aprovada: "Já fazes" nas quatro e Casa aprovada', () {
    final r = _danilo().comCasa({
      'perfil': {'approval_status': 'approved', 'name': 'Danilo', 'nif': '123'},
    });
    expect(r.handymanApproved, isTrue);
    expect(r.hasHandyman, isTrue);
    final jaFaz = atividadesDisponiveis(r).where((x) => x.jaFaz).map((x) => x.papel).toSet();
    expect(jaFaz, containsAll({'delivery', 'cleaner', 'washer', 'handyman'}));
    expect(r.handymanProfile!['name'], 'Danilo');
  });

  test('comCasa pendente: "Em análise", nunca "Já fazes"', () {
    final r = _danilo().comCasa({'perfil': {'approval_status': 'pending'}});
    final a = atividadesDisponiveis(r).firstWhere((x) => x.papel == 'handyman');
    expect(a.emAnalise, isTrue);
    expect(a.jaFaz, isFalse);
  });

  test('comCasa sem perfil (não é profissional / falhou): resumo igual', () {
    expect(_danilo().comCasa(null).hasHandyman, isFalse);
    expect(_danilo().comCasa({'perfil': null}).handymanStatus, isNull);
  });

  test('o trabalho da Casa tem tabela para o tempo real e entra em Casa pela entrada', () {
    const t = TrabalhoEmCurso(
        categoria: 'casa', bookingId: 'x', estado: 'aceite', morada: '', ganhoCents: 2125);
    expect(t.tabela, 'casa_pedidos');
    expect(t.titulo, 'Trabalho da Casa a decorrer');
    final r = _danilo().comCasa({'perfil': {'approval_status': 'approved'}});
    expect(entradaDoPrestador(r, pendente: const TrabalhoPendente(casa: true)),
        EntradaDoPrestador.casa); // trabalho da Casa à espera manda
  });
}
