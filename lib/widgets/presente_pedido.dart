import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';
import '../services/interruptores_app.dart';
import '../services/presente_service.dart';
import '../utils/origem_partilha.dart';
import '../config/bora_tema.dart';

/// "É um presente" — o cartão do ecrã de pagamento (nota-90 · B14).
///
/// Só aparece em pedidos de restaurantes e lojas e só com o interruptor
/// `feature_enviar_presente` ligado. Desligado não desenha nada (nem espaço).
///
/// O que o cliente escreve fica em [PresenteService] como pendente; quem cria
/// o pedido chama `gravarPendenteEmSegundoPlano(orderId)` quando há id real.
/// Não muda o preço e nunca trava o pagamento por causa do servidor.
class PresenteCheckoutCartao extends StatefulWidget {
  const PresenteCheckoutCartao({
    super.key,
    required this.serviceType,
    this.servico,
    this.diasAteApagar,
  });

  final OrderServiceType serviceType;

  /// Só para testes.
  final PresenteService? servico;

  /// Só para testes: dias até os dados de quem recebe serem apagados.
  final int? diasAteApagar;

  @override
  State<PresenteCheckoutCartao> createState() => _PresenteCheckoutCartaoState();
}

class _PresenteCheckoutCartaoState extends State<PresenteCheckoutCartao> {
  final TextEditingController _nome = TextEditingController();
  final TextEditingController _telefone = TextEditingController();
  final TextEditingController _mensagem = TextEditingController();

  bool _visivel = false;
  bool _marcado = false;
  int _dias = 7;

  PresenteService get _servico => widget.servico ?? PresenteService.instance;

  @override
  void initState() {
    super.initState();
    if (PresenteService.aplica(widget.serviceType)) unawaited(_carregar());
  }

  Future<void> _carregar() async {
    final servico = _servico;
    final ligado = await servico.ligado();
    if (!ligado || !mounted) return;
    final dias = widget.diasAteApagar ??
        await InterruptoresApp.instance
            .inteiro(InterruptoresApp.presenteApagarDias);
    if (!mounted) return;
    setState(() {
      _visivel = true;
      if (dias > 0) _dias = dias;
    });
    _registar();
  }

  DadosPresente get _dados => DadosPresente(
        nome: _nome.text,
        telefone: _telefone.text,
        mensagem: _mensagem.text,
      );

  void _registar() =>
      _servico.definirPendente(this, marcado: _marcado, dados: _dados);

  void _marcar(bool v) {
    setState(() => _marcado = v);
    _registar();
  }

  void _mudou(String _) {
    setState(() {});
    _registar();
  }

  @override
  void dispose() {
    _servico.largarPendente(this);
    _nome.dispose();
    _telefone.dispose();
    _mensagem.dispose();
    super.dispose();
  }

