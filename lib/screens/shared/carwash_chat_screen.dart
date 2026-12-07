import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../services/bloqueio_service.dart';

import '../../l10n/tr.dart';
import '../../widgets/bora_denunciar.dart';

/// LAVAGEM AUTO — chat cliente ⇄ lavador.
/// Mesmo desenho do chat da Limpeza: realtime na tabela `carwash_messages`,
/// e botão de telefone dos dois lados.
class CarwashChatScreen extends StatefulWidget {
  const CarwashChatScreen({
    super.key,
    required this.bookingId,
    required this.myRole, // 'client' | 'washer'
    required this.title,
    this.otherPhone,
  });

  final String bookingId;
  final String myRole;
  final String title;
  final String? otherPhone;

  @override
  State<CarwashChatScreen> createState() => _CarwashChatScreenState();
}

class _CarwashChatScreenState extends State<CarwashChatScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();

  SupabaseClient get _sb => Supabase.instance.client;

  List<Map<String, dynamic>> _messages = [];
  RealtimeChannel? _channel;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
    _subscribe();
  }

  @override
  void dispose() {
    final ch = _channel;
    if (ch != null) _sb.removeChannel(ch);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await _sb
          .from('carwash_messages')
          .select()
          .eq('booking_id', widget.bookingId)
          .order('created_at');
      if (!mounted) return;
      setState(() => _messages =
          (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList());
      _scrollToEnd();
    } catch (_) {/* lista fica vazia; o utilizador pode tentar enviar */}
  }

  void _subscribe() {
    _channel = _sb.channel('carwash_chat_${widget.bookingId}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'carwash_messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'booking_id',
          value: widget.bookingId,
        ),
        callback: (payload) {
          if (!mounted) return;
          setState(() => _messages = [..._messages, payload.newRecord]);
          _scrollToEnd();
        },
      )
      ..subscribe();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _sb.from('carwash_messages').insert({
        'booking_id': widget.bookingId,
        'sender_role': widget.myRole,
        'message': text,
      });
      _controller.clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível enviar. Tente outra vez.'.tr)),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _call() async {
    final phone = widget.otherPhone;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    // Directriz 1.2: quem bloqueia deixa de ver as mensagens do outro lado.
    final refDoOutro = 'lavagem:${widget.bookingId}:${widget.myRole}';
    final bloqueado = BloqueioService.estaBloqueado(refDoOutro);
    final messages = _messages
        .where((m) => !bloqueado || m['sender_role'] == widget.myRole)
        .toList();
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        actions: [
          // Directriz 1.2: poder denunciar o que se le nesta conversa.
          BotaoDenunciar(
            sobreQuem: widget.title,
            refDoOutro: refDoOutro,
            onMudou: () => setState(() {}),
          ),
          if ((widget.otherPhone ?? '').isNotEmpty)
            IconButton(
              onPressed: _call,
              icon: const Icon(Icons.phone),
              tooltip: 'Ligar'.tr,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Spacing.xxl),
                      child: Text(
                        'Ainda não há mensagens.\nEscreva a primeira aqui em baixo.'.tr,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.tema.textoSuave),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(Spacing.lg),
                    itemCount: messages.length,
                    itemBuilder: (_, i) {
                      final m = messages[i];
                      final mine = m['sender_role'] == widget.myRole;
                      return Align(
                        alignment:
                            mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: Spacing.sm),
                          padding: const EdgeInsets.symmetric(
                              horizontal: Spacing.md, vertical: Spacing.sm),
                          constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.75),
                          decoration: BoxDecoration(
                            color: mine ? context.tema.marca : context.tema.superficie,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            (m['message'] ?? '').toString(),
                            style: TextStyle(
                              color:
                                  mine ? context.tema.sobreMarca : context.tema.texto,
                            ),
                          ),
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
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Escreva a sua mensagem'.tr,
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: Spacing.md, vertical: Spacing.sm),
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
