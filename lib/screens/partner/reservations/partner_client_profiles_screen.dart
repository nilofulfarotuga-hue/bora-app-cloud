import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../models/client_restaurant_profile.dart';
import '../../../stores/partner_reservas_store.dart';
import '../../../widgets/bora/bora_bottom_action_bar.dart';

import '../../../l10n/tr.dart';
/// Reservas PRO F4 — guest book partner-side.
///
/// Layout inspirado em SevenRooms guest book + OpenTable guest profiles.
/// 3 tabs (Todos / VIP / Bloqueados) + search por name/phone client-side.
class PartnerClientProfilesScreen extends StatefulWidget {
  const PartnerClientProfilesScreen({
    super.key,
    required this.restaurantId,
  });

  final String restaurantId;

  @override
  State<PartnerClientProfilesScreen> createState() =>
      _PartnerClientProfilesScreenState();
}

class _PartnerClientProfilesScreenState
    extends State<PartnerClientProfilesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tab;
  late Future<List<ClientRestaurantProfile>> _future;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    _refresh();
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = context
          .read<PartnerReservasStore>()
          .fetchClientProfiles(widget.restaurantId);
    });
  }

  Future<void> _openEditor(ClientRestaurantProfile p) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ProfileEditorSheet(
        profile: p,
        onChanged: _refresh,
      ),
    );
  }

  String _relativeLastVisit(DateTime? lastVisit) {
    if (lastVisit == null) return 'Nunca visitou'.tr;
    final diff = DateTime.now().difference(lastVisit);
    if (diff.inDays == 0) return 'Hoje'.tr;
    if (diff.inDays == 1) return 'Ontem'.tr;
    if (diff.inDays < 7) return 'Há {0} dias'.trArgs([diff.inDays]);
    if (diff.inDays < 30) {
      final w = (diff.inDays / 7).floor();
      return 'Há {0} {1}'.trArgs([w, (w == 1 ? "semana" : "semanas").tr]);
    }
    if (diff.inDays < 365) {
      final m = (diff.inDays / 30).floor();
      return 'Há {0} {1}'.trArgs([m, (m == 1 ? "mês" : "meses").tr]);
    }
    final y = (diff.inDays / 365).floor();
    return 'Há {0} {1}'.trArgs([y, (y == 1 ? "ano" : "anos").tr]);
  }

  List<ClientRestaurantProfile> _filter(
      List<ClientRestaurantProfile> list, int tabIndex) {
    Iterable<ClientRestaurantProfile> base = list;
    switch (tabIndex) {
      case 1:
        base = base.where((p) => p.isVip);
        break;
      case 2:
        base = base.where((p) => p.isBlocked);
        break;
      default:
        break;
    }
    if (_query.isEmpty) return base.toList();
    final q = _query.toLowerCase();
    return base.where((p) {
      final name = (p.clientName ?? '').toLowerCase();
      final phone = (p.clientPhone ?? '').toLowerCase();
      return name.contains(q) || phone.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        elevation: 0,
        iconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        actionsIconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: Text(
          'Clientes'.tr,
          style: TextStyle(color: context.tema.sobreBarraTopo, fontWeight: FontWeight.w600),
        ),
        bottom: TabBar(
          controller: _tab,
          onTap: (_) => setState(() {}),
          labelColor: context.tema.sobreBarraTopo,
          unselectedLabelColor: Colors.white70,
          indicatorColor: context.tema.sobreBarraTopo,
          tabs: [
            Tab(text: 'Todos'.tr),
            Tab(text: 'VIP'),
            Tab(text: 'Bloqueados'.tr),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Procurar por nome ou telefone'.tr,
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<ClientRestaurantProfile>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 48, color: context.tema.erroVivo),
                          const SizedBox(height: 12),
                          Text(
                            snap.error
                                .toString()
                                .replaceFirst('Exception: ', ''),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: _refresh,
                            child: Text('Tentar de novo'.tr),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final all = snap.data ?? const [];
                final list = _filter(all, _tab.index);
                if (list.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async => _refresh(),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(height: 80),
                        Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Sem perfis para mostrar.'.tr,
                              style:
                                  TextStyle(color: context.tema.textoSecundario),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _refresh(),
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: ListTile(
                          onTap: () => _openEditor(p),
                          leading: CircleAvatar(
                            backgroundColor: p.isVip
                                ? const Color(0xFFD4AF37)
                                : context.tema.marca
                                    .withValues(alpha: 0.1),
                            child: Icon(
                              p.isBlocked
                                  ? Icons.block
                                  : (p.isVip ? Icons.star : Icons.person),
                              color:
                                  p.isVip ? Colors.white : context.tema.marcaTexto,
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.clientName ?? 'Cliente'.tr,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (p.isVip)
                                const _SmallBadge(
                                  label: 'VIP',
                                  color: Color(0xFFD4AF37),
                                ),
                              if (p.isBlocked)
                                _SmallBadge(
                                  label: 'Bloqueado'.tr,
                                  color: context.tema.erroVivo,
                                ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if ((p.clientPhone ?? '').isNotEmpty)
                                Text(
                                  p.clientPhone!,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              Text(
                                '{0} visitas • {1} no-shows • {2} cancels'.trArgs([p.totalVisits, p.totalNoShows, p.totalLateCancels]),
                                style: const TextStyle(fontSize: 12),
                              ),
                              Text(
                                _relativeLastVisit(p.lastVisitAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.tema.textoSecundario,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ),
                          trailing: const Icon(Icons.chevron_right),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallBadge extends StatelessWidget {
  const _SmallBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _ProfileEditorSheet extends StatefulWidget {
  const _ProfileEditorSheet({
    required this.profile,
    required this.onChanged,
  });

  final ClientRestaurantProfile profile;
  final VoidCallback onChanged;

  @override
  State<_ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends State<_ProfileEditorSheet> {
  late bool _isVip;
  late bool _isBlocked;
  late TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _isVip = widget.profile.isVip;
    _isBlocked = widget.profile.isBlocked;
    _notesCtrl = TextEditingController(text: widget.profile.partnerNotes ?? '');
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleVip(bool v) async {
    setState(() => _isVip = v);
    try {
      await context
          .read<PartnerReservasStore>()
          .toggleVip(widget.profile.id, v);
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isVip = !v);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  Future<void> _toggleBlock(bool v) async {
    String? reason;
    if (v) {
      final ctrl = TextEditingController();
      final got = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Motivo do bloqueio'.tr),
          content: TextField(
            controller: ctrl,
            decoration: InputDecoration(
              labelText: 'Motivo (opcional)'.tr,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar'.tr),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: context.tema.erroVivo),
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: Text('Bloquear'.tr),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (got == null) {
        return;
      }
      reason = got.isEmpty ? null : got;
    }
    setState(() => _isBlocked = v);
    try {
      await context.read<PartnerReservasStore>().toggleBlock(
            profileId: widget.profile.id,
            isBlocked: v,
            reason: reason,
          );
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBlocked = !v);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  Future<void> _saveNotes() async {
    final notes = _notesCtrl.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await context.read<PartnerReservasStore>().updatePartnerNotes(
            widget.profile.id,
            notes.isEmpty ? null : notes,
          );
      widget.onChanged();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Notas guardadas.'.tr)),
      );
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return Padding(
      // Teclado OU barra do sistema (Android 15 edge-to-edge); os 24 px de
      // respiro ficam no Padding de dentro.
      padding: EdgeInsets.only(
        bottom: BoraBottomActionBar.folgaInferior(context, base: 0),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.clientName ?? 'Cliente'.tr,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: context.tema.texto,
              ),
            ),
            if ((p.clientPhone ?? '').isNotEmpty)
              Text(
                p.clientPhone!,
                style: TextStyle(color: context.tema.textoSecundario),
              ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('VIP'),
              subtitle: Text('Cliente preferencial'.tr),
              value: _isVip,
              activeThumbColor: const Color(0xFFD4AF37),
              onChanged: _toggleVip,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Bloqueado'.tr),
              subtitle: Text(
                p.isBlocked && (p.blockedReason ?? '').isNotEmpty
                    ? 'Motivo: {0}'.trArgs([p.blockedReason])
                    : 'Não pode fazer reservas'.tr,
              ),
              value: _isBlocked,
              activeThumbColor: context.tema.erroVivo,
              onChanged: _toggleBlock,
            ),
            const SizedBox(height: 8),
            Text(
              'Notas privadas'.tr,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _notesCtrl,
              maxLength: 500,
              maxLines: 3,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Preferências, dietas, alergias...'.tr,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saveNotes,
                style: FilledButton.styleFrom(
                  backgroundColor: context.tema.acao,
                  foregroundColor: context.tema.sobreAcao,
                ),
                icon: const Icon(Icons.save),
                label: Text('Guardar notas'.tr),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