  InputDecoration _campo(String rotulo, {String? erro, String? ajuda}) =>
      InputDecoration(
        labelText: rotulo,
        errorText: erro,
        helperText: ajuda,
        helperMaxLines: 3,
        errorMaxLines: 3,
        isDense: true,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.md)),
      );

  @override
  Widget build(BuildContext context) {
    if (!_visivel || !PresenteService.aplica(widget.serviceType)) {
      return const SizedBox.shrink();
    }
    final telefoneMau = _telefone.text.trim().isNotEmpty &&
        DadosPresente.telefoneNormalizado(_telefone.text) == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      child: Container(
        key: const Key('presente_cartao'),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(Radii.lg),
          boxShadow: AppColors.shadowCard,
        ),
        padding: const EdgeInsets.symmetric(
            horizontal: Spacing.lg, vertical: Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.card_giftcard, color: AppColors.primary),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'É um presente'.tr,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        'Quem recebe segue a entrega por um link, sem instalar nada.'
                            .tr,
                        style: TextStyle(
                            fontSize: 12, color: context.tema.textoSecundario),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const Key('presente_interruptor'),
                  value: _marcado,
                  activeThumbColor: AppColors.primary,
                  onChanged: _marcar,
                ),
              ],
            ),
            if (_marcado) ...[
              const SizedBox(height: Spacing.md),
              TextField(
                key: const Key('presente_nome'),
                controller: _nome,
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                onChanged: _mudou,
                decoration: _campo('Nome de quem recebe'.tr).copyWith(
                  counterText: '',
                ),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                key: const Key('presente_telefone'),
                controller: _telefone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                  LengthLimitingTextInputFormatter(18),
                ],
                onChanged: _mudou,
                decoration: _campo(
                  'Telemóvel de quem recebe'.tr,
                  erro: telefoneMau
                      ? 'Confere o número: 9 dígitos, sem espaços a mais.'.tr
                      : null,
                  ajuda:
                      'Só o estafeta desta entrega o vê. Apagamos este número {0} dias depois da entrega.'
                          .trArgs(['$_dias']),
                ),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                key: const Key('presente_mensagem'),
                controller: _mensagem,
                maxLength: DadosPresente.mensagemMaxima,
                maxLines: 2,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                onChanged: _mudou,
                decoration: _campo('Mensagem (opcional)'.tr),
              ),
              Text(
                'Depois de pagares, partilhas o link com quem recebe. É lá que aparece o código para dar ao estafeta.'
                    .tr,
                style: TextStyle(
                    fontSize: 12, color: context.tema.textoSecundario),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// O cartão do presente no ecrã de seguimento do comprador: partilhar o link
/// com quem recebe, ou "Tentar de novo" se os dados não ficaram guardados.
/// Pedido que não é presente (ou interruptor desligado) não desenha nada.
class PresenteDoPedidoCartao extends StatefulWidget {
  const PresenteDoPedidoCartao({
    super.key,
    required this.order,
    this.servico,
    this.partilhar,
  });

  final OrderModel order;

  /// Só para testes.
  final PresenteService? servico;

  /// Só para testes: em vez da folha de partilha do telemóvel.
  final Future<void> Function(String texto)? partilhar;

  @override
  State<PresenteDoPedidoCartao> createState() => _PresenteDoPedidoCartaoState();
}

class _PresenteDoPedidoCartaoState extends State<PresenteDoPedidoCartao> {
  PresenteDoPedido? _presente;
  bool _ligado = false;
  bool _aTentar = false;

  PresenteService get _servico => widget.servico ?? PresenteService.instance;

  @override
  void initState() {
    super.initState();
    _servico.addListener(_mudou);
    if (PresenteService.aplica(widget.order.serviceType)) unawaited(_ler());
  }

  @override
  void dispose() {
    _servico.removeListener(_mudou);
    super.dispose();
  }

  void _mudou() {
    if (!mounted) return;
    // Acabou de ficar guardado em segundo plano: ir buscar o link.
    if (_presente == null && _servico.porGravarDe(widget.order.id) == null) {
      unawaited(_ler());
    }
    setState(() {});
  }

  Future<void> _ler() async {
    final servico = _servico;
    final ligado = await servico.ligado();
    if (!ligado || !mounted) return;
    final p = await servico.meu(widget.order.id);
    if (!mounted) return;
    setState(() {
      _ligado = true;
      _presente = p;
    });
  }

  Future<void> _tentarDeNovo() async {
    if (_aTentar) return;
    setState(() => _aTentar = true);
    await _servico.tentarDeNovo(widget.order.id);
    if (!mounted) return;
    setState(() => _aTentar = false);
  }

  Future<void> _partilhar(PresenteDoPedido p) async {
    final texto = PresenteService.textoDePartilha(p);
    try {
      if (widget.partilhar != null) {
        await widget.partilhar!(texto);
      } else {
        await Share.share(texto,
            sharePositionOrigin: origemDaPartilha(context));
      }
    } catch (e) {
      debugPrint('[presente] partilha falhou: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final porGravar = _servico.porGravarDe(widget.order.id);
    if (porGravar != null) {
      return _Moldura(
        chave: const Key('presente_por_gravar'),
        icone: Icons.error_outline,
        cor: AppColors.error,
        titulo: 'O presente não ficou guardado'.tr,
        texto: PresenteService.mensagemDeErro(porGravar.erro),
        acao: porGravar.podeRepetir
            ? TextButton(
                key: const Key('presente_tentar_de_novo'),
                onPressed: _aTentar ? null : _tentarDeNovo,
                child: Text(_aTentar ? 'A tentar…'.tr : 'Tentar de novo'.tr),
              )
            : null,
      );
    }
    final p = _presente;
    if (!_ligado || p == null || p.apagado || p.url.isEmpty) {
      return const SizedBox.shrink();
    }
    final terminado = widget.order.status == OrderStatus.delivered ||
        widget.order.status == OrderStatus.rejected ||
        widget.order.status == OrderStatus.cancelled;
    return _Moldura(
      chave: const Key('presente_do_pedido'),
      icone: Icons.card_giftcard,
      cor: AppColors.primary,
      titulo: 'Presente para {0}'.trArgs([p.nome]),
      texto: terminado
          ? 'Este pedido já terminou.'.tr
          : 'Envia o link a quem vai receber: mostra o estado da entrega e o código para dar ao estafeta.'
              .tr,
      acao: terminado
          ? null
          : FilledButton.icon(
              key: const Key('presente_partilhar'),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.textOnPrimary),
              onPressed: () => _partilhar(p),
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text('Partilhar o link'.tr),
            ),
    );
  }
}

class _Moldura extends StatelessWidget {
  const _Moldura({
    required this.chave,
    required this.icone,
    required this.cor,
    required this.titulo,
    required this.texto,
    this.acao,
  });

  final Key chave;
  final IconData icone;
  final Color cor;
  final String titulo;
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: chave,
      margin: const EdgeInsets.only(bottom: Spacing.md),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 20, color: cor),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  titulo,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            texto,
            style:
                const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          if (acao != null) ...[
            const SizedBox(height: Spacing.sm),
            acao!,
          ],
        ],
      ),
    );
  }
}

