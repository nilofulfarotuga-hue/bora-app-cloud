import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../config/bora_tema.dart';

/// Quanto tempo a janela espera pelo MB WAY de um pedido.
///
/// noite-farmacia-17-11 (3.1): eram 120 s e o MB WAY leva ~4 min a chegar a
/// alguns clientes. A 16/11 (pedido 1006af87; antes 25/10 4c462849 e 28/10
/// 6361fa99) a janela fechou antes, o pedido foi cancelado e o cliente pagou
/// depois. Agora espera 4 minutos.
const int mbwayEsperaPedidoSegundos = 240;

/// nota-90 (B1, 05/12/2026): estados de `orders.payment_status` em que já não
/// vale a pena esperar. Desde 01/11 a Stripe recusou 7 MB WAY em 3 a 43 s
/// (número sem MB WAY, recusado na app do banco) e a janela continuava a contar
/// até aos 4 minutos, porque só olhava para "pago". O cliente ficava parado a
/// olhar para um pedido que o servidor já tinha cancelado.
/// O pedido já está cancelado no servidor sem ter sido pago (não é um valor de
/// `orders.payment_status`: é o que [mbwayEstadoDaLinha] devolve nesse caso).
const String mbwayEstadoPedidoCancelado = 'pedido_cancelado';

const Set<String> mbwayEstadosFalhados = <String>{
  'failed',
  'cancelled_no_charge',
  'refunded',
  mbwayEstadoPedidoCancelado,
};

/// O pagamento deste pedido já falhou no servidor?
bool mbwayPagamentoFalhou(String? estado) =>
    estado != null && mbwayEstadosFalhados.contains(estado);

/// Como acabou a espera (achado-8, 05/12/2026). A janela continua a fechar com
/// `true`/`false`, mas quem a abre precisa de saber PORQUÊ para não mandar
/// cancelar um pedido que já está cancelado nem dizer "tenta outra vez" a
/// quem pagou e foi devolvido.
enum MbwayFimEspera {
  /// O pedido ficou pago.
  pago,

  /// A Stripe deu o pagamento por falhado (recusado na app do banco, número
  /// sem MB WAY). O pedido ainda existe: quem abriu a janela cancela-o.
  recusado,

  /// O pedido já está cancelado no servidor, sem cobrança. Não se cancela
  /// outra vez (o servidor responderia 409).
  pedidoCancelado,

  /// O dinheiro entrou e foi devolvido (pagou depois de o pedido fechar).
  devolvido,

  /// Passou o tempo sem resposta.
  tempoEsgotado,

  /// O cliente carregou em "Cancelar pagamento".
  desistiu,
}

/// O estado a usar pela janela, a partir da linha do pedido
/// (`payment_status` e `status`). Pedido cancelado sem estar pago nem
/// devolvido → [mbwayEstadoPedidoCancelado], seja qual for o texto do estado
/// do pagamento.
String? mbwayEstadoDaLinha(Map<String, dynamic>? linha) {
  if (linha == null) return null;
  final pagamento = linha['payment_status']?.toString();
  if (pagamento == 'paid' || pagamento == 'refunded') return pagamento;
  if (linha['status']?.toString() == 'cancelled') {
    return mbwayEstadoPedidoCancelado;
  }
  return pagamento;
}

/// O estado já decide a espera? `null` = continuar à espera.
MbwayFimEspera? mbwayFimDoEstado(String? estado) {
  switch (estado) {
    case 'paid':
      return MbwayFimEspera.pago;
    case 'refunded':
      return MbwayFimEspera.devolvido;
    case 'cancelled_no_charge':
    case mbwayEstadoPedidoCancelado:
      return MbwayFimEspera.pedidoCancelado;
    case 'failed':
      return MbwayFimEspera.recusado;
    default:
      return null;
  }
}

/// achado-41 (05/12/2026): o pedido já está fechado no servidor (cancelado sem cobrança,
/// ou pago tarde e devolvido)? Quem abriu a janela NÃO o manda cancelar outra vez: o
/// servidor respondia 409 e o cliente lia "não conseguimos cancelar por falta de rede".
bool mbwayJaFechadoNoServidor(MbwayFimEspera? fim) =>
    fim == MbwayFimEspera.pedidoCancelado || fim == MbwayFimEspera.devolvido;

