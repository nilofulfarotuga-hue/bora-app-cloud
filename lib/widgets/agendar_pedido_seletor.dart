/// AGENDAR PEDIDOS (item 5 do adendo 5, 29/10/2026) — o seletor do cliente no
/// carrinho: "Entregar agora" ou "Agendar" (dia + janela de 30 min, até 7 dias).
///
/// Só aparece com o interruptor `scheduled_orders_enabled` ligado e numa loja
/// a que o servidor dá janelas (desde 30/10 também mercados e lojas não
/// parceiras) e, desde 31/12/2026, no Favor (com `kLojaFavor`); nunca envios. Com a loja FECHADA agora,
/// "Entregar agora" fica desligado ("Loja fechada: agenda para quando abrir")
/// e a primeira janela livre vem já escolhida (o cliente só confirma ou
/// troca). A hora fica em [AgendarPedidoEstado]; o carrinho marca-a no
/// servidor ANTES de criar o pedido (`client_preparar_agendamento`) e
/// confirma-a depois (ver `CartStore.finishOrder` e o ecrã de pagamento).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/restaurant_model.dart';
import '../services/agendar_pedido.dart';
import '../services/agendar_pedido_service.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import 'bora/aviso_dia_especial.dart';

/// O que o carrinho põe no ecrã: lê o carrinho e a loja e mostra o seletor
/// (ou nada). Uma só linha no `cart_screen.dart`.
class AgendarPedidoNoCarrinho extends StatefulWidget {
  const AgendarPedidoNoCarrinho({super.key});

  @override
  State<AgendarPedidoNoCarrinho> createState() => _AgendarPedidoNoCarrinhoState();
}

class _AgendarPedidoNoCarrinhoState extends State<AgendarPedidoNoCarrinho> {
  @override
  void initState() {
    super.initState();
    // A configuração pode ainda não ter chegado quando o carrinho abre.
    unawaited(AgendarPedidoEstado.instance.carregarConfig());
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore>();
    final id = cart.vendorRestaurantId;
    if (id == null) return const SizedBox.shrink();
    // A loja ainda pode não estar na lista (mercado aberto por outro caminho):
    // o servidor já disse que tem janelas, por isso o seletor aparece na mesma
    // — os dias vêm então só do servidor. Sem isto, numa loja fechada o
    // "Finalizar pedido" ficava à espera de uma hora que não dava para escolher.
    final loja = context.watch<RestaurantStore>().restaurantById(id);
    // 27/11/2026 (ordem do Danilo): com a loja fechada, o carrinho diz logo
    // quando abre e que se pode marcar para esse dia ou outro.
    final aviso = cart.lojaFechadaAgora && cart.items.isNotEmpty
        ? AvisoLojaFechadaCarrinho(
            texto: (cart.agendamentoDisponivel || cart.carrinhoEncomendaFesta) &&
                    loja != null
                ? loja.avisoAgendar
                : cart.avisoLojaFechada,
          )
        : null;
    if (!cart.agendamentoDisponivel) return aviso ?? const SizedBox.shrink();
    final seletor = AgendarPedidoSeletor(
      key: ValueKey('agendar-$id'),
      restaurantId: id,
      horas: loja?.businessHours ?? _semHorario,
      pausaAte: loja?.pausaAte,
      lojaFechadaAgora: cart.lojaFechadaAgora,
    );
    // nota-90 B21: no agendamento, o próximo dia especial da loja (ex.:
    // "Fechada qui 25/12 (Natal)"), para o cliente perceber porque esse dia
    // não aparece. Com o interruptor desligado não desenha nada.
    final especial = loja == null
        ? null
        : AvisoDiaEspecial(
            loja: loja, margem: const EdgeInsets.only(bottom: 8));
    if (aviso == null && especial == null) return seletor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (aviso != null) aviso,
        if (especial != null) especial,
        seletor,
      ],
    );
  }
}

