import '../../services/push_token_service.dart';
import '../prestador_autorizacao_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../models/cleaning_models.dart';
import '../../services/roles_service.dart';
import '../../services/servico_localizacao.dart';
import '../../services/tvde_visibilidade.dart';
import '../../stores/cleaner_store.dart';
import '../../stores/session_store.dart';
import '../../models/cleaning_qualidade_models.dart' show mensagemQualidade;
import '../../widgets/limpeza_qualidade/fotos_limpeza_profissional.dart';
import '../../widgets/limpeza_qualidade/tempo_extra_profissional.dart';
import '../../widgets/aviso_atividade_banner.dart';
import '../../widgets/proximo_trabalho_card.dart';
import '../../widgets/aviso_toque_banner.dart';
import '../../widgets/bora/bora.dart';
import '../../widgets/bora_support_sheet.dart';
import '../../widgets/payments/collect_badge.dart';
import '../../widgets/cleaning_chat_button.dart';
import '../../widgets/multirole_switch_card.dart';
import '../../widgets/portao_do_prestador.dart';
import '../../widgets/prestador_documentos_em_falta.dart';
import '../../widgets/profile_switcher_button.dart';
import '../driver/driver_role_apply_screen.dart';
import '../prestador/conta_suspensa_screen.dart';
import 'cleaner_apply_screen.dart';
import 'cleaner_availability_screen.dart';
import '../ganhos_screen.dart';
import '../../widgets/botao_rota.dart';
import '../../widgets/guia_limpeza.dart';
import '../../widgets/plano_limpeza_info_profissional.dart';
import '../../widgets/ganho_de_hoje_card.dart';
import '../../widgets/selo_serie_limpeza.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/aviso_dados_fiscais_em_falta.dart';
import 'cleaner_history_screen.dart';

/// LIMPEZA — painel da profissional. Router por estado da candidatura:
/// sem registo → convite; pending → em análise; rejected → recandidatar;
/// suspended → aviso; approved → painel (ofertas + agenda + atalhos).
class CleanerHomeScreen extends StatefulWidget {
  const CleanerHomeScreen({super.key, this.comoEntrada = false});

  /// true quando este ecrã é a entrada da pessoa na app (só faz limpeza, ou
  /// o perfil de estafeta ainda não foi aprovado) — ver `PortaoDoPrestador`.
  final bool comoEntrada;

  @override
  State<CleanerHomeScreen> createState() => _CleanerHomeScreenState();
}

class _CleanerHomeScreenState extends State<CleanerHomeScreen> {
  RolesSummary _roles = RolesSummary.empty();

