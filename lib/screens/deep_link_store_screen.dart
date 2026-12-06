import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../services/destino_pendente.dart';
import '../stores/services_store.dart';
import 'client/pedido_grupo/pedido_grupo_entrar_screen.dart';
import 'client/services/provider_detail_screen.dart';
import 'client_login_screen.dart';
import 'market/market_store_screen.dart';

import '../l10n/tr.dart';

/// true se a resposta de `lojas_escondidas_para_mim()` (lista de ids que a
/// sessão atual NÃO pode ver) traz esta loja.
bool lojaEstaEscondida(Object? resposta, String id) =>
    resposta is List && resposta.any((e) => e?.toString() == id);

/// Ecrã de uma loja escondida aberta por link sem acesso (sem sessão ou fora
/// da lista): não diz o nome nem mostra nada da loja, só pede para entrar.
class LojaEscondidaAviso extends StatelessWidget {
  const LojaEscondidaAviso({super.key, required this.onEntrar});

  final VoidCallback onEntrar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        foregroundColor: AppColors.textPrimary,
        // achado-28: o tema põe os ícones das barras a branco; sem isto a seta
        // de voltar não se via neste fundo claro.
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline,
                    size: 56, color: AppColors.textSecondary),
                const SizedBox(height: Spacing.md),
                Text(
                  'Esta loja ainda não está aberta.'.tr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  'Entra com a tua conta para a ver.'.tr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: Spacing.lg),
                FilledButton(
                  onPressed: onEntrar,
                  child: Text('Entrar'.tr),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ponto de entrada para links vindos de fora: o site, um QR, o WhatsApp.
///
/// URLs canónicas (o site depende delas — não renomear):
///   https://bora-app-web.pages.dev/#/loja/{restaurant_id}
///   https://bora-app-web.pages.dev/#/servico/{service_provider_id}
///
/// A leitura é pública: quem não tem sessão vê a ficha na mesma. Só ao tocar
/// em marcar/pedir é que é encaminhado para o registo — e aí o destino fica
/// guardado em [DestinoPendente] para voltar aqui e não à home.
class DeepLinkStoreScreen extends StatefulWidget {
  const DeepLinkStoreScreen({super.key, required this.tipo, required this.id});

  /// 'loja' (restaurants) ou 'servico' (service_providers).
  final String tipo;
  final String id;

  static const String prefixoLoja = '/loja/';
  static const String prefixoServico = '/servico/';

  @override
  State<DeepLinkStoreScreen> createState() => _DeepLinkStoreScreenState();
}

class _DeepLinkStoreScreenState extends State<DeepLinkStoreScreen> {
  late Future<Widget> _destino;

  @override
  void initState() {
    super.initState();
    _destino = _carregar();
  }

  Future<Widget> _carregar() async {
    // nota-90 B13: quem criou conta a partir do link de um grupo volta a ele.
    if (widget.tipo == 'grupo') return PedidoGrupoEntrarScreen(codigo: widget.id);
    if (widget.tipo == 'servico') {
      final p = await context.read<ServicesStore>().fetchProviderDetail(widget.id);
      if (p == null) return _naoEncontrado('Não encontrámos este serviço.'.tr);
      return ProviderDetailScreen(provider: p);
    }

    // Loja: o MarketStoreScreen só precisa de id, nome e se é parceiro —
    // não é preciso construir o modelo inteiro.
    final linha = await Supabase.instance.client
        .from('restaurants')
        .select('id, name, is_partner, approval_status')
        .eq('id', widget.id)
        .maybeSingle();

    if (linha == null) {
      // baresi 03/12: uma loja escondida (so_lista_permissao) não vem para
      // quem está fora da lista — o servidor diz quais são, sem mostrar mais
      // nada delas. Em vez de "não encontrámos", pede-se que entre na conta.
      if (await _escondidaParaMim(widget.id)) return _lojaFechada();
      return _naoEncontrado('Não encontrámos esta loja.'.tr);
    }
    if (linha['approval_status'] != 'approved') {
      return _naoEncontrado('Não encontrámos esta loja.'.tr);
    }
    return MarketStoreScreen(
      restaurantId: widget.id,
      storeName: (linha['name'] ?? 'Loja').toString(),
      isPartnerStore: linha['is_partner'] == true,
    );
  }

  Future<bool> _escondidaParaMim(String id) async {
    try {
      final r = await Supabase.instance.client.rpc('lojas_escondidas_para_mim');
      return lojaEstaEscondida(r, id);
    } catch (_) {
      return false;
    }
  }

  /// Quem entra a partir daqui volta a esta loja: o destino fica guardado
  /// (o registo termina com popUntil e a home traz a pessoa de volta) e, se
  /// o login voltar a este ecrã, a loja carrega-se outra vez já com a sessão.
  Future<void> _entrar() async {
    await DestinoPendente.guardar('loja', widget.id);
    if (!mounted) return;
    final entrou = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
      ),
    );
    if (!mounted || entrou != true) return;
    await DestinoPendente.limpar();
    if (!mounted) return;
    setState(() => _destino = _carregar());
  }

  Widget _lojaFechada() => LojaEscondidaAviso(onEntrar: _entrar);

  Widget _naoEncontrado(String mensagem) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storefront_outlined,
                    size: 56, color: AppColors.textSecondary),
                const SizedBox(height: Spacing.md),
                Text(
                  mensagem,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  'Pode ter mudado de morada ou já não estar disponível.'.tr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: Spacing.lg),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  child: Text('Ver tudo o que há no Bora'.tr),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _destino,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: AppColors.surface,
            body: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          );
        }
        if (snap.hasError) {
          return _naoEncontrado('Não foi possível abrir esta página.'.tr);
        }
        return snap.data!;
      },
    );
  }
}
