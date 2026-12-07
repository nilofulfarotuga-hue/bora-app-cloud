import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/cartao_presente.dart';
import '../../services/cartao_presente_service.dart';
import '../../services/destino_pendente.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_primary_button.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../client_login_screen.dart';

bool _temContaReal() {
  try {
    final u = Supabase.instance.client.auth.currentUser;
    return u != null && (u.email ?? '').toLowerCase() != 'guest@bora.com';
  } catch (_) {
    return false;
  }
}

/// Usar um cartão-presente (nota-90 · B14, 05/12/2026).
///
/// Chega-se aqui pelo link (`/#/cartao/<código>`) ou por "Tenho um código".
/// Precisa de conta: sem sessão pede para entrar e volta aqui a seguir.
/// ⚠️ Dinheiro: o crédito é feito pelo servidor, UMA vez por cartão; a app só
/// pede e mostra a resposta. Os erros aparecem dentro do ecrã.
class CartaoPresenteResgatarScreen extends StatefulWidget {
  const CartaoPresenteResgatarScreen({
    super.key,
    this.codigoInicial,
    this.servico,
    this.temConta,
    this.entrar,
  });

  /// O código que veio no link (ou `null` para o cliente o escrever).
  final String? codigoInicial;

  /// Só para testes.
  final CartaoPresenteService? servico;
  final bool Function()? temConta;
  final Future<bool> Function()? entrar;

  /// Prefixo da rota do link público. URL CANÓNICA — não renomear: está nos
  /// links já enviados (`cartao_presente_link_base_url`).
  static const String prefixo = '/cartao/';

  @override
  State<CartaoPresenteResgatarScreen> createState() =>
      _CartaoPresenteResgatarScreenState();
}

