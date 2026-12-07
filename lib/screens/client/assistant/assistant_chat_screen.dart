// BORA ASSISTENTE (07/10/2026) — ecrã de conversa do assistente de compras.
//
// O cliente escreve, dita ou fotografa a lista; a Edge Function
// `client-assistant` responde com texto curto + cartões (propostas por loja,
// divisão em 2 lojas, favores, lista lida da foto, chips de acção).
// A conversa activa fica em SharedPreferences e o histórico vem de
// `assistant_chat_messages` (a coluna `structured` redesenha os cartões).
//
// Verde #16A34A na barra; o único laranja é o "Encher o carrinho".

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../services/assistant_service.dart';
import '../../../stores/cart_store.dart';
import '../../../utils/safe_image_picker.dart';
import '../../../widgets/bora_foto_ecra_inteiro.dart';
import 'amigo_bora_entrada.dart';
import 'assistant_acoes.dart';
import 'assistant_cards.dart';
import '../../../utils/euros.dart';

/// Amigo Bora: uma conversa parada há mais de 6 h recomeça com a saudação
/// (a antiga fica no histórico do servidor).
const Duration kAmigoConversaNova = Duration(hours: 6);

/// Deve o Amigo saudar ao abrir? (puro, testado)
bool amigoDeveSaudar({
  required bool personalidade,
  required bool temMensagens,
  required DateTime? ultimaMensagem,
  required bool temPedidoInicial,
  DateTime? agora,
}) {
  if (!personalidade || temPedidoInicial) return false;
  if (!temMensagens) return true;
  if (ultimaMensagem == null) return false;
  return (agora ?? DateTime.now()).difference(ultimaMensagem) > kAmigoConversaNova;
}

class AssistantChatScreen extends StatefulWidget {
  const AssistantChatScreen({
    super.key,
    this.mensagemInicial,
    this.propostaInicial,
  });

  /// Enviada logo ao abrir (ex. vinda de uma faixa da home).
  final String? mensagemInicial;

  /// `/assistente?proposta=<uuid>` (web): abre e enche logo o carrinho.
  final String? propostaInicial;

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _Msg {
  _Msg.utilizador(this.texto, {this.imagens = const [], this.imageUrl})
      : deUtilizador = true,
        daEquipa = false,
        reply = null;
  _Msg.assistente(this.reply)
      : deUtilizador = false,
        daEquipa = false,
        texto = reply?.texto ?? '',
        imagens = const [],
        imageUrl = null;

  /// Conversas ao vivo (15/11/2026): escrita por uma pessoa da Equipa Bora
  /// no painel (papel 'admin').
  _Msg.equipa(this.texto)
      : deUtilizador = false,
        daEquipa = true,
        reply = null,
        imagens = const [],
        imageUrl = null;

  final bool deUtilizador;
  final bool daEquipa;
  final String texto;

  /// Fotos enviadas nesta mensagem (uma ou várias, até [kAssistantMaxFotos]).
  final List<Uint8List> imagens;
  final String? imageUrl;
  final AssistantReply? reply;
}

/// Reduz a foto para 1280 px no lado maior, JPEG q80 (corre em isolate).
Uint8List _reencodar(Uint8List bytes) {
  final dec = img.decodeImage(bytes);
  if (dec == null) return bytes;
  final maior = dec.width > dec.height ? dec.width : dec.height;
  final out = maior > 1280
      ? img.copyResize(
          dec,
          width: dec.width >= dec.height ? 1280 : null,
          height: dec.height > dec.width ? 1280 : null,
          interpolation: img.Interpolation.average,
        )
      : dec;
  return Uint8List.fromList(img.encodeJpg(out, quality: 80));
}

class _AssistantChatScreenState extends State<AssistantChatScreen>
    with AssistantAcoesMixin<AssistantChatScreen>, WidgetsBindingObserver {
  final List<_Msg> _msgs = [];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _foco = FocusNode();

  String? _conversationId;
  bool _carregando = true;
  bool _aPensar = false;
  String? _banner;
  int? _restantesHoje;
  int _poupancaCents = 0;

  // Voz
  stt.SpeechToText? _stt;
  bool _sttDisponivel = true;
  bool _aOuvir = false;
  String _textoAntesDoDitado = '';

  // Conversas ao vivo (15/11/2026): respostas da Equipa Bora nesta conversa.
  final Set<String> _idsEquipa = {};
  void Function()? _desligarEquipa;
  String? _conversaOuvida;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(AssistantFlags.carregar());
    unawaited(_arranque());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _desligarEquipa?.call();
    _stt?.stop();
    _input.dispose();
    _scroll.dispose();
    _foco.dispose();
    super.dispose();
  }

