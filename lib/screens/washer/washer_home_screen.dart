import '../../services/push_token_service.dart';
import '../prestador_autorizacao_screen.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../models/carwash_models.dart';
import '../../widgets/aviso_atividade_banner.dart';
import '../../widgets/proximo_trabalho_card.dart';
import '../../widgets/aviso_toque_banner.dart';
import '../../widgets/botao_rota.dart';
import '../../widgets/ganho_de_hoje_card.dart';
import '../../widgets/portao_do_prestador.dart';
import '../../widgets/prestador_documentos_em_falta.dart';
import '../../services/carwash_upload_service.dart';
import '../../services/servico_localizacao.dart';
import '../../stores/washer_store.dart';
import '../../utils/safe_image_picker.dart';
import '../prestador/conta_suspensa_screen.dart';
import '../shared/carwash_chat_screen.dart';
import '../../widgets/aviso_dados_fiscais_em_falta.dart';
import 'washer_pickup_photos_screen.dart';

/// LAVAGEM AUTO — ecrã do lavador.
/// Ofertas rotativas com prazo + trabalho em curso com os botões de estado.
class WasherHomeScreen extends StatefulWidget {
  const WasherHomeScreen({super.key, this.comoEntrada = false});

  /// true quando este ecrã é a entrada da pessoa na app (só faz lavagens, ou
  /// o perfil de estafeta ainda não foi aprovado) — ver `PortaoDoPrestador`.
  final bool comoEntrada;

  @override
  State<WasherHomeScreen> createState() => _WasherHomeScreenState();
}

class _WasherHomeScreenState extends State<WasherHomeScreen> {
  /// [ronda 04/10 · app-estafeta #9] Trava de toque duplo: enquanto um botão
  /// (aceitar, passar, avançar) está a gravar, os outros ficam desligados.
  bool _aAgir = false;

  Future<void> _comTrava(Future<void> Function() acao) async {
    if (_aAgir) return;
    setState(() => _aAgir = true);
    try {
      await acao();
    } finally {
      if (mounted) setState(() => _aAgir = false);
    }
  }

