/// AGENDAR PEDIDOS (item 5 do adendo 5, 29/10/2026) — o separador "Agendados"
/// do parceiro: os pedidos com hora marcada, do mais próximo para o mais
/// distante, com "faltam X min". Os que estão a 30 minutos ou menos ficam
/// destacados e tocam o som do alerta UMA vez (enquanto este ecrã estiver
/// aberto; o aviso com a app fechada vem do servidor — proposta 03).
///
/// Só se chega aqui com o interruptor `scheduled_orders_enabled` ligado (o
/// atalho do painel esconde-se desligado).
///
/// 30/12/2026 (Danilo, Ovos Fulfaro): os cartões não faziam nada ao toque e
/// mandavam "aceitar no ecrã principal". Agora cada cartão tem o botão do passo
/// seguinte: "Aceitar pedido" (lojas que não são de comida) e, nas lojas que
/// entregam elas próprias, "A caminho" e "Entregue". Nos restaurantes, que
/// escolhem os minutos de preparação, tocar no cartão volta ao ecrã principal.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/bora_tema.dart';
import '../../models/restaurant_model.dart';
import '../../services/agendar_pedido.dart';
import '../../services/agendar_pedido_service.dart';
import '../../services/entrega_propria_localizacao.dart';
import '../../services/entrega_semanal.dart';
import '../../services/notification_service.dart'
    show cancelPartnerOrderNotification;
import '../../services/quando_chamar_service.dart';
import '../../services/sound_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/partner/quando_chamar_estafeta.dart';

import '../../l10n/tr.dart';
class PartnerAgendadosScreen extends StatefulWidget {
  const PartnerAgendadosScreen({
    super.key,
    required this.restaurant,
    this.api,
    this.relogio,
    this.aoAvisar,
    this.intervalo = const Duration(seconds: 30),
    this.aceitarNoServidor,
    this.marcarNoServidor,
  });

  final RestaurantModel restaurant;

  /// Só para testes: troca o servidor por uma porta de mentira.
  final AgendarPedidoApi? api;

  /// Só para testes: um relógio fixo.
  final DateTime Function()? relogio;

  /// O que fazer quando um pedido entra nos 30 minutos (por defeito toca o alerta).
  final void Function(PedidoAgendado pedido)? aoAvisar;

  /// De quanto em quanto tempo o ecrã refaz as contas (e, de 4 em 4, vai ao servidor).
  final Duration intervalo;

  /// Só para testes: faz de `partner_aceitar_pedido` (com a hora de pronto).
  final Future<({bool ok, String? erro})> Function(
      String orderId, DateTime prontoEm)? aceitarNoServidor;

  /// Só para testes: faz de `entrega_propria_marcar` ('a_caminho'/'entregue').
  final Future<({bool ok, String? erro})> Function(
      String orderId, String acao)? marcarNoServidor;

  @override
  State<PartnerAgendadosScreen> createState() => _PartnerAgendadosScreenState();
}

class _PartnerAgendadosScreenState extends State<PartnerAgendadosScreen> {
  late final AgendarPedidoApi _api = widget.api ?? AgendarPedidoSupabase();
  List<PedidoAgendado> _pedidos = const [];
  bool _carregando = true;
  String? _erro;
  Timer? _timer;
  int _ticks = 0;
  final Set<String> _avisados = <String>{};
  SoundService? _som;

  /// Pedidos com um botão carregado à espera do servidor.
  final Set<String> _ocupados = <String>{};