  /// A app voltou: o tempo real pode ter perdido respostas da equipa.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_releEquipa());
  }

  /// Liga o tempo real das respostas da Equipa Bora à conversa aberta (e
  /// desliga o da anterior). Sem conversa, fica desligado.
  void _ouvirEquipa() {
    final id = _conversationId;
    if (id == _conversaOuvida) return;
    _desligarEquipa?.call();
    _desligarEquipa = null;
    _conversaOuvida = id;
    if (id == null) return;
    _desligarEquipa = AssistantService.ouvirEquipa(id, _chegouDaEquipa);
  }

  void _chegouDaEquipa(AssistantHistoryMessage m) {
    if (!mounted || m.content.trim().isEmpty) return;
    final id = m.id;
    if (id != null && !_idsEquipa.add(id)) return;
    setState(() => _msgs.add(_Msg.equipa(m.content)));
    _irParaOFim();
  }

  /// Relê o histórico e junta as respostas da equipa que ainda não estão no
  /// ecrã (ao voltar à app; antes da migração não há tempo real).
  Future<void> _releEquipa() async {
    final id = _conversationId;
    if (id == null || _carregando) return;
    try {
      final hist = await AssistantService.historico(id);
      if (!mounted || id != _conversationId) return;
      final novas = [
        for (final h in hist)
          if (h.daEquipa &&
              h.id != null &&
              !_idsEquipa.contains(h.id) &&
              h.content.trim().isNotEmpty)
            h,
      ];
      if (novas.isEmpty) return;
      setState(() {
        for (final h in novas) {
          _idsEquipa.add(h.id!);
          _msgs.add(_Msg.equipa(h.content));
        }
      });
      _irParaOFim();
    } catch (e) {
      debugPrint('[Assistente] reler equipa: $e');
    }
  }

  Future<void> _arranque() async {
    final id = await AssistantService.conversaGuardada();
    DateTime? ultimaMensagem;
    if (id != null) {
      try {
        final hist = await AssistantService.historico(id);
        if (!mounted) return;
        _conversationId = id;
        if (hist.isNotEmpty) ultimaMensagem = hist.last.createdAt;
        for (final h in hist) {
          if (h.role == 'user') {
            _msgs.add(_Msg.utilizador(h.content, imageUrl: h.imageUrl));
          } else if (h.daEquipa) {
            if (h.id != null) _idsEquipa.add(h.id!);
            if (h.content.trim().isNotEmpty) _msgs.add(_Msg.equipa(h.content));
          } else if (h.reply != null) {
            _msgs.add(_Msg.assistente(h.reply));
            final r = h.reply!;
            if (r.poupancaAcumuladaCents > 0) {
              _poupancaCents = r.poupancaAcumuladaCents;
            }
          }
        }
      } catch (e) {
        debugPrint('[Assistente] histórico: $e');
      }
    }
    if (!mounted) return;
    setState(() => _carregando = false);
    _irParaOFim();
    _ouvirEquipa();

    // Amigo Bora (08/11/2026): saudação ao abrir (sem modelo, sem quota) —
    // "Hoje é sexta. Queres o do costume?" quando bate com um hábito.
    await AssistantFlags.carregar();
    if (!mounted) return;
    final inicial = (widget.mensagemInicial?.trim().isNotEmpty ?? false) ||
        (widget.propostaInicial?.isNotEmpty ?? false);
    if (amigoDeveSaudar(
      personalidade: AssistantFlags.personalidade.value,
      temMensagens: _msgs.isNotEmpty,
      ultimaMensagem: ultimaMensagem,
      temPedidoInicial: inicial,
    )) {
      await _saudar(comecarDeNovo: _msgs.isNotEmpty);
    }

    final m = widget.mensagemInicial?.trim();
    if (m != null && m.isNotEmpty) {
      await _enviar(m);
    }
    final p = widget.propostaInicial;
    if (p != null && p.isNotEmpty) {
      await _abrirPropostaPorId(p);
    }
  }

  Future<void> _saudar({required bool comecarDeNovo}) async {
    final cart = context.read<CartStore>();
    final entrega = cart.deliveryLocation;
    if (mounted) setState(() => _aPensar = true);
    final r = await AssistantService.abrir(
      dropoffLat: entrega?.latitude,
      dropoffLng: entrega?.longitude,
      apartmentDelivery: cart.apartmentDelivery,
    );
    if (!mounted) return;
    setState(() {
      _aPensar = false;
      if (r == null) return;
      if (comecarDeNovo) {
        _msgs.clear();
        _conversationId = null;
      }
      if (r.conversationId != null) _conversationId = r.conversationId;
      _msgs.add(_Msg.assistente(r));
    });
    if (r != null && (comecarDeNovo || r.conversationId != null)) {
      unawaited(AssistantService.guardarConversa(_conversationId));
    }
    _ouvirEquipa();
    _irParaOFim();
  }

  Future<void> _abrirPropostaPorId(String id) async {
    try {
      final prop = await AssistantService.proposta(id);
      if (!mounted) return;
      if (prop == null) {
        snack('Esta proposta já não está disponível.'.tr);
        return;
      }
      await encher(prop);
    } catch (e) {
      debugPrint('[Assistente] proposta $id: $e');
      if (mounted) snack('Esta proposta já não está disponível.'.tr);
    }
  }

  void _irParaOFim() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  // ── Enviar ────────────────────────────────────────────────────────────

  Future<void> _enviar(String texto,
      {List<Uint8List> imagens = const []}) async {
    final t = texto.trim();
    if ((t.isEmpty && imagens.isEmpty) || _aPensar) return;
    if (_aOuvir) await _pararVoz();
    if (!mounted) return;

    setState(() {
      _msgs.add(_Msg.utilizador(t, imagens: imagens));
      _aPensar = true;
      _banner = null;
      _input.clear();
    });
    _irParaOFim();

    final cart = context.read<CartStore>();
    final entrega = cart.deliveryLocation;
    try {
      final reply = await AssistantService.enviar(
        conversationId: _conversationId,
        message: t.isEmpty ? null : t,
        // Uma foto vai por image_base64, várias por images[] (ver
        // montarCorpoAssistente). O tipo sai dos bytes (PNG da web ≠ JPEG).
        imagens: [
          for (final b in imagens)
            AssistantFotoEnvio(base64: base64Encode(b), mime: mimeDaImagem(b)),
        ],
        dropoffLat: entrega?.latitude,
        dropoffLng: entrega?.longitude,
        apartmentDelivery: cart.apartmentDelivery,
      );
      if (!mounted) return;
      final novoId = reply.conversationId;
      if (novoId != null && novoId != _conversationId) {
        _conversationId = novoId;
        unawaited(AssistantService.guardarConversa(novoId));
      }
      _ouvirEquipa();
      setState(() {
        _msgs.add(_Msg.assistente(reply));
        _aPensar = false;
        _restantesHoje = reply.messagesRemainingToday ?? _restantesHoje;
        if (reply.poupancaAcumuladaCents > 0) {
          _poupancaCents = reply.poupancaAcumuladaCents;
        }
        if (reply.handoff) {
          _banner = reply.ticketId == null
              ? 'Passei a conversa ao suporte humano.'.tr
              : 'Passei a conversa ao suporte humano (ticket #{0}).'
                  .trArgs([reply.ticketId!.substring(0, 8)]);
        }
      });
    } on AssistantException catch (e) {
      if (!mounted) return;
      setState(() {
        _aPensar = false;
        _banner = _textoDoErro(e);
      });
    }
    _irParaOFim();
  }

  String _textoDoErro(AssistantException e) {
    if (e.texto.isNotEmpty) return e.texto;
    switch (e.codigo) {
      case 'quota':
        return 'Chegaste ao limite de mensagens de hoje. Amanhã há mais.'.tr;
      case 'disabled':
        return 'O assistente está desligado de momento.'.tr;
      case 'auth':
        return 'Inicia sessão para falar com o assistente.'.tr;
      case 'rede':
        return 'Sem ligação. Verifica a internet e tenta outra vez.'.tr;
    }
    return 'Não consegui responder agora. Tenta outra vez.'.tr;
  }

  // ── Foto ──────────────────────────────────────────────────────────────

  Future<void> _escolherFoto() async {
    if (_aPensar) return;
    ImageSource? fonte;
    if (kIsWeb) {
      fonte = ImageSource.gallery;
    } else {
      fonte = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text('Tirar foto da lista'.tr),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text('Escolher da galeria (até {0} fotos)'
                    .trArgs([kAssistantMaxFotos])),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    }
    if (fonte == null || !mounted) return;
    try {
      // Câmara: uma foto. Galeria (e web): várias de uma vez — a lista em
      // várias fotos, ou os prints do carrinho da Glovo/Uber para comparar.
      final List<XFile> escolhidas;
      if (fonte == ImageSource.camera) {
        final x = await SafeImagePicker.pickImage(
          source: fonte,
          maxWidth: 1280,
          maxHeight: 1280,
          imageQuality: 80,
        );
        escolhidas = x == null ? const [] : [x];
      } else {
        escolhidas = await SafeImagePicker.pickMultiImage(
          maxWidth: 1280,
          maxHeight: 1280,
          imageQuality: 80,
          limit: kAssistantMaxFotos,
        );
      }
      if (escolhidas.isEmpty || !mounted) return;
      final aUsar = escolhidas.length > kAssistantMaxFotos
          ? escolhidas.sublist(0, kAssistantMaxFotos)
          : escolhidas;
      if (escolhidas.length > kAssistantMaxFotos) {
        snack('Mando só as primeiras {0} fotos.'.trArgs([kAssistantMaxFotos]));
      }
      final fotos = <Uint8List>[];
      for (final x in aUsar) {
        var bytes = await x.readAsBytes();
        // O seletor já reduz na maioria dos aparelhos; isto garante o tecto.
        if (bytes.length > 1200 * 1024) {
          bytes = await compute(_reencodar, bytes);
        }
        fotos.add(bytes);
      }
      if (!mounted || fotos.isEmpty) return;
      await _enviar(_input.text, imagens: fotos);
    } catch (e) {
      debugPrint('[Assistente] foto: $e');
      if (mounted) snack('Não consegui ler a foto.'.tr);
    }
  }

  // ── Voz ───────────────────────────────────────────────────────────────

  Future<void> _alternarVoz() async {
    if (_aOuvir) {
      await _pararVoz();
      return;
    }
    final s = _stt ??= stt.SpeechToText();
    bool ok = s.isAvailable;
    if (!ok) {
      try {
        ok = await s.initialize(
          onError: (e) {
            debugPrint('[Assistente] voz erro: ${e.errorMsg}');
            if (mounted && e.permanent) setState(() => _aOuvir = false);
          },
          onStatus: (st) {
            if (!mounted) return;
            if (st == 'done' || st == 'notListening') {
              setState(() => _aOuvir = false);
            }
          },
        );
      } catch (e) {
        debugPrint('[Assistente] voz init: $e');
        ok = false;
      }
    }
    if (!mounted) return;
    if (!ok) {
      setState(() => _sttDisponivel = false);
      snack('Ditado por voz não disponível neste aparelho.'.tr);
      return;
    }
    _textoAntesDoDitado = _input.text.trim();
    setState(() => _aOuvir = true);
    try {
      await s.listen(
        onResult: (r) {
          if (!mounted) return;
          final dito = r.recognizedWords.trim();
          final novo = _textoAntesDoDitado.isEmpty
              ? dito
              : '$_textoAntesDoDitado $dito';
          _input.value = TextEditingValue(
            text: novo,
            selection: TextSelection.collapsed(offset: novo.length),
          );
          if (r.finalResult) setState(() => _aOuvir = false);
        },
        // ignore: deprecated_member_use
        localeId: 'pt_PT',
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
    } catch (e) {
      debugPrint('[Assistente] voz listen: $e');
      if (mounted) setState(() => _aOuvir = false);
    }
  }

  Future<void> _pararVoz() async {
    try {
      await _stt?.stop();
    } catch (_) {}
    if (mounted) setState(() => _aOuvir = false);
  }

  // ── Cartões (as ações vivem em assistant_acoes.dart, partilhadas com o
  //    ecrã do rosto do Amigo) ──────────────────────────────────────────

  @override
  Iterable<AssistantReply> get respostasMostradas =>
      _msgs.map((m) => m.reply).whereType<AssistantReply>();

  @override
  Future<void> enviarAoAssistente(String texto) => _enviar(texto);

  Future<void> _novaConversa() async {
    if (_msgs.isEmpty && _conversationId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nova conversa'.tr),
        content: Text(
            'A conversa actual fica guardada no teu histórico. Começar de novo?'
                .tr),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Voltar'.tr)),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Começar de novo'.tr)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AssistantService.guardarConversa(null);
    if (!mounted) return;
    setState(() {
      _conversationId = null;
      _msgs.clear();
      _idsEquipa.clear();
      _banner = null;
    });
    _ouvirEquipa();
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        elevation: 0,
        foregroundColor: context.tema.sobreBarraTopo,
        iconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        actionsIconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        // Amigo Bora (08/11/2026): com a personalidade ligada, o nome ao
        // cliente é "Amigo Bora", com o avatar.
        title: ValueListenableBuilder<bool>(
          valueListenable: AssistantFlags.personalidade,
          builder: (_, amigo, __) => Row(
            children: [
              if (amigo)
                const AmigoBoraAvatar(tamanho: 26)
              else
                const Icon(Icons.auto_awesome, size: 20),
              const SizedBox(width: 8),
              Text(amigo ? 'Amigo Bora'.tr : 'Bora Assistente'.tr,
                  style: TextStyle(color: context.tema.sobreBarraTopo)),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Nova conversa'.tr,
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _novaConversa,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(26),
          child: Container(
            width: double.infinity,
            color: context.tema.marcaLavada,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              _textoEstado(),
              style: const TextStyle(fontSize: 11, color: AppColors.primaryDark),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          if (_banner != null)
            Container(
              width: double.infinity,
              color: const Color(0xFFFFF7ED),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 18, color: context.tema.notaForte),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_banner!,
                        style: TextStyle(
                            fontSize: 13, color: context.tema.texto)),
                  ),
                ],
              ),
            ),
          Expanded(child: _corpo()),
          _Composer(
            controller: _input,
            foco: _foco,
            aPensar: _aPensar,
            aOuvir: _aOuvir,
            mostrarVoz: _sttDisponivel,
            onEnviar: () => _enviar(_input.text),
            onFoto: _escolherFoto,
            onVoz: _alternarVoz,
          ),
        ],
      ),
    );
  }

  String _textoEstado() {
    final partes = <String>[];
    if (_poupancaCents > 0) {
      partes.add('Já poupaste {0}'
          .trArgs([eur((_poupancaCents / 100))]));
    }
    if (_restantesHoje != null) {
      partes.add('Restam {0} mensagens hoje'.trArgs([_restantesHoje]));
    }
    if (partes.isEmpty) {
      // Adendo 1-B (09/11/2026): o Amigo é amigo para tudo, não só de compras.
      return AssistantFlags.personalidade.value
          ? 'Amigo para o que quiseres: comida, mercado, Favores, limpeza e dúvidas.'.tr
          : 'Compara preços nas lojas da Guarda e enche o carrinho por ti.'.tr;
    }
    return partes.join(' · ');
  }

  Widget _corpo() {
    if (_carregando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_msgs.isEmpty && !_aPensar) {
      return AssistantEmptyState(onSugestao: _enviar);
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      itemCount: _msgs.length + (_aPensar ? 1 : 0),
      itemBuilder: (_, i) {
        if (i >= _msgs.length) return const _APensar();
        final m = _msgs[i];
        if (m.deUtilizador) return _BalaoUtilizador(msg: m);
        // Conversas ao vivo (15/11/2026): a resposta de uma pessoa da equipa
        // e o aviso de que a equipa está a acompanhar (o robô calado).
        if (m.daEquipa) return BalaoEquipaBora(texto: m.texto);
        if (m.reply!.equipaAcompanha) {
          return NotaEquipaAcompanha(texto: m.reply!.texto);
        }
        return _BalaoAssistente(
          reply: m.reply!,
          aEncherId: aEncherId,
          onEncher: encher,
          onFavor: pedirFavor,
          onAcao: acao,
          onConfirmarLista: _enviar,
          onDeixa: tocarDeixa,
        );
      },
    );
  }
}

