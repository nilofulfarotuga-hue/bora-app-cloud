import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../models/carwash_models.dart';
import '../../../services/carwash_upload_service.dart';
import '../../../stores/carwash_store.dart';
import '../../../utils/euros.dart';
import '../../../widgets/bora/bora_bottom_action_bar.dart';
import '../../../widgets/bora_foto_ecra_inteiro.dart';
import '../../../widgets/recibo_do_servico.dart';
import '../../shared/carwash_chat_screen.dart';
import 'carwash_payment_flow.dart';

import '../../../l10n/tr.dart';

/// LAVAGEM AUTO — acompanhamento do cliente.
/// Barra de estados igual à da entrega + ETA + fotos antes/depois + chat.
class CarwashTrackingScreen extends StatefulWidget {
  const CarwashTrackingScreen({super.key});

  @override
  State<CarwashTrackingScreen> createState() => _CarwashTrackingScreenState();
}

class _CarwashTrackingScreenState extends State<CarwashTrackingScreen>
    with WidgetsBindingObserver {
  String _washerName = '';
  String _washerPhone = '';
  bool _aPagar = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadWasher());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Espelho do servidor ao voltar ao foreground: o realtime pode ter
    // perdido eventos com a app em background.
    if (state == AppLifecycleState.resumed) {
      context.read<CarwashStore>().refreshTracked().then((_) => _loadWasher());
    }
  }

  Future<void> _loadWasher() async {
    final b = context.read<CarwashStore>().tracked;
    if (b?.washerId == null) return;
    try {
      // 23/12/2026: a leitura direta de `washers` vinha sempre vazia (a RLS só
      // deixa ler a própria linha) e o botão Ligar ficava sem número.
      final res = await Supabase.instance.client.rpc(
          'carwash_contacto_lavador',
          params: {'p_booking_id': b!.id});
      final row = res is Map ? Map<String, dynamic>.from(res) : null;
      if (row != null && mounted) {
        setState(() {
          _washerName = (row['name'] ?? '').toString();
          _washerPhone = (row['phone'] ?? '').toString();
        });
      }
    } catch (_) {/* nome do lavador é conforto, não bloqueia */}
  }

  Future<void> _call(String phone) async {
    if (phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _cancelar(CarwashBooking b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Cancelar a lavagem?'.tr),
        content: Text(
          b.status == CarwashStatus.scheduled
              ? 'Ainda ninguém aceitou, por isso não há qualquer custo.'.tr
              : 'Já há um lavador a caminho. Pode haver uma taxa de cancelamento.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Voltar'.tr)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Cancelar lavagem'.tr)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final store = context.read<CarwashStore>();
    final done = await store.cancelBooking(b.id);
    // Se já tinha sido pago, devolve o que exceder a taxa de cancelamento.
    // Prémio do check-in: não houve pagamento; o vale volta sozinho.
    if (done && b.paymentMethod != 'cash' && b.paymentMethod != 'premio' && b.paymentStatus != 'unpaid') {
      await store.reversePayment(b.id);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(done ? 'Lavagem cancelada.' : 'Não foi possível cancelar.'),
    ));
  }

  Future<void> _confirmar(CarwashBooking b) async {
    int estrelas = 5;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Correu tudo bem?'.tr),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Confirme para fechar o pedido.'.tr),
              const SizedBox(height: Spacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '{0} estrelas'.trArgs([i]),
                      onPressed: () => setLocal(() => estrelas = i),
                      icon: Icon(
                        i <= estrelas ? Icons.star : Icons.star_border,
                        color: context.tema.aviso,
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Agora não'.tr)),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Confirmar'.tr)),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await context
        .read<CarwashStore>()
        .confirmCompletion(b.id, rating: estrelas);
  }

  @override
  Widget build(BuildContext context) {
    final b = context.watch<CarwashStore>().tracked;
    if (b == null) {
      return Scaffold(
        body: Center(child: Text('Sem pedido para acompanhar.'.tr)),
      );
    }

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text('A sua lavagem'.tr),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        actions: [
          if (b.washerId != null && b.status.isActive)
            IconButton(
              tooltip: 'Mensagem'.tr,
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CarwashChatScreen(
                    bookingId: b.id,
                    myRole: 'client',
                    title: _washerName.isEmpty ? 'Lavador' : _washerName,
                    otherPhone: _washerPhone,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<CarwashStore>().refreshTracked(),
        child: ListView(
          padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.lg, Spacing.lg,
              BoraBottomActionBar.folgaInferior(context)),
          children: [
            _EstadoCabecalho(booking: b, washerName: _washerName),
            const SizedBox(height: Spacing.lg),
            _BarraEstados(status: b.status),
            // Recibo que o lavador passou (modelo intermediário, 21/12/2026).
            if (b.status == CarwashStatus.completed)
              ReciboDoServicoCartao(
                  key: ValueKey('recibo-lavagem-${b.id}'), categoria: 'lavagem', bookingId: b.id),
            const SizedBox(height: Spacing.xl),

            if (b.washerId != null && b.status.isActive) ...[
              Row(
                children: [
                  // Sem número não há botão: um botão mudo é pior.
                  if (_washerPhone.isNotEmpty) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _call(_washerPhone),
                        icon: const Icon(Icons.phone),
                        label: Text('Ligar'.tr),
                      ),
                    ),
                    const SizedBox(width: Spacing.md),
                  ],
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CarwashChatScreen(
                            bookingId: b.id,
                            myRole: 'client',
                            title: _washerName.isEmpty ? 'Lavador' : _washerName,
                            otherPhone: _washerPhone,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: Text('Mensagem'.tr),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.lg),
            ],

            // Por pagar (cartão/MB WAY): dá uma segunda oportunidade sem
            // obrigar a refazer o pedido.
            if (b.paymentMethod != 'cash' &&
                b.paymentStatus == 'unpaid' &&
                b.status.isActive) ...[
              Container(
                padding: const EdgeInsets.all(Spacing.lg),
                margin: const EdgeInsets.only(bottom: Spacing.lg),
                decoration: BoxDecoration(
                  color: context.tema.aviso.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Falta o pagamento'.tr,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      'Este pedido ainda não foi pago por {0}.'.trArgs([b.paymentMethod == 'card' ? 'cartão' : 'MB WAY']),
                      style: TextStyle(color: context.tema.textoSecundario),
                    ),
                    const SizedBox(height: Spacing.md),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        // [Pedido duplicado · 04/10] trava própria: um 2.º
                        // toque criava um 2.º pagamento (cartão ou MB WAY).
                        onPressed: _aPagar
                            ? null
                            : () async {
                                if (_aPagar) return;
                                setState(() => _aPagar = true);
                                try {
                                  final store = context.read<CarwashStore>();
                                  await CarwashPaymentFlow.pay(
                                      context, store, b);
                                } finally {
                                  if (mounted) {
                                    setState(() => _aPagar = false);
                                  }
                                }
                              },
                        style: FilledButton.styleFrom(
                            backgroundColor: context.tema.acao),
                        child: Text(
                            'Pagar {0} €'.trArgs([b.totalEur.toStringAsFixed(2).replaceAll('.', ',')])),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            _CartaoDados(booking: b),

            if (b.photosBefore.isNotEmpty) ...[
              const SizedBox(height: Spacing.lg),
              _Fotos(
                titulo: 'Como o carro estava na recolha'.tr,
                fotos: b.photosBefore,
              ),
            ],
            if (b.photosAfter.isNotEmpty) ...[
              const SizedBox(height: Spacing.lg),
              _Fotos(titulo: 'Como ficou'.tr, fotos: b.photosAfter),
            ],

            const SizedBox(height: Spacing.xl),

            if (b.status == CarwashStatus.delivered)
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: () => _confirmar(b),
                  style:
                      FilledButton.styleFrom(backgroundColor: context.tema.acao),
                  child: Text('Está tudo certo — fechar pedido'.tr),
                ),
              ),

            if (b.status == CarwashStatus.scheduled ||
                b.status == CarwashStatus.accepted ||
                b.status == CarwashStatus.onTheWay) ...[
              const SizedBox(height: Spacing.sm),
              TextButton(
                onPressed: () => _cancelar(b),
                child: Text('Cancelar lavagem'.tr,
                    style: TextStyle(color: context.tema.erro)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EstadoCabecalho extends StatelessWidget {
  const _EstadoCabecalho({required this.booking, required this.washerName});
  final CarwashBooking booking;
  final String washerName;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    String subtitulo;
    if (b.status == CarwashStatus.scheduled) {
      subtitulo = 'Estamos a procurar um lavador perto de si.'.tr;
    } else if (b.showsEta && b.etaAt != null) {
      final h = b.etaAt!;
      subtitulo = 'Chega daqui a ~{0} min (por volta das {1}:{2}).'.trArgs([b.etaMinutes, h.hour.toString().padLeft(2, '0'), h.minute.toString().padLeft(2, '0')]);
    } else {
      subtitulo = switch (b.status) {
        CarwashStatus.pickedUp => 'O carro já está com o lavador.'.tr,
        CarwashStatus.inProgress => 'A lavagem está a decorrer.'.tr,
        CarwashStatus.delivering => 'O carro está lavado e a caminho de volta.'.tr,
        CarwashStatus.delivered => 'O carro foi entregue. Confirme para fechar.'.tr,
        CarwashStatus.completed => 'Pedido fechado. Obrigado!'.tr,
        CarwashStatus.cancelled => 'Este pedido foi cancelado.'.tr,
        _ => '',
      };
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            b.status.clientLabel,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: context.tema.texto,
            ),
          ),
          if (washerName.isNotEmpty && b.status.isActive) ...[
            const SizedBox(height: 2),
            Text('com {0}'.trArgs([washerName]),
                style: TextStyle(color: context.tema.textoSecundario)),
          ],
          const SizedBox(height: Spacing.xs),
          Text(subtitulo,
              style: TextStyle(
                  color: context.tema.textoSecundario, height: 1.35)),
        ],
      ),
    );
  }
}

class _BarraEstados extends StatelessWidget {
  const _BarraEstados({required this.status});
  final CarwashStatus status;

  @override
  Widget build(BuildContext context) {
    if (status == CarwashStatus.cancelled) return const SizedBox.shrink();
    final atual = status.step;

    return Column(
      children: [
        for (var i = 0; i < kCarwashSteps.length; i++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i <= atual ? context.tema.marca : context.tema.divisor,
                    ),
                    child: i < atual
                        ? Icon(Icons.check, size: 14, color: context.tema.sobreMarca)
                        : null,
                  ),
                  if (i < kCarwashSteps.length - 1)
                    Container(
                      width: 2,
                      height: 26,
                      color: i < atual ? context.tema.marca : context.tema.divisor,
                    ),
                ],
              ),
              const SizedBox(width: Spacing.md),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  kCarwashSteps[i],
                  style: TextStyle(
                    fontWeight: i == atual ? FontWeight.w800 : FontWeight.w400,
                    color: i <= atual
                        ? context.tema.texto
                        : context.tema.textoSuave,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _CartaoDados extends StatelessWidget {
  const _CartaoDados({required this.booking});
  final CarwashBooking booking;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        children: [
          _linha('Serviço'.tr, b.serviceType.label),
          _linha('Matrícula'.tr, b.plate),
          if (b.carMakeModel.isNotEmpty) _linha('Carro', b.carMakeModel),
          _linha('Onde'.tr, b.addressLine),
          _linha('Pagamento'.tr,
              switch (b.paymentMethod) {
                'card' => 'Cartão',
                'mbway' => 'MB WAY'.tr,
                'premio' => 'Prémio do check-in (pago pela Bora)'.tr,
                _ => 'Dinheiro'.tr,
              }),
          const Divider(height: Spacing.xl),
          // Prémio do check-in (28/11/2026): já descontado no total.
          if (b.checkinPremioCents > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.sm),
              child: Row(children: [
                Expanded(child: Text('Prémio do check-in'.tr)),
                Text('- ${eur(b.checkinPremioCents / 100.0)}'),
              ]),
            ),
          Row(
            children: [
              Expanded(
                child: Text('Total'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              Text(eur(b.totalEur), // app-15-11: "12,50 €"
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: context.tema.marcaTexto)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _linha(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              child: Text(k,
                  style: const TextStyle(color: AppColors.textSubtle)),
            ),
            Expanded(
              child: Text(v,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary)),
            ),
          ],
        ),
      );
}

/// Fotos do bucket PRIVADO — mostradas por signed URL.
class _Fotos extends StatelessWidget {
  const _Fotos({required this.titulo, required this.fotos});
  final String titulo;
  final List<CarwashPhoto> fotos;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo,
            style: TextStyle(
                fontWeight: FontWeight.w800, color: context.tema.texto)),
        const SizedBox(height: Spacing.sm),
        SizedBox(
          height: 110,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: fotos.length,
            separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
            itemBuilder: (_, i) => _FotoTile(foto: fotos[i]),
          ),
        ),
      ],
    );
  }
}

