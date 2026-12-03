// Ecrãs da viagem do estafeta (missão viagem-varios-pedidos-2026-12-03, Bloco 2).
//
// "Uma coisa de cada vez, o mais didático possível" (Danilo, 03/12 20:44):
// - no topo, "Paragem 2 de 5" com as letras coloridas dos pedidos;
// - tocar na barra abre todas as paragens por ordem; tocar numa → "Ir primeiro aqui?";
// - o cartão grande mostra SÓ a paragem atual: RECOLHER/COMPRAR/ENTREGAR, letra e
//   cor, nome do cliente em grande, loja, morada com Navegar, itens, #código e o
//   pagamento; numa recolha com 2–3 pedidos, um visto por pedido ("escreve A no saco").
// A ordem vem do servidor (ViagemService); aqui só se desenha.

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../models/order_model.dart';
import '../models/viagem_model.dart';
import '../services/navigation_service.dart';
import '../utils/euros.dart';

/// Letra do pedido num quadrado com a cor da viagem (texto branco).
class LetraPedido extends StatelessWidget {
  const LetraPedido({super.key, required this.letra, required this.cor, this.tamanho = 28, this.realce = false});

  final String letra;
  final Color cor;
  final double tamanho;
  final bool realce;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cor,
        borderRadius: BorderRadius.circular(tamanho * 0.25),
        border: realce ? Border.all(color: Colors.black, width: 2) : null,
      ),
      child: Text(
        letra,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: tamanho * 0.55,
          height: 1,
        ),
      ),
    );
  }
}

String _hora(DateTime? t, bool estimada) {
  if (t == null) return '';
  final h = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  return estimada ? '~$h' : h;
}

String _tipoCurto(TipoParagem t) => switch (t) {
      TipoParagem.recolha => 'Recolher',
      TipoParagem.compra => 'Comprar',
      TipoParagem.favor => 'Favor',
      TipoParagem.entrega => 'Entregar',
    };

/// "Paragem 2 de 5" + as letras de todos os pedidos. Tocar abre a lista.
class ViagemBarra extends StatelessWidget {
  const ViagemBarra({super.key, required this.viagem, required this.feitas, required this.onTap});

  final Viagem viagem;
  final int feitas;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final atual = viagem.paragemAtual;
    final total = feitas + viagem.paragens.length;
    final n = feitas + (atual?.ordem ?? 1);
    final letrasAtual = {for (final p in atual?.pedidos ?? const <ViagemPedido>[]) p.letra};
    return Semantics(
      identifier: 'viagem_barra',
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Text('Paragem $n de $total',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final p in viagem.pedidos)
                      LetraPedido(letra: p.letra, cor: p.cor, tamanho: 24, realce: letrasAtual.contains(p.letra)),
                  ],
                ),
              ),
              const Text('Ver todas', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lista de todas as paragens por ordem. Tocar numa que não é a atual pergunta
/// "Ir primeiro aqui?" e, se sim, chama [onEscolher] com a chave.
Future<void> mostrarListaParagens(
  BuildContext context, {
  required Viagem viagem,
  required int feitas,
  required Future<String?> Function(String chave) onEscolher,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            const Text('As paragens desta viagem',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              viagem.regra == 'aceitacao'
                  ? 'Há um pedido atrasado: as entregas seguem a ordem em que os aceitaste.'
                  : 'Ordem sugerida pelo caminho mais rápido. Podes escolher outra.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            ),
            const SizedBox(height: 12),
            for (final p in viagem.paragens)
              _LinhaParagem(
                paragem: p,
                numero: feitas + p.ordem,
                onTap: p.atual
                    ? null
                    : () async {
                        final sim = await showDialog<bool>(
                          context: ctx,
                          builder: (d) => AlertDialog(
                            title: const Text('Ir primeiro aqui?'),
                            content: Text('${_tipoCurto(p.tipo)} ${p.letras}'
                                '${p.tipo == TipoParagem.entrega ? ' — ${ViagemPedido.primeiroNome(p.pedidos.first.cliente)}' : ' — ${p.loja ?? ''}'}'
                                '\nA rota recalcula à volta desta paragem.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Não')),
                              FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Sim, ir aqui')),
                            ],
                          ),
                        );
                        if (sim != true || !ctx.mounted) return;
                        final erro = await onEscolher(p.chave);
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        if (erro != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erro)));
                        }
                      },
              ),
          ],
        ),
      ),
    ),
  );
}

