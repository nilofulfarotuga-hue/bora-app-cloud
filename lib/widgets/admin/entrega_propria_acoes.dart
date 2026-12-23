/// ENTREGA PRÓPRIA — botões e cartão do topo do painel (23/12/2026, pedido do Danilo). PT-BR.
///
/// O botão "A caminho" existia só num ecrã escondido no menu Sistema, e o
/// pedido dos ovos aparecia em "Pedidos" com frases de entregador. Agora:
///   - [EntregasPropriasHojeCard]: no topo do painel, as entregas de hoje com
///     o botão "Entregar para Ricardo";
///   - [BotoesEntregaPropria]: os mesmos botões na lista e no detalhe do pedido.
/// Quem manda continua a ser o servidor (`entrega_propria_marcar`).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../screens/admin/_admin_rpc_errors.dart';
import '../../screens/admin/admin_entregas_proprias_screen.dart';
import '../../services/entrega_propria.dart';
import '../../services/entrega_propria_localizacao.dart';

/// "Ricardo França" → "Ricardo"; sem nome → "o cliente".
String primeiroNomeEntrega(String nome) {
  final n = nome.trim();
  return n.isEmpty ? 'o cliente' : n.split(RegExp(r'\s+')).first;
}

/// Navegação no Google Maps até à morada, a partir de onde se está.
Uri urlNavegar(EntregaPropriaPedido p) => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': p.dropoffAddress.trim().isNotEmpty
          ? p.dropoffAddress.trim()
          : '${p.lat ?? ''},${p.lng ?? ''}',
      'travelmode': 'driving',
    });

/// Um pedido lido da tabela `orders` (lista e detalhe do painel), com o
/// horário calculado aqui pela mesma tabela dos horários da loja.
EntregaPropriaPedido entregaPropriaDoPedido(Map<String, dynamic> o) {
  final quando = DateTime.tryParse('${o['scheduled_for'] ?? o['created_at'] ?? ''}');
  final j = quando == null ? null : janelaEntregaPropriaDe(quando);
  String hh(int h) => '${h.toString().padLeft(2, '0')}:00';
  return EntregaPropriaPedido.fromJson({
    ...o,
    'loja': o['vendor_name'],
    'total': o['customer_total'] ?? o['total'] ?? o['price'],
    if (j != null)
      'janela': {'nome': j.nome, 'inicio': hh(j.inicioHora), 'fim': hh(j.fimHora)},
  });
}

/// "Entrega pela própria loja · Tarde 14h–16h"
String textoEntregaPropriaPainel(EntregaPropriaPedido p) {
  if (p.janelaInicio.isEmpty) return 'Entrega pela própria loja (sem entregador)';
  final horas = JanelaDaLoja(nome: '', inicio: p.janelaInicio, fim: p.janelaFim).horas;
  return 'Entrega pela própria loja · ${p.janelaNome.isEmpty ? '' : '${p.janelaNome} '}$horas';
}

String _erroPtBr(String e) => switch (e) {
      'pagamento_por_confirmar' => 'o pagamento na app ainda não está confirmado',
      'nao_e_entrega_propria' => 'esta loja não é de entrega própria',
      'estado_invalido' => 'o pedido já não está neste estado',
      'ja_entregue' => 'já estava entregue',
      'forbidden' => 'sem permissão',
      _ => e.isEmpty ? 'tente outra vez' : e,
    };