  @override
  void initState() {
    super.initState();
    // Sem isto, quem for aprovado com a app JA ABERTA fica sem
    // aparelho registado ate reiniciar — e um pedido que chegue
    // nesse intervalo nao toca a ninguem. O portao de autenticacao
    // no main.dart apanha o arranque; isto apanha o meio da sessao.
    PushTokenService.registerForRole('cleaner').ignore();
    // Modelo intermediário (21/12): sem autorização não há trabalhos novos.
    PrestadorAutorizacaoScreen.verificar(context);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<CleanerStore>().loadProfile();
    });
    // MULTI-PAPEL: saber se já é estafeta (para pré-preencher a candidatura
    // e mostrar o card de troca de papel no painel).
    RolesService.mySummary().then((r) {
      if (mounted) setState(() => _roles = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CleanerStore>();
    final profile = store.profile;

    return Scaffold(
      appBar: BoraScreenAppBar(
        title: 'Limpezas — Profissional',
        // [Limpadora presa · 03/10 · Mayra] "Mudar de modo" SEMPRE visível
        // (cliente, estafeta, limpeza, lavagem) — antes só aparecia quando
        // este ecrã era a entrada, e só como ícones sem texto.
        actions: widget.comoEntrada
            ? acoesDaEntradaDoPrestador(context, modoAtual: 'cleaner')
            : const [ProfileSwitcherButton(modoAtual: 'cleaner', comTexto: true)],
      ),
      body: !store.profileLoaded
          ? const Center(child: CircularProgressIndicator())
          : profile == null
              ? _InviteView(onApply: _openApply)
              : switch (profile.approvalStatus) {
                  'approved' => _PanelView(store: store, roles: _roles),
                  'pending' => _StatusView(
                      icon: Icons.hourglass_top,
                      color: context.tema.aviso,
                      title: 'Candidatura em análise',
                      subtitle:
                          'A equipa Bora está a rever os teus dados. '
                          'Avisamos-te assim que estiver aprovada.',
                      // [26/10/2026] O que falta, com um botão por item para
                      // enviar aqui mesmo (mesma regra do painel).
                      extra: const PrestadorDocumentosEmFalta(papel: 'cleaner'),
                    ),
                  // [01/11/2026 · B8] Motivo, até quando, quem decidiu e
                  // "Pedir revisão" (Diretiva 2024/2831 art. 11.º).
                  'suspended' => const ContaSuspensaView(
                      tiposConta: {'limpeza'},
                      tituloSemRegisto: 'Conta suspensa para revisão',
                      textoSemRegisto:
                          'A tua conta está em revisão pela equipa Bora. '
                          'Fala connosco para saberes mais.',
                    ),
                  _ => _RejectedView(
                      reason: profile.rejectionReason,
                      onReapply: _openApply,
                    ),
                },
    );
  }

  void _openApply() {
    Navigator.push(
      context,
      MaterialPageRoute(
        // MULTI-PAPEL: se já é estafeta, pré-preenche com os dados do driver.
        builder: (_) => CleanerApplyScreen(prefill: _roles.driverProfile),
      ),
    ).then((_) {
      if (mounted) context.read<CleanerStore>().loadProfile();
    });
  }
}

// ─── estados sem painel ──────────────────────────────────────────────────────

class _InviteView extends StatelessWidget {
  const _InviteView({required this.onApply});
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Spacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: context.tema.marcaLavada,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.cleaning_services,
                  size: 48, color: context.tema.marcaTexto),
            ),
          ),
          const SizedBox(height: Spacing.lg),
          Text(
            'Ganha com limpezas',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: context.tema.texto,
                ),
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            'Recebe 85% de cada limpeza + o valor dos produtos quando os '
            'levas. Tu escolhes os dias, as horas e a zona onde trabalhas.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.tema.textoSecundario, height: 1.4),
          ),
          const SizedBox(height: Spacing.xl),
          BoraPrimaryButton(
            label: 'Quero candidatar-me',
            icon: Icons.arrow_forward,
            onPressed: onApply,
          ),
        ],
      ),
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.extra,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  /// Por baixo do texto (a candidatura pendente mostra o que falta).
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    // Rola: a lista do que falta pode não caber num ecrã pequeno.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // [20/10/2026] Candidatura nova: o comprovativo de atividade é o
            // que falta para a aprovação andar (aviso com botão Enviar).
            const AvisoAtividadeBanner(
                margem: EdgeInsets.only(bottom: Spacing.lg), emCandidatura: true),
            Icon(icon, size: 64, color: color),
            const SizedBox(height: Spacing.lg),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto)),
            const SizedBox(height: Spacing.sm),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.tema.textoSecundario, height: 1.4)),
            if (extra != null) ...[
              const SizedBox(height: Spacing.xl),
              extra!,
            ],
          ],
        ),
      ),
    );
  }
}

class _RejectedView extends StatelessWidget {
  const _RejectedView({required this.reason, required this.onReapply});
  final String? reason;
  final VoidCallback onReapply;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Spacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.cancel_outlined, size: 64, color: context.tema.erro),
          const SizedBox(height: Spacing.lg),
          Text('Candidatura recusada',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: context.tema.texto)),
          if (reason != null && reason!.isNotEmpty) ...[
            const SizedBox(height: Spacing.sm),
            Text('Motivo: $reason',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.tema.textoSecundario)),
          ],
          const SizedBox(height: Spacing.xl),
          BoraPrimaryButton(
            label: 'Candidatar de novo',
            icon: Icons.refresh,
            onPressed: onReapply,
          ),
        ],
      ),
    );
  }
}

// ─── painel aprovado ─────────────────────────────────────────────────────────

class _PanelView extends StatelessWidget {
  const _PanelView({required this.store, required this.roles});
  final CleanerStore store;
  final RolesSummary roles;

