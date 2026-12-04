// "Este talão é do outro pedido" (missão mover-talao-2026-12-04) — como a Glovo.
//
// Na viagem com 2+ compras: o estafeta escolhe o pedido que tem o talão errado
// (se houver mais de um com talão), vê os outros pedidos pela letra e o nome
// (A — Isabel, B — Luís) e passa o talão para o certo. O servidor recusa
// quando já não dá (entregue, contas fechadas, o outro já tem talão) e diz
// porquê. Depois, o pedido de onde saiu fica com "Falta o talão do A".

import 'package:flutter/material.dart';

import '../models/viagem_model.dart';
import '../services/talao_mover_service.dart';
import 'viagem_widgets.dart';

/// Botão pequeno por baixo da paragem atual. Nada a mostrar = SizedBox.
class TalaoTrocadoBotao extends StatelessWidget {
  const TalaoTrocadoBotao({super.key, required this.viagem, this.onMovido});

  final Viagem viagem;

  /// O talão passou de [origem] para outro pedido (para recarregar e avisar).
  final void Function(ViagemPedido origem)? onMovido;

  @override
  Widget build(BuildContext context) {
    final origens = TalaoMoverService.origensPossiveis(viagem);
    if (origens.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        child: Semantics(
          identifier: 'btn_talao_de_outro_pedido',
          child: OutlinedButton.icon(
            key: const Key('btn_talao_de_outro_pedido'),
            onPressed: () => _abrir(context, origens),
            icon: const Icon(Icons.swap_horiz_rounded),
            label: const Text('Este talão é do outro pedido'),
          ),
        ),
      ),
    );
  }

  Future<void> _abrir(BuildContext context, List<ViagemPedido> origens) async {
    var origem = origens.length == 1 ? origens.first : null;
    origem ??= await showModalBottomSheet<ViagemPedido>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
            title: Text('Que pedido tem o talão errado?',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          for (final p in origens)
            ListTile(
              key: Key('talao_origem_${p.letra}'),
              leading: LetraPedido(letra: p.letra, cor: p.cor),
              title: Text(p.rotulo),
              subtitle: p.itensResumo == null ? null : Text(p.itensResumo!),
              onTap: () => Navigator.of(c).pop(p),
            ),
        ]),
      ),
    );
    if (origem == null || !context.mounted) return;
    final movido = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => TalaoDestinosFolha(origem: origem!),
    );
    if (movido == true) onMovido?.call(origem);
  }
}

/// A folha com os pedidos da viagem para onde o talão pode ir.
class TalaoDestinosFolha extends StatefulWidget {
  const TalaoDestinosFolha({super.key, required this.origem});

  final ViagemPedido origem;

  @override
  State<TalaoDestinosFolha> createState() => _TalaoDestinosFolhaState();
}

class _TalaoDestinosFolhaState extends State<TalaoDestinosFolha> {
  TalaoDestinos? _d;
  bool _aMover = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final d = await TalaoMoverService.destinos(widget.origem.orderId);
    if (!mounted) return;
    setState(() => _d = d);
  }

  Future<void> _escolher(TalaoDestino d) async {
    final valor = _d?.talaoCents;
    final o = widget.origem;
    final confirma = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Passar o talão para o ${d.rotulo}?'),
        content: Text(
          'O talão${valor == null ? '' : ' de ${TalaoMoverService.euros(valor)}'} sai do '
          '${o.rotulo} e fica no ${d.rotulo}.\n\n'
          'Depois tens de tirar a foto do talão certo do ${o.rotulo} antes de o entregar.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('btn_confirmar_mover_talao'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Passar o talão'),
          ),
        ],
      ),
    );
    if (confirma != true || !mounted) return;
    setState(() {
      _aMover = true;
      _erro = null;
    });
    final r = await TalaoMoverService.mover(o.orderId, d.orderId);
    if (!mounted) return;
    if (r.ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text('Talão passado para o ${d.rotulo}. Agora tira a foto do talão do ${o.rotulo}.'),
      ));
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _aMover = false;
      _erro = r.mensagem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final o = widget.origem;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              LetraPedido(letra: o.letra, cor: o.cor),
              const SizedBox(width: 8),
              Expanded(
                child: Text('O talão gravado no ${o.rotulo} é de que pedido?',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ]),
            if (d?.talaoCents != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Talão de ${TalaoMoverService.euros(d!.talaoCents!)}',
                    style: TextStyle(color: Colors.grey.shade700)),
              ),
            const SizedBox(height: 12),
            if (d == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!d.ok)
              Text(TalaoMoverService.mensagemDoErro(d.erro ?? ''))
            else if (d.destinos.isEmpty)
              const Text('Não há outro pedido de compra nesta viagem.')
            else
              for (final x in d.destinos)
                ListTile(
                  key: Key('talao_destino_${x.letra}'),
                  contentPadding: EdgeInsets.zero,
                  enabled: x.pode && !_aMover,
                  leading: LetraPedido(letra: x.letra, cor: x.cor),
                  title: Text(x.rotulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text([
                    if (x.itensResumo != null) x.itensResumo!,
                    if (d.pareceDe == x.orderId) 'O talão lido parece deste pedido.',
                    if (!x.pode && x.mensagem != null) x.mensagem!,
                  ].join('\n')),
                  trailing: x.pode ? const Icon(Icons.chevron_right) : null,
                  onTap: x.pode && !_aMover ? () => _escolher(x) : null,
                ),
            if (_aMover)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!,
                    key: const Key('talao_mover_erro'),
                    style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.w600)),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _aMover ? null : () => Navigator.of(context).pop(false),
                child: const Text('Fechar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Falta o talão do A — Isabel": o talão saiu para outro pedido. A entrega
/// trava no servidor até tirar a foto do talão certo.
class FaltaTalaoAviso extends StatelessWidget {
  const FaltaTalaoAviso({super.key, required this.rotulo, required this.onTirar});

  /// "A — Isabel" (ou o nome do cliente fora de viagem).
  final String rotulo;
  final VoidCallback onTirar;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Falta o talão do $rotulo',
            style: TextStyle(fontWeight: FontWeight.w800, color: Colors.red.shade900)),
        const SizedBox(height: 4),
        const Text('O talão passou para outro pedido. Tira a foto do talão certo antes de entregar.'),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Semantics(
            identifier: 'btn_tirar_talao_certo',
            child: FilledButton.icon(
              key: const Key('btn_tirar_talao_certo'),
              onPressed: onTirar,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text('Tirar o talão do ${rotulo.split(' — ').first}'),
            ),
          ),
        ),
      ]),
    );
  }
}