class _BalaoUtilizador extends StatelessWidget {
  const _BalaoUtilizador({required this.msg});
  final _Msg msg;

  @override
  Widget build(BuildContext context) {
    final imagens = msg.imagens;
    final url = msg.imageUrl;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: context.tema.marca,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Toque → foto inteira (visualizador comum, 08/10/2026).
            // Várias fotos (01/11/2026): miniaturas lado a lado.
            if (imagens.length == 1)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => BoraFotoEcraInteiro.abrir(context,
                    imagem: MemoryImage(imagens.first)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(imagens.first,
                      width: 180, fit: BoxFit.cover),
                ),
              )
            else if (imagens.length > 1)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  for (final b in imagens)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => BoraFotoEcraInteiro.abrir(context,
                          imagem: MemoryImage(b)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(context.tema.raioSm),
                        child: Image.memory(b,
                            width: 84, height: 84, fit: BoxFit.cover),
                      ),
                    ),
                ],
              )
            else if (url != null && url.isNotEmpty)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => BoraFotoEcraInteiro.abrir(context, urlOrPath: url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    width: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Icon(
                        Icons.image_not_supported_outlined,
                        color: Colors.white70),
                  ),
                ),
              ),
            if (msg.texto.isNotEmpty) ...[
              if (imagens.isNotEmpty || (url != null && url.isNotEmpty))
                const SizedBox(height: 6),
              Text(msg.texto,
                  style: TextStyle(color: context.tema.sobreMarca, fontSize: 15)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Conversas ao vivo (15/11/2026): resposta escrita por uma pessoa da Equipa
/// Bora no painel — balão à parte, com "Equipa Bora" por cima (nunca o nome
/// de quem respondeu).
class BalaoEquipaBora extends StatelessWidget {
  const BalaoEquipaBora({super.key, required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const Key('balao-equipa-bora'),
        margin: const EdgeInsets.only(bottom: 12, right: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: context.tema.marcaSuave,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          ),
          border: Border.all(color: context.tema.marca),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.support_agent,
                    size: 16, color: AppColors.primaryDark),
                const SizedBox(width: 6),
                Text(
                  'Equipa Bora'.tr,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(texto,
                style: TextStyle(
                    fontSize: 15, color: context.tema.texto, height: 1.35)),
          ],
        ),
      ),
    );
  }
}

