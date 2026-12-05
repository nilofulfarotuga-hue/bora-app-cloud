import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/avaliacao_loja.dart';
import '../../services/avaliacoes_loja_service.dart';
import '../../services/interruptores_app.dart';

/// Um prato do pedido que se pode votar.
typedef PratoDoPedido = ({String productId, String nome});

/// "Gostaste de cada prato?": polegar para cima ou para baixo por prato de um
/// pedido entregue (nota-90 · B6). O voto grava logo ao tocar; tocar outra vez
/// no mesmo polegar retira-o. O servidor (`votar_prato`) confirma que o
/// pedido é do cliente, foi entregue e trazia esse prato.
///
/// Com o interruptor `feature_avaliacoes_cliente` desligado, ou sem pratos,
/// não desenha nada. Também não aparece quando o servidor diz que o polegar
/// não se aplica ao pedido (`polegar_pratos_aplicavel`): loja que é farmácia
/// ou pedido de teste. Se essa resposta só chegar ao votar (`nao_aplicavel`),
/// o bloco esconde-se sem mostrar erro.
class VotosPratos extends StatefulWidget {
  const VotosPratos({
    super.key,
    required this.orderId,
    required this.pratos,
    this.porta,
  });

  final String orderId;
  final List<PratoDoPedido> pratos;

  /// Só para testes.
  @visibleForTesting
  final AvaliacoesLojaPorta? porta;

  @override
  State<VotosPratos> createState() => _VotosPratosState();
}

class _VotosPratosState extends State<VotosPratos> {
  late final AvaliacoesLojaPorta _porta =
      widget.porta ?? AvaliacoesLojaServidor();
  bool _visivel = false;
  final Map<String, VotoPrato> _votos = <String, VotoPrato>{};
  final Set<String> _aGravar = <String>{};
  String? _erro;

  /// Cada prato uma vez, mesmo que venha em duas linhas do pedido.
  late final List<PratoDoPedido> _pratos = () {
    final vistos = <String>{};
    return [
      for (final p in widget.pratos)
        if (p.productId.trim().isNotEmpty && vistos.add(p.productId)) p,
    ];
  }();

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    if (_pratos.isEmpty) return;
    final ligado = await InterruptoresApp.instance
        .ligado(InterruptoresApp.avaliacoesCliente);
    if (!ligado || !mounted) return;
    final aplicavel = await _porta.polegarAplicavel(widget.orderId);
    if (!aplicavel || !mounted) return;
    setState(() => _visivel = true);
    final meus = await _porta.meusVotos([for (final p in _pratos) p.productId]);
    if (!mounted) return;
    setState(() => _votos.addAll(meus));
  }

  String _mensagem(String? codigo) {
    switch (codigo) {
      case 'pedido_nao_entregue':
        return 'Só podes votar nos pratos de um pedido que já recebeste.'.tr;
      case 'prato_fora_do_pedido':
        return 'Este prato já não está no menu da loja.'.tr;
      case 'convidado':
        return 'Entra na tua conta para votar nos pratos.'.tr;
      case 'tempo':
        return 'O voto está a demorar a seguir. Verifica a ligação e tenta outra vez.'
            .tr;
    }
    return 'Não foi possível gravar o teu voto. Tenta outra vez.'.tr;
  }

  Future<void> _votar(PratoDoPedido prato, VotoPrato tocado) async {
    final id = prato.productId;
    if (_aGravar.contains(id)) return;
    final antes = _votos[id];
    final novo = antes == tocado ? null : tocado;
    setState(() {
      _aGravar.add(id);
      _erro = null;
      if (novo == null) {
        _votos.remove(id);
      } else {
        _votos[id] = novo;
      }
    });
    final r = await _porta.votarPrato(
        orderId: widget.orderId, productId: id, voto: novo);
    if (!mounted) return;
    setState(() {
      _aGravar.remove(id);
      if (!r.ok) {
        // Não ficou gravado: volta ao que estava e diz porquê, aqui mesmo.
        if (antes == null) {
          _votos.remove(id);
        } else {
          _votos[id] = antes;
        }
        if (r.codigo == 'nao_aplicavel') {
          // Farmácia ou pedido de teste: não é um erro do cliente, o bloco
          // simplesmente não é para este pedido.
          _visivel = false;
        } else {
          _erro = _mensagem(r.codigo);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visivel || _pratos.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('votos_pratos'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Gostaste de cada prato?'.tr,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Spacing.xs),
        Text(
          'O teu polegar ajuda os outros clientes a escolher.'.tr,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: Spacing.xs),
        for (final p in _pratos)
          Row(
            children: [
              Expanded(
                child: Text(
                  p.nome,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              _Polegar(
                key: Key('voto_gostei_${p.productId}'),
                icone: Icons.thumb_up_alt_outlined,
                iconeMarcado: Icons.thumb_up_alt_rounded,
                rotulo: 'Gostei de {0}'.trArgs([p.nome]),
                marcado: _votos[p.productId] == VotoPrato.gostei,
                cor: AppColors.primary,
                aoTocar: _aGravar.contains(p.productId)
                    ? null
                    : () => _votar(p, VotoPrato.gostei),
              ),
              _Polegar(
                key: Key('voto_nao_gostei_${p.productId}'),
                icone: Icons.thumb_down_alt_outlined,
                iconeMarcado: Icons.thumb_down_alt_rounded,
                rotulo: 'Não gostei de {0}'.trArgs([p.nome]),
                marcado: _votos[p.productId] == VotoPrato.naoGostei,
                cor: AppColors.error,
                aoTocar: _aGravar.contains(p.productId)
                    ? null
                    : () => _votar(p, VotoPrato.naoGostei),
              ),
            ],
          ),
        if (_erro != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.xs),
            child: Text(
              _erro!,
              key: const Key('votos_pratos_erro'),
              style: const TextStyle(fontSize: 13, color: AppColors.error),
            ),
          ),
      ],
    );
  }
}

class _Polegar extends StatelessWidget {
  const _Polegar({
    super.key,
    required this.icone,
    required this.iconeMarcado,
    required this.rotulo,
    required this.marcado,
    required this.cor,
    required this.aoTocar,
  });

  final IconData icone;
  final IconData iconeMarcado;
  final String rotulo;
  final bool marcado;
  final Color cor;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: rotulo,
      isSelected: marcado,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: aoTocar,
      icon: Icon(icone, color: AppColors.textSecondary),
      selectedIcon: Icon(iconeMarcado, color: cor),
    );
  }
}