  DateTime _agora() => (widget.relogio ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _carregar();
    _timer = Timer.periodic(widget.intervalo, (_) {
      if (!mounted) return;
      _ticks++;
      if (_ticks % 4 == 0) {
        _carregar(silencioso: true);
      } else {
        setState(_verificarAvisos);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _carregar({bool silencioso = false}) async {
    if (!silencioso) {
      setState(() {
        _carregando = true;
        _erro = null;
      });
    }
    try {
      final lista = await _api.pedidosDoParceiro(widget.restaurant.id);
      if (!mounted) return;
      setState(() {
        _pedidos = lista;
        _carregando = false;
        _erro = null;
        _verificarAvisos();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _carregando = false;
        if (!silencioso || _pedidos.isEmpty) {
          _erro = 'Não consegui carregar os pedidos agendados. Puxa para atualizar.'.tr;
        }
      });
    }
  }

  void _dizer(String texto, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(texto),
        backgroundColor: erro ? context.tema.erroTexto : null,
      ));
  }

  /// Aceita aqui mesmo. Nas lojas que entregam elas próprias (ou de entrega
  /// semanal/diária) vale a hora que o cliente escolheu; nas outras que não são
  /// de comida pergunta-se "Quando chamamos o estafeta?", como no painel.
  Future<void> _aceitar(PedidoAgendado p) async {
    if (!_ocupados.add(p.id)) return;
    setState(() {});
    try {
      final loja = widget.restaurant;
      var horaDoCliente = loja.entregaPropria;
      if (!horaDoCliente) {
        final semanal = EntregaSemanalEstado.instance;
        await semanal.verificarLoja(loja.id);
        if (!mounted) return;
        horaDoCliente = semanal.horaDoCliente(loja.id, p.quando);
      }
      final agora = _agora();
      DateTime prontoEm;
      if (horaDoCliente) {
        prontoEm = p.quando.isBefore(agora) ? agora : p.quando;
      } else {
        final escolha = await escolherQuandoChamarEstafeta(context,
            loja: loja, pedidoPara: p.quando);
        if (escolha == null || !mounted) return;
        prontoEm = escolha.prontoEm(_agora());
      }
      final r = await (widget.aceitarNoServidor ??
          aceitarPedidoProntoEm)(p.id, prontoEm);
      if (r.ok) {
        // Pára o toque deste pedido, como o painel faz.
        unawaited(cancelPartnerOrderNotification(p.id)
            .catchError((Object e) => debugPrint('[Agendados] toque: $e')));
        _dizer('Pedido aceite.'.tr);
      } else {
        _dizer(
            'Não foi possível aceitar o pedido — #{0}.{1}'
                .trArgs([p.codigo, motivoAceitarComHora(r.erro)]),
            erro: true);
      }
      if (mounted) await _carregar(silencioso: true);
    } finally {
      _ocupados.remove(p.id);
      if (mounted) setState(() {});
    }
  }

  static Future<({bool ok, String? erro})> _marcarSupabase(
      String orderId, String acao) async {
    try {
      final r = await Supabase.instance.client.rpc('entrega_propria_marcar',
          params: {'p_order_id': orderId, 'p_acao': acao});
      return (
        ok: r is Map && r['ok'] == true,
        erro: r is Map ? r['error']?.toString() : null
      );
    } catch (e) {
      debugPrint('[Agendados] entrega_propria_marcar: $e');
      return (ok: false, erro: e.toString());
    }
  }

  /// "A caminho" / "Entregue" da entrega própria — o mesmo que no painel.
  Future<void> _marcar(PedidoAgendado p, String acao) async {
    if (!_ocupados.add(p.id)) return;
    setState(() {});
    try {
      final r =
          await (widget.marcarNoServidor ?? _marcarSupabase)(p.id, acao);
      if (!r.ok) {
        _dizer(
            r.erro == 'pagamento_por_confirmar'
                ? 'O pagamento na app ainda não está confirmado.'.tr
                : 'Não foi possível marcar. Tente outra vez.'.tr,
            erro: true);
      } else if (acao == 'entregue') {
        EntregaPropriaLocalizacao.instance.parar(p.id);
        _dizer('Pedido entregue.'.tr);
      } else {
        final comGps = await EntregaPropriaLocalizacao.instance.iniciar(p.id);
        _dizer(comGps
            ? 'A caminho — o cliente foi avisado e vê a tua posição no mapa.'.tr
            : 'A caminho — o cliente foi avisado. Sem localização, não vê o mapa a mexer.'.tr);
      }
      if (mounted) await _carregar(silencioso: true);
    } finally {
      _ocupados.remove(p.id);
      if (mounted) setState(() {});
    }
  }

  /// O botão do passo seguinte, ou null quando aqui não há nada a fazer.
  Widget? _botao(PedidoAgendado p) {
    final ocupado = _ocupados.contains(p.id);
    final ({String chave, String texto, IconData icone, VoidCallback acao})? b;
    if (!p.aceite) {
      b = widget.restaurant.lojaNaoComida || widget.restaurant.entregaPropria
          ? (
              chave: 'aceitar',
              texto: 'Aceitar pedido'.tr,
              icone: Icons.check,
              acao: () => _aceitar(p),
            )
          : null;
    } else if (widget.restaurant.entregaPropria && p.estado == 'preparing') {
      b = (
        chave: 'a-caminho',
        texto: 'A caminho'.tr,
        icone: Icons.local_shipping_outlined,
        acao: () => _marcar(p, 'a_caminho'),
      );
    } else if (widget.restaurant.entregaPropria && p.estado == 'onTheWay') {
      b = (
        chave: 'entregue',
        texto: 'Entregue'.tr,
        icone: Icons.check_circle_outline,
        acao: () => _marcar(p, 'entregue'),
      );
    } else {
      b = null;
    }
    if (b == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ElevatedButton.icon(
        key: Key('agendado-${b.chave}-${p.id}'),
        onPressed: ocupado ? null : b.acao,
        icon: ocupado
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(b.icone),
        label: Text(b.texto),
        style: ElevatedButton.styleFrom(
          backgroundColor: context.tema.destaque2,
          foregroundColor: context.tema.sobreDestaque2,
          minimumSize: const Size(double.infinity, 48),
        ),
      ),
    );
  }

  /// Marca como avisados (e dispara o som) os pedidos que acabaram de entrar nos 30 min.
  void _verificarAvisos() {
    final agora = _agora();
    for (final p in _pedidos) {
      if (_avisados.contains(p.id)) continue;
      if (!deviaAvisarParceiro(p.quando, agora)) continue;
      _avisados.add(p.id);
      if (widget.aoAvisar != null) {
        widget.aoAvisar!(p);
      } else {
        unawaited((_som ??= SoundService()).playOnce(som: SomBora.aviso));
      }
    }
  }

  String _metodo(PedidoAgendado p) {
    final m = switch (p.metodo) {
      'cash' => 'Dinheiro'.tr,
      'card' => 'Cartão'.tr,
      'mbway' => 'MB Way'.tr,
      final outro => outro ?? '—',
    };
    // 30/11/2026: 'authorized' = valor reservado no cartão do cliente; para a
    // loja conta como pago (a cobrança faz-se quando a loja aceita).
    return p.pagamento == 'paid' || p.pagamento == 'authorized'
        ? '{0} · pago'.trArgs([m])
        : m;
  }

  String _euros(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';

  @override
  Widget build(BuildContext context) {
    final agora = _agora();
    final urgentes =
        _pedidos.where((p) => deviaAvisarParceiro(p.quando, agora)).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Pedidos agendados'.tr)),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                key: const Key('agendados-lista'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                children: [
                  if (_erro != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_erro!,
                          key: const Key('agendados-erro'),
                          style: TextStyle(color: context.tema.erro)),
                    ),
                  if (urgentes.isNotEmpty)
                    Container(
                      key: const Key('agendados-alerta'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.tema.aviso.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.tema.aviso),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.alarm, color: context.tema.aviso),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              urgentes.length == 1
                                  ? 'Pedido agendado: {0}. Comece a preparar.'.trArgs([faltaTexto(urgentes.first.quando, agora)])
                                  : '{0} pedidos agendados a 30 minutos ou menos. Comece a preparar.'.trArgs([urgentes.length]),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_pedidos.isEmpty && _erro == null)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'Nenhum pedido agendado de momento.'.tr,
                        key: Key('agendados-vazio'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.tema.textoSecundario),
                      ),
                    ),
                  ..._porDia(agora),
                ],
              ),
            ),
    );
  }

  List<Widget> _porDia(DateTime agora) {
    final out = <Widget>[];
    DateTime? diaAtual;
    for (final p in _pedidos) {
      final parede = paredeLisboa(p.quando);
      final dia = DateTime.utc(parede.year, parede.month, parede.day);
      if (diaAtual != dia) {
        diaAtual = dia;
        out.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Text(
            _tituloDoDia(dia, agora),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ));
      }
      out.add(_cartao(p, agora));
    }
    return out;
  }

  String _tituloDoDia(DateTime dia, DateTime agora) {
    final hoje = paredeLisboa(agora);
    final diff = dia.difference(DateTime.utc(hoje.year, hoje.month, hoje.day)).inDays;
    if (diff == 0) return 'Hoje'.tr;
    if (diff == 1) return 'Amanhã'.tr;
    const nomes = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
    return '${nomes[dia.weekday - 1]} ${dataCurta(dia)}';
  }

  Widget _cartao(PedidoAgendado p, DateTime agora) {
    final urgente = deviaAvisarParceiro(p.quando, agora);
    final parede = paredeLisboa(p.quando);
    final inicio = DateTime.utc(parede.year, parede.month, parede.day, parede.hour, parede.minute);
    final janela = JanelaAgendada(
      inicio: inicio,
      fim: inicio.add(const Duration(minutes: kAgendarJanelaMinutos)),
    );
    final cor = urgente ? context.tema.aviso : context.tema.divisor;
    final botao = _botao(p);
    return Card(
      key: Key('agendado-${p.id}'),
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cor, width: urgente ? 2 : 1),
      ),
      child: InkWell(
        // Sem botão aqui, o cartão leva ao painel, onde está o passo seguinte.
        onTap: botao == null ? () => Navigator.of(context).maybePop() : null,
        child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(janela.horas,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    faltaTexto(p.quando, agora),
                    key: Key('agendado-falta-${p.id}'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: urgente ? context.tema.aviso : context.tema.textoSecundario,
                    ),
                  ),
                ),
                Text('#${p.codigo}',
                    style: TextStyle(color: context.tema.textoSecundario)),
              ],
            ),
            const SizedBox(height: 6),
            if ((p.clienteNome ?? '').trim().isNotEmpty)
              Text(p.clienteNome!, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (p.itens.isNotEmpty) Text(p.itens),
            const SizedBox(height: 4),
            Text('${_euros(p.totalEur)} · ${_metodo(p)}',
                style: TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
            if ((p.notas ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(p.notas!,
                  style: TextStyle(fontSize: 12, color: context.tema.textoSecundario)),
            ],
            const SizedBox(height: 6),
            Text(
              p.aceite
                  ? 'Aceite{0}'.trArgs([p.prepMin != null ? ' · preparação ${p.prepMin} min' : ''])
                  : botao == null
                      ? 'Por aceitar — aceita no ecrã principal'.tr
                      : 'Por aceitar'.tr,
              key: Key('agendado-estado-${p.id}'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.aceite ? context.tema.sucesso : context.tema.erro,
              ),
            ),
            if (botao != null) botao,
          ],
        ),
        ),
      ),
    );
  }
}
