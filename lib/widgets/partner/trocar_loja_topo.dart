// nota-90 B20 (06/12/2026): "trocar de loja" no topo do painel do parceiro.
// Um dono com várias lojas (pelas duas colunas de dono, user_ e user_id) ou um
// funcionário de outra loja escolhe aqui a loja que quer ver. Só aparece com o
// interruptor `feature_equipa_lojas` ligado e com 2 ou mais lojas; senão não
// ocupa espaço nenhum.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/auth_store.dart';
import '../../config/app_colors.dart';
import '../../l10n/tr.dart';
import '../../models/equipa_loja.dart';
import '../../services/equipa_service.dart';
import '../../services/interruptores_app.dart';
import '../../services/loja_colunas.dart';
import '../../stores/restaurant_store.dart';

class TrocarLojaTopo extends StatefulWidget {
  const TrocarLojaTopo({
    super.key,
    required this.restaurantIdAtual,
    this.service,
    this.ligado,
    this.aoEscolher,
  });

  final String restaurantIdAtual;
  final EquipaService? service;

  /// Só para testes: lê o interruptor sem ir ao servidor.
  final Future<bool> Function()? ligado;

  /// Só para testes: o que fazer com a loja escolhida.
  final Future<void> Function(LojaAcessivel loja)? aoEscolher;

  @override
  State<TrocarLojaTopo> createState() => _TrocarLojaTopoState();
}

class _TrocarLojaTopoState extends State<TrocarLojaTopo> {
  List<LojaAcessivel> _lojas = const [];

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    final ligado = await (widget.ligado?.call() ??
        InterruptoresApp.instance.ligado(InterruptoresApp.equipaLojas));
    if (!ligado) return;
    final lojas = await (widget.service ?? EquipaService()).minhasLojas();
    if (!mounted) return;
    setState(() => _lojas = lojas);
  }

  Future<void> _abrir(LojaAcessivel loja) async {
    if (widget.aoEscolher != null) return widget.aoEscolher!(loja);
    final auth = context.read<AuthStore>();
    final store = context.read<RestaurantStore>();
    final messenger = ScaffoldMessenger.of(context);
    var r = store.restaurantById(loja.restaurantId);
    if (r == null) {
      try {
        // fecho-tudo C1: colunas escritas (nunca select()).
        final sb = Supabase.instance.client;
        final linha = await sb
            .from('restaurants')
            .select(LojaColunas.doModeloAgora(sb))
            .eq('id', loja.restaurantId)
            .maybeSingle();
        if (linha != null) r = RestaurantStore.lojaDaLinha(linha);
      } catch (_) {}
    }
    if (r == null) {
      messenger.showSnackBar(SnackBar(
          content: Text('Não foi possível abrir essa loja. Tenta de novo.'.tr)));
      return;
    }
    auth.setPartnerRestaurant(r);
  }

  @override
  Widget build(BuildContext context) {
    if (_lojas.length < 2) return const SizedBox.shrink();
    return PopupMenuButton<LojaAcessivel>(
      key: const Key('trocar_loja_topo'),
      tooltip: 'Trocar de loja'.tr,
      icon: const Icon(Icons.storefront_outlined),
      onSelected: (l) {
        if (l.restaurantId != widget.restaurantIdAtual) _abrir(l);
      },
      itemBuilder: (_) => [
        for (final l in _lojas)
          PopupMenuItem<LojaAcessivel>(
            key: Key('trocar_loja_${l.restaurantId}'),
            value: l,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                l.restaurantId == widget.restaurantIdAtual
                    ? Icons.check_circle
                    : Icons.store_outlined,
                color: AppColors.primary,
              ),
              title: Text(l.nome),
              subtitle: Text(l.dono ? 'Dono'.tr : 'Equipa'.tr),
            ),
          ),
      ],
    );
  }
}
