import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_store.dart';
import '../config/bora_tema.dart';
import '../models/service_provider_model.dart';
import '../stores/partner_appointments_store.dart';
import '../stores/restaurant_store.dart';
import 'partner/services/partner_services_hub_screen.dart';
import 'partner_dashboard_screen.dart';
import 'partner_login_screen.dart';
import 'pending_approval_screen.dart';
import 'prestador/conta_suspensa_screen.dart';
import 'register_partner_screen.dart';
import '../widgets/partner/partner_lang_sync.dart';

import '../l10n/tr.dart';
class PartnerEntryScreen extends StatelessWidget {
  const PartnerEntryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authStore = context.watch<AuthStore>();
    final restaurantStore = context.watch<RestaurantStore>();

    final partner = authStore.currentPartner;
    final partnerRestaurant = authStore.partnerRestaurant;

    if (partner != null) {
      if (partnerRestaurant != null) {
        // [01/11/2026 · B8] Loja desligada pela equipa (is_active_admin=false):
        // mostra o motivo e "Pedir revisão" antes do painel, com um botão
        // para entrar na mesma (o estado muda o que vê, nunca se entra).
        return PortaoContaSuspensa(
          key: ValueKey('portao-loja-${partnerRestaurant.id}'),
          lerDesligado:
              PortaoContaSuspensa.lerDe('restaurants', partnerRestaurant.id),
          child: PartnerLangSync(
            restaurantId: partnerRestaurant.id,
            child: PartnerDashboardScreen(restaurant: partnerRestaurant),
          ),
        );
      }

      // A REGRA (2026-08-27): se existe uma loja cujo DONO é o utilizador
      // autenticado, vai para o painel dessa loja. Ponto.
      //
      // O estado da loja — Em breve, fechada, offline, por aprovar — muda o
      // que ele vê DENTRO do painel, nunca se ele entra.
      //
      // A pergunta era feita pelo email da loja (`restaurantByEmail`), e isso
      // partiu com a Goola Açaí: a coluna `restaurants.email` ficou por
      // preencher quando a conta foi criada, a busca não achou nada, e o dono
      // foi parar ao wizard de criar conta. O email é um campo de CONTACTO,
      // não uma chave de ligação — a ligação é `restaurants.user_id`.
      //
      // O email fica como segunda hipótese só para as lojas antigas que ainda
      // não tenham dono gravado.
      final existingRestaurant =
          restaurantStore.restaurantByOwner(authStore.userId) ??
              restaurantStore.restaurantByEmail(partner.email);
      if (existingRestaurant != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          authStore.setPartnerRestaurant(existingRestaurant);
        });
        return const _PartnerLoading();
      }

      // No `restaurants` row for this partner. Before assuming an incomplete
      // restaurant signup, check the Serviços/Barbearias vertical: a partner
      // may own a `service_providers` record instead (e.g. the demo
      // barbearia.nobre@bora.app). If so, their home is the marcações hub.
      return const _PartnerNoRestaurantRouter();
    }

    return const PartnerLoginScreen();
  }
}

/// Spinner shown while the partner's restaurant is being attached.
class _PartnerLoading extends StatelessWidget {
  const _PartnerLoading();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.superficie,
      body: Center(child: CircularProgressIndicator(color: context.tema.marcaTexto)),
    );
  }
}

/// Decides the home for a logged-in partner that has no `restaurants` row:
/// the Serviços hub when a `service_providers` record exists, otherwise the
/// restaurant registration flow (legacy behaviour). Covers the session-restore
/// path where role=partner is loaded from prefs without going through login.
class _PartnerNoRestaurantRouter extends StatefulWidget {
  const _PartnerNoRestaurantRouter();

  @override
  State<_PartnerNoRestaurantRouter> createState() =>
      _PartnerNoRestaurantRouterState();
}