class _LinhaParagem extends StatelessWidget {
  const _LinhaParagem({required this.paragem, required this.numero, this.onTap});

  final ViagemParagem paragem;
  final int numero;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = paragem;
    final titulo = p.tipo == TipoParagem.entrega
        ? '${_tipoCurto(p.tipo)} a ${ViagemPedido.primeiroNome(p.pedidos.firstOrNull?.cliente ?? '')}'
        : '${_tipoCurto(p.tipo)} em ${p.loja ?? 'loja'}';
    return Card(
      color: p.atual ? const Color(0xFFECFDF5) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.atual ? const Color(0xFF16A34A) : Colors.grey.shade300, width: p.atual ? 2 : 1),
      ),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: p.atual ? const Color(0xFF16A34A) : Colors.grey.shade300,
          child: Text('$numero',
              style: TextStyle(color: p.atual ? Colors.white : Colors.black87, fontWeight: FontWeight.w700)),
        ),
        title: Row(children: [
          for (final x in p.pedidos) ...[
            LetraPedido(letra: x.letra, cor: x.cor, tamanho: 22),
            const SizedBox(width: 4),
          ],
          const SizedBox(width: 4),
          Expanded(child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        subtitle: Text(
          [
            if (p.tipo != TipoParagem.entrega && p.pedidos.isNotEmpty)
              p.pedidos.map((x) => x.rotulo).join(' · '),
            if ((p.morada ?? '').isNotEmpty) p.morada!,
          ].join('\n'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (p.atual)
              const Text('AGORA', style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w800, fontSize: 12)),
            Text(_hora(p.eta, p.tempoEstimado), style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// O único botão da paragem atual (regra do Danilo, 03/12): "Recolhi o A — Bruna",
/// "Recolhi os 2 (A — Bruna, B — Luís)" (só com os vistos todos), "A caminho do
/// A — Bruna", "Entreguei o A — Bruna". [comAcao] = pedidos desta paragem com uma
/// ação possível agora; [estados] = estado de cada pedido ('pickedUp', 'onTheWay').
/// Compra e Favor: null aqui (o ecrã usa a ação do próprio pedido).
({String? rotulo, String? bloqueada, List<String> pedidos})? acaoDaParagem(
  ViagemParagem p, {
  required Set<String> comAcao,
  required Map<String, String> estados,
  Set<String> conferidos = const {},
}) {
  switch (p.tipo) {
    case TipoParagem.recolha:
      final ids = [for (final x in p.pedidos) if (comAcao.contains(x.orderId)) x];
      if (ids.isEmpty) return null;
      if (ids.length >= 2 && !ids.every((x) => conferidos.contains(x.orderId))) {
        return (rotulo: null, bloqueada: 'Confere os ${ids.length} pedidos primeiro', pedidos: const []);
      }
      return (
        rotulo: ids.length == 1
            ? 'Recolhi o ${ids.first.rotulo}'
            : 'Recolhi os ${ids.length} (${ids.map((x) => x.rotulo).join(', ')})',
        bloqueada: null,
        pedidos: [for (final x in ids) x.orderId],
      );
    case TipoParagem.entrega:
      final x = p.pedidos.firstOrNull;
      if (x == null || !comAcao.contains(x.orderId)) return null;
      final fecha = estados[x.orderId] == 'onTheWay';
      return (
        rotulo: fecha ? 'Entreguei o ${x.rotulo}' : 'A caminho do ${x.rotulo}',
        bloqueada: null,
        pedidos: [x.orderId],
      );
    case TipoParagem.compra:
    case TipoParagem.favor:
      return null;
  }
}

/// O que o estafeta tem de fazer com o dinheiro deste pedido (a conta de sempre
/// do OrderModel; nada se calcula aqui).
String textoPagamento(OrderModel? o) {
  if (o == null) return '';
  if (o.paymentMethod != PaymentMethod.cash) return 'Já pago na app';
  final compraPorFechar = !o.isPartnerStore &&
      (o.serviceType == OrderServiceType.storeShopping || o.serviceType == OrderServiceType.restaurant) &&
      !o.isPurchaseFinalized;
  if (compraPorFechar) return 'A dinheiro — o valor certo aparece depois do talão';
  return 'Cobrar ${eur(o.totalToCollectCash)} em dinheiro';
}

/// Cartão grande da paragem atual.
class ParagemAtualCartao extends StatelessWidget {
  const ParagemAtualCartao({
    super.key,
    required this.paragem,
    required this.pedidosLocais,
    this.conferidos = const {},
    this.onConferir,
    this.selecionadoId,
    this.onSelecionar,
  });

  final ViagemParagem paragem;

  /// Os OrderModel da app, por id (pagamento, telefone).
  final Map<String, OrderModel> pedidosLocais;

  /// Recolha com 2–3 pedidos: os que o estafeta já conferiu.
  final Set<String> conferidos;
  final void Function(String orderId, bool visto)? onConferir;

  /// Compra com 2–3 pedidos: o separador aberto (A, B, C).
  final String? selecionadoId;
  final ValueChanged<String>? onSelecionar;

  @override
  Widget build(BuildContext context) {
    final p = paragem;
    final entrega = p.tipo == TipoParagem.entrega;
    final primeiro = p.pedidos.firstOrNull;
    final destino = (p.lat != null && p.lng != null) ? ll.LatLng(p.lat!, p.lng!) : null;
    final cor = primeiro?.cor ?? Colors.grey;
    final varios = p.pedidos.length > 1;
    return Semantics(
      identifier: 'paragem_atual',
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: cor, width: 3),
          borderRadius: BorderRadius.circular(16),
          color: cor.withValues(alpha: 0.06),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(p.verbo,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: cor, letterSpacing: 0.5)),
              const SizedBox(width: 10),
              for (final x in p.pedidos) ...[
                LetraPedido(letra: x.letra, cor: x.cor, tamanho: 32),
                const SizedBox(width: 6),
              ],
              const Spacer(),
              if (p.eta != null)
                Text(_hora(p.eta, p.tempoEstimado),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ]),
            const SizedBox(height: 8),
            if (entrega && primeiro != null)
              Text(primeiro.cliente,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1))
            else
              Text(p.loja ?? 'Loja', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            if (entrega && (primeiro?.loja ?? '').isNotEmpty)
              Text('Da loja ${primeiro!.loja}', style: TextStyle(color: Colors.grey.shade700)),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.place_outlined, size: 18),
              const SizedBox(width: 4),
              Expanded(
                child: Text(p.morada ?? 'Sem morada',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: destino == null ? null : () => NavigationService.openNavigationOptions(context, destino),
                icon: const Icon(Icons.navigation_outlined, size: 18),
                label: const Text('Navegar'),
              ),
            ]),
            const SizedBox(height: 10),
            if (p.tipo == TipoParagem.compra && varios) ...[
              const Text('Paga um pedido de cada vez, cada um com o seu talão:',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final x in p.pedidos)
                  ChoiceChip(
                    selected: (selecionadoId ?? primeiro?.orderId) == x.orderId,
                    onSelected: (_) => onSelecionar?.call(x.orderId),
                    avatar: LetraPedido(letra: x.letra, cor: x.cor, tamanho: 20),
                    label: Text(ViagemPedido.primeiroNome(x.cliente)),
                  ),
              ]),
              const SizedBox(height: 8),
            ],
            for (final x in p.pedidos)
              _LinhaPedido(
                pedido: x,
                local: pedidosLocais[x.orderId],
                mostrarVisto: p.tipo == TipoParagem.recolha && varios,
                visto: conferidos.contains(x.orderId),
                onVisto: onConferir == null ? null : (v) => onConferir!(x.orderId, v),
                destacado: p.tipo == TipoParagem.compra && varios &&
                    (selecionadoId ?? primeiro?.orderId) == x.orderId,
              ),
            if (p.tipo == TipoParagem.recolha && varios) ...[
              const SizedBox(height: 6),
              Text(
                'Confere cada pedido e escreve a letra no saco (${p.pedidos.map((x) => '${x.letra} — ${ViagemPedido.primeiroNome(x.cliente)}').join(', ')}).',
                style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LinhaPedido extends StatelessWidget {
  const _LinhaPedido({
    required this.pedido,
    required this.local,
    required this.mostrarVisto,
    required this.visto,
    this.onVisto,
    this.destacado = false,
  });

  final ViagemPedido pedido;
  final OrderModel? local;
  final bool mostrarVisto;
  final bool visto;
  final ValueChanged<bool>? onVisto;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final x = pedido;
    final pagamento = textoPagamento(local);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: destacado ? x.cor : Colors.grey.shade300, width: destacado ? 2 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LetraPedido(letra: x.letra, cor: x.cor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${x.letra} — ${x.cliente}  ${x.codigo}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                if ((x.itensResumo ?? '').isNotEmpty)
                  Text(x.itensResumo!, style: const TextStyle(fontSize: 14)),
                if (pagamento.isNotEmpty)
                  Text(pagamento,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: pagamento.startsWith('Cobrar') ? const Color(0xFFC2410C) : const Color(0xFF15803D),
                      )),
                if (x.atrasado)
                  const Text('Atrasado', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (mostrarVisto)
            Semantics(
              identifier: 'conferir_${x.letra}',
              child: Checkbox(value: visto, onChanged: onVisto == null ? null : (v) => onVisto!(v ?? false)),
            ),
        ],
      ),
    );
  }
}

