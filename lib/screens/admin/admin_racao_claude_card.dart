// 29/11/2026 (missão economia-api-2026-11-29, B5): cartão "Ração de hoje" do crédito do Claude no
// /admin/motores. Mostra o saldo, a ração de hoje, o gasto de hoje por robô e os dias até o próximo
// crédito, e deixa o Danilo mudar a ração. Model → Store → Screen: racao_claude_model.dart →
// RacaoClaudeStore → este cartão.
// 04/12/2026 (missão claude-mes-todo, B5): textos passados à regra de 04/12 (tudo pelo Claude, Haiku no
// automático, travão por hora) e o gasto por robô com o modelo usado.

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../models/racao_claude_model.dart';
import '../../stores/racao_claude_store.dart';
import '_admin_rpc_errors.dart';

String _usd(double v) => 'US\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';

class CartaoRacaoClaude extends StatefulWidget {
  const CartaoRacaoClaude({super.key, this.store});

  /// Só para testes; em produção fica nulo e usa o Supabase.
  final RacaoClaudeStore? store;

  @override
  State<CartaoRacaoClaude> createState() => _CartaoRacaoClaudeState();
}

class _CartaoRacaoClaudeState extends State<CartaoRacaoClaude> {
  late final RacaoClaudeStore _store = widget.store ?? RacaoClaudeStore();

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

  Widget _kv(String k, String v) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: const TextStyle(fontSize: 11, color: AppColors.textSubtle)),
            Text(v, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ],
        ),
      );

  Future<void> _mudar(RacaoClaude r) async {
    final valor = TextEditingController(text: r.automatica ? '' : r.racaoFixaUsd!.toStringAsFixed(2).replaceAll('.', ','));
    final reserva = TextEditingController(text: r.reservaClientesPct.toStringAsFixed(0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mudar a ração do Claude'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'Ração = quanto o Claude pode gastar por dia. Deixe vazio para a automática '
            '(saldo ÷ dias até o próximo crédito: hoje ${_usd(r.racaoAutomaticaUsd)}). '
            'Passada a ração, o automático (Hermes, torre, agentes) fica todo no Haiku e o robô do Jai desce do Opus ao '
            'Sonnet; clientes e a conversa com você nunca param enquanto houver saldo.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Ração por dia (US\$) — vazio = automática'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: reserva,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Fatia guardada para os clientes (%)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final txt = valor.text.trim().replaceAll(',', '.');
    final usd = txt.isEmpty ? null : double.tryParse(txt);
    final pct = double.tryParse(reserva.text.trim().replaceAll(',', '.'));
    if ((txt.isNotEmpty && (usd == null || usd < 0)) || pct == null || pct < 0 || pct > 100) {
      messenger.showSnackBar(const SnackBar(content: Text('Valor inválido.')));
      return;
    }
    try {
      await _store.gravar(racaoDiaUsd: usd, reservaClientesPct: pct);
      messenger.showSnackBar(SnackBar(
          content: Text(usd == null ? 'Ração automática ligada.' : 'Ração fixa em ${_usd(usd)} por dia.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${humanizeAdminRpcError(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final r = _store.racao;
        final cabecalho = Row(children: [
          const Icon(Icons.savings_outlined, color: AppColors.primary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Ração de hoje (regra de 04/12: tudo pelo Claude, Haiku no automático)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          if (_store.carregando || _store.gravando)
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _store.carregar),
          if (r != null)
            IconButton(
              tooltip: 'Mudar a ração',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _store.gravando ? null : () => _mudar(r),
            ),
        ]);
        final Widget corpo;
        if (_store.erro != null && r == null) {
          corpo = Text('Erro ao ler: ${humanizeAdminRpcError(_store.erro!)}',
              style: const TextStyle(fontSize: 13, color: AppColors.error));
        } else if (r == null) {
          corpo = const Text('Carregando…', style: TextStyle(color: AppColors.textSubtle));
        } else {
          final internos = r.porRoboHoje.where((g) => g.internoForaDoHaiku).toList();
          final passada = r.gastoHojeUsd >= r.racaoHojeUsd;
          corpo = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 18, runSpacing: 8, children: [
              _kv('Saldo (crédito lido − gasto desde a leitura)', _usd(r.saldoUsd)),
              _kv(r.automatica ? 'Ração de hoje (automática)' : 'Ração de hoje (fixada no painel)', _usd(r.racaoHojeUsd)),
              _kv('Gasto de hoje no Claude', _usd(r.gastoHojeUsd)),
              _kv('Sobra hoje (passa para amanhã)', _usd(r.sobraHojeUsd < 0 ? 0 : r.sobraHojeUsd)),
              _kv('Dias até o próximo crédito', '${r.diasAteProximo} d'),
              _kv('Fatia guardada para os clientes', '${r.reservaClientesPct.toStringAsFixed(0)} % · Jai até ${_usd(r.limiteJaiUsd)}'),
              _kv('Travão por hora (limite do automático)', 'US\$ 1,00 ou 40 chamadas Sonnet por hora'),
            ]),
            const SizedBox(height: 8),
            Text(
              passada
                  ? 'Ração de hoje passada: o automático (Hermes, torre, agentes) fica todo no Haiku até amanhã; '
                      'clientes e a conversa com você continuam no Sonnet enquanto houver saldo.'
                  : 'Dentro da ração. Clientes e a conversa com você: Sonnet. Automático (rondas, torre, fiscal, '
                      'agentes, radares, Dipsy): Haiku, e só sobe ao Sonnet se o Haiku falhar 2 vezes no mesmo pedido.',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: passada ? context.tema.nota : AppColors.primary),
            ),
            const SizedBox(height: 4),
            const Text(
              'Travão por hora: se o automático passar de US\$ 1,00 numa hora (ou 40 chamadas Sonnet), o resto da hora '
              'fica no Haiku e chega uma linha no seu Telegram (no máximo uma por hora). O Hermes nunca para. '
              'Motores grátis só se o saldo da API (o crédito da Anthropic) chegar a zero.',
              style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
            ),
            if (internos.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                  'Atenção: ${internos.length} robô(s) do automático usaram Sonnet ou Opus hoje (o Haiku falhou 2 vezes) '
                  '— ver lista abaixo.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.tema.nota)),
            ],
            const SizedBox(height: 10),
            const Text('Gasto de hoje por robô e modelo (dia de Lisboa)', style: TextStyle(fontWeight: FontWeight.w600)),
            if (r.porRoboHoje.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('Nenhuma chamada ao Claude hoje.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle)),
              ),
            ...r.porRoboHoje.map((g) => Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                      '${g.robo} · ${GastoRoboHoje.rotuloModelo(g.modelo)} (${GastoRoboHoje.rotuloClasse(g.classe)}): '
                      '${_usd(g.usd)} · ${g.chamadas} chamadas',
                      style: TextStyle(fontSize: 13, color: g.internoForaDoHaiku ? context.tema.nota : null)),
                )),
          ]);
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              cabecalho,
              const SizedBox(height: 8),
              corpo,
            ]),
          ),
        );
      },
    );
  }
}
