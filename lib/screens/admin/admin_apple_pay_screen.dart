// Painel admin (PT-BR) — "Apple Pay".
// nota-90 b1 (06/12/2026, pedido da Claude.ai com o "autorizo" do Danilo).
//
// Liga e desliga o botão Apple Pay na folha do cartão do iPhone
// (`platform_settings.feature_apple_pay`, nasce DESLIGADO) e mostra o estado de
// cada peça: interruptor, última mudança, Merchant ID e o que falta fora da app.
// Não mexe em preços nem comissões: o Apple Pay paga o mesmo PaymentIntent
// (pedido de cobrança do Stripe) que o cartão.
//
// Termos técnicos explicados entre parênteses, como manda o painel admin.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/ios_launch_flags.dart' show kAppleMerchantId;
import '../../services/interruptores_app.dart';
import '../../utils/hora_lisboa.dart';
import '_admin_rpc_errors.dart';

/// Lê o valor do interruptor como vem de `admin_list_settings` (jsonb: `true`,
/// `"true"` ou texto). Qualquer outra coisa conta como desligado. Função pura.
bool applePayLigadoDe(Object? valor) {
  if (valor is bool) return valor;
  return '$valor'.replaceAll('"', '').trim().toLowerCase() == 'true';
}

class AdminApplePayScreen extends StatefulWidget {
  const AdminApplePayScreen({super.key});

  static const String settingKey = InterruptoresApp.applePay;

  @override
  State<AdminApplePayScreen> createState() => _AdminApplePayScreenState();
}

class _AdminApplePayScreenState extends State<AdminApplePayScreen> {
  bool _loading = true;
  bool _aGuardar = false;
  String? _erro;
  bool _existe = false;
  bool _ligado = false;
  String? _mudadoEm;

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final res = await _sb.rpc('admin_list_settings');
      _existe = false;
      if (res is List) {
        for (final s in res) {
          final m = (s as Map).cast<String, dynamic>();
          if (m['key'] == AdminApplePayScreen.settingKey) {
            _existe = true;
            _ligado = applePayLigadoDe(m['value']);
            _mudadoEm = m['updated_at']?.toString();
          }
        }
      }
    } catch (e) {
      _erro = 'Não deu para ler o interruptor: ${humanizeAdminRpcError(e)}';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _mudar(bool ligar) async {
    if (ligar == _ligado) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ligar ? 'Ligar o Apple Pay?' : 'Desligar o Apple Pay?'),
        content: Text(ligar
            ? 'No pagamento seguinte, quem paga com cartão no iPhone passa a ver o botão Apple Pay na folha do cartão (versões com o Apple Pay; as antigas não mudam).\n\nAntes de ligar, confirme que o certificado Apple Pay (Payment Processing Certificate) está no Stripe, na conta onde entram os pagamentos. Sem ele o botão aparece mas o pagamento falha.\n\nNenhum preço muda.'
            : 'O botão Apple Pay deixa de aparecer no pagamento seguinte. Cartão, MB Way e dinheiro continuam iguais.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ligar ? 'Ligar' : 'Desligar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _aGuardar = true);
    try {
      await _sb.rpc('admin_update_setting', params: {
        'p_key': AdminApplePayScreen.settingKey,
        'p_value': ligar,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ligar
              ? 'Apple Pay LIGADO. Vale no próximo pagamento com cartão no iPhone.'
              : 'Apple Pay DESLIGADO.')));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não guardou: ${humanizeAdminRpcError(e)}')));
    } finally {
      if (mounted) setState(() => _aGuardar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Apple Pay'),
        actions: [
          IconButton(onPressed: _loading ? null : _carregar, icon: const Icon(Icons.refresh), tooltip: 'Recarregar'),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                padding: const EdgeInsets.all(Spacing.md),
                children: [
                  if (_erro != null) _aviso(_erro!, cor: Colors.red.shade700),
                  _cartaoInterruptor(),
                  const SizedBox(height: Spacing.md),
                  _cartaoEstado(),
                ],
              ),
            ),
    );
  }

  Widget _cartao({required String titulo, required List<Widget> filhos}) => Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(Radii.md),
          boxShadow: AppColors.shadowCard,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: Spacing.sm),
            ...filhos,
          ],
        ),
      );

  Widget _aviso(String texto, {Color? cor}) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text(texto, style: TextStyle(fontSize: 12, color: cor ?? AppColors.textSecondary)),
      );

  Widget _cartaoInterruptor() {
    return _cartao(titulo: 'Interruptor — botão Apple Pay no iPhone', filhos: [
      if (!_existe)
        _aviso(
            'A chave feature_apple_pay ainda não existe em platform_settings (migração por aplicar). A app trata como DESLIGADO.',
            cor: Colors.orange.shade800),
      SwitchListTile(
        key: const Key('admin_apple_pay_interruptor'),
        contentPadding: EdgeInsets.zero,
        title: Text(_ligado ? 'LIGADO' : 'DESLIGADO',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: _ligado ? AppColors.primary : AppColors.textSecondary)),
        subtitle: const Text(
            'Ligado: o botão Apple Pay aparece na folha do cartão (PaymentSheet do Stripe) do iPhone. Android e site não mudam.',
            style: TextStyle(fontSize: 12)),
        value: _ligado,
        onChanged: (_aGuardar || !_existe) ? null : _mudar,
      ),
      if (_mudadoEm != null) _aviso('Última mudança: ${dataHoraLisboa(_mudadoEm)} (hora de Lisboa).'),
    ]);
  }

  Widget _cartaoEstado() {
    Widget linha(IconData icone, Color cor, String texto) => Padding(
          padding: const EdgeInsets.only(bottom: Spacing.xs),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icone, size: 18, color: cor),
            const SizedBox(width: Spacing.sm),
            Expanded(child: Text(texto, style: const TextStyle(fontSize: 13))),
          ]),
        );
    const ok = Icons.check_circle;
    const espera = Icons.schedule;
    return _cartao(titulo: 'Estado das peças', filhos: [
      linha(ok, AppColors.primary,
          'Merchant ID (identificador de comerciante da Apple): $kAppleMerchantId — criado e ligado no App ID pt.boraapp.bora.'),
      linha(ok, AppColors.primary,
          'App iPhone: pede a permissão Apple Pay (entitlement) e usa este Merchant ID a partir da versão publicada a 06/12/2026.'),
      linha(espera, Colors.orange.shade800,
          'Certificado Apple Pay no Stripe: tratado fora da app. Tem de estar na conta Stripe onde entram os pagamentos com cartão (ver "Stripe — duas contas").'),
      linha(_ligado ? ok : espera, _ligado ? AppColors.primary : Colors.orange.shade800,
          _ligado ? 'Interruptor ligado: o botão está à vista dos clientes.' : 'Interruptor desligado: ninguém vê o botão ainda.'),
      const SizedBox(height: Spacing.xs),
      _aviso('Os pagamentos com Apple Pay aparecem em "Pagamentos/Cartões" como pagamentos com cartão (o Stripe regista-os assim) e os estornos fazem-se lá.'),
    ]);
  }

}