class _FotoTile extends StatelessWidget {
  const _FotoTile({required this.foto});
  final CarwashPhoto foto;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: CarwashUploadService.signedUrl(foto.url),
      builder: (_, snap) {
        final aCarregar = snap.connectionState == ConnectionState.waiting;
        final url = snap.data;
        return Column(
          children: [
            // Toque → foto inteira (visualizador comum, 08/10/2026).
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: url == null
                  ? null
                  : () => BoraFotoEcraInteiro.abrir(context, urlOrPath: url),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: url == null
                    // Sem URL: distinguir "ainda a carregar" de "não deu".
                    // Antes ficava em roda-viva para sempre quando a foto
                    // não existia no bucket.
                    ? Container(
                        width: 140,
                        height: 88,
                        color: context.tema.superficie2,
                        child: Center(
                          child: aCarregar
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(Icons.image_not_supported_outlined,
                                  color: context.tema.textoSuave),
                        ),
                      )
                    : Image.network(url,
                        width: 140,
                        height: 88,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                              width: 140,
                              height: 88,
                              color: context.tema.superficie2,
                              child: Icon(Icons.broken_image,
                                  color: context.tema.textoSuave),
                            )),
              ),
            ),
            if (foto.angle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(foto.angle,
                    style: TextStyle(
                        fontSize: 11, color: context.tema.textoSuave)),
              ),
          ],
        );
      },
    );
  }
}
