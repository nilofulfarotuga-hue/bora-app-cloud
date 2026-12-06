// M1 08/11/2026 — NIF da fatura para o estafeta em loja NÃO-parceira.
// M10 b2-nif 09/11/2026 — cartão laranja "NIF PARA A FATURA" + caixa
// obrigatória "Dei este NIF na caixa e está no talão" (ou "Não consegui" com
// motivo) nas folhas do talão (compras e Favor com compra).
//
// Regra do Danilo (10/11/2026, fechada com o contabilista; substitui a de
// 04/11 e 08/11): o estafeta só dá NIF na caixa quando o CLIENTE pediu fatura
// com NIF. Sem NIF do cliente o talão é consumidor final e o cartão não
// aparece. O NIF da Bora nunca vai na caixa (foi tirado do sistema a 10/11).
// O NIF e se aparece vêm do servidor (RPC `driver_order_invoice_nif` →
// `_nif_caixa_regra`) — a app não decide nada; por cautela, mesmo que um
// servidor antigo devolva outro NIF, o cartão só aparece se for do cliente.
//
// Na loja parceira (a loja trata da fatura), num erro, sem rede ou com a função
// ainda fora do servidor, o cartão não aparece e a caixa não trava nada (nunca
// parte o ecrã onde está nem a entrega). A resposta da caixa sobe em segundo
// plano (`NifCaixaEnvio`, 3 tentativas) e também nunca trava a entrega.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../utils/nif_pt.dart';
import '../l10n/tr.dart';

/// Chamada a uma função do servidor (injetável nos testes).
typedef NifRpc = Future<dynamic> Function(
    String funcao, Map<String, dynamic> params);

/// 10/11/2026: o NIF que o estafeta dá na caixa só pode ser o do CLIENTE
/// (pediu fatura com NIF). Qualquer outro (ex.: o da Bora, de um servidor
/// antigo) não se mostra nem obriga a caixa.
bool nifEDoCliente(Map<dynamic, dynamic> d) =>
    d['tipo'] == 'cliente' || d['pediu_fatura'] == true;

Future<dynamic> _rpcSupabase(String funcao, Map<String, dynamic> params) =>
    Supabase.instance.client.rpc(funcao, params: params);

/// Laranja da marca (#F97316) e o tom escuro para texto legível.
const Color _laranja = Color(0xFFF97316);
const Color _laranjaEscuro = Color(0xFFC2410C);

/// Os motivos de "Não consegui pôr o NIF" ("Outro" pede texto).
const List<String> kMotivosNifNaoDado = [
  'A loja não aceitou',
  'Esqueci-me',
  'Outro',
];

/// O que aparece por baixo do botão de finalizar enquanto a caixa do NIF não
/// tem resposta.
const String kAvisoNifPorResponder =
    'Responde à caixa do NIF: marca "Dei este NIF na caixa" ou '
    '"Não consegui" com o motivo.';

/// A resposta do estafeta à caixa do NIF.
@immutable
class NifCaixaResposta {
  const NifCaixaResposta.dado()
      : dado = true,
        motivo = null;
  const NifCaixaResposta.naoDado(String this.motivo) : dado = false;

  final bool dado;
  final String? motivo;

  @override
  bool operator ==(Object other) =>
      other is NifCaixaResposta && other.dado == dado && other.motivo == motivo;

  @override
  int get hashCode => Object.hash(dado, motivo);

  @override
  String toString() => dado ? 'dado' : 'naoDado($motivo)';
}

/// O que a folha do talão lê para ligar/desligar o botão de finalizar.
class NifCaixaController extends ChangeNotifier {
  bool _aplica = false;
  // Revisão M10: o cartão avisa depois do fotograma; se o ecrã pai já
  // destruiu o controlador, o aviso é ignorado em vez de rebentar.
  bool _fechado = false;

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
  NifCaixaResposta? _resposta;

  /// O servidor mandou mostrar o NIF neste pedido.
  bool get aplica => _aplica;

  NifCaixaResposta? get resposta => _resposta;

  /// A caixa está à vista e ainda sem resposta → o botão fica desligado.
  bool get porResponder => _aplica && _resposta == null;

  /// Texto a mostrar por baixo do botão, ou null quando não trava.
  String? get motivoBloqueio => porResponder ? kAvisoNifPorResponder.tr : null;

  void definirAplica(bool aplica) {
    if (_fechado || aplica == _aplica) return;
    _aplica = aplica;
    notifyListeners();
  }