/// O erro que o servidor deu, em português para o estafeta. Nunca "não foi
/// possível" a seco: a recusa do talão diz de que pedido é (caso accc11c5).
String mensagemDoServidor(String? erro, {String? letra}) {
  final e = (erro ?? '').trim();
  final doPedido = letra == null ? 'deste pedido' : 'do pedido $letra';
  if (e.contains('talao_em_falta') || e.contains('Falta o talão') || e.contains('Falta o valor final') ||
      e.contains('Falta a foto do talao')) {
    return 'Falta o talão $doPedido. Faz a compra e o talão antes de seguir.';
  }
  if (e.contains('pin_required')) return 'Este pedido precisa do código do cliente.';
  if (e.contains('not_your_order')) return 'Este pedido já não é teu.';
  if (e.contains('invalid_status') || e.contains('concurrent_transition')) {
    return 'O pedido mudou entretanto. A lista foi atualizada.';
  }
  if (e.contains('SocketException') || e.contains('TimeoutException') || e.contains('network')) {
    return 'Sem ligação ao servidor. Tenta outra vez.';
  }
  final m = RegExp(r'message:\s*([^,)]+)').firstMatch(e);
  if (m != null) return 'O servidor recusou: ${m.group(1)!.trim()}';
  return e.isEmpty ? 'Não foi possível atualizar o pedido.' : 'Não foi possível atualizar o pedido ($e).';
}

/// Aviso antes de marcar entregue longe da morada deste cliente.
/// true = é mesmo este pedido.
Future<bool> confirmarLongeDaMorada(BuildContext context, {required String nome, required int metros}) async {
  final sim = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFF97316), size: 40),
      title: Text('Estás longe da morada de ${ViagemPedido.primeiroNome(nome)}'),
      content: Text('Estás a cerca de $metros m da morada. É mesmo este pedido?'),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Não, voltar')),
        FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Sim, é este')),
      ],
    ),
  );
  return sim == true;
}