/// Confirma, marca no servidor e liga/desliga a posição ao vivo deste pedido.
/// Devolve true quando o servidor aceitou.
Future<bool> marcarEntregaPropriaPainel(BuildContext context,
    EntregasPropriasApi api, EntregaPropriaPedido p, String acao) async {
  final nome = primeiroNomeEntrega(p.customerName);
  final entregue = acao == 'entregue';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(entregue ? 'Marcar como entregue?' : 'Marcar como a caminho?'),
      content: Text(entregue
          ? 'Pedido de $nome (${p.dropoffAddress}). '
              '${p.paymentMethod == 'cash' ? 'O pagamento em dinheiro fica como recebido.' : ''}'
          : 'Só $nome recebe o aviso de que a encomenda está a caminho e passa a ver '
              'a posição deste aparelho no mapa até marcar "Entregue" (máximo 90 min).'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
            key: const ValueKey('ep-confirmar'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(entregue ? 'Entregue' : 'Estou a caminho')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final avisos = ScaffoldMessenger.of(context);
  try {
    final r = await api.marcar(p.id, acao);
    final sucesso = r['ok'] == true;
    var semGps = false;
    if (sucesso && !entregue) {
      semGps = !await EntregaPropriaLocalizacao.instance.iniciar(p.id);
    } else if (sucesso) {
      EntregaPropriaLocalizacao.instance.parar(p.id);
    }
    avisos.showSnackBar(SnackBar(
      content: Text(sucesso
          ? (entregue
              ? 'Entregue ✓'
              : semGps
                  ? 'A caminho — $nome foi avisado. Sem localização, não vê o mapa mexer.'
                  : 'A caminho — $nome foi avisado e vê a posição deste aparelho no mapa.')
          : 'Não deu: ${_erroPtBr('${r['error'] ?? ''}')}'),
    ));
    return sucesso;
  } catch (e) {
    avisos.showSnackBar(SnackBar(content: Text('Erro: ${humanizeAdminRpcError(e)}')));
    return false;
  }
}

/// "Entregar para Ricardo" → depois "Abrir no mapa" e "Entregue".
class BotoesEntregaPropria extends StatefulWidget {
  const BotoesEntregaPropria({
    super.key,
    required this.pedido,
    required this.onMudou,
    this.api,
  });

  final EntregaPropriaPedido pedido;
  final FutureOr<void> Function() onMudou;
  final EntregasPropriasApi? api;

  @override
  State<BotoesEntregaPropria> createState() => _BotoesEntregaPropriaState();
}

class _BotoesEntregaPropriaState extends State<BotoesEntregaPropria> {
  bool _ocupado = false;

  Future<void> _marcar(String acao) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      final ok = await marcarEntregaPropriaPainel(
          context, widget.api ?? EntregasPropriasSupabase(), widget.pedido, acao);
      if (ok) await widget.onMudou();
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _navegar() async {
    try {
      await launchUrl(urlNavegar(widget.pedido), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Não consegui abrir o mapa.')));
      }
    }
  }

  Future<void> _retomarPosicao() async {
    final ok = await EntregaPropriaLocalizacao.instance.iniciar(widget.pedido.id);
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sem localização. Ligue o GPS e autorize a app.')));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pedido;
    if (!p.pendente) return const SizedBox.shrink();
    final nome = primeiroNomeEntrega(p.customerName);
    if (!p.aCaminho) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(
          key: Key('ep-a-caminho-${p.id}'),
          onPressed: _ocupado ? null : () => _marcar('a_caminho'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.local_shipping_outlined),
          label: Text('Entregar para $nome', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: Key('ep-entregue-${p.id}'),
            onPressed: _ocupado ? null : () => _marcar('entregue'),
            child: const Text('Já entreguei'),
          ),
        ),
      ]);
    }
    return ListenableBuilder(
      listenable: EntregaPropriaLocalizacao.instance,
      builder: (context, _) {
        final aPartilhar = EntregaPropriaLocalizacao.instance.partilha(p.id);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (aPartilhar)
            Text('$nome está vendo você no mapa.',
                key: Key('ep-a-partilhar-${p.id}'),
                style: const TextStyle(fontSize: 12.5, color: AppColors.primaryDark))
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: Key('ep-retomar-${p.id}'),
                onPressed: _retomarPosicao,
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('Mostrar minha posição no mapa'),
              ),
            ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                key: Key('ep-navegar-${p.id}'),
                onPressed: _navegar,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.navigation_outlined),
                label: const Text('Abrir no mapa'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: Key('ep-entregue-${p.id}'),
                onPressed: _ocupado ? null : () => _marcar('entregue'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Entregue'),
              ),
            ),
          ]),
        ]);
      },
    );
  }
}

/// Topo do painel: as entregas próprias de HOJE ainda por fazer. Sem nenhuma
/// (ou sem rede) não ocupa espaço. Atualiza sozinho a cada minuto.
class EntregasPropriasHojeCard extends StatefulWidget {
  const EntregasPropriasHojeCard({super.key, this.api, this.relogio});

  final EntregasPropriasApi? api;

  /// Só para testes: um relógio fixo.
  final DateTime Function()? relogio;

  @override
  State<EntregasPropriasHojeCard> createState() => _EntregasPropriasHojeCardState();
}

class _EntregasPropriasHojeCardState extends State<EntregasPropriasHojeCard> {
  late final EntregasPropriasApi _api = widget.api ?? EntregasPropriasSupabase();
  List<EntregaPropriaPedido> _pedidos = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_ler()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ler() async {
    try {
      final r = await _api.carregar(dias: 1);
      final hoje = r['hoje']?.toString() ??
          diaLisboaDe((widget.relogio ?? DateTime.now)());
      final todos = (r['pedidos'] is List)
          ? [
              for (final p in r['pedidos'] as List)
                EntregaPropriaPedido.fromJson(Map<String, dynamic>.from(p as Map))
            ]
          : <EntregaPropriaPedido>[];
      if (!mounted) return;
      setState(() => _pedidos = [
            for (final p in pedidosDoDia(todos, hoje))
              if (p.pendente && !p.isTest) p
          ]);
    } catch (e) {
      debugPrint('[EntregasPropriasHojeCard] $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pedidos.isEmpty) return const SizedBox.shrink();
    final n = _pedidos.length;
    return Card(
      key: const Key('ep-hoje-card'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.local_shipping_outlined, color: AppColors.primaryDark),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                n == 1 ? 'Você tem 1 entrega hoje' : 'Você tem $n entregas hoje',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            TextButton(
              key: const Key('ep-hoje-ver-todas'),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const AdminEntregasPropriasScreen()));
                if (mounted) unawaited(_ler());
              },
              child: const Text('Ver lista'),
            ),
          ]),
          for (final p in _pedidos) ...[
            const Divider(height: 18),
            Text(
              '${p.customerName.isEmpty ? 'Cliente' : p.customerName} · ${JanelaDaLoja(nome: '', inicio: p.janelaInicio, fim: p.janelaFim).horas}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(p.dropoffAddress.isEmpty ? 'Sem morada' : p.dropoffAddress),
            if (p.items.isNotEmpty)
              Text(itensTexto(p.items), style: const TextStyle(fontSize: 13)),
            if (p.customerNotes.trim().isNotEmpty)
              Text('Nota: ${p.customerNotes.trim()}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            Text(textoPagamento(p),
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
            const SizedBox(height: 8),
            BotoesEntregaPropria(
                key: ValueKey('ep-botoes-${p.id}'), pedido: p, api: _api, onMudou: _ler),
          ],
        ]),
      ),
    );
  }
}
