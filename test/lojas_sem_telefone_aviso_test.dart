// Painel: aviso "Lojas sem telefone (o estafeta não consegue ligar)"
// (missão telefone-loja-estafeta-2026-12-06).
import 'package:bora_app/widgets/admin/lojas_sem_telefone_aviso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _loja(String nome,
        {String? phone,
        String? whatsapp,
        bool ativa = true,
        bool parceira = true,
        String aprovacao = 'approved'}) =>
    {
      'id': nome.toLowerCase(),
      'name': nome,
      'address': 'Guarda',
      'phone': phone,
      'whatsapp': whatsapp,
      'is_active_admin': ativa,
      'is_partner': parceira,
      'approval_status': aprovacao,
    };

void main() {
  test('só parceiras ativas e aprovadas sem telefone nem WhatsApp', () {
    final r = LojasSemTelefoneAviso.lojasSemTelefone([
      _loja('ComTelefone', phone: '+351 271 000 000'),
      _loja('SoWhatsapp', whatsapp: '+351900000000'),
      _loja('SemNada'),
      _loja('Espacos', phone: '   ', whatsapp: ''),
      _loja('Desligada', ativa: false),
      _loja('Pendente', aprovacao: 'pending'),
      _loja('NaoParceira', parceira: false),
    ]);
    expect(r.map((e) => e['name']), ['SemNada', 'Espacos']);
  });

  testWidgets('mostra o aviso, abre a lista e o atalho de editar',
      (t) async {
    Map<String, dynamic>? editada;
    final lojas = [_loja('SemNada')];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LojasSemTelefoneAviso(
          lojas: lojas,
          onEditar: (l) => editada = l,
        ),
      ),
    ));
    expect(
        find.text('Lojas parceiras sem telefone (o estafeta não consegue ligar): 1'),
        findsOneWidget);
    expect(find.text('Editar loja'), findsNothing);
    await t.tap(find.text('Lojas parceiras sem telefone (o estafeta não consegue ligar): 1'));
    await t.pump();
    await t.tap(find.text('Editar loja'));
    expect(editada?['name'], 'SemNada');
  });

  testWidgets('sem lojas em falta não mostra nada', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LojasSemTelefoneAviso(lojas: const [], onEditar: (_) {}),
      ),
    ));
    expect(find.byKey(const Key('aviso_lojas_sem_telefone')), findsNothing);
  });
}