  @override
  void initState() {
    super.initState();
    // Sem isto, quem for aprovado com a app JA ABERTA fica sem
    // aparelho registado ate reiniciar — e um pedido que chegue
    // nesse intervalo nao toca a ninguem. O portao de autenticacao
    // no main.dart apanha o arranque; isto apanha o meio da sessao.
    PushTokenService.registerForRole('washer').ignore();
    // Modelo intermediário (21/12): sem autorização não há trabalhos novos.
    PrestadorAutorizacaoScreen.verificar(context);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final s = context.read<WasherStore>();
      await s.loadProfile();
      await s.refreshAll();
    });
  }

  Future<void> _call(String phone) async {
    if (phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  void _erro(String? msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg ?? 'Não foi possível concluir.')),
    );
  }

  Future<void> _avancar(CarwashBooking b) async {
    final store = context.read<WasherStore>();
    bool ok = false;

    switch (b.status) {
      case CarwashStatus.accepted:
        ok = await store.markOnTheWay(b.id);
        if (ok && mounted) await ServicoLocalizacao.instance.pedir(context);
      case CarwashStatus.onTheWay:
        // As 4 fotos vivem no ecrã próprio; ele é que chama markPickedUp.
        final feito = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => WasherPickupPhotosScreen(booking: b),
          ),
        );
        ok = feito == true;
      case CarwashStatus.pickedUp:
        ok = await store.markStarted(b.id);
      case CarwashStatus.inProgress:
        final fotos = await _pedirFotosDepois();
        ok = await store.markDelivering(b.id, photos: fotos);
      case CarwashStatus.delivering:
        ok = await store.markDelivered(b.id);
        // FIM DO TRABALHO — volta sozinho ao ecra de onde veio. Ate 2026-08-29
        // ficava preso aqui ate carregar na setinha, e o Danilo apanhou isso
        // no teste ao vivo.
        if (ok && mounted && Navigator.canPop(context)) {
          Navigator.pop(context);
          return;
        }
      default:
        return;
    }
    if (!ok) _erro(store.lastError);
  }

  /// Fotos do "depois" — OPCIONAIS. O ecrã convida, não obriga.
  Future<List<CarwashPhoto>> _pedirFotosDepois() async {
    // Lido ANTES do primeiro await: o context nao atravessa o gap assincrono.
    final b = context.read<WasherStore>().activeJob;
    if (b == null) return const [];

    final quer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mostra como ficou'),
        content: const Text(
          'Queres juntar fotos do carro lavado? O cliente gosta de ver — '
          'mas é à tua escolha.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Agora não')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tirar fotos')),
        ],
      ),
    );
    if (quer != true) return const [];

    final out = <CarwashPhoto>[];
    for (var i = 0; i < 3; i++) {
      final f = await SafeImagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (f == null) break;
      try {
        final path = await CarwashUploadService.upload(
          f,
          bookingId: b.id,
          kind: 'after',
          tag: 'depois$i',
        );
        out.add(CarwashPhoto(angle: '', url: path));
      } catch (_) {/* opcional — segue sem esta */}
      if (!mounted) break;
      final mais = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text('Queres tirar mais uma?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Chega')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Mais uma')),
          ],
        ),
      );
      if (mais != true) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<WasherStore>();

    if (!store.isWasher) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Lavagem Auto'),
          backgroundColor: context.tema.barraTopo,
          foregroundColor: context.tema.sobreBarraTopo,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.xxl),
            child: Text(
              'A tua conta ainda não está registada como lavador.\n'
              'Fala com a equipa Bora.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
          ),
        ),
      );
    }

    // [01/11/2026 · B8] Banido ou suspenso: antes via "ainda está por
    // aprovar" (enganador). Agora vê o motivo, até quando, quem decidiu e
    // pode pedir revisão (Diretiva 2024/2831 art. 11.º).
    final perfil = store.profile;
    if (perfil != null &&
        (perfil.isBanned ||
            perfil.approvalStatus == 'suspended' ||
            perfil.approvalStatus == 'banned')) {
      return Scaffold(
        backgroundColor: context.tema.fundo,
        appBar: AppBar(
          title: const Text('Lavagem Auto'),
          backgroundColor: context.tema.barraTopo,
          foregroundColor: context.tema.sobreBarraTopo,
          actions: widget.comoEntrada
              ? acoesDaEntradaDoPrestador(context, modoAtual: 'washer')
              : null,
        ),
        body: const ContaSuspensaView(
          tiposConta: {'lavagem'},
          tituloSemRegisto: 'Conta suspensa',
          textoSemRegisto: 'A tua conta de lavador está suspensa pela equipa '
              'Bora. Fala connosco para saberes o motivo.',
        ),
      );
    }

    final ativos = store.jobs.where((j) => j.status.isActive).toList();

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: const Text('Lavagem Auto'),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        actions:
            widget.comoEntrada
                ? acoesDaEntradaDoPrestador(context, modoAtual: 'washer')
                : null,
      ),
      body: RefreshIndicator(
        onRefresh: store.refreshAll,
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            // [21/12/2026] recibo-ao-cliente: ainda não autorizou a Bora a cobrar por ele → "Autorizar".
            const AutorizacaoEmFaltaFaixa(margem: EdgeInsets.only(bottom: Spacing.md)),
            // [10/10/2026] O que pode calar a oferta de lavagem (volume do
            // alarme, canal, "Não incomodar"…) + "Corrigir". Só com a conta
            // aprovada (antes disso não há ofertas).
            AvisoToqueBanner(
              ativo: store.isApproved,
              margem: const EdgeInsets.only(bottom: Spacing.md),
            ),
            // [20/10/2026] Falta o comprovativo de atividade — aviso, não bloqueia.
            AvisoAtividadeBanner(
                margem: const EdgeInsets.only(bottom: Spacing.md),
                emCandidatura: !store.isApproved),
            // [10/11/2026] Faltam dados para as Finanças (DAC7) — aviso, não bloqueia.
            const AvisoDadosFiscaisEmFalta(
                papel: 'lavagem', semComprovativo: true,
                margem: EdgeInsets.only(bottom: Spacing.md)),
            // Missão m2 (08/11/2026): lavagem aceite para outro dia.
            const ProximoTrabalhoCard(
                categoria: 'lavagem', margem: EdgeInsets.only(bottom: Spacing.md)),
            // O total do dia de TUDO o que ele faz — o mesmo cartão dos ecrãs
            // do estafeta, do TVDE e da limpeza.
            GanhoDeHojeCard(recarregarQuando: store),
            const SizedBox(height: Spacing.lg),

            if (!store.isApproved)
              Container(
                padding: const EdgeInsets.all(Spacing.lg),
                margin: const EdgeInsets.only(bottom: Spacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: const Text(
                  'A tua conta ainda está por aprovar. '
                  'Assim que for aprovada começas a receber pedidos.',
                ),
              ),
            // [26/10/2026] Candidatura pendente: o que falta, com um botão por
            // item para enviar aqui mesmo (mesma regra do painel).
            if (store.profile?.approvalStatus == 'pending') ...[
              const PrestadorDocumentosEmFalta(papel: 'washer'),
              const SizedBox(height: Spacing.lg),
            ],

            if (store.offers.isNotEmpty) ...[
              const _Seccao('Pedidos para ti'),
              for (final o in store.offers)
                _OfertaCard(
                  booking: o,
                  onAccept: _aAgir
                      ? null
                      : () => _comTrava(() async {
                            final ok = await store.accept(o.id);
                            if (!ok) _erro(store.lastError);
                          }),
                  onReject: _aAgir
                      ? null
                      : () => _comTrava(() async {
                            final ok = await store.reject(o.id);
                            if (!ok) _erro(store.lastError);
                          }),
                ),
              const SizedBox(height: Spacing.lg),
            ],

            if (ativos.isNotEmpty) ...[
              const _Seccao('A decorrer'),
              for (final j in ativos)
                _TrabalhoCard(
                  booking: j,
                  onAvancar:
                      _aAgir ? null : () => _comTrava(() => _avancar(j)),
                  onCall: () => _call(j.clientPhone),
                  onChat: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CarwashChatScreen(
                        bookingId: j.id,
                        myRole: 'washer',
                        title: 'Cliente',
                        otherPhone: j.clientPhone,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: Spacing.lg),
            ],

            if (store.offers.isEmpty && ativos.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.huge),
                child: Center(
                  child: Text('Sem pedidos de momento.',
                      style: TextStyle(color: context.tema.textoSuave)),
                ),
              ),

            if (store.jobs.any((j) => !j.status.isActive)) ...[
              const _Seccao('Feitos'),
              for (final j in store.jobs.where((j) => !j.status.isActive).take(10))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.check_circle_outline,
                      color: context.tema.textoSuave),
                  title: Text('${j.plate} · ${j.serviceType.label}'),
                  subtitle: Text(j.status.clientLabel),
                  trailing: Text('${j.washerEarningsEur.toStringAsFixed(2)} €',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Seccao extends StatelessWidget {
  const _Seccao(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text(text,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: context.tema.texto)),
      );
}

class _OfertaCard extends StatelessWidget {
  const _OfertaCard({
    required this.booking,
    required this.onAccept,
    required this.onReject,
  });

  final CarwashBooking booking;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.md),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: context.tema.marca, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(b.serviceType.label,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)),
              ),
              Text('${b.washerEarningsEur.toStringAsFixed(2)} €',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: context.tema.marcaTexto)),
            ],
          ),
          const SizedBox(height: 2),
          Text('o que recebes',
              style: TextStyle(fontSize: 11, color: context.tema.textoSuave)),
          const SizedBox(height: Spacing.md),
          _linha(Icons.confirmation_number_outlined,
              '${b.plate}${b.carMakeModel.isEmpty ? '' : ' · ${b.carMakeModel}'}'
              '${b.carColor.isEmpty ? '' : ' · ${b.carColor}'}'),
          Row(
            children: [
              Expanded(child: _linha(Icons.place_outlined, b.addressLine)),
              // ABRIR A ROTA (2026-08-29): vai buscar o carro do cliente e
              // tinha so a morada escrita.
              BotaoRota(
                  morada: b.addressLine, lat: b.lat, lng: b.lng, compacto: true),
            ],
          ),
          if (b.pickupNotes.isNotEmpty)
            _linha(Icons.vpn_key_outlined, b.pickupNotes),
          _linha(Icons.phone_outlined, b.clientPhone),
          _linha(
            Icons.schedule,
            b.whenMode == 'now'
                ? 'Para agora'
                : 'Para ${b.scheduledAt.day}/${b.scheduledAt.month} às '
                    '${b.scheduledAt.hour.toString().padLeft(2, '0')}:'
                    '${b.scheduledAt.minute.toString().padLeft(2, '0')}',
          ),
          const SizedBox(height: Spacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                    onPressed: onReject, child: const Text('Passar')),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: onAccept,
                  style:
                      FilledButton.styleFrom(backgroundColor: context.tema.acao),
                  child: const Text('Aceitar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _linha(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(i, size: 16, color: AppColors.textSubtle),
            const SizedBox(width: Spacing.sm),
            Expanded(
                child: Text(t,
                    style: const TextStyle(color: AppColors.textSecondary))),
          ],
        ),
      );
}