/// A linha que o estafeta DESTE pedido vê enquanto o leva: é um presente, o
/// nome de quem recebe e o telemóvel (toca para ligar). O servidor só responde
/// ao estafeta atribuído e só com a entrega em curso; fora disso não desenha.
class PresenteLinhaEstafeta extends StatefulWidget {
  const PresenteLinhaEstafeta({
    super.key,
    required this.orderId,
    required this.status,
    this.servico,
    this.ligar,
  });

  final String orderId;

  /// Muda quando o pedido avança: volta a perguntar ao servidor.
  final OrderStatus status;

  /// Só para testes.
  final PresenteService? servico;
  final Future<void> Function(String telefone)? ligar;

  @override
  State<PresenteLinhaEstafeta> createState() => _PresenteLinhaEstafetaState();
}

class _PresenteLinhaEstafetaState extends State<PresenteLinhaEstafeta> {
  PresenteParaEstafeta? _presente;

  PresenteService get _servico => widget.servico ?? PresenteService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  @override
  void didUpdateWidget(PresenteLinhaEstafeta antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.orderId != widget.orderId || antigo.status != widget.status) {
      unawaited(_ler());
    }
  }

  Future<void> _ler() async {
    final servico = _servico;
    final pedido = widget.orderId;
    if (!await servico.ligado()) return;
    final p = await servico.paraEstafeta(pedido);
    if (!mounted || pedido != widget.orderId) return;
    setState(() => _presente = p);
  }

  Future<void> _ligar(String telefone) async {
    try {
      if (widget.ligar != null) {
        await widget.ligar!(telefone);
      } else {
        await launchUrl(Uri(scheme: 'tel', path: telefone));
      }
    } catch (e) {
      debugPrint('[presente] ligar falhou: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _presente;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm),
      child: Container(
        key: const Key('presente_linha_estafeta'),
        width: double.infinity,
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.card_giftcard, size: 18, color: AppColors.primary),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'É um presente. Entrega a {0} e pede-lhe o código.'
                        .trArgs([p.nome]),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  if (p.telefone.isNotEmpty)
                    InkWell(
                      key: const Key('presente_ligar'),
                      onTap: () => _ligar(p.telefone),
                      child: Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: Spacing.xs),
                        child: Text(
                          'Ligar a quem recebe: {0}'.trArgs([p.telefone]),
                          style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.primaryDark,
                              decoration: TextDecoration.underline),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