  void responder(NifCaixaResposta? resposta) {
    if (_fechado || resposta == _resposta) return;
    _resposta = resposta;
    notifyListeners();
  }
}

/// Envio da resposta (`estafeta_confirmar_nif_caixa`): 3 tentativas, nunca
/// lança e nunca faz esperar quem chama [emSegundoPlano].
class NifCaixaEnvio {
  NifCaixaEnvio._();

  static const int tentativas = 3;

  @visibleForTesting
  static NifRpc rpc = _rpcSupabase;

  @visibleForTesting
  static Duration Function(int tentativa) espera =
      (t) => Duration(seconds: 2 * t);

  /// true = gravado (ou o pedido não precisa de NIF); false = desistiu.
  static Future<bool> enviar(String orderId, NifCaixaResposta r) async {
    for (var i = 1; i <= tentativas; i++) {
      try {
        final res = await rpc('estafeta_confirmar_nif_caixa', {
          'p_order_id': orderId,
          'p_dado': r.dado,
          'p_motivo': r.motivo,
        });
        if (res is Map && res['ok'] == true) return true;
        if (res is Map && res['ok'] == false) {
          // Recusa do servidor (ex.: não é o teu pedido): repetir não muda.
          debugPrint('[nif-caixa] recusado: ${res['error']}');
          return false;
        }
        debugPrint('[nif-caixa] resposta inesperada: $res');
      } catch (e) {
        debugPrint('[nif-caixa] tentativa $i falhou: $e');
      }
      if (i < tentativas) await Future<void>.delayed(espera(i));
    }
    return false;
  }

  /// Dispara e esquece: a entrega segue logo, com ou sem rede.
  static void emSegundoPlano(String orderId, NifCaixaResposta r) {
    unawaited(enviar(orderId, r).catchError((Object e) {
      debugPrint('[nif-caixa] $e');
      return false;
    }));
  }
}

class DriverInvoiceNifCard extends StatefulWidget {
  const DriverInvoiceNifCard({
    super.key,
    required this.orderId,
    this.caixa,
    this.rpc,
  });

  final String orderId;

  /// Com controlador: mostra a caixa obrigatória "Dei este NIF na caixa e está
  /// no talão" / "Não consegui" (folhas do talão). Sem ele: só o NIF.
  final NifCaixaController? caixa;

  /// Só para testes: em vez do Supabase.
  final NifRpc? rpc;

  @override
  State<DriverInvoiceNifCard> createState() => _DriverInvoiceNifCardState();
}

