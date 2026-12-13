/// ENTREGA SEMANAL (missão loja-semanal-terca-2026-12-13) — o cartão do
/// carrinho onde o cliente escolhe a terça e a janela (Manhã, Tarde, Noite)
/// ou a "Entrega rápida (até 1 hora)". Só aparece nas lojas que o servidor diz
/// serem semanais; nas outras não ocupa espaço nenhum.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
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
    // Levantar na loja = sem estafeta: a gorjeta sai (13/12/2026).
    if (erro == null && e.levantar) context.read<CartStore>().setTipCents(0);
    if (erro != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(EntregaSemanalEstado.mensagem(erro).tr)));
      if (erro == 'data_fora_do_prazo' ||
          erro == 'janela_invalida' ||
          erro == 'janela_fechada' ||
          erro == 'rapida_desligada' ||
          erro == 'levantar_desligado') {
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
          color: esc == null ? AppColors.primary : context.tema.divisor,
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
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: context.tema.texto)),
              ),
              if (_aMarcar)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 4),
            Text(
              // 13/12/2026 (Danilo, ovos): entrega a 0 € diz "Entrega grátis".
              o.taxaEntrega <= 0
                  ? '{0} · {1}'.trArgs([
                      (o.modoDiario ? 'Entrega todos os dias' : 'Entrega à terça').tr,
                      'Entrega grátis'.tr,
                    ])
                  : '{0} · entrega {1}'.trArgs([
                      (o.modoDiario ? 'Entrega todos os dias' : 'Entrega à terça').tr,
                      eur(o.taxaEntrega),
                    ]),
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
            if (o.corteTexto.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(o.corteTexto,
                    style: TextStyle(color: context.tema.textoSuave, fontSize: 12)),
              ),
            for (final d in o.datas) ...[
              const SizedBox(height: 10),
              Text(_capital(d.rotulo),
                  key: Key('entrega_semanal_data_${d.data}'),
                  style: TextStyle(fontWeight: FontWeight.w600, color: context.tema.texto)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final j in d.janelas)
                    ChoiceChip(
                      key: Key('entrega_semanal_${d.data}_${j.id}'),
                      label: Text('{0} ({1}–{2})'.trArgs([j.nome, j.inicio, j.fim])),
                      selected: esc != null && esc.modo == 'terca' && esc.data == d.data && esc.janelaId == j.id,
                      selectedColor: context.tema.marcaSuave,
                      onSelected: _aMarcar
                          ? null
                          : (_) => _escolher(id, EscolhaSemanal.terca(data: d.data, janelaId: j.id)),
                    ),
                ],
              ),
            ],
            if (o.datas.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('Não há janelas livres nos próximos dias.'.tr,
                    style: TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
              ),
            if (o.rapidaDisponivel || o.levantarDisponivel) const Divider(height: 24),
            if (o.rapidaDisponivel)
              _linhaOpcao(
                key: const Key('entrega_semanal_rapida'),
                marcada: esc?.rapida == true,
                titulo: 'Entrega rápida (até 1 hora)'.tr,
                valor: eur(o.taxaRapida),
                onTap: () => _escolher(id, const EscolhaSemanal.rapida()),
              ),
            // Adendo 2: Levantar na loja do clube (o texto vem do servidor).
            if (o.levantarDisponivel)
              _linhaOpcao(
                key: const Key('entrega_semanal_levantar'),
                marcada: esc?.levantar == true,
                titulo: o.levantarTexto.isEmpty ? 'Levantar na loja'.tr : o.levantarTexto,
                valor: 'Sem taxa de entrega'.tr,
                onTap: () => _escolher(id, const EscolhaSemanal.levantar()),
              ),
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

  Widget _linhaOpcao({
    required Key key,
    required bool marcada,
    required String titulo,
    required String valor,
    required VoidCallback onTap,
  }) =>
      InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: _aMarcar ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(
              marcada ? Icons.radio_button_checked : Icons.radio_button_off,
              color: marcada ? AppColors.primary : context.tema.textoSuave,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(titulo,
                  style: TextStyle(fontWeight: FontWeight.w600, color: context.tema.texto)),
            ),
            Text(valor, style: TextStyle(fontWeight: FontWeight.w600, color: context.tema.texto)),
          ]),
        ),
      );

  static String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Numa loja semanal/diária o carrinho e o pagamento mostram a janela
/// escolhida ("Segunda 14/12, Manhã 10:00–12:00"), o levantamento ou a
/// "Entrega rápida até 1 hora" — nunca a promessa de minutos (Danilo,
/// 13/12/2026). Nas outras lojas desenha [senao] (a promessa de sempre).
/// [cartao] = o cartão grande do topo do carrinho (cara nova); senão a linha.
class ChegadaEntregaSemanal extends StatelessWidget {
  const ChegadaEntregaSemanal({super.key, required this.lojaId, required this.senao, this.cartao = false});

  final String? lojaId;
  final Widget senao;
  final bool cartao;

  @override
  Widget build(BuildContext context) {
    final est = EntregaSemanalEstado.instance;
    return ListenableBuilder(
      listenable: est,
      builder: (context, _) {
        if (!est.eSemanal(lojaId)) return senao;
        final texto = est.textoChegada(lojaId);
        if (texto == null) return const SizedBox.shrink();
        final e = est.escolhaDe(lojaId);
        final icone = e?.levantar == true
            ? Icons.storefront_outlined
            : e?.rapida == true
                ? Icons.bolt
                : Icons.event_outlined;
        final t = context.tema;
        if (cartao) {
          return Container(
            key: const Key('chegada_semanal_carrinho'),
            width: double.infinity,
            padding: const EdgeInsets.all(Spacing.lg),
            decoration: BoxDecoration(color: t.barraTopo, borderRadius: BorderRadius.circular(t.raioLg)),
            child: Row(
              children: [
                Icon(icone, size: 30, color: t.sobreBarraTopoSuave),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Text(
                    texto,
                    style: TextStyle(
                      fontFamily: t.letraTitulos,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: t.sobreBarraTopo,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          key: const Key('linha_chegada_semanal'),
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: Row(
            children: [
              Icon(icone, size: 18, color: t.textoSecundario),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(texto,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.texto)),
              ),
            ],
          ),
        );
      },
    );
  }
}
