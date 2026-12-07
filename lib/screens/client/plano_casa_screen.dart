import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/auth_store.dart';
import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/order_model.dart';
import '../../models/plano_casa.dart';
import '../../stores/order_store.dart';
import '../../stores/plano_casa_store.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/bora/lista_estado.dart';
import '../../widgets/home/meus_habituais.dart'
    show escolherHabituais, resumoDosProdutos;
import '../orders_screen.dart' show pedirDeNovoPedido;

/// Perfil → Casa no automático (nota-90-2026-12-05 · B37).
///
/// Um plano da casa num só calendário: as limpezas dos planos, o cabaz
/// semanal do mercado (um pedido antigo que se repete num dia da semana) e os
/// lembretes da farmácia. O cabaz pede confirmação na véspera: sem
/// confirmação não se compra nada. Confirmar põe o cabaz no carrinho pelo
/// "Pedir de novo" de sempre e o cliente paga no checkout. Ao domingo, quem
/// quiser recebe o resumo da semana.
class PlanoCasaScreen extends StatefulWidget {
  const PlanoCasaScreen({
    super.key,
    this.store,
    this.hoje,
    this.pedidosParaCabaz,
    this.aoConfirmar,
  });

  /// Só para testes: estado com servidor a fingir.
  final PlanoCasaStore? store;

  /// Só para testes: o dia de hoje.
  final DateTime? hoje;

  /// Só para testes: os pedidos que podem virar cabaz.
  final List<OrderModel>? pedidosParaCabaz;

  /// Só para testes: o que fazer com o pedido confirmado. Por defeito, o
  /// "Pedir de novo" (carrinho → checkout).
  final void Function(String orderId)? aoConfirmar;

  @override
  State<PlanoCasaScreen> createState() => _PlanoCasaScreenState();
}

class _PlanoCasaScreenState extends State<PlanoCasaScreen> {
  late final PlanoCasaStore _store = widget.store ?? PlanoCasaStore();