class _DriverInvoiceNifCardState extends State<DriverInvoiceNifCard> {
  Map<String, dynamic>? _dados;
  bool _copiado = false;
  bool _dei = false;
  bool _naoConsegui = false;
  String? _motivo;
  final _outroCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didUpdateWidget(covariant DriverInvoiceNifCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId) {
      _dados = null;
      _copiado = false;
      _dei = false;
      _naoConsegui = false;
      _motivo = null;
      _outroCtrl.clear();
      // Avisar o controlador só depois do fotograma: aqui ainda se está a
      // construir o ecrã, e um setState no pai a meio do build congela.
      final caixa = widget.caixa;
      if (caixa != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || caixa != widget.caixa) return;
          caixa
            ..definirAplica(_dados != null)
            ..responder(null);
          _atualizarResposta();
        });
      }
      _carregar();
    }
  }

  @override
  void dispose() {
    // Revisão M10: se o cartão sai do ecrã, a caixa já não está à vista e o
    // botão não pode ficar preso (avisa-se depois do fotograma, nunca no build).
    final caixa = widget.caixa;
    if (caixa != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => caixa.definirAplica(false));
    }
    _outroCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final id = widget.orderId;
    try {
      final res = await (widget.rpc ?? _rpcSupabase)(
        'driver_order_invoice_nif',
        {'p_order_id': id},
      );
      if (!mounted || id != widget.orderId) return;
      if (res is Map &&
          res['ok'] == true &&
          res['mostrar'] == true &&
          nifEDoCliente(res) &&
          soDigitosNif(res['nif']?.toString()).isNotEmpty) {
        setState(() {
          _dados = Map<String, dynamic>.from(res);
          _reporResposta(res['confirmado']);
        });
        widget.caixa?.definirAplica(true);
        _atualizarResposta();
      }
    } catch (e) {
      // Calado de propósito: sem o NIF o ecrã continua a funcionar.
      debugPrint('[nif-estafeta] $e');
    }
  }

  /// A folha reabriu depois de o estafeta já ter respondido: a resposta
  /// guardada no servidor volta à caixa.
  void _reporResposta(Object? confirmado) {
    if (confirmado is! Map) return;
    if (confirmado['dado'] == true) {
      _dei = true;
      _naoConsegui = false;
      return;
    }
    final m = (confirmado['motivo'] as String? ?? '').trim();
    if (confirmado['dado'] != false || m.isEmpty) return;
    _dei = false;
    _naoConsegui = true;
    if (kMotivosNifNaoDado.contains(m) && m != 'Outro') {
      _motivo = m;
    } else {
      _motivo = 'Outro';
      _outroCtrl.text = m.startsWith('Outro: ') ? m.substring(7) : m;
    }
  }

  void _atualizarResposta() {
    final caixa = widget.caixa;
    if (caixa == null) return;
    NifCaixaResposta? r;
    if (_dei) {
      r = const NifCaixaResposta.dado();
    } else if (_naoConsegui && _motivo != null) {
      if (_motivo == 'Outro') {
        final t = _outroCtrl.text.trim();
        r = t.length >= 3 ? NifCaixaResposta.naoDado('Outro: $t') : null;
      } else {
        r = NifCaixaResposta.naoDado(_motivo!);
      }
    }
    caixa.responder(r);
  }

  Future<void> _copiar(String nif) async {
    await Clipboard.setData(ClipboardData(text: nif));
    if (mounted) setState(() => _copiado = true);
  }

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    if (d == null) return const SizedBox.shrink();
    final nif = soDigitosNif(d['nif']?.toString());
    if (nif.isEmpty || !nifEDoCliente(d)) return const SizedBox.shrink();
    final nome = (d['nome'] as String? ?? '').trim();
    return Container(
      key: const Key('driver_invoice_nif_card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _laranja.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _laranja, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.receipt_long, color: _laranja, size: 22),
              const SizedBox(width: 8),
              Text(
                'NIF PARA A FATURA'.tr,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: _laranjaEscuro,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  formatarNif(nif),
                  key: const Key('nif_caixa_numero'),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
              TextButton.icon(
                key: const Key('nif_caixa_copiar'),
                onPressed: () => _copiar(nif),
                icon: Icon(_copiado ? Icons.check : Icons.copy, size: 18),
                label: Text(_copiado ? 'Copiado'.tr : 'Copiar'.tr),
              ),
            ],
          ),
          Text(
            'Do cliente — pediu fatura'.tr,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (nome.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Nome na fatura: {0}'.trArgs([nome]),
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Diz este NIF na caixa ANTES de pagar.'.tr,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _laranjaEscuro,
            ),
          ),
          if (widget.caixa != null) ..._caixa(),
        ],
      ),
    );
  }

  List<Widget> _caixa() {
    return [
      const Divider(height: 16),
      CheckboxListTile(
        key: const Key('nif_caixa_dei'),
        value: _dei,
        onChanged: (v) => setState(() {
          _dei = v ?? false;
          if (_dei) _naoConsegui = false;
          _atualizarResposta();
        }),
        title: Text(
          'Dei este NIF na caixa e está no talão'.tr,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
        activeColor: AppColors.primary,
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('nif_caixa_nao_consegui'),
          onPressed: () => setState(() {
            _naoConsegui = !_naoConsegui;
            if (_naoConsegui) {
              _dei = false;
            } else {
              _motivo = null;
            }
            _atualizarResposta();
          }),
          icon: Icon(
              _naoConsegui ? Icons.expand_less : Icons.error_outline,
              size: 18),
          label: Text('Não consegui pôr o NIF'.tr),
        ),
      ),
      if (_naoConsegui) ...[
        Text('Porquê?'.tr,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var i = 0; i < kMotivosNifNaoDado.length; i++)
              ChoiceChip(
                key: Key('nif_motivo_$i'),
                label: Text(kMotivosNifNaoDado[i].tr),
                selected: _motivo == kMotivosNifNaoDado[i],
                onSelected: (_) => setState(() {
                  _motivo = kMotivosNifNaoDado[i];
                  _atualizarResposta();
                }),
              ),
          ],
        ),
        if (_motivo == 'Outro') ...[
          const SizedBox(height: 6),
          TextField(
            key: const Key('nif_motivo_outro'),
            controller: _outroCtrl,
            maxLength: 200,
            onChanged: (_) => setState(_atualizarResposta),
            decoration: InputDecoration(
              labelText: 'Escreve o motivo'.tr,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ],
    ];
  }
}