/// achado-41: o que dizer ao cliente quando a espera acaba sem pagamento e se sabe
/// porquê. `null` = não se sabe o motivo certo (tempo esgotado, desistiu): fica a frase
/// geral de quem abriu a janela.
String? mbwayMotivoDoFim(MbwayFimEspera? fim) {
  switch (fim) {
    case MbwayFimEspera.devolvido:
      return 'O pagamento MB WAY entrou tarde e foi devolvido: o dinheiro volta à tua conta.'.tr;
    case MbwayFimEspera.pedidoCancelado:
      return 'O pagamento foi cancelado e não foi cobrado nada.'.tr;
    case MbwayFimEspera.recusado:
      return 'O pagamento foi recusado na app MB WAY.'.tr;
    case MbwayFimEspera.pago:
    case MbwayFimEspera.tempoEsgotado:
    case MbwayFimEspera.desistiu:
    case null:
      return null;
  }
}

/// 235 → "3:55". A contagem em minutos lê-se melhor do que "235 s".
String mbwayTempoRestante(int segundos) {
  final s = segundos < 0 ? 0 : segundos;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Janela "Aguarda a confirmação no MB WAY" do pedido.
///
/// Fecha com `true` quando o pedido fica pago e com `false` quando o tempo
/// acaba, o cliente CONFIRMA que quer cancelar, ou o servidor já deu o
/// pagamento por falhado (aí fecha logo, para o cliente tentar de novo). O
/// motivo exato chega por [MbwayEsperaPedidoDialog.onFim]. O botão voltar do Android já
/// não a fecha (antes fechava sem perguntar e o pedido era cancelado com o MB
/// WAY ainda vivo no telemóvel): pergunta o mesmo que o "Cancelar".
class MbwayEsperaPedidoDialog extends StatefulWidget {
  const MbwayEsperaPedidoDialog({
    super.key,
    required this.orderId,
    required this.amount,
    this.segundos = mbwayEsperaPedidoSegundos,
    this.lerEstadoPagamento,
    this.intervaloLeitura = const Duration(seconds: 3),
    this.onFim,
    this.agora,
  });

  final String orderId;
  final double amount;
  final int segundos;

  /// Para testes: lê o estado do pagamento (por defeito, do Supabase, por
  /// [mbwayEstadoDaLinha]: um pedido já cancelado sem estar pago dá
  /// [mbwayEstadoPedidoCancelado]).
  final Future<String?> Function(String orderId)? lerEstadoPagamento;
  final Duration intervaloLeitura;

  /// Chamado uma vez, mesmo antes de a janela fechar, com o motivo do fim.
  final ValueChanged<MbwayFimEspera>? onFim;

  /// Para testes: o relógio (por defeito, `DateTime.now`).
  final DateTime Function()? agora;

  @override
  State<MbwayEsperaPedidoDialog> createState() => _MbwayEsperaPedidoDialogState();
}

class _MbwayEsperaPedidoDialogState extends State<MbwayEsperaPedidoDialog> {
  late int _secondsLeft = widget.segundos;
  bool _done = false;
  bool _aPerguntar = false;

  /// A hora a que a espera acaba. A contagem lê-se do relógio, não de quantos
  /// segundos a app esteve acordada: no iPhone a app dorme enquanto o cliente
  /// está na app MB WAY e, ao voltar, a janela ainda dizia quase "4:00".
  late final DateTime _limite;

  /// A rota desta janela e a da pergunta "cancelar?". Fecha-se sempre a rota
  /// certa: se uma notificação abrir um ecrã por cima, um `pop` fechava esse
  /// ecrã e a janela ficava presa.
  Route<dynamic>? _rota;
  Route<dynamic>? _rotaPergunta;

  DateTime _agora() => (widget.agora ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _limite = _agora().add(Duration(seconds: widget.segundos));
    _countdown();
    _poll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rota ??= ModalRoute.of(context);
  }

  int _resta() {
    final ms = _limite.difference(_agora()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _fecharPergunta() {
    final pergunta = _rotaPergunta;
    _rotaPergunta = null;
    if (pergunta != null && pergunta.isActive) {
      Navigator.of(context).removeRoute(pergunta);
    }
  }

  void _fechar(MbwayFimEspera fim) {
    if (_done || !mounted) return;
    _done = true;
    _fecharPergunta();
    widget.onFim?.call(fim);
    final pago = fim == MbwayFimEspera.pago;
    final navegador = Navigator.of(context);
    final rota = _rota;
    if (rota != null && rota.isActive && !rota.isCurrent) {
      // Há um ecrã por cima desta janela: tira-se ESTA rota, não a de cima.
      navegador.removeRoute(rota, pago);
    } else {
      navegador.pop(pago);
    }
  }

  void _countdown() async {
    while (mounted && !_done) {
      final resta = _resta();
      if (resta != _secondsLeft) setState(() => _secondsLeft = resta);
      if (resta <= 0) break;
      await Future.delayed(const Duration(seconds: 1));
    }
    if (!mounted || _done) return;
    // achado-35 (05/12/2026): a contagem segue o relógio, por isso quem aprova
    // no banco e só volta à Bora depois do prazo chegava aqui com o tempo já
    // acabado e lia "tempo esgotado" com o pedido PAGO. Antes de desistir
    // pergunta-se uma última vez ao servidor e fecha-se pelo que ele disser.
    var fim = MbwayFimEspera.tempoEsgotado;
    try {
      final estado =
          await _ler(widget.orderId).timeout(const Duration(seconds: 8));
      fim = mbwayFimDoEstado(estado) ?? MbwayFimEspera.tempoEsgotado;
    } catch (_) {
      // Sem rede: fica "tempo esgotado"; quem abriu a janela tenta cancelar e
      // o servidor recusa se o dinheiro tiver entrado.
    }
    _fechar(fim);
  }

  Future<String?> _ler(String id) async {
    if (widget.lerEstadoPagamento != null) return widget.lerEstadoPagamento!(id);
    final row = await Supabase.instance.client
        .from('orders')
        .select('payment_status, status')
        .eq('id', id)
        .maybeSingle();
    return mbwayEstadoDaLinha(row);
  }

  void _poll() async {
    while (mounted && !_done) {
      await Future.delayed(widget.intervaloLeitura);
      if (!mounted || _done) break;
      try {
        final estado = await _ler(widget.orderId);
        if (!mounted || _done) break;
        // Pago, ou já falhado no servidor: não se faz o cliente esperar o
        // resto do tempo.
        final fim = mbwayFimDoEstado(estado);
        if (fim != null) _fechar(fim);
      } catch (_) {}
    }
  }

  /// "Cancelar" e o botão voltar: só fecha se o cliente confirmar.
  Future<void> _pedirCancelar() async {
    if (_done || _aPerguntar) return;
    _aPerguntar = true;
    final sim = await showDialog<bool>(
      context: context,
      builder: (c) {
        _rotaPergunta = ModalRoute.of(c);
        return AlertDialog(
          key: const Key('mbway_cancelar_confirmar'),
          title: Text('Cancelar o pagamento?'.tr),
          content: Text(
              'Se já aprovaste na app MB WAY, espera mais um pouco: o pedido confirma sozinho. Se cancelares, o pedido é cancelado e o pagamento no MB WAY deixa de valer.'
                  .tr),
          actions: [
            TextButton(
              key: const Key('mbway_continuar_espera'),
              onPressed: () => Navigator.pop(c, false),
              child: Text('Continuar à espera'.tr),
            ),
            TextButton(
              key: const Key('mbway_cancelar_sim'),
              onPressed: () => Navigator.pop(c, true),
              child: Text('Cancelar pagamento'.tr),
            ),
          ],
        );
      },
    );
    _aPerguntar = false;
    _rotaPergunta = null;
    if (sim == true) _fechar(MbwayFimEspera.desistiu);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pedirCancelar();
      },
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.phone_iphone, color: Colors.red.shade700),
            const SizedBox(width: 8),
            // Revisão 15/11 (nota 17): "MB WAY", como nas outras frases.
            Flexible(child: Text('Aguarda a confirmação no MB WAY'.tr)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            Text(
              'Enviámos um pedido de {0} € para o teu telemóvel.\nAbre a app MB WAY e confirma.'
                  .trArgs([widget.amount.toStringAsFixed(2).replaceAll('.', ',')]),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            // Lembrete do que fazer: quem nunca usou não sabe que tem de sair
            // desta app e aprovar na outra.
            Container(
              key: const Key('mbway_lembrete'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Aprova na app MB WAY. Não precisas de voltar a carregar em nada aqui: assim que aprovares, o pedido segue sozinho.'
                    .tr,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, height: 1.35),
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const Key('mbway_barra_tempo'),
                value: widget.segundos <= 0
                    ? 0
                    : (_secondsLeft / widget.segundos).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: AppColors.primary.withValues(alpha: 0.15),
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Tens ainda {0} para aprovar'
                  .trArgs([mbwayTempoRestante(_secondsLeft)]),
              key: const Key('mbway_segundos'),
              style: TextStyle(
                color: context.tema.textoSecundario,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('mbway_cancelar'),
            onPressed: _pedirCancelar,
            child: Text('Cancelar'.tr),
          ),
        ],
      ),
    );
  }
}