  Future<void> _switchToDriver(BuildContext context) async {
    final nav = Navigator.of(context);
    await context.read<SessionStore>().setRole(UserRole.driver);
    // _RootNavigator (na raiz) reconstrói para a home do estafeta.
    nav.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final profile = store.profile!;
    return RefreshIndicator(
      onRefresh: () async {
        await store.loadWork();
      },
      child: ListView(
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          // [21/12/2026] recibo-ao-cliente: ainda não autorizou a Bora a cobrar por ele → "Autorizar".
          const AutorizacaoEmFaltaFaixa(margem: EdgeInsets.only(bottom: Spacing.md)),
          // [10/10/2026] O que pode calar a oferta de limpeza (volume do
          // alarme, canal, "Não incomodar"…) + "Corrigir". Só se ela estiver
          // a receber limpezas.
          AvisoToqueBanner(
            ativo: profile.isActive,
            margem: const EdgeInsets.only(bottom: Spacing.md),
          ),
          // [20/10/2026] Falta o comprovativo de atividade — aviso, não bloqueia.
          const AvisoAtividadeBanner(margem: EdgeInsets.only(bottom: Spacing.md)),
          // [10/11/2026] Faltam dados para as Finanças (DAC7) — aviso, não bloqueia.
          const AvisoDadosFiscaisEmFalta(
              papel: 'limpeza', semComprovativo: true,
              margem: EdgeInsets.only(bottom: Spacing.md)),
          // Missão m2 (08/11/2026): limpeza aceite para outro dia — cartão
          // pequeno aqui, nunca na faixa "a decorrer".
          const ProximoTrabalhoCard(
              categoria: 'limpeza', margem: EdgeInsets.only(bottom: Spacing.md)),
          // O total do dia de TUDO o que ela faz — o mesmo cartão dos ecrãs
          // do estafeta, do TVDE e da lavagem.
          GanhoDeHojeCard(recarregarQuando: store),
          const SizedBox(height: Spacing.lg),

          // Disponibilidade geral (interruptor da própria)
          Container(
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(
              color: context.tema.superficie,
              borderRadius: BorderRadius.circular(context.tema.raioLg),
              border: Border.all(color: context.tema.divisor),
            ),
            child: Row(
              children: [
                Icon(
                  profile.isActive
                      ? Icons.check_circle
                      : Icons.pause_circle_filled,
                  color: profile.isActive
                      ? context.tema.marcaTexto
                      : context.tema.textoSuave,
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.isActive
                            ? 'A receber novas limpezas'
                            : 'Em pausa — sem novas ofertas',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: context.tema.texto),
                      ),
                      if (profile.ratingsCount > 0)
                        Text(
                          '★ ${profile.ratingAvg.toStringAsFixed(1)} '
                          '(${profile.ratingsCount}) · '
                          '${profile.cleaningsDone} limpezas',
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                _DisponivelSwitch(store: store, activo: profile.isActive),
              ],
            ),
          ),
          const SizedBox(height: Spacing.lg),

          // MULTI-PAPEL: convite/troca para Entregas e Viagens (estafeta).
          // M10 2.11 (09/11/2026): com o Bora Motorista fechado
          // (`tvde_app_visivel` = false) só se fala de Entregas.
          MultiRoleSwitchCard(
            icon: Icons.two_wheeler,
            otherStatus: roles.driverStatus,
            inviteTitle: TvdeVisibilidade.aberto
                ? 'Trabalha também em Entregas e Viagens?'
                : 'Trabalha também em Entregas?',
            inviteSubtitle:
                'Usa a mesma conta e ganha nas duas frentes. Só pedimos o '
                'veículo e os documentos.',
            activeTitle: TvdeVisibilidade.aberto
                ? 'As minhas Entregas e Viagens'
                : 'As minhas Entregas',
            pendingTitle: 'Candidatura a estafeta em análise',
            onInvite: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    DriverRoleApplyScreen(prefill: roles.cleanerProfile),
              ),
            ),
            onOpen: () => _switchToDriver(context),
          ),
          const SizedBox(height: Spacing.lg),

          // Atalhos
          Row(
            children: [
              Expanded(
                child: _ShortcutCard(
                  icon: Icons.event_available,
                  label: 'A minha disponibilidade',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CleanerAvailabilityScreen()),
                  ),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _ShortcutCard(
                  icon: Icons.payments_outlined,
                  label: 'Ganhos',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const GanhosScreen()),
                  ),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _ShortcutCard(
                  icon: Icons.history,
                  label: 'Histórico',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CleanerHistoryScreen()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.md),
          Row(
            children: [
              Expanded(
                child: _ShortcutCard(
                  icon: Icons.support_agent_outlined,
                  label: 'Suporte',
                  // Mesmo canal do estafeta (BoraIA + WhatsApp + Email).
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const BoraSupportSheet(),
                  ),
                ),
              ),
              const SizedBox(width: Spacing.md),
              const Expanded(child: SizedBox()),
            ],
          ),
          const SizedBox(height: Spacing.lg),

          if (store.slots.isEmpty) ...[
            InkWell(
              borderRadius: BorderRadius.circular(context.tema.raioLg),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const CleanerAvailabilityScreen()),
              ),
              child: Container(
                padding: const EdgeInsets.all(Spacing.md),
                decoration: BoxDecoration(
                  color: context.tema.aviso.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(context.tema.raioLg),
                  border: Border.all(
                      color: context.tema.aviso.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: context.tema.aviso),
                    const SizedBox(width: Spacing.md),
                    Expanded(
                      child: Text(
                        'Ainda não marcaste a tua disponibilidade — sem ela '
                        'não recebes ofertas. Toca aqui para marcar os teus '
                        'dias e horas.',
                        style: TextStyle(color: context.tema.texto),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: context.tema.aviso),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Spacing.lg),
          ],

          // Ofertas pendentes
          if (store.offers.isNotEmpty) ...[
            const _SectionLabel('Novas ofertas'),
            for (final b in store.offers)
              _OfferCard(booking: b, store: store),
            const SizedBox(height: Spacing.md),
          ],

          // Agenda ativa
          const _SectionLabel('As minhas limpezas'),
          if (store.agenda.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.md),
              child: Text(
                'Sem limpezas marcadas. As novas ofertas aparecem aqui.',
                style: TextStyle(color: context.tema.textoSecundario),
              ),
            )
          else
            for (final b in store.agenda) _AgendaCard(booking: b, store: store),
          const SizedBox(height: Spacing.xl),
        ],
      ),
    );
  }
}