class _PartnerNoRestaurantRouterState
    extends State<_PartnerNoRestaurantRouter> {
  late Future<ServiceProviderModel?> _future;
  late Future<String?> _restaurantStatusFuture;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  /// app-15-11: também serve para "Tentar de novo" e para depois de o
  /// parceiro enviar o registo (o ecrã de análise aparece aqui, no sítio,
  /// sem tirar o _RootNavigator da árvore).
  void _recarregar() => setState(_ler);

  void _ler() {
    // BUG (parceiro-serviços preso em "Submetido para Análise", 2026-07-18):
    // `force: true` — este router decide entre o hub de gestão e o ecrã de
    // análise, por isso NUNCA pode confiar num `service_providers` cacheado
    // de uma leitura anterior (ex.: pré-aquecido no login enquanto ainda
    // estava pending). Sempre reconsulta o estado atual no Supabase.
    _future =
        context.read<PartnerAppointmentsStore>().loadMyProvider(force: true);
    // BUG 1 (cadastro parceiro 2026-07-14): sem isto, um parceiro com
    // candidatura 'pending' que faz logout/login caía sempre no wizard do
    // zero (a lista pública de restaurants só inclui approved). Verifica a
    // própria linha (qualquer status) via RLS owner-read dedicada.
    final userId = context.read<AuthStore>().userId;
    _restaurantStatusFuture = userId == null
        ? Future.value(null)
        : context.read<RestaurantStore>().ownRestaurantApprovalStatus(userId);
    // app-15-11 (Juiz): o FutureBuilder deste estado só começa a ouvir depois
    // de o primeiro acabar; um erro de rede rápido ficava "sem dono". Este
    // ouvinte só o marca como tratado — o ecrã continua a mostrar
    // "Tentar de novo" pelo próprio FutureBuilder.
    _restaurantStatusFuture.catchError((Object _) => null);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ServiceProviderModel?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _PartnerLoading();
        }
        final provider = snap.data;
        if (provider != null) {
          // BUG (parceiro-serviços preso em "Submetido para Análise",
          // 2026-07-18): antes só se verificava "existe uma linha", nunca o
          // seu `approval_status` — um prestador pending ou rejected entrava
          // directo no hub de gestão, e um aprovado podia ficar preso no
          // ecrã de análise se essa mesma linha tivesse sido lida antes da
          // aprovação. Agora o gate é sempre o status fresco.
          if (provider.approvalStatus == 'approved') {
            // [01/11/2026 · B8] Barbearia desligada pela equipa: motivo +
            // "Pedir revisão", com botão para entrar no painel na mesma.
            return PortaoContaSuspensa(
              desligado: !provider.isActiveAdmin,
              child: const PartnerServicesHubScreen(),
            );
          }
          if (provider.approvalStatus == 'pending') {
            return PendingApprovalScreen(categoryName: provider.category);
          }
          // rejected (ou status desconhecido) — cai para a verificação de
          // `restaurants` abaixo, igual ao ramo já existente para
          // restaurantes: deixa o parceiro refazer a candidatura em vez de
          // lhe dar acesso ao hub com uma candidatura recusada.
        }
        return FutureBuilder<String?>(
          future: _restaurantStatusFuture,
          builder: (context, statusSnap) {
            if (statusSnap.connectionState != ConnectionState.done) {
              return const _PartnerLoading();
            }
            // app-15-11: sem rede não se sabe se a loja existe — não se manda
            // um parceiro aprovado criar outra.
            if (statusSnap.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Não foi possível ver o estado da sua loja. Verifique a internet.'.tr,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        key: const Key('parceiro_entrada_tentar_de_novo'),
                        onPressed: _recarregar,
                        child: Text('Tentar de novo'.tr),
                      ),
                    ]),
                  ),
                ),
              );
            }
            if (statusSnap.data == 'pending') {
              return const PendingApprovalScreen();
            }
            // ULTIMA REDE (2026-08-27): existe uma loja APROVADA cujo dono e
            // este utilizador, mas ela ainda nao esta na lista carregada em
            // memoria (primeiro arranque, lista por sincronizar, ou a loja
            // fora da listagem publica). Antes so o caso 'pending' era
            // tratado, e um dono de loja aprovada caia no wizard de criar
            // conta — que para ele e um beco: submeter outra vez sobre uma
            // loja que ja existe nao o leva ao painel nenhum.
            //
            // Aqui recarrega-se a lista e espera-se, em vez de o mandar
            // criar o que ja tem.
            if (statusSnap.data == 'approved') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!context.mounted) return;
                context.read<RestaurantStore>().loadRestaurantsFromSupabase();
              });
              return const _PartnerLoading();
            }
            return RegisterPartnerScreen(aoSubmeter: _recarregar);
          },
        );
      },
    );
  }
}
