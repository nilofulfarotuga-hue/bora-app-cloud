import 'package:flutter/material.dart';
import '../services/wallet_service.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/skeleton_lista.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/pay_debt_modal.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';
import '../utils/hora_lisboa.dart';
import '../config/bora_tema.dart';

/// Wallet History — lista de transactions do utilizador (saldo livre + tokens).
class WalletHistoryScreen extends StatefulWidget {
  const WalletHistoryScreen({super.key, this.highlightOrderId});

  /// T2.4: when provided, the wallet transactions list highlights txs related
  /// to this order (top-pinned + filter button).
  final String? highlightOrderId;

  @override
  State<WalletHistoryScreen> createState() => _WalletHistoryScreenState();
}

class _WalletHistoryScreenState extends State<WalletHistoryScreen> {
  WalletBalance? _balance;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final b = await WalletService.instance.getBalance();
      if (mounted) setState(() => _balance = b);
    } catch (e) {
      if (mounted) {
        setState(() =>
            _error = 'Não foi possível carregar o saldo. Tenta de novo.'.tr);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Saldo Bora'.tr),
      floatingActionButton: const BoraSupportFab(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const SkeletonLista(comFoto: false)
            : _error != null
                ? ListView(children: [
                    const SizedBox(height: 80),
                    Center(child: Text(_error!, style: TextStyle(color: context.tema.erro))),
                  ])
                : _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final b = _balance!;
    final isNeg = b.isNegative;
    final isBlocked = b.isBlocked;
    final cardColor = isNeg ? context.tema.erroFundo : context.tema.sucessoFundo;
    final iconColor = isNeg ? context.tema.erroTexto : context.tema.sucessoVivo;
    final subtitle = isBlocked
        ? 'BLOQUEADO — regulariza para fazeres pedidos'.tr
        : (isNeg
            ? 'Saldo devedor — descontado na próxima compra'.tr
            : 'Livre, nunca expira');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Card saldo livre (Sessão 3B: vermelho se negativo)
        Card(
          color: cardColor,
          child: ListTile(
            leading: Icon(Icons.account_balance_wallet, color: iconColor),
            title: Text('Saldo Bora'.tr),
            subtitle: Text(subtitle,
                style: TextStyle(
                  color: isNeg ? context.tema.erroForte : null,
                  fontWeight: isBlocked ? FontWeight.w700 : null,
                )),
            trailing: Text(b.freeFormatted,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isNeg ? context.tema.erroTexto : null)),
          ),
        ),
        // BUG #1 frontend (§54 / 2026-05-12) — botão "Pagar dívida agora" + guard Stripe €0.50
        if (isNeg) ...[
          const SizedBox(height: 8),
          if (b.debtCents >= 50)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final paid = await showDialog<bool>(
                    context: context,
                    builder: (_) => PayDebtModal(debtCents: b.debtCents),
                  );
                  if (paid == true && mounted) {
                    await _load();
                  }
                },
                icon: const Icon(Icons.payment),
                label: Text('Pagar dívida agora ({0} €)'.trArgs([(b.debtCents / 100).toStringAsFixed(2).replaceAll('.', ',')])),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.acao,
                  foregroundColor: context.tema.sobreAcao,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'Dívida menor que €0.50 — será cobrada no próximo pedido.'.tr,
                style: TextStyle(fontSize: 12, color: context.tema.erroTexto, fontStyle: FontStyle.italic),
                textAlign: TextAlign.center,
              ),
            ),
        ],
        const SizedBox(height: 8),
        // Card tokens
        Card(
          color: context.tema.ouroFundo,
          child: ListTile(
            leading: Icon(Icons.toll, color: context.tema.ouro),
            title: Text('Tokens'.tr),
            subtitle: Text('Até 50% desconto no checkout · ≈{0} €'.trArgs([(b.tokensValueCents / 100).toStringAsFixed(2).replaceAll('.', ',')])),
            trailing: Text('${b.tokensBalance}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text('Histórico recente'.tr,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        if (b.lastTransactions.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text('Sem movimentos ainda.'.tr)),
          )
        else
          ...b.lastTransactions.map(_txTile),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Saldo não reembolsável em dinheiro.'.tr,
            style: TextStyle(fontSize: 11, color: context.tema.tintaLeve),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _txTile(WalletTx tx) {
    final color = tx.isCredit ? context.tema.sucessoVivo : context.tema.erroVivo;
    final sign = tx.isCredit ? '+' : '';
    // Sessão 3B: ícone distinto por kind (default: arrow up/down)
    IconData icon;
    Color iconCol = color;
    switch (tx.kind) {
      case 'settlement':
        icon = Icons.swap_horiz;
        iconCol = context.tema.textoSecundario;
        break;
      case 'forgive':
        icon = Icons.favorite;
        iconCol = context.tema.marca;
        break;
      case 'adjustment':
        icon = Icons.edit;
        iconCol = context.tema.aviso;
        break;
      case 'debit':
        icon = Icons.shopping_basket;
        iconCol = context.tema.erroTexto;
        break;
      case 'refund_credit_free':
      case 'refund_credit_tokens':
        icon = Icons.undo;
        iconCol = context.tema.sucessoTexto;
        break;
      case 'admin_grant':
      case 'gift_card': // nota-90 B14: cartão-presente resgatado
        icon = Icons.card_giftcard;
        iconCol = context.tema.sucessoVivo;
        break;
      case 'admin_revoke':
        icon = Icons.remove_circle_outline;
        iconCol = context.tema.erroTexto;
        break;
      case 'cashback':
        icon = Icons.savings;
        iconCol = context.tema.sucessoVivo;
        break;
      case 'referral':
        icon = Icons.group;
        iconCol = context.tema.info;
        break;
      // BUG #1 backend (§53) — taxa de cancelamento
      case 'cancel_fee_debit':
        icon = Icons.cancel_schedule_send;
        iconCol = context.tema.erroTexto;
        break;
      default:
        icon = tx.isCredit ? Icons.arrow_downward : Icons.arrow_upward;
    }
    final balanceLine = tx.balanceAfterCents != null
        ? '\nSaldo após: {0} €'.trArgs([(tx.balanceAfterCents! / 100).toStringAsFixed(2).replaceAll('.', ',')])
        : '';
    return ListTile(
      leading: Icon(icon, color: iconCol),
      title: Text(tx.kindLabel),
      subtitle: Text(
        '${tx.reason}\n${_fmtDate(tx.createdAt)}$balanceLine',
        maxLines: 4,
      ),
      isThreeLine: true,
      trailing: Text(
        '$sign${eur((tx.amountCents.abs() / 100))}',
        style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16),
      ),
    );
  }

  // app-15-11: hora de Lisboa (nunca a do telemóvel), "15/11 14:30".
  String _fmtDate(DateTime d) {
    final l = horaLisboa(d);
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(l.day)}/${dd(l.month)} ${dd(l.hour)}:${dd(l.minute)}';
  }
}