/// [PADRAO_BORA 3.13 · 05/09] O interruptor "estou disponível" da profissional.
///
/// Widget próprio só por causa do guarda: estava `onChanged: store.busy ? null
/// : …`, ou seja qualquer outra operação do `CleanerStore` a meio deixava-a
/// sem se conseguir pôr disponível (ou indisponível, que é pior — é assim que
/// se recusa trabalho). O painel à volta é sem estado; extrair vinte linhas
/// sai mais barato e mais seguro do que reescrever as duzentas do painel.
class _DisponivelSwitch extends StatefulWidget {
  const _DisponivelSwitch({required this.store, required this.activo});
  final CleanerStore store;
  final bool activo;

  @override
  State<_DisponivelSwitch> createState() => _DisponivelSwitchState();
}

class _DisponivelSwitchState extends State<_DisponivelSwitch> {
  bool _aGuardar = false;

  Future<void> _alternar(bool v) async {
    if (_aGuardar) return;
    setState(() => _aGuardar = true);
    try {
      await widget.store.setProfile(isActive: v);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Não foi possível mudar a disponibilidade.')));
      }
    }
    if (mounted) setState(() => _aGuardar = false);
  }

  @override
  Widget build(BuildContext context) => Switch(
        value: widget.activo,
        activeThumbColor: context.tema.marca,
        onChanged: _aGuardar ? null : _alternar,
      );
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.divisor),
        ),
        child: Column(
          children: [
            Icon(icon, color: context.tema.marcaTexto, size: 28),
            const SizedBox(height: Spacing.xs),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: context.tema.texto)),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: Text(text,
          style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: context.tema.texto)),
    );
  }
}

/// Dia e hora de LISBOA (01/11/2026: estava no fuso do telemóvel, ao
/// contrário do acompanhamento do cliente e do painel).
String _fmtWhen(DateTime instante) {
  final d = paredeLisboa(instante);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} às ${two(d.hour)}:${two(d.minute)}';
}

