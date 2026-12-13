/// ENTREGA SEMANAL (missão loja-semanal-terca-2026-12-13) — o cartão do
/// carrinho onde o cliente escolhe a terça e a janela (Manhã, Tarde, Noite)
/// ou a "Entrega rápida (até 1 hora)". Só aparece nas lojas que o servidor diz
/// serem semanais; nas outras não ocupa espaço nenhum.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/entrega_semanal.dart';
import '../stores/cart_store.dart';
import '../utils/euros.dart';

class EntregaSemanalNoCarrinho extends StatefulWidget {
  const EntregaSemanalNoCarrinho({super.key});

  @override
  State<EntregaSemanalNoCarrinho> createState() => _EntregaSemanalNoCarrinhoState();
}

class _EntregaSemanalNoCarrinhoState extends State<EntregaSemanalNoCarrinho> {
  bool _aMarcar = false;

  Future<void> _escolher(String lojaId, EscolhaSemanal e) async {
    if (_aMarcar) return;
    setState(() => _aMarcar = true);
    final erro = await EntregaSemanalEstado.instance.escolher(lojaId, e);
    if (!mounted) return;
    setState(() => _aMarcar = false);
    if (erro != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(EntregaSemanalEstado.mensagem(erro).tr)));
      if (erro == 'data_fora_do_prazo' || erro == 'janela_invalida' || erro == 'rapida_desligada') {
        await EntregaSemanalEstado.instance.verificarLoja(lojaId, forcar: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore>();
    // O carrinho avisa quando as opções/escolha mudam (ouve o estado).
    final estado = EntregaSemanalEstado.instance;
    final id = cart.vendorRestaurantId;
    if (id == null || !cart.entregaSemanal) return const SizedBox.shrink();
    final o = estado.opcoesDe(id)!;
    final esc = estado.escolhaDe(id);

    return Card(
      key: const Key('entrega_semanal_cartao'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: esc == null ? AppColors.primary : Colors.black12,
          width: esc == null ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.calendar_month_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Quando quer receber?'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              if (_aMarcar)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 4),
            Text(
              '{0} · entrega {1}'.trArgs([
                'Entrega à terça'.tr,
                eur(o.taxaEntrega),
              ]),
              style: const TextStyle(color: Colors.black54, fontSize: 13),
            ),
            if (o.corteTexto.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(o.corteTexto,
                    style: const TextStyle(color: Colors.black45, fontSize: 12)),
              ),
            for (final d in o.datas) ...[
              const SizedBox(height: 10),
              Text(_capital(d.rotulo),
                  key: Key('entrega_semanal_data_${d.data}'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final j in d.janelas)
                    ChoiceChip(
                      key: Key('entrega_semanal_${d.data}_${j.id}'),
                      label: Text('{0} ({1}–{2})'.trArgs([j.nome, j.inicio, j.fim])),
                      selected: esc != null && !esc.rapida && esc.data == d.data && esc.janelaId == j.id,
                      selectedColor: AppColors.primaryLight,
                      onSelected: _aMarcar
                          ? null
                          : (_) => _escolher(id, EscolhaSemanal.terca(data: d.data, janelaId: j.id)),
                    ),
                ],
              ),
            ],
            if (o.rapidaDisponivel) ...[
              const Divider(height: 24),
              InkWell(
                key: const Key('entrega_semanal_rapida'),
                borderRadius: BorderRadius.circular(10),
                onTap: _aMarcar ? null : () => _escolher(id, const EscolhaSemanal.rapida()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Icon(
                      esc?.rapida == true ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: esc?.rapida == true ? AppColors.primary : Colors.black38,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Entrega rápida (até 1 hora)'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text(eur(o.taxaRapida), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ],
            if (esc == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Escolha o dia e a hora da entrega.'.tr,
                    style: const TextStyle(color: AppColors.primary, fontSize: 13)),
              ),
          ],
        ),
      ),
    );
  }

  static String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