class _CartaoPresenteResgatarScreenState
    extends State<CartaoPresenteResgatarScreen> {
  final TextEditingController _campo = TextEditingController();

  late bool _comConta;
  String _codigo = '';
  CartaoPresenteVisto? _visto;
  bool _aLer = false;
  bool _aResgatar = false;
  int? _creditadoCents;
  String? _erro;

  CartaoPresenteService get _servico =>
      widget.servico ?? CartaoPresenteService.instance;

  @override
  void initState() {
    super.initState();
    _comConta = (widget.temConta ?? _temContaReal)();
    _codigo = CartaoPresenteService.codigoDe(widget.codigoInicial ?? '');
    _campo.text = _codigo;
    if (_comConta && _codigo.isNotEmpty) unawaited(_ver());
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final navegador = Navigator.of(context);
    if (_codigo.isNotEmpty) {
      await DestinoPendente.guardar('cartao', _codigo);
    }
    if (!mounted) return;
    final entrou = widget.entrar != null
        ? await widget.entrar!()
        : await navegador.push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
            ),
          );
    if (!mounted || entrou != true) return;
    await DestinoPendente.limpar();
    if (!mounted) return;
    setState(() => _comConta = (widget.temConta ?? _temContaReal)());
    if (_comConta && _codigo.isNotEmpty) unawaited(_ver());
  }

  Future<void> _ver() async {
    final codigo = CartaoPresenteService.codigoDe(_campo.text);
    if (codigo.length < 8) {
      setState(() => _erro =
          'Escreve o código do cartão-presente ou cola o link que recebeste.'
              .tr);
      return;
    }
    // Sem `FocusScope.of(context)`: isto também corre a partir do initState.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _codigo = codigo;
      _aLer = true;
      _erro = null;
      _visto = null;
    });
    try {
      final v = await _servico.ver(codigo);
      if (!mounted) return;
      setState(() => _visto = v);
    } on CartaoPresenteErro catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _aLer = false);
    }
  }

  Future<void> _resgatar() async {
    if (_aResgatar) return;
    setState(() {
      _aResgatar = true;
      _erro = null;
    });
    try {
      final cents = await _servico.resgatar(_codigo);
      if (!mounted) return;
      setState(() => _creditadoCents = cents);
    } on CartaoPresenteErro catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _aResgatar = false);
    }
  }

  static String _dia(DateTime d) {
    final l = horaLisboa(d);
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(l.day)}/${dd(l.month)}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Usar um cartão-presente'.tr),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: _corpo(),
        ),
      ),
    );
  }

  List<Widget> _corpo() {
    if (_creditadoCents != null) return _sucesso(_creditadoCents!);
    if (!_comConta) return _semConta();
    final visto = _visto;
    return [
      if (visto == null) ...[
        Text(
          'Escreve o código ou cola o link que recebeste.'.tr,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Spacing.md),
        TextField(
          key: const Key('cartao_codigo'),
          controller: _campo,
          enabled: !_aLer,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: 'Código do cartão-presente'.tr,
            isDense: true,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(context.tema.raioMd)),
          ),
          onSubmitted: (_) => _ver(),
        ),
        const SizedBox(height: Spacing.lg),
      ] else ...[
        _cartao(visto),
        const SizedBox(height: Spacing.lg),
      ],
      if (_erro != null) ...[
        Container(
          key: const Key('cartao_resgatar_erro'),
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(
            color: context.tema.erro.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(color: context.tema.erro.withValues(alpha: 0.4)),
          ),
          child: Text(_erro!,
              style: TextStyle(color: context.tema.erro, fontSize: 13)),
        ),
        const SizedBox(height: Spacing.lg),
      ],
      if (visto == null)
        BoraPrimaryButton(
          key: const Key('cartao_ver'),
          label: 'Ver o cartão'.tr,
          loading: _aLer,
          onPressed: _ver,
        )
      else if (visto.podeResgatar)
        BoraPrimaryButton(
          key: const Key('cartao_resgatar'),
          label: 'Juntar {0} à minha Carteira'
              .trArgs([eurCents(visto.valorCents)]),
          loading: _aResgatar,
          onPressed: _resgatar,
        )
      else
        Text(
          CartaoPresenteService.mensagemDeErro(visto.motivo ?? '', {
            'resgatado_por_mim': visto.resgatadoPorMim,
          }),
          key: const Key('cartao_nao_pode'),
          style: TextStyle(
              fontWeight: FontWeight.w600, color: context.tema.texto),
        ),
    ];
  }

  Widget _cartao(CartaoPresenteVisto v) {
    final de = (v.de ?? '').trim();
    final mensagem = (v.mensagem ?? '').trim();
    return Container(
      key: const Key('cartao_visto'),
      padding: const EdgeInsets.all(Spacing.xl),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(context.tema.raioXl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.card_giftcard,
              color: context.tema.sobreMarca, size: 32),
          const SizedBox(height: Spacing.md),
          Text(
            de.isEmpty
                ? 'Cartão-presente Bora'.tr
                : 'Cartão-presente de {0}'.trArgs([de]),
            style:
                TextStyle(color: context.tema.sobreMarca, fontSize: 14),
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            eurCents(v.valorCents),
            style: TextStyle(
                color: context.tema.sobreMarca,
                fontSize: 36,
                fontWeight: FontWeight.w800),
          ),
          if (mensagem.isNotEmpty) ...[
            const SizedBox(height: Spacing.md),
            Text(
              mensagem,
              style: TextStyle(
                  color: context.tema.sobreMarca,
                  fontSize: 15,
                  fontStyle: FontStyle.italic),
            ),
          ],
          if (v.expiraEm != null) ...[
            const SizedBox(height: Spacing.md),
            Text(
              'Válido até {0}'.trArgs([_dia(v.expiraEm!)]),
              style: TextStyle(
                  color: context.tema.sobreMarca, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _semConta() => [
        const SizedBox(height: Spacing.xxl),
        Icon(Icons.card_giftcard, size: 56, color: context.tema.marcaTexto),
        const SizedBox(height: Spacing.md),
        Text(
          'Tens um cartão-presente Bora à tua espera.'.tr,
          key: const Key('cartao_sem_conta'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Spacing.sm),
        Text(
          'Entra na tua conta, ou cria uma, para juntares o valor à tua Carteira Bora.'
              .tr,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.xl),
        BoraPrimaryButton(
          key: const Key('cartao_entrar'),
          label: 'Entrar ou criar conta'.tr,
          onPressed: _entrar,
        ),
      ];

  List<Widget> _sucesso(int cents) => [
        const SizedBox(height: Spacing.xxl),
        Icon(Icons.check_circle, size: 64, color: context.tema.sucesso),
        const SizedBox(height: Spacing.md),
        Text(
          '{0} na tua Carteira Bora'.trArgs([eurCents(cents)]),
          key: const Key('cartao_resgatado'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: Spacing.sm),
        Text(
          'Podes usar este saldo para pagar os teus pedidos na Bora. Não dá para o levantar em dinheiro.'
              .tr,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.xl),
        BoraPrimaryButton(
          key: const Key('cartao_fechar'),
          label: 'Fechar'.tr,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ];
}
