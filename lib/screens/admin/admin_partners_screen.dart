import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/admin/admin_coming_soon.dart';
import '../../widgets/admin/lojas_sem_telefone_aviso.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../services/admin_audit_service.dart';
import '../../services/admin_export_service.dart';
import '../../services/loja_colunas.dart';
import '../../models/restaurant_model.dart';
import '../../stores/restaurant_store.dart';
import 'admin_partner_detail_screen.dart';
import '../../services/prestador_suspensao_service.dart';
import '../../widgets/admin/papeis_da_pessoa.dart' show pedirMotivoAdmin;

class AdminPartnersScreen extends StatefulWidget {
  const AdminPartnersScreen({super.key});

  @override
  State<AdminPartnersScreen> createState() => _AdminPartnersScreenState();
}

class _AdminPartnersScreenState extends State<AdminPartnersScreen> {
  List<Map<String, dynamic>> _restaurants = [];
  bool _loading = true;
  String? _error;

  /// Filtro rápido "Só em breve".
  bool _onlyComingSoon = false;

  List<Map<String, dynamic>> get _visible => _onlyComingSoon
      ? _restaurants.where((r) => r['coming_soon'] == true).toList()
      : _restaurants;

  int get _comingSoonCount =>
      _restaurants.where((r) => r['coming_soon'] == true).length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// "Aberta agora" ou o motivo de estar fechada, como o cliente vê.
  /// `null` enquanto a loja não estiver carregada no RestaurantStore.
  /// Mesma regra do app do cliente (horário, pausa, Festas, hora de Lisboa).
  String? _abertaAgora(Map<String, dynamic> linha) {
    final RestaurantModel loja;
    try {
      loja = RestaurantStore.lojaDaLinha(linha);
    } catch (_) {
      return null;
    }
    if (loja.comingSoon) return 'Em breve';
    if (loja.fechadaParaCliente) return loja.faixaFechada;
    // Festas vendem por encomenda: "aberta" a qualquer hora seria mentira.
    if (loja.belongsTo(BusinessCategory.festas)) return 'Aceita encomendas';
    return 'Aberta agora';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sb = Supabase.instance.client;
      final data = await sb
          .from('restaurants')
          // 26/10 (adendo A5): "aberta agora?" calcula-se daqui, para TODAS as
          // lojas (pendentes e desligadas incluídas).
          // fecho-tudo-2026-12-07 C1: colunas escritas (nunca select()): o
          // servidor fecha as colunas privadas e um select() inteiro falhava.
          .select(LojaColunas.doModeloAgora(sb))
          .order('name');
      // Telefone/WhatsApp (aviso "lojas sem telefone") vêm pela função
      // guardada do admin, juntos a cada linha.
      final privados = await LojaColunas.dadosPrivados(sb);
      if (mounted) {
        setState(() {
          _restaurants = [
            for (final r in data)
              LojaColunas.juntar(Map<String, dynamic>.from(r),
                  privados[r['id']?.toString()]),
          ];
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleActive(String id, bool currentActive) async {
    final newActive = !currentActive;
    // Ronda 04/10: desativar uma loja tira-a da app dos clientes — pede
    // confirmação (reativar não precisa).
    // [01/11/2026 · B8] Desativar = suspender: o gatilho do servidor recusa o
    // UPDATE direto sem motivo escrito (Diretiva 2024/2831; Reg. 2019/1150).
    // Agora pede o motivo (mín. 10 letras) e chama admin_suspender_prestador,
    // que grava o registo, desliga a loja e avisa o dono.
    String? motivo;
    if (!newActive) {
      motivo = await pedirMotivoAdmin(
        context,
        titulo: 'Desativar esta loja?',
        explicacao: 'A loja deixa de aparecer aos clientes até você a '
            'reativar. O dono recebe o motivo por escrito e pode pedir '
            'revisão (uma pessoa responde em 7 dias).',
        confirmar: 'Desativar',
        perigoso: true,
        minimo: kMinLetrasMotivoSuspensao,
      );
      if (motivo == null || !mounted) return;
    }
    try {
      if (!newActive) {
        await PrestadorSuspensaoService.suspender(
          tabela: 'restaurants',
          entidadeId: id,
          tipo: 'suspensao',
          motivo: motivo!,
        );
      } else {
        await Supabase.instance.client
            .from('restaurants')
            .update({'is_active_admin': newActive}).eq('id', id);
        // Fecha o registo legal da suspensão (se houver).
        await PrestadorSuspensaoService.fecharRegistoAberto(
            'restaurants', id, 'Loja reativada no painel');
      }

      // Best-effort audit (never blocks UX). entity_id stays null because
      // restaurants.id is TEXT, not UUID — the textual id travels in details.
      unawaited(AdminAuditService.logAction(
        action: 'partner_toggle',
        entityType: 'restaurant',
        details: {
          'restaurant_id': id,
          'old': currentActive,
          'new': newActive,
          if (motivo != null) 'motivo': motivo,
        },
      ));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(newActive
            ? 'Parceiro reactivado.'
            : 'Parceiro desactivado pelo admin. O dono recebe o motivo.'),
        backgroundColor:
            newActive ? AppColors.success : AppColors.warning,
        duration: const Duration(seconds: 2),
      ));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Falhou actualizar parceiro: '
            '${traduzirErroSuspensaoOuNull(e) ?? e}'),
        backgroundColor: AppColors.error,
        duration: const Duration(seconds: 4),
      ));
    }
  }

  IconData _categoryIcon(String? cat) {
    switch (cat) {
      case 'supermarket':
        return Icons.local_grocery_store;
      case 'pharmacy':
        return Icons.local_pharmacy;
      case 'store':
        return Icons.storefront;
      case 'festas':
        return Icons.celebration;
      case 'sobremesa':
        return Icons.icecream;
      default:
        return Icons.restaurant;
    }
  }

  String _categoryLabel(String? cat) {
    const labels = {
      'restaurant': 'Restaurante',
      'supermarket': 'Supermercado',
      'pharmacy': 'Farmácia',
      'store': 'Loja',
      'beauty': 'Beleza',
      'festas': 'Festas',
      // Sobremesas (2026-08-27) — açaí, sorvetes e doces. Uma loja pode estar
      // aqui E em Restaurantes ao mesmo tempo, pela coluna extra_categories.
      'sobremesa': 'Sobremesas',
    };
    return labels[cat] ?? (cat ?? '—');
  }

  /// Item 20 (paridade-admin-360): exportar a lista visível para CSV.
  Future<void> _exportCsv() async {
    try {
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      await AdminExportService.instance.exportCsv(
        filename: 'bora_parceiros_$stamp.csv',
        headers: const [
          'id', 'nome', 'categoria', 'morada', 'ativo', 'em_breve',
          'texto_em_breve',
        ],
        rows: _visible
            .map((r) => [
                  r['id'] ?? '',
                  r['name'] ?? '',
                  r['category'] ?? '',
                  r['address'] ?? '',
                  (r['is_active_admin'] == false) ? 'não' : 'sim',
                  (r['coming_soon'] == true) ? 'sim' : 'não',
                  r['coming_soon_text'] ?? '',
                ])
            .toList(),
        subject: 'Parceiros Bora ($stamp)',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erro ao exportar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Parceiros / Restaurantes',
        actions: [
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Exportar CSV',
            onPressed: _restaurants.isEmpty ? null : _exportCsv,
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load)
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Erro: $_error'))
              : Column(
                children: [
                  AdminComingSoonFilterBar(
                    onlyComingSoon: _onlyComingSoon,
                    total: _comingSoonCount,
                    onChanged: (v) => setState(() => _onlyComingSoon = v),
                  ),
                  // 06/12/2026: o estafeta só consegue ligar à loja parceira se ela
                  // tiver telefone (ou WhatsApp). Lista as que faltam.
                  LojasSemTelefoneAviso(
                    lojas: LojasSemTelefoneAviso.lojasSemTelefone(_restaurants),
                    onEditar: _abrirLoja,
                  ),
                  Expanded(
                    child: RefreshIndicator(
                  onRefresh: _load,
                  child: _visible.isEmpty
                      ? const Center(child: Text('Sem parceiros registados'))
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _visible.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final r = _visible[i];
                            final isActive =
                                r['is_active_admin'] as bool? ?? true;
                            final category = r['category'] as String?;
                            final comingSoon = r['coming_soon'] == true;
                            return Card(
                              shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(Radii.lg)),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      AppColors.primary.withValues(alpha: 0.1),
                                  child: Icon(_categoryIcon(category),
                                      color: AppColors.primary),
                                ),
                                title: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        r['name'] as String? ?? '—',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    if (comingSoon)
                                      const AdminComingSoonBadge(),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_categoryLabel(category)} · ${r['address'] as String? ?? ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (_abertaAgora(r)
                                        case final estado?)
                                      Text(
                                        'Aberta agora? $estado',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: estado == 'Aberta agora'
                                              ? AppColors.primary
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Em breve',
                                      icon: Icon(
                                        Icons.schedule,
                                        color: comingSoon
                                            ? const Color(0xFFF97316)
                                            : AppColors.textSecondary,
                                      ),
                                      onPressed: () => _editComingSoon(r),
                                    ),
                                    Switch(
                                      value: isActive,
                                      onChanged: (_) => _toggleActive(
                                          r['id'] as String, isActive),
                                    ),
                                    const Icon(Icons.chevron_right,
                                        color: AppColors.textSecondary),
                                  ],
                                ),
                                onTap: () => _abrirLoja(r),
                              ),
                            );
                          },
                        ),
                ),
                  ),
                ],
              ),
    );
  }

  /// Abre a ficha da loja (editar dados, telefone, WhatsApp) e recarrega.
  void _abrirLoja(Map<String, dynamic> r) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminPartnerDetailScreen(
          restaurantId: r['id'] as String,
          initialName: r['name'] as String? ?? '—',
        ),
      ),
    ).then((_) => _load());
  }

  /// Liga/desliga o "Em breve" e edita o texto do banner do cliente.
  Future<void> _editComingSoon(Map<String, dynamic> r) async {
    final changed = await showAdminComingSoonDialog(
      context: context,
      table: 'restaurants',
      id: r['id'] as String,
      name: r['name'] as String? ?? '—',
      currentValue: r['coming_soon'] == true,
      currentText: r['coming_soon_text'] as String?,
    );
    if (changed) await _load();
  }
}