/// 27/11/2026: a caixa do carrinho com a frase da loja fechada (quando abre,
/// quando fecha e que se pode marcar). Bem visível, sem laranja (o laranja do
/// ecrã é o botão de finalizar).
class AvisoLojaFechadaCarrinho extends StatelessWidget {
  const AvisoLojaFechadaCarrinho({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    if (texto.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('aviso-loja-fechada-carrinho'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.schedule, color: context.tema.marcaTexto, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: context.tema.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horário desconhecido: nenhum dia local (os dias vêm só do servidor).
const DayHours _diaFechado = DayHours(closed: true);
const BusinessHours _semHorario = BusinessHours(
  mon: _diaFechado,
  tue: _diaFechado,
  wed: _diaFechado,
  thu: _diaFechado,
  fri: _diaFechado,
  sat: _diaFechado,
  sun: _diaFechado,
);

class AgendarPedidoSeletor extends StatefulWidget {
  const AgendarPedidoSeletor({
    super.key,
    required this.restaurantId,
    required this.horas,
    required this.lojaFechadaAgora,
    this.pausaAte,
    this.aoMudarModo,
    this.estado,
    this.relogio,
  });

  final String restaurantId;
  final BusinessHours horas;
  final bool lojaFechadaAgora;
  final DateTime? pausaAte;

  /// Avisa quem o mostra: `true` = o cliente tocou em "Agendar".
  final ValueChanged<bool>? aoMudarModo;

  /// Só para testes: outro estado (com a sua porta de mentira).
  final AgendarPedidoEstado? estado;

  /// Só para testes: um relógio fixo.
  final DateTime Function()? relogio;

  @override
  State<AgendarPedidoSeletor> createState() => _AgendarPedidoSeletorState();
}

class _AgendarPedidoSeletorState extends State<AgendarPedidoSeletor> {
  late final AgendarPedidoEstado _estado =
      widget.estado ?? AgendarPedidoEstado.instance;

  bool _agendar = false;
  DateTime? _dia;
  List<JanelaAgendada> _janelas = const [];
  bool _aCarregar = false;
  int _geracao = 0;

  DateTime _agora() => (widget.relogio ?? DateTime.now)();

  /// Os dias que o horário da loja deixa, mais o primeiro dia em que o
  /// servidor deu janelas (30/10/2026: mercados e lojas não parceiras podem
  /// ter o horário só do lado do servidor). O servidor valida sempre.
  List<DateTime> get _dias {
    final locais = diasComJanelas(
      horas: widget.horas,
      agora: _agora(),
      maxDias: _estado.config.maxDias,
      antecedenciaMin: _estado.config.antecedenciaMin,
      pausaAte: widget.pausaAte,
    );
    final doServidor = _estado.primeiroDiaComJanelas(widget.restaurantId);
    if (doServidor == null || locais.contains(doServidor)) return locais;
    return [...locais, doServidor]..sort();
  }

  @override
  void initState() {
    super.initState();
    _estado.addListener(_aoMudarEstado);
    final jaEscolheu = _estado.escolhaPara(widget.restaurantId);
    _agendar = widget.lojaFechadaAgora || jaEscolheu;
    if (_agendar) {
      final escolha = _estado.escolha;
      // Loja fechada: abre no 1.º dia com janelas que o servidor deu.
      final primeiro = _estado.primeiroDiaComJanelas(widget.restaurantId);
      _dia = jaEscolheu && escolha != null
          ? escolha.dia
          : (primeiro ?? (_dias.isEmpty ? null : _dias.first));
      if (_dia != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _dia != null) unawaited(_carregarJanelas(_dia!));
        });
      }
    }
  }

  @override
  void didUpdateWidget(AgendarPedidoSeletor old) {
    super.didUpdateWidget(old);
    // A loja abriu/fechou enquanto o ecrã estava aberto.
    if (widget.lojaFechadaAgora && !_agendar) _mudarModo(true);
  }

  @override
  void dispose() {
    _estado.removeListener(_aoMudarEstado);
    super.dispose();
  }

  void _aoMudarEstado() {
    if (mounted) setState(() {});
  }

  void _mudarModo(bool agendar) {
    setState(() => _agendar = agendar);
    widget.aoMudarModo?.call(agendar);
    if (!agendar) {
      _estado.limpar();
      return;
    }
    final dias = _dias;
    _dia ??= dias.isEmpty ? null : dias.first;
    if (_dia != null) unawaited(_carregarJanelas(_dia!));
  }

  Future<void> _carregarJanelas(DateTime dia) async {
    final minha = ++_geracao;
    setState(() {
      _dia = dia;
      _aCarregar = true;
    });
    List<JanelaAgendada> lista;
    try {
      lista = await _estado.api.janelas(widget.restaurantId, dia);
    } catch (_) {
      // Sem resposta do servidor: mostra o que o horário da loja diz. O
      // servidor volta a validar quando o pedido é gravado.
      lista = janelasDoDia(
        horas: widget.horas,
        dia: dia,
        agora: _agora(),
        maxDias: _estado.config.maxDias,
        antecedenciaMin: _estado.config.antecedenciaMin,
        pausaAte: widget.pausaAte,
      );
    }
    if (!mounted || minha != _geracao) return;
    setState(() {
      _janelas = lista;
      _aCarregar = false;
    });
    final atual = _estado.escolha;
    final aindaValida = atual != null &&
        _estado.escolhaPara(widget.restaurantId) &&
        lista.contains(atual);
    // Loja fechada: a primeira janela livre já vem escolhida.
    if (!aindaValida && widget.lojaFechadaAgora && lista.isNotEmpty && _agendar) {
      _estado.escolher(widget.restaurantId, lista.first);
    } else if (!aindaValida && atual != null && atual.dia == dia) {
      _estado.limpar();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_estado.ligado) return const SizedBox.shrink();
    final dias = _dias;
    final escolha = _estado.escolhaPara(widget.restaurantId) ? _estado.escolha : null;
    return Container(
      key: const Key('agendar-seletor'),
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        // Adendo 2 (13/12/2026): cores do tema — com AppColors.surface fixo a
        // caixa ficava branca no modo escuro e o título (do tema) invisível.
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quando queres receber?'.tr,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: context.tema.texto),
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            key: const Key('agendar-modo'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment<bool>(
                value: false,
                enabled: !widget.lojaFechadaAgora,
                label: Text('Entregar agora'.tr),
                icon: const Icon(Icons.flash_on, size: 18),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text('Agendar'.tr),
                icon: const Icon(Icons.event, size: 18),
              ),
            ],
            selected: {_agendar},
            onSelectionChanged: (s) => _mudarModo(s.first),
          ),
          if (widget.lojaFechadaAgora) ...[
            const SizedBox(height: 6),
            Text(
              'Loja fechada: agenda para quando abrir'.tr,
              key: const Key('agendar-fechada'),
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.tema.texto),
            ),
          ],
          if (_agendar) ...[
            const SizedBox(height: 10),
            if (dias.isEmpty)
              Text(
                'Esta loja não aceita pedidos agendados neste momento.'.tr,
                key: const Key('agendar-sem-dias'),
                style: const TextStyle(fontSize: 13, color: AppColors.error),
              )
            else ...[
              SizedBox(
                height: 40,
                child: ListView.separated(
                  key: const Key('agendar-dias'),
                  scrollDirection: Axis.horizontal,
                  itemCount: dias.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final d = dias[i];
                    final sel = _dia != null && _dia == d;
                    return ChoiceChip(
                      key: Key('agendar-dia-${d.year}-${d.month}-${d.day}'),
                      label: Text(rotuloDoDia(d, _agora())),
                      selected: sel,
                      onSelected: (_) => _carregarJanelas(d),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              if (_aCarregar)
                Text('A carregar horários…'.tr,
                    style: TextStyle(fontSize: 12, color: context.tema.textoSecundario))
              else if (_janelas.isEmpty)
                Text('Sem horários livres neste dia.'.tr,
                    key: const Key('agendar-sem-janelas'),
                    style: TextStyle(fontSize: 13, color: context.tema.textoSecundario))
              else
                Wrap(
                  key: const Key('agendar-janelas'),
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final j in _janelas)
                      ChoiceChip(
                        key: Key('agendar-janela-${j.horas}'),
                        label: Text(j.horas),
                        selected: escolha == j,
                        onSelected: (_) => _estado.escolher(widget.restaurantId, j),
                      ),
                  ],
                ),
            ],
            const SizedBox(height: 8),
            if (escolha != null) ...[
              Text(
                textoAgendadoPara(escolha),
                key: const Key('agendar-resumo'),
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: context.tema.marcaTexto),
              ),
              const SizedBox(height: 2),
              Text(
                'Podes cancelar sem custo até 1 h antes.'.tr,
                key: const Key('agendar-cancelar'),
                style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
              ),
            ] else if (dias.isNotEmpty)
              Text(
                'Escolhe uma hora para continuar.'.tr,
                key: const Key('agendar-falta'),
                style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
              ),
          ],
        ],
      ),
    );
  }
}
