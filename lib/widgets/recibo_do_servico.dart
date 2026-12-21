import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/fatura_nif_service.dart';
import '../services/recibo_cliente_service.dart';
import 'fatura_nif_card.dart';

/// Casa, Limpeza e Lavagem (missão recibo-ao-cliente-2026-12-21): quem passa o recibo ao cliente é o
/// profissional, pelo valor total. Aqui ficam as duas peças do lado do cliente:
/// - [FaturaNifDoServico]: "Queres fatura com NIF?" ao marcar (opcional; o NIF fica NAQUELE serviço);
/// - [ReciboDoServicoCartao]: "Ver recibo" no detalhe do serviço, quando o profissional o anexar.

/// "Queres fatura com NIF?" ao marcar. Nasce como no pagamento: desligado, ou ligado e preenchido
/// se o cliente já tem um NIF guardado (pode desligar).
class FaturaNifDoServico extends StatefulWidget {
  const FaturaNifDoServico({super.key, required this.controller, this.lerPerfil = true});

  final FaturaNifController controller;

  /// Os testes desligam a leitura do perfil guardado.
  final bool lerPerfil;

  /// Grava a escolha no serviço acabado de criar. Nunca lança nem trava a marcação.
  static Future<bool> gravar(FaturaNifController c, String categoria, String bookingId,
      {Future<dynamic> Function(Map<String, dynamic> params)? gravar}) {
    final d = c.pedido;
    return ReciboClienteService.gravarNifDoServico(
      categoria: categoria,
      bookingId: bookingId,
      nif: d?.nif,
      nome: d?.nome,
      gravar: gravar,
    );
  }

  @override
  State<FaturaNifDoServico> createState() => _FaturaNifDoServicoState();
}

class _FaturaNifDoServicoState extends State<FaturaNifDoServico> {
  @override
  void initState() {
    super.initState();
    if (widget.lerPerfil) widget.controller.carregarPerfil(FaturaNifService.instance);
  }

  @override
  Widget build(BuildContext context) => FaturaNifCard(
        key: const Key('fatura_nif_servico'),
        controller: widget.controller,
        titulo: 'Queres fatura com NIF?'.tr,
        explicacao:
            'Opcional. O profissional passa-te o recibo com este NIF. Sem NIF, vai como consumidor final.'
                .tr,
      );
}

/// "Ver recibo" no detalhe do serviço. Nada à vista enquanto não houver recibo.
class ReciboDoServicoCartao extends StatefulWidget {
  const ReciboDoServicoCartao({
    super.key,
    required this.categoria,
    required this.bookingId,
    this.ler,
    this.abrir,
  });

  final String categoria;
  final String bookingId;

  /// Para os testes.
  final Future<ReciboDoServico?> Function(String categoria, String bookingId)? ler;
  final Future<void> Function(ReciboDoServico recibo)? abrir;

  @override
  State<ReciboDoServicoCartao> createState() => _ReciboDoServicoCartaoState();
}

class _ReciboDoServicoCartaoState extends State<ReciboDoServicoCartao> {
  ReciboDoServico? _recibo;
  bool _aAbrir = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final r = await (widget.ler ?? ReciboClienteService.reciboDoServico)(
        widget.categoria, widget.bookingId);
    if (mounted) setState(() => _recibo = r);
  }

  Future<void> _abrir() async {
    final r = _recibo;
    if (r == null) return;
    setState(() => _aAbrir = true);
    try {
      await (widget.abrir ??
          (x) async {
            final url = await ReciboClienteService.ligacaoDoFicheiro(x.pdfPath);
            await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          })(r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text('Não foi possível abrir o recibo. Tenta outra vez.'.tr)));
      }
    } finally {
      if (mounted) setState(() => _aAbrir = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _recibo;
    if (r == null) return const SizedBox.shrink();
    return Card(
      key: const Key('recibo_do_servico'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        leading: const Icon(Icons.receipt_long, color: AppColors.primary),
        title: Text('O teu recibo chegou'.tr,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(r.anexadoEm == null
            ? 'Passado pelo profissional.'.tr
            : 'Passado pelo profissional a {0}.'
                .trArgs([ReciboClientePendente.dataCurta(r.anexadoEm!)])),
        trailing: _aAbrir
            ? const SizedBox(
                width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : TextButton(
                key: const Key('ver_recibo'),
                onPressed: _abrir,
                child: Text('Ver recibo'.tr),
              ),
      ),
    );
  }
}
