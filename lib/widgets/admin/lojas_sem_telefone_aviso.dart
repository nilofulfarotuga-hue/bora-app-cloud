import 'package:flutter/material.dart';

/// Aviso do painel (PT-BR): lojas PARCEIRAS ativas sem telefone nem WhatsApp.
///
/// Missão telefone-loja-estafeta-2026-12-06: o estafeta tem o botão
/// "Ligar à loja" até recolher o pedido, mas só aparece se a loja tiver
/// `phone` (ou, na falta, `whatsapp`). Este aviso mostra ao admin quais
/// lojas ativas estão sem número, com atalho para editar cada uma.
/// Nunca inventa números: só lista.
class LojasSemTelefoneAviso extends StatefulWidget {
  const LojasSemTelefoneAviso({
    super.key,
    required this.lojas,
    required this.onEditar,
  });

  /// Lojas já filtradas por [lojasSemTelefone].
  final List<Map<String, dynamic>> lojas;

  /// Abre a ficha da loja para editar o telefone.
  final void Function(Map<String, dynamic> loja) onEditar;

  /// Só parceiras (`is_partner = true`): correção do Danilo 06/12/2026 18:13,
  /// o telefone da loja só aparece em lojas parceiras.
  /// Loja ativa = ligada pelo admin (`is_active_admin`) e aprovada
  /// (`approval_status = approved`), o mesmo filtro que o app usa para as
  /// mostrar aos clientes. Sem número = `phone` e `whatsapp` vazios.
  static List<Map<String, dynamic>> lojasSemTelefone(
      List<Map<String, dynamic>> linhas) {
    bool vazio(Object? v) => (v as String? ?? '').trim().isEmpty;
    return linhas
        .where((r) =>
            r['is_partner'] == true &&
            r['is_active_admin'] == true &&
            r['approval_status'] == 'approved' &&
            vazio(r['phone']) &&
            vazio(r['whatsapp']))
        .toList();
  }

  @override
  State<LojasSemTelefoneAviso> createState() => _LojasSemTelefoneAvisoState();
}

class _LojasSemTelefoneAvisoState extends State<LojasSemTelefoneAviso> {
  bool _aberto = false;

  @override
  Widget build(BuildContext context) {
    final lojas = widget.lojas;
    if (lojas.isEmpty) return const SizedBox.shrink();
    const laranja = Color(0xFFF97316);
    return Card(
      key: const Key('aviso_lojas_sem_telefone'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      color: laranja.withValues(alpha: 0.08),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.phone_disabled, color: laranja),
            title: Text(
              'Lojas parceiras sem telefone (o estafeta não consegue ligar): '
              '${lojas.length}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Lojas parceiras ativas sem telefone nem WhatsApp. Até recolher '
              'o pedido o estafeta vê o botão "Ligar à loja" (chamada '
              'telefônica) só se a loja parceira tiver número. Lojas não '
              'parceiras nunca mostram telefone.',
            ),
            trailing: Icon(_aberto ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _aberto = !_aberto),
          ),
          if (_aberto)
            for (final r in lojas)
              ListTile(
                dense: true,
                title: Text(r['name'] as String? ?? '—'),
                subtitle: Text(r['address'] as String? ?? ''),
                trailing: TextButton.icon(
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('Editar loja'),
                  onPressed: () => widget.onEditar(r),
                ),
              ),
        ],
      ),
    );
  }
}
