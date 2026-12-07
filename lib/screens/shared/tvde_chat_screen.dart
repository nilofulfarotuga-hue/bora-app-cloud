import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../services/bloqueio_service.dart';
import '../../stores/tvde_chat_store.dart';
import '../../widgets/bora/bora.dart';

import '../../l10n/tr.dart';
import '../../widgets/bora_denunciar.dart';

/// E — Chat bidirecional TVDE (reusa o padrão do chat do delivery). Scoped por
/// corrida. [myRole] = 'client' no lado do passageiro, 'driver' no motorista.
/// [otherPhone] habilita o botão de ligar (tel:) no topo.
class TvdeChatScreen extends StatefulWidget {
  const TvdeChatScreen({
    super.key,
    required this.rideId,
    required this.myRole,
    required this.title,
    this.otherPhone,
  });

  final String rideId;
  final String myRole;
  final String title;
  final String? otherPhone;

  @override
  State<TvdeChatScreen> createState() => _TvdeChatScreenState();
}

class _TvdeChatScreenState extends State<TvdeChatScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  late final TvdeChatStore _chatStore;

  @override
  void initState() {
    super.initState();
    _chatStore = context.read<TvdeChatStore>();
    _chatStore.listen(widget.rideId);
  }

  @override
  void dispose() {
    _chatStore.unlisten(widget.rideId);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await context.read<TvdeChatStore>().sendMessage(
            rideId: widget.rideId,
            senderRole: widget.myRole,
            content: text,
          );
      _controller.clear();
      _scrollToEnd();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Não foi possível enviar. Tenta de novo.'.tr)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _call() async {
    final phone = widget.otherPhone;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<TvdeChatStore>();
    // Directriz 1.2: quem bloqueia deixa de ver as mensagens do outro lado.
    final refDoOutro = 'tvde:${widget.rideId}:${widget.myRole}';
    final bloqueado = BloqueioService.estaBloqueado(refDoOutro);
    final messages = store
        .messagesForRide(widget.rideId)
        .where((m) => !bloqueado || m.senderRole == widget.myRole)
        .toList();
    // Codex 12/09: entrega do chat resistente ao atraso do realtime.
    final syncError = store.syncErrorForRide(widget.rideId);
    // [Item I] com o chat aberto, marca lidas as mensagens recebidas do outro
    // lado (na abertura e as que forem chegando) → o badge zera e mantém-se a 0.
    if (store.unreadFor(widget.rideId, widget.myRole) > 0) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => store.markRead(widget.rideId, widget.myRole));
    }

    return Scaffold(
      appBar: BoraScreenAppBar(
        title: widget.title,
        actions: [
          // Directriz 1.2: poder denunciar o que se le nesta conversa.
          BotaoDenunciar(
            sobreQuem: widget.title,
            refDoOutro: refDoOutro,
            onMudou: () => setState(() {}),
          ),
          if (widget.otherPhone != null && widget.otherPhone!.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.call),
              tooltip: 'Ligar'.tr,
              onPressed: _call,
            ),
        ],
      ),
      body: Column(
        children: [
          if (syncError != null)
            Container(
              width: double.infinity,
              color: context.tema.aviso.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.md,
                vertical: Spacing.xs,
              ),
              child: Text(
                syncError.tr,
                style: TextStyle(color: context.tema.texto),
                textAlign: TextAlign.center,
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Text('Ainda sem mensagens. Diz olá 👋'.tr,
                        style: TextStyle(color: context.tema.textoSuave)),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(Spacing.md),
                    itemCount: messages.length,
                    itemBuilder: (_, i) {
                      final m = messages[i];
                      final mine = m.senderRole == widget.myRole;
                      return Align(
                        alignment:
                            mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: Spacing.md, vertical: Spacing.sm),
                          constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.72),
                          decoration: BoxDecoration(
                            color: mine
                                ? context.tema.marca
                                : context.tema.superficie,
                            borderRadius:
                                BorderRadius.circular(context.tema.raioMd + 2),
                            border: mine
                                ? null
                                : Border.all(color: context.tema.divisor),
                          ),
                          child: Text(m.content,
                              style: TextStyle(
                                  color: mine
                                      ? context.tema.sobreMarca
                                      : context.tema.texto)),
                        ),
                      );
                    },
                  ),
          ),
          if (bloqueado)
            BarraBloqueado(
              refDoOutro: refDoOutro,
              onMudou: () => setState(() {}),
            )
          else
            SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(Spacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Escreve uma mensagem…'.tr,
                        filled: true,
                        fillColor: context.tema.superficie,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: Spacing.md, vertical: Spacing.sm),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(context.tema.raioLg),
                          borderSide:
                              BorderSide(color: context.tema.divisor),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Spacing.sm),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: 'Enviar'.tr,
                    style: IconButton.styleFrom(
                        backgroundColor: context.tema.acao),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