/// Taxa de deslocação (19/11/2026): já está dentro do "Ganhas" e é toda da
/// profissional. "\ninclui €29,00 de deslocação (28,6 km de estrada)".
String _deslocacao(CleaningBooking b) {
  // Equipa (19/11/2026): "Equipa de 2 — tu e mais 1".
  final equipa = b.isTeam
      ? '\nEquipa de ${b.teamSize} — tu e mais ${b.teamSize - 1}'
      : '';
  if (b.travelFeeCents <= 0) return equipa;
  final km = b.travelDistanceKm;
  return '$equipa\ninclui ${CleaningLabels.euro(b.travelFeeCents)} de deslocação'
      '${km == null ? '' : ' (${CleaningLabels.km(km)} km de estrada)'}';
}

/// S4 (01/11/2026): "Semanal"/"Quinzenal" e "Cliente habitual" na oferta e
/// na agenda — a profissional percebe que é uma série que se repete com ela.
class _SelosDaSerie extends StatelessWidget {
  const _SelosDaSerie({required this.booking, required this.habitual});
  final CleaningBooking booking;
  final bool habitual;

  @override
  Widget build(BuildContext context) {
    if (!booking.isRecurring && !habitual) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.xs),
      child: Wrap(
        spacing: Spacing.xs,
        runSpacing: Spacing.xs,
        children: [
          if (booking.isRecurring)
            SeloLimpeza(
              booking.recurrenceLabel,
              key: Key('cleaner_selo_serie_${booking.id}'),
              tamanho: 13,
            ),
          if (habitual)
            SeloLimpeza(
              'Cliente habitual',
              key: Key('cleaner_selo_habitual_${booking.id}'),
              icone: Icons.favorite,
              tamanho: 13,
            ),
        ],
      ),
    );
  }
}

class _OfferCard extends StatefulWidget {
  const _OfferCard({required this.booking, required this.store});
  final CleaningBooking booking;
  final CleanerStore store;

  @override
  State<_OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends State<_OfferCard> {
  CleaningBooking get booking => widget.booking;
  CleanerStore get store => widget.store;

  /// [PADRAO_BORA 3.13 · 05/09] Guarda LOCAL desta oferta. Antes, os dois
  /// botões dependiam do `busy` GLOBAL do `CleanerStore`: bastava outra
  /// operação a meio — um refresh, a agenda a carregar — para "Recusar" e
  /// "Aceitar" nascerem mortos. E esta oferta EXPIRA ("Expira em X min"): um
  /// botão morto durante alguns segundos é a oferta a perder-se sozinha nas
  /// mãos da profissional. Mesma cicatriz da corrida real de 05/09/2026.
  bool _respondendo = false;

  Future<void> _responder(Future<void> Function() accao, String msgOk) async {
    if (_respondendo) return;
    setState(() => _respondendo = true);
    await _run(context, accao, msgOk);
    if (mounted) setState(() => _respondendo = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final minsLeft =
        b.offerExpiresAt?.difference(DateTime.now()).inMinutes;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.marcaLavada,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.marca, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${b.typeLabel} · ${b.sizeLabel}',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: context.tema.texto)),
            const SizedBox(height: 2),
            Text(
              '${_fmtWhen(b.scheduledAt)} · ${b.addressCity}\n'
              'Ganhas ${CleaningLabels.euro(b.cleanerEarningsCents)}'
              '${b.productsBy == 'cleaner' ? ' (produtos incluídos)' : ''}'
              '${_deslocacao(b)}',
              style: TextStyle(
                  color: context.tema.textoSecundario, height: 1.4),
            ),
            _SelosDaSerie(booking: b, habitual: store.clienteHabitual(b)),
            // GUIA (15/10): o que fazer e o que levar, já antes de aceitar.
            GuiaLimpezaCaixa(booking: b),
            if (minsLeft != null && minsLeft >= 0)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.xs),
                child: Text('Expira em $minsLeft min',
                    style: TextStyle(
                        color: context.tema.aviso,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _respondendo
                        ? null
                        : () => _responder(() => store.rejectBooking(b.id),
                            'Oferta recusada.'),
                    child: const Text('Recusar'),
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: context.tema.acao),
                    onPressed: _respondendo
                        ? null
                        : () => _responder(() => store.acceptBooking(b.id),
                            'Limpeza aceite! 🎉'),
                    child: const Text('Aceitar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<void> Function() action,
      String successMsg) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(successMsg)));
    } catch (e) {
      final expired = e.toString().contains('offer');
      messenger.showSnackBar(SnackBar(
          content: Text(expired
              ? 'Esta oferta já não está disponível.'
              : 'Não foi possível concluir. Tenta de novo.')));
    }
  }
}