  DateTime get _hoje => widget.hoje ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _store.carregar();
  }

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  List<OrderModel> _pedidosParaCabaz() {
    if (widget.pedidosParaCabaz != null) return widget.pedidosParaCabaz!;
    final auth = context.read<AuthStore>();
    final doCliente = context.read<OrderStore>().ordersForCurrentClient(
        phone: auth.currentClient?.phone, userId: auth.userId);
    return escolherHabituais(doCliente, max: 8);
  }

  Future<void> _confirmar(CabazCasa c) async {
    final r = await _store.confirmar(c.id);
    if (r.erro != null) return _aviso(r.erro!);
    final orderId = r.orderId ?? '';
    if (orderId.isEmpty || !mounted) return;
    final f = widget.aoConfirmar;
    if (f != null) return f(orderId);
    await _pedirDeNovo(orderId);
  }

  Future<void> _pedirDeNovo(String orderId) async {
    OrderModel? pedido = context
        .read<OrderStore>()
        .orders
        .where((o) => o.id == orderId)
        .firstOrNull;
    if (pedido == null) {
      try {
        final row = await Supabase.instance.client
            .from('orders')
            .select()
            .eq('id', orderId)
            .maybeSingle();
        if (row != null) pedido = OrderModel.fromSupabase(row);
      } catch (e) {
        debugPrint('[PlanoCasaScreen] pedido $orderId não lido: $e');
      }
    }
    if (!mounted) return;
    if (pedido == null) {
      return _aviso('Não encontrámos o pedido deste cabaz.'.tr);
    }
    await pedirDeNovoPedido(context, pedido);
  }

  Future<void> _saltar(CabazCasa c) async {
    final erro = await _store.saltar(c.id);
    _aviso(erro ?? 'Esta semana fica sem cabaz. Volta na semana seguinte.'.tr);
  }

  Future<int?> _escolherDia({int? atual}) => showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 0, Spacing.lg, Spacing.xs),
                child: Text('Em que dia queres encomendar o cabaz?'.tr,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              // O dia não agenda a entrega: confirmar leva ao checkout de
              // sempre e o pedido segue logo (revisão B37).
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 0, Spacing.lg, Spacing.sm),
                child: Text(
                    'Confirmas na véspera ou no próprio dia e o pedido segue logo para a loja.'
                        .tr,
                    style: TextStyle(color: context.tema.textoSecundario)),
              ),
              for (var d = 1; d <= 7; d++)
                ListTile(
                  key: Key('plano_casa_dia_$d'),
                  title: Text(nomeDiaSemana(d)),
                  trailing: d == atual
                      ? Icon(Icons.check, color: context.tema.marcaTexto)
                      : null,
                  onTap: () => Navigator.pop(ctx, d),
                ),
            ],
          ),
        ),
      );

  Future<void> _juntarCabaz() async {
    final pedidos = _pedidosParaCabaz();
    if (pedidos.isEmpty) {
      return _aviso(
          'Ainda não tens pedidos entregues de mercado ou restaurante para repetir.'
              .tr);
    }
    final pedido = await showModalBottomSheet<OrderModel>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Spacing.lg, 0, Spacing.lg, Spacing.sm),
              child: Text('Que pedido queres repetir todas as semanas?'.tr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            for (final o in pedidos)
              ListTile(
                key: Key('plano_casa_pedido_${o.id}'),
                leading: Icon(Icons.shopping_basket_outlined,
                    color: context.tema.marcaTexto),
                title: Text(o.vendorName ?? o.serviceType.label),
                subtitle: Text(resumoDosProdutos(o),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.pop(ctx, o),
              ),
          ],
        ),
      ),
    );
    if (pedido == null || !mounted) return;
    final dia = await _escolherDia();
    if (dia == null || !mounted) return;
    final erro = await _store.criarCabaz(orderId: pedido.id, diaSemana: dia);
    _aviso(erro ??
        'Cabaz guardado. Na véspera pedimos a tua confirmação.'.tr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Casa no automático'.tr),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => switch (_store.estado) {
          EstadoPlanoCasa.aCarregar => const ListaACarregar(),
          EstadoPlanoCasa.erro => ListaComErro(
              onRetry: _store.carregar,
              message:
                  'Não foi possível carregar o plano da casa. Verifica a ligação e tenta outra vez.'
                      .tr,
            ),
          EstadoPlanoCasa.pronto => _conteudo(),
        },
      ),
    );
  }

  Widget _conteudo() {
    final dias = agruparPorDia(_store.eventos);
    return RefreshIndicator(
      onRefresh: () => _store.carregar(aVista: false),
      child: ListView(
        key: const Key('plano_casa_lista'),
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          Text(
            'Limpezas, cabaz da semana e farmácia num só calendário. Sem a tua confirmação na véspera, o cabaz não é comprado.'
                .tr,
            style: TextStyle(color: context.tema.textoSecundario),
          ),
          const SizedBox(height: Spacing.lg),
          _titulo('Próximas duas semanas'.tr),
          if (dias.isEmpty)
            _CartaoVazio(
              texto:
                  'Ainda não há nada no teu calendário. Junta um cabaz semanal, marca uma limpeza com plano ou liga um lembrete na farmácia.'
                      .tr,
            )
          else
            for (final d in dias) ...[
              Padding(
                padding: const EdgeInsets.only(
                    top: Spacing.sm, bottom: Spacing.xs),
                child: Text(rotuloDia(d.key, _hoje),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: context.tema.textoSecundario)),
              ),
              for (final e in d.value) _linhaEvento(e),
            ],
          const SizedBox(height: Spacing.xl),
          _titulo('Os meus cabazes semanais'.tr),
          for (final c in _store.cabazes) _cartaoCabaz(c),
          const SizedBox(height: Spacing.sm),
          OutlinedButton.icon(
            key: const Key('plano_casa_juntar_cabaz'),
            onPressed: _store.ocupado ? null : _juntarCabaz,
            icon: const Icon(Icons.add),
            label: Text('Juntar um cabaz semanal'.tr),
          ),
          const SizedBox(height: Spacing.xl),
          Card(
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              key: const Key('plano_casa_resumo'),
              value: _store.resumoDomingo,
              activeThumbColor: context.tema.marca,
              onChanged: _store.ocupado
                  ? null
                  : (v) async {
                      final erro = await _store.definirResumo(v);
                      if (erro != null) _aviso(erro);
                    },
              title: Text('Resumo ao domingo'.tr),
              subtitle: Text(
                  'Ao domingo à tarde dizemos-te o que vem na semana.'.tr),
            ),
          ),
        ],
      ),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.xs),
        child: Text(t,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      );

  Widget _linhaEvento(EventoCasa e) {
    final (icone, titulo) = switch (e.tipo) {
      TipoEventoCasa.limpeza => (Icons.cleaning_services_outlined, 'Limpeza'.tr),
      TipoEventoCasa.cabaz => (
          Icons.shopping_basket_outlined,
          'Cabaz da semana'.tr
        ),
      TipoEventoCasa.farmacia => (
          Icons.local_pharmacy_outlined,
          'Lembrete da farmácia'.tr
        ),
    };
    final partes = <String>[
      if (e.hora != null) e.hora!,
      if (e.nome != null) e.nome!,
      if (e.tipo == TipoEventoCasa.cabaz && e.itens != null)
        '{0} artigos'.trArgs([e.itens]),
      if (e.tipo == TipoEventoCasa.cabaz && e.confirmado) 'Confirmado'.tr,
      if (e.tipo == TipoEventoCasa.cabaz && e.estado == 'por_confirmar')
        'Falta confirmar'.tr,
      if (e.tipo == TipoEventoCasa.farmacia) 'Hora de repetir o pedido'.tr,
    ];
    final cabaz =
        e.tipo == TipoEventoCasa.cabaz ? _store.cabaz(e.refId) : null;
    return Card(
      key: Key('plano_casa_evento_${e.tipo.name}_${e.data.day}'),
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                child: Icon(icone, color: context.tema.marcaTexto),
              ),
              title: Text(titulo,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(partes.join(' · ')),
            ),
            if (cabaz != null && e.cabazPorConfirmar)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 0, Spacing.lg, Spacing.sm),
                child: Wrap(
                  spacing: Spacing.sm,
                  runSpacing: Spacing.xs,
                  children: [
                    FilledButton(
                      key: const Key('plano_casa_confirmar'),
                      style: FilledButton.styleFrom(
                          backgroundColor: context.tema.acao),
                      onPressed:
                          _store.ocupado ? null : () => _confirmar(cabaz),
                      child: Text('Confirmar e ir ao carrinho'.tr),
                    ),
                    TextButton(
                      key: const Key('plano_casa_saltar'),
                      onPressed: _store.ocupado ? null : () => _saltar(cabaz),
                      child: Text('Saltar esta semana'.tr),
                    ),
                  ],
                ),
              ),
            // Já confirmado, mas a compra pode não ter seguido (loja fechada,
            // carrinho não substituído, saiu do checkout): volta ao carrinho.
            // Confirmar outra vez no servidor não regista nada de novo.
            if (cabaz != null &&
                e.confirmado &&
                e.precisaConfirmar &&
                !_hoje.isBefore(e.data.subtract(const Duration(days: 1))))
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 0, Spacing.lg, Spacing.sm),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('plano_casa_ir_carrinho'),
                    onPressed: _store.ocupado ? null : () => _confirmar(cabaz),
                    icon: const Icon(Icons.shopping_cart_outlined),
                    label: Text('Ir ao carrinho'.tr),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cartaoCabaz(CabazCasa c) {
    return Card(
      key: Key('plano_casa_cabaz_${c.id}'),
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      child: ListTile(
        leading: Icon(Icons.shopping_basket_outlined,
            color: context.tema.marcaTexto),
        title: Text(c.loja == null ? c.nome : '${c.nome} · ${c.loja}'),
        subtitle: Text(
            '${'Todas as semanas: {0}'.trArgs([nomeDiaSemana(c.diaSemana)])} · ${c.resumo()}'),
        trailing: PopupMenuButton<String>(
          key: Key('plano_casa_menu_${c.id}'),
          onSelected: (op) async {
            if (op == 'dia') {
              final dia = await _escolherDia(atual: c.diaSemana);
              if (dia == null || dia == c.diaSemana) return;
              final erro = await _store.mudarDia(c.id, dia);
              if (erro != null) _aviso(erro);
            } else if (op == 'desligar') {
              final erro = await _store.desligar(c.id);
              _aviso(erro ?? 'Cabaz desligado.'.tr);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'dia', child: Text('Mudar o dia'.tr)),
            PopupMenuItem(
                value: 'desligar', child: Text('Desligar o cabaz'.tr)),
          ],
        ),
      ),
    );
  }
}

class _CartaoVazio extends StatelessWidget {
  const _CartaoVazio({required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.lg),
        child: Row(
          children: [
            Icon(Icons.event_available_outlined,
                color: context.tema.marcaTexto, size: 32),
            const SizedBox(width: Spacing.md),
            Expanded(child: Text(texto)),
          ],
        ),
      ),
    );
  }
}
