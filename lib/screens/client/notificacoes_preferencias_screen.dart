import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/preferencias_notificacoes.dart';
import '../../stores/preferencias_notificacoes_store.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/bora/lista_estado.dart';

/// Perfil → Notificações (nota-90-2026-12-05 · B12).
///
/// O cliente escolhe os avisos que quer receber. Os dos pedidos estão sempre
/// ligados. Cada mudança grava na hora; se falhar, o interruptor volta atrás e
/// o aviso aparece aqui mesmo, no ecrã.
class NotificacoesPreferenciasScreen extends StatefulWidget {
  const NotificacoesPreferenciasScreen({super.key, this.store});

  /// Só para testes: estado com servidor a fingir.
  final PreferenciasNotificacoesStore? store;

  @override
  State<NotificacoesPreferenciasScreen> createState() =>
      _NotificacoesPreferenciasScreenState();
}

class _NotificacoesPreferenciasScreenState
    extends State<NotificacoesPreferenciasScreen> {
  late final PreferenciasNotificacoesStore _store =
      widget.store ?? PreferenciasNotificacoesStore();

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Notificações'.tr),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => switch (_store.estado) {
          EstadoPreferenciasNotificacoes.aCarregar => const ListaACarregar(),
          EstadoPreferenciasNotificacoes.erro => ListaComErro(
              onRetry: _store.carregar,
              message:
                  'Não foi possível carregar as tuas notificações. Verifica a ligação e tenta outra vez.'
                      .tr,
            ),
          EstadoPreferenciasNotificacoes.pronto => _lista(),
        },
      ),
    );
  }

  Widget _lista() {
    const categorias = CategoriaNotificacao.values;
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        Text(
          'Escolhe os avisos que queres receber. Cada mudança fica guardada na hora.'
              .tr,
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.md),
        if (_store.aviso != AvisoPreferenciasNotificacoes.nenhum) ...[
          _Aviso(texto: _textoDoAviso(_store.aviso)),
          const SizedBox(height: Spacing.md),
        ],
        Container(
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            boxShadow: context.tema.sombraSm,
          ),
          child: Column(
            children: [
              for (var i = 0; i < categorias.length; i++) ...[
                if (i > 0) Divider(height: 1, color: context.tema.divisor),
                _linha(categorias[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _linha(CategoriaNotificacao c) {
    final (icone, titulo, descricao) = _textos(c);
    return SwitchListTile(
      key: Key('notif_pref_${c.chave}'),
      secondary: Icon(icone, color: context.tema.marcaTexto),
      title: Text(titulo,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      subtitle: Text(descricao,
          style: TextStyle(fontSize: 13, color: context.tema.textoSecundario)),
      activeThumbColor: context.tema.marca,
      value: _store.ligada(c),
      onChanged: c.sempreLigada || _store.aGravar
          ? null
          : (ligado) => _store.mudar(c, ligado),
    );
  }

  static (IconData, String, String) _textos(CategoriaNotificacao c) =>
      switch (c) {
        CategoriaNotificacao.pedidos => (
            Icons.receipt_long_outlined,
            'Pedidos'.tr,
            'Estado do pedido, estafeta a caminho e avisos da tua conta. Ficam sempre ligados.'
                .tr,
          ),
        CategoriaNotificacao.promocoes => (
            Icons.local_offer_outlined,
            'Promoções'.tr,
            'Descontos, campanhas e novidades do Bora.'.tr,
          ),
        CategoriaNotificacao.lojasFavoritas => (
            Icons.favorite_border,
            'Novidades das lojas favoritas'.tr,
            'Avisos das lojas que guardaste nos teus favoritos.'.tr,
          ),
        CategoriaNotificacao.checkin => (
            Icons.event_available_outlined,
            'Lembretes do check-in'.tr,
            'Um aviso por dia para não perderes a tua sequência.'.tr,
          ),
        CategoriaNotificacao.restauranteDoDia => (
            Icons.restaurant_outlined,
            'Restaurante do dia'.tr,
            'A sugestão de cada dia: uma loja de manhã e um restaurante ao fim da tarde.'
                .tr,
          ),
      };

  static String _textoDoAviso(AvisoPreferenciasNotificacoes aviso) =>
      switch (aviso) {
        AvisoPreferenciasNotificacoes.precisaDePromocoes =>
          'Para receberes estes avisos, liga também as Promoções.'.tr,
        _ =>
          'Não foi possível guardar. A tua escolha ficou como estava. Tenta outra vez.'
              .tr,
      };
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('notif_prefs_aviso'),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.erro.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.erro.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: context.tema.erro, size: 20),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Text(texto,
                style: TextStyle(fontSize: 14, color: context.tema.texto)),
          ),
        ],
      ),
    );
  }
}