class _AgendaCard extends StatefulWidget {
  const _AgendaCard({required this.booking, required this.store});
  final CleaningBooking booking;
  final CleanerStore store;

  @override
  State<_AgendaCard> createState() => _AgendaCardState();
}

class _AgendaCardState extends State<_AgendaCard> {
  CleaningBooking get booking => widget.booking;
  CleanerStore get store => widget.store;

  Map<String, dynamic>? _client;

  @override
  void initState() {
    super.initState();
    // Card público do cliente (nome/foto/telefone) — identidade só depois
    // de aceitar, padrão TVDE D2.
    store.clientCard(booking.id).then((c) {
      if (mounted) setState(() => _client = c);
    });
  }

  Future<void> _callClient() async {
    final phone = _client?['phone'] as String?;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.divisor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${b.typeLabel} · ${b.sizeLabel}',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.tema.texto)),
                ),
                Text(b.status.labelPt,
                    style: TextStyle(
                        color: context.tema.marcaTexto,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${_fmtWhen(b.scheduledAt)}\n'
              '${b.addressStreet}, ${b.addressCity} ${b.addressPostal}'
              '${b.notes.isNotEmpty ? '\nNota: ${b.notes}' : ''}\n'
              'Ganhas ${CleaningLabels.euro(b.cleanerEarningsCents)} · '
              '${b.paymentMethod == 'cash' ? 'Dinheiro no local' : 'Pago na app'}'
              '${_deslocacao(b)}',
              style: TextStyle(
                  color: context.tema.textoSecundario, height: 1.4),
            ),
            _SelosDaSerie(booking: b, habitual: store.clienteHabitual(b)),
            // ABRIR A ROTA (2026-08-29): o motorista tem mapa, quem limpa
            // tinha a morada escrita e copiava-a a mao.
            Align(
              alignment: Alignment.centerLeft,
              // Sem coordenadas: o modelo da limpeza nao as traz, so a
              // morada escrita. O Google Maps procura por ela na mesma.
              child: BotaoRota(
                morada:
                    '${b.addressStreet}, ${b.addressCity} ${b.addressPostal}',
              ),
            ),
            // GUIA (15/10): o que fazer e o que levar nesta limpeza.
            GuiaLimpezaCaixa(booking: b),
            // PLANOS (28/11): empresa, tarefas e acesso (só no dia).
            PlanoLimpezaInfoProfissional(booking: b),
            // Badge de cobrança UNIFICADO (mesmo widget do delivery/TVDE):
            // dinheiro → cobrar o total; card/MB Way → já pago (não cobrar).
            const SizedBox(height: 6),
            CollectBadge(
              state: b.paymentMethod == 'cash'
                  ? CollectState.collectCash
                  : CollectState.paidOnline,
              // Equipa: cada profissional recebe só a sua parte.
              amountCents: b.paymentMethod == 'cash' ? b.myShareCents : null,
            ),
            const SizedBox(height: Spacing.sm),
            // Cliente (nome/foto) + comunicação — só com serviço em curso.
            if (const [
              CleaningStatus.accepted,
              CleaningStatus.onTheWay,
              CleaningStatus.inProgress,
              CleaningStatus.done,
            ].contains(b.status)) ...[
              // Parte 7 — durante o serviço (a caminho / em curso / concluir), se
              // for dinheiro, lembrete GRANDE de cobrar (antes era uma linha tímida).
              if (b.paymentMethod == 'cash')
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: Spacing.sm),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: context.tema.avisoFundo,
                    borderRadius: BorderRadius.circular(context.tema.raioLg),
                    border:
                        Border.all(color: Colors.orange.shade400, width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.payments,
                          color: context.tema.avisoTextoForte, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'RECEBER ${CleaningLabels.euro(b.myShareCents)} EM DINHEIRO',
                          style: TextStyle(
                            color: context.tema.avisoTextoForte,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: context.tema.marcaLavada,
                    backgroundImage:
                        (_client?['photo_url'] as String?)?.isNotEmpty == true
                            ? NetworkImage(_client!['photo_url'] as String)
                            : null,
                    child: (_client?['photo_url'] as String?)?.isNotEmpty == true
                        ? null
                        : Icon(Icons.person,
                            size: 18, color: context.tema.marcaTexto),
                  ),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(
                      (_client?['name'] as String?)?.isNotEmpty == true
                          ? _client!['name'] as String
                          : 'Cliente',
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: context.tema.texto),
                    ),
                  ),
                  CleaningChatButton(
                    bookingId: b.id,
                    myRole: 'cleaner',
                    title: (_client?['name'] as String?)?.isNotEmpty == true
                        ? _client!['name'] as String
                        : 'Cliente',
                    otherPhone: _client?['phone'] as String?,
                    compact: true,
                  ),
                  if ((_client?['phone'] as String?)?.isNotEmpty == true)
                    IconButton(
                      onPressed: _callClient,
                      tooltip: 'Ligar',
                      icon: Icon(Icons.call, color: context.tema.marcaTexto),
                    ),
                ],
              ),
              const SizedBox(height: Spacing.sm),
            ],
            _actionRow(context),
          ],
        ),
      ),
    );
  }

  Widget _actionRow(BuildContext context) {
    final b = booking;
    switch (b.status) {
      case CleaningStatus.accepted:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: context.tema.acao),
                    onPressed: _agindo
                        ? null
                        : () => _safe(context, () async {
                              await store.markOnTheWay(b.id);
                              if (context.mounted) {
                                await ServicoLocalizacao.instance.pedir(context);
                              }
                            }),
                    icon: const Icon(Icons.directions_walk, size: 18),
                    label: const Text('A caminho'),
                  ),
                ),
                _menu(context),
              ],
            ),
            // Regra de 24/11/2026: só há deslocação paga com "A caminho" marcado.
            Padding(
              padding: const EdgeInsets.only(top: Spacing.xs),
              child: Text(
                'Toca em «A caminho» quando saíres. Se o cliente cancelar quando já estás a caminho, recebes a deslocação.',
                key: const Key('limpeza_dica_deslocacao'),
                style: TextStyle(color: context.tema.textoSecundario, fontSize: 12),
              ),
            ),
          ],
        );
      case CleaningStatus.onTheWay:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 30/11/2026: fotos ANTES ao chegar (só com o servidor pronto).
            FotosLimpezaProfissional(
                bookingId: b.id, podeAntes: true, podeDepois: false),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style:
                        FilledButton.styleFrom(backgroundColor: context.tema.acao),
                    onPressed:
                        _agindo ? null : () => _safe(context, () => store.markStarted(b.id)),
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Iniciar limpeza'),
                  ),
                ),
                _menu(context),
              ],
            ),
          ],
        );
      case CleaningStatus.inProgress:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 30/11/2026: «O cliente pede mais 1 h» e as fotos antes/depois.
            PedidoTempoExtraProfissional(bookingId: b.id),
            FotosLimpezaProfissional(
                bookingId: b.id, podeAntes: true, podeDepois: true),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              onPressed: _agindo
                  ? null
                  : () => _safe(context, () => store.markDone(b.id),
                      aoTerminar: true),
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Concluir limpeza'),
            ),
          ],
        );
      case CleaningStatus.done:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'À espera da confirmação do cliente (automática em 24 h).',
              style: TextStyle(color: context.tema.textoSuave, fontSize: 12),
            ),
            const SizedBox(height: Spacing.sm),
            OutlinedButton.icon(
              onPressed: () => _rateClient(context),
              icon: const Icon(Icons.star_border, size: 18),
              label: const Text('Avaliar o cliente'),
            ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  /// Avaliação do cliente pela profissional (avaliação bidirecional — paridade
  /// TVDE/delivery; a mesma RPC cleaning_submit_rating deteta o sujeito).
  Future<void> _rateClient(BuildContext context) async {
    var stars = 5;
    final commentCtrl = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Como foi o cliente?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: () => setDialogState(() => stars = i),
                      tooltip: i == 1 ? '1 estrela' : '$i estrelas',
                      icon: Icon(i <= stars ? Icons.star : Icons.star_border,
                          color: ctx.tema.aviso, size: 30),
                    ),
                ],
              ),
              TextField(
                controller: commentCtrl,
                maxLines: 2,
                decoration:
                    const InputDecoration(hintText: 'Comentário (opcional)'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Agora não')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Enviar')),
          ],
        ),
      ),
    );
    if (submitted != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await store.rateClient(booking.id, stars, comment: commentCtrl.text.trim());
      messenger.showSnackBar(
          const SnackBar(content: Text('Obrigado pela avaliação! 💚')));
    } catch (e) {
      final already = e.toString().contains('already_rated');
      messenger.showSnackBar(SnackBar(
          content: Text(already
              ? 'Já avaliaste este cliente.'
              : 'Não foi possível enviar a avaliação.')));
    }
  }

  /// Menu com cancelar / no-show (só quando aplicável).
  Widget _menu(BuildContext context) {
    final b = booking;
    final canNoShow = DateTime.now().isAfter(b.scheduledAt);
    return PopupMenuButton<String>(
      tooltip: 'Mais opções',
      icon: Icon(Icons.more_vert, color: context.tema.textoSecundario),
      onSelected: (v) {
        if (v == 'cancel') _confirmCancel(context);
        if (v == 'no_show') _confirmNoShow(context);
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
            value: 'cancel', child: Text('Cancelar esta limpeza')),
        if (canNoShow)
          const PopupMenuItem(
              value: 'no_show', child: Text('Cliente não apareceu')),
      ],
    );
  }

  Future<void> _confirmCancel(BuildContext context) async {
    final b = booking;
    final hoursLeft =
        b.scheduledAt.difference(DateTime.now()).inMinutes / 60.0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar esta limpeza?'),
        content: Text(hoursLeft < 24
            ? 'Faltam menos de 24 h — este cancelamento conta para o limite '
                'de cancelamentos tardios (3 em 30 dias suspende a conta). '
                'A reserva volta para as outras profissionais.'
            : 'A reserva volta para as outras profissionais.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Manter')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Cancelar limpeza',
                  style: TextStyle(color: ctx.tema.erro))),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await _safe(context, () => store.cancelBooking(b.id));
    }
  }

  Future<void> _confirmNoShow(BuildContext context) async {
    final b = booking;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cliente não apareceu?'),
        content: const Text(
            'Só marca não comparência se estás na morada à hora marcada e o '
            'cliente não responde. É aplicada a taxa de 100% ao cliente.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Voltar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Marcar não comparência',
                  style: TextStyle(color: ctx.tema.erro))),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await _safe(context, () => store.cancelBooking(b.id, noShow: true));
    }
  }

  /// [aoTerminar] marca a ULTIMA accao da limpeza. Ate 2026-08-29 a
  /// profissional ficava presa neste ecra depois de concluir, ate carregar na
  /// setinha — o Danilo apanhou isso no teste ao vivo. Agora volta sozinha ao
  /// ecra de onde veio; a avaliacao do cliente continua aqui enquanto o
  /// pedido esperar a confirmacao dele.
  /// [PADRAO_BORA 3.13 · 05/09] Guarda LOCAL das acções deste cartão ("A
  /// caminho", "Iniciar limpeza", "Concluir limpeza"). Dependiam do `busy`
  /// GLOBAL do `CleanerStore` — qualquer outra operação a meio deixava a
  /// profissional sem conseguir marcar o fim do trabalho dela.
  bool _agindo = false;

  Future<void> _safe(BuildContext context, Future<void> Function() fn,
      {bool aoTerminar = false}) async {
    if (_agindo) return;
    setState(() => _agindo = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await fn();
      if (aoTerminar) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Limpeza concluída. Podes avaliar o cliente em '
                '"A minha Limpeza".')));
        if (navigator.canPop()) navigator.pop();
      }
    } catch (e) {
      // 30/11/2026: o servidor recusa concluir sem as fotos (com o interruptor ligado).
      messenger.showSnackBar(SnackBar(
          content: Text(e.toString().contains('faltam_fotos')
              ? mensagemQualidade(e)
              : 'Não foi possível concluir. Tenta de novo.')));
    }
    // Reposto SEMPRE, também quando falha: um botão que fica a rodar para
    // sempre é o mesmo defeito por outra porta.
    if (mounted) setState(() => _agindo = false);
  }
}