class _TrabalhoCard extends StatelessWidget {
  const _TrabalhoCard({
    required this.booking,
    required this.onAvancar,
    required this.onCall,
    required this.onChat,
  });

  final CarwashBooking booking;
  final VoidCallback? onAvancar;
  final VoidCallback onCall;
  final VoidCallback onChat;

  /// Texto do botão que faz avançar o pedido.
  String get _acao => switch (booking.status) {
        CarwashStatus.accepted => 'A caminho',
        CarwashStatus.onTheWay => 'Recolhi o carro',
        CarwashStatus.pickedUp => 'A lavar',
        CarwashStatus.inProgress => 'A entregar',
        CarwashStatus.delivering => 'Entregue',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.md),
      padding: const EdgeInsets.all(Spacing.lg),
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
                child: Text('${b.plate} · ${b.serviceType.label}',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.sm, vertical: 3),
                decoration: BoxDecoration(
                  color: context.tema.marcaLavada,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(b.status.clientLabel,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: context.tema.marcaTexto)),
              ),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          Text(b.addressLine,
              style: TextStyle(color: context.tema.textoSecundario)),
          if (b.pickupNotes.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(b.pickupNotes,
                style: TextStyle(
                    fontSize: 12, color: context.tema.textoSuave)),
          ],
          const SizedBox(height: Spacing.md),
          Row(
            children: [
              IconButton.outlined(
                  tooltip: 'Ligar ao cliente',
                  onPressed: onCall, icon: const Icon(Icons.phone)),
              const SizedBox(width: Spacing.sm),
              IconButton.outlined(
                  tooltip: 'Falar com o cliente',
                  onPressed: onChat,
                  icon: const Icon(Icons.chat_bubble_outline)),
              const SizedBox(width: Spacing.md),
              if (_acao.isNotEmpty)
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: onAvancar,
                      style: FilledButton.styleFrom(
                          backgroundColor: context.tema.acao),
                      child: Text(_acao,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
