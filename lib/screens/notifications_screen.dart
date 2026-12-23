import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../models/order_model.dart';
import '../services/assistant_service.dart';
import '../services/in_app_notifications_service.dart';
import '../stores/order_store.dart';
import '../widgets/bora/lista_estado.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import 'client/assistant/assistant_chat_screen.dart';
import 'order_details_screen.dart';
import 'servico_aviso_destino.dart';
import 'shared/comprovativo_atividade_screen.dart';
import 'shared/documentos_em_falta_screen.dart';

import '../l10n/tr.dart';

/// T2.3 — Lista de in-app notifications cliente.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _loading = true;
  bool _failed = false;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await InAppNotificationsService.instance.listOrThrow();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      debugPrint('[NotificationsScreen] load error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _markAll() async {
    try {
      await InAppNotificationsService.instance.markAllRead();
    } catch (e) {
      debugPrint('[NotificationsScreen] markAll error: $e');
    }
    if (!mounted) return;
    await _load();
  }

  /// Toque numa notificação: marca como lida e, se for de um pedido, abre o
  /// pedido (padrão Glovo/Uber Eats).
  Future<void> _open(Map<String, dynamic> n) async {
    if (n['read_at'] == null) {
      try {
        await InAppNotificationsService.instance.markRead(n['id'] as String);
      } catch (e) {
        debugPrint('[NotificationsScreen] markRead error: $e');
      }
    }
    if (!mounted) return;
    // [20/10/2026] "Falta o comprovativo de atividade" → o ecrã de envio.
    if (n['kind'] == 'provider_atividade') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ComprovativoAtividadeScreen()),
      );
      if (!mounted) return;
      await _load();
      return;
    }
    // [18/11/2026] "Faltam documentos na tua candidatura" (painel → Pedir
    // documentos em falta) → a lista do que falta, onde se envia cada um.
    // Avisos antigos (kind admin_push) com o mesmo título também abrem.
    final papelDocs = papelDoAvisoDeDocumentos(n);
    if (papelDocs != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DocumentosEmFaltaScreen(papel: papelDocs)),
      );
      if (!mounted) return;
      await _load();
      return;
    }
    // [15/11/2026 · conversas ao vivo] "A equipa Bora respondeu" → a conversa
    // do Amigo onde a equipa escreveu (related_id = id da conversa).
    if (n['kind'] == 'amigo_resposta') {
      final conversa = n['related_id']?.toString() ?? '';
      if (conversa.isNotEmpty) await AssistantService.guardarConversa(conversa);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AssistantChatScreen()),
      );
      if (!mounted) return;
      await _load();
      return;
    }
    // [23/12/2026] Casa, limpeza, lavagem e marcações não são `orders`: abrem
    // o acompanhamento, onde estão as mensagens e o telefone.
    final relacionado = n['related_id']?.toString() ?? '';
    final categoria = categoriaDoAviso(n['kind']?.toString());
    if (categoria != null) {
      final abriu = await abrirServicoDoSino(context, categoria, relacionado);
      if (!mounted) return;
      if (abriu) {
        await _load();
        return;
      }
    }
    final order = await _orderFor(n['related_id'] as String?);
    if (!mounted) return;
    // O recibo de um serviço (`recibo_cliente`) não diz a categoria no tipo.
    if (order == null && n['kind'] == 'recibo_cliente') {
      await abrirServicoDoSino(context, null, relacionado);
      if (!mounted) return;
    }
    if (order != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => OrderDetailsScreen(order: order)),
      );
      if (!mounted) return;
    }
    await _load();
  }

  Future<OrderModel?> _orderFor(String? relatedId) async {
    if (relatedId == null || relatedId.isEmpty) return null;
    for (final o in context.read<OrderStore>().orders) {
      if (o.id == relatedId) return o;
    }
    try {
      final row = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('id', relatedId)
          .maybeSingle();
      return row == null ? null : OrderModel.fromSupabase(row);
    } catch (_) {
      // Não é um pedido (marcação, limpeza, campanha…) — fica só lida.
      return null;
    }
  }

  IconData _iconFor(String kind) {
    switch (kind) {
      case 'cashback':
        return Icons.celebration;
      case 'cancellation':
        return Icons.cancel_outlined;
      case 'refund':
        return Icons.replay;
      case 'referral':
        return Icons.card_giftcard;
      case 'promo':
        return Icons.local_offer;
      case 'admin':
        return Icons.campaign;
      // [17/10/2026 · cancelamento tardio] "Corrida cancelada · recebes
      // 3,75 €" — a compensação ao motorista quando o cliente cancela tarde.
      case 'tvde_cancel_comp':
        return Icons.euro;
      // [20/10/2026] Comprovativo de atividade nas Finanças.
      case 'provider_atividade':
      case kKindDocumentosEmFalta:
        return Icons.description_outlined;
      // [31/10/2026] "Preço ajustado ao peso" (produto ao quilo pesado pelo
      // estafeta). Tocar abre o pedido, como as outras de pedido.
      case 'order_weight_adjusted':
        return Icons.scale_outlined;
      // [15/11/2026] A Equipa Bora respondeu na conversa do Amigo.
      case 'amigo_resposta':
        return Icons.support_agent;
      default:
        return Icons.notifications;
    }
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _items.where((n) => n['read_at'] == null).length;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(
        title: 'Notificações'.tr,
        actions: [
          if (unreadCount > 0)
            TextButton(
              onPressed: _markAll,
              child: Text('Marcar todas'.tr,
                  style: TextStyle(color: context.tema.sobreBarraTopo)),
            ),
        ],
      ),
      floatingActionButton: const BoraSupportFab(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const ListaACarregar()
            : _failed
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      ListaComErro(onRetry: _load),
                    ],
                  )
            : _items.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      Center(
                          child: Text('Sem notificações.'.tr,
                              style: TextStyle(color: context.tema.textoSecundario))),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _items.length,
                    itemBuilder: (_, i) {
                      final n = _items[i];
                      final unread = n['read_at'] == null;
                      return Container(
                        margin: const EdgeInsets.symmetric(
                            horizontal: Spacing.md, vertical: Spacing.xs),
                        decoration: BoxDecoration(
                          color: unread
                              ? context.tema.marcaSuave
                              : context.tema.superficie,
                          borderRadius: BorderRadius.circular(context.tema.raioLg),
                          boxShadow: context.tema.sombraCartao,
                        ),
                        child: ListTile(
                          leading: Icon(_iconFor(n['kind'] as String? ?? ''),
                              color: context.tema.marcaTexto),
                          title: Text(n['title'] as String? ?? '',
                              style: TextStyle(
                                  color: context.tema.texto,
                                  fontWeight: unread
                                      ? FontWeight.bold
                                      : FontWeight.normal)),
                          subtitle: Text(n['body'] as String? ?? '',
                              style: TextStyle(
                                  color: context.tema.textoSecundario)),
                          trailing: unread
                              ? Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                      color: context.tema.erro,
                                      shape: BoxShape.circle))
                              : null,
                          onTap: () => _open(n),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