/// A resposta do servidor quando a Equipa Bora assumiu a conversa (modo
/// 'equipa'): o robô não responde; fica só o aviso, discreto, ao centro.
class NotaEquipaAcompanha extends StatelessWidget {
  const NotaEquipaAcompanha({super.key, required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) {
    final t = texto.trim().isEmpty
        ? 'A Equipa Bora está a acompanhar esta conversa.'.tr
        : texto.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: Container(
          key: const Key('nota-equipa-acompanha'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: context.tema.marcaLavada,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(color: context.tema.divisor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.support_agent,
                  size: 16, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Flexible(
                child: Text(t,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.primaryDark)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BalaoAssistente extends StatelessWidget {
  const _BalaoAssistente({
    required this.reply,
    required this.aEncherId,
    required this.onEncher,
    required this.onFavor,
    required this.onAcao,
    required this.onConfirmarLista,
    required this.onDeixa,
  });

  final AssistantReply reply;
  final String? aEncherId;
  final void Function(AssistantProposal) onEncher;
  final void Function(List<AssistantFavor>) onFavor;
  final void Function(AssistantAcao) onAcao;
  final void Function(String) onConfirmarLista;
  final void Function(AssistantDeixa) onDeixa;

  @override
  Widget build(BuildContext context) {
    final r = reply;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (r.texto.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: context.tema.superficie,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
                border: Border.all(color: context.tema.divisor),
              ),
              child: Text(r.texto,
                  style: TextStyle(
                      fontSize: 15, color: context.tema.texto, height: 1.35)),
            ),
          AssistantCartoesDaResposta(
            reply: r,
            aEncherId: aEncherId,
            onEncher: onEncher,
            onFavor: onFavor,
            onAcao: onAcao,
            onConfirmarLista: onConfirmarLista,
            onDeixa: onDeixa,
          ),
        ],
      ),
    );
  }
}

class _APensar extends StatelessWidget {
  const _APensar();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: context.tema.marca),
          ),
          const SizedBox(width: 10),
          Text('a pensar…'.tr,
              style: TextStyle(
                  color: context.tema.textoSecundario,
                  fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.foco,
    required this.aPensar,
    required this.aOuvir,
    required this.mostrarVoz,
    required this.onEnviar,
    required this.onFoto,
    required this.onVoz,
  });

  final TextEditingController controller;
  final FocusNode foco;
  final bool aPensar;
  final bool aOuvir;
  final bool mostrarVoz;
  final VoidCallback onEnviar;
  final VoidCallback onFoto;
  final VoidCallback onVoz;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.tema.superficie,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Enviar foto da lista'.tr,
                onPressed: aPensar ? null : onFoto,
                icon: const Icon(Icons.photo_camera_outlined),
                color: AppColors.primaryDark,
              ),
              if (mostrarVoz)
                IconButton(
                  tooltip: aOuvir ? 'Parar'.tr : 'Ditar por voz'.tr,
                  onPressed: aPensar ? null : onVoz,
                  icon: Icon(aOuvir ? Icons.mic : Icons.mic_none),
                  color: aOuvir ? context.tema.erro : AppColors.primaryDark,
                ),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: foco,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => onEnviar(),
                  decoration: InputDecoration(
                    hintText: aOuvir
                        ? 'A ouvir…'.tr
                        : 'Escreve a tua lista…'.tr,
                    isDense: true,
                    filled: true,
                    fillColor: context.tema.fundo,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                tooltip: 'Enviar'.tr,
                onPressed: aPensar ? null : onEnviar,
                style: IconButton.styleFrom(
                  backgroundColor: context.tema.acao,
                  foregroundColor: context.tema.sobreAcao,
                ),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
