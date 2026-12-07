import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../services/ajuda_estafeta_service.dart';
import '../../services/interruptores_app.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../support_chat_screen.dart';

/// nota-90 B28 (06/12/2026) — Ajuda por IA para estafetas.
///
/// O estafeta pergunta por texto ou voz (ditado para texto) e recebe a
/// resposta com as regras do Bora e o pedido em curso (Edge Function
/// `ajuda-estafeta`, só Claude Haiku; sem Claude responde a regra escrita).
/// Cada resposta tem "Ajudou?" e "Falar com uma pessoa" (abre uma reclamação
/// para a equipa e oferece o chat do suporte). Interruptor
/// `feature_ajuda_ia_estafeta` (nasce desligado).
class AjudaEstafetaScreen extends StatefulWidget {
  const AjudaEstafetaScreen({
    super.key,
    this.orderId,
    this.service,
    this.abrirSuporte,
  });

  /// O pedido de onde se abriu (null = o pedido em curso, se houver).
  final String? orderId;
  final AjudaEstafetaService? service;

  /// Para testes: em vez de abrir o chat do suporte.
  final void Function(BuildContext context, String? orderId, String pergunta)?
      abrirSuporte;

  /// Perguntas de exemplo (as mais comuns na rua).
  static const List<String> sugestoes = <String>[
    'Onde deixo o saco?',
    'O cliente não atende',
    'A loja está fechada',
    'Não tenho troco',
  ];

  @override
  State<AjudaEstafetaScreen> createState() => _AjudaEstafetaScreenState();
}

class _Mensagem {
  _Mensagem.estafeta(this.texto)
      : doEstafeta = true,
        resposta = null;
  _Mensagem.ajuda(AjudaResposta this.resposta)
      : doEstafeta = false,
        texto = resposta.resposta ?? '';
  _Mensagem.aviso(this.texto)
      : doEstafeta = false,
        resposta = null;

  final bool doEstafeta;
  final String texto;
  final AjudaResposta? resposta;
  String pergunta = '';
  bool? util;
  bool passouHumano = false;
  bool aPassar = false;
}

class _AjudaEstafetaScreenState extends State<AjudaEstafetaScreen> {
  late final AjudaEstafetaService _service =
      widget.service ?? AjudaEstafetaService();
  final TextEditingController _campo = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_Mensagem> _mensagens = <_Mensagem>[];
  bool _aPerguntar = false;

  stt.SpeechToText? _stt;
  bool _aOuvir = false;
  bool _vozDisponivel = true;

  @override
  void dispose() {
    _stt?.stop();
    _campo.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(t)));
  }

  void _descer() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  static String _textoDoMotivo(String? motivo) {
    switch (motivo) {
      case 'desligado':
        return 'A ajuda está desligada de momento. Usa «Falar com uma pessoa» no suporte.'
            .tr;
      case 'nao_e_estafeta':
        return 'A ajuda é só para estafetas aprovados.'.tr;
      case 'sem_rede':
        return 'Sem ligação. Verifica a internet e tenta outra vez.'.tr;
      default:
        return 'Não foi possível responder agora. Tenta outra vez.'.tr;
    }
  }

  /// [paraServidor]: o texto que vai ao servidor quando é diferente do que se
  /// mostra (as sugestões vão sempre em português, porque as palavras-chave das
  /// regras escritas estão em português; a app em inglês mostra-as traduzidas).
  Future<void> _perguntar([String? texto, String? paraServidor]) async {
    final pergunta = (texto ?? _campo.text).trim();
    if (pergunta.length < 2 || _aPerguntar) return;
    if (_aOuvir) await _pararVoz();
    setState(() {
      _mensagens.add(_Mensagem.estafeta(pergunta));
      _aPerguntar = true;
      _campo.clear();
    });
    _descer();
    final r = await _service.perguntar(paraServidor ?? pergunta,
        orderId: widget.orderId);
    if (!mounted) return;
    setState(() {
      _aPerguntar = false;
      _mensagens.add(r.ok
          ? (_Mensagem.ajuda(r)..pergunta = pergunta)
          : _Mensagem.aviso(_textoDoMotivo(r.motivo)));
    });
    _descer();
  }

  Future<void> _avaliar(_Mensagem m, bool util) async {
    final id = m.resposta?.conversaId;
    if (id == null || m.util != null) return;
    setState(() => m.util = util);
    final ok = await _service.avaliar(id, util);
    if (!ok && mounted) setState(() => m.util = null);
    if (ok) _snack('Obrigado. Isto ajuda a melhorar as respostas.'.tr);
  }

  Future<void> _passarHumano(_Mensagem m) async {
    final id = m.resposta?.conversaId;
    if (id == null || m.aPassar || m.passouHumano) return;
    setState(() => m.aPassar = true);
    final queixa = await _service.passarHumano(id);
    if (!mounted) return;
    setState(() {
      m.aPassar = false;
      m.passouHumano = queixa != null;
    });
    if (queixa == null) {
      _snack('Não foi possível avisar a equipa. Tenta outra vez.'.tr);
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content:
          Text('A equipa já recebeu a tua pergunta e responde-te.'.tr),
      action: SnackBarAction(
        label: 'Abrir chat'.tr,
        onPressed: () => _abrirSuporte(m.pergunta),
      ),
      duration: const Duration(seconds: 6),
    ));
  }

  void _abrirSuporte(String pergunta) {
    final f = widget.abrirSuporte;
    if (f != null) {
      f(context, widget.orderId, pergunta);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SupportChatScreen(
        orderId: widget.orderId,
        initialMessage: pergunta,
      ),
    ));
  }

  Future<void> _alternarVoz() async {
    if (_aOuvir) {
      await _pararVoz();
      return;
    }
    final s = _stt ??= stt.SpeechToText();
    var ok = s.isAvailable;
    if (!ok) {
      try {
        ok = await s.initialize(
          onError: (e) {
            debugPrint('[AjudaEstafeta] voz erro: ${e.errorMsg}');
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
        debugPrint('[AjudaEstafeta] voz init: $e');
        ok = false;
      }
    }
    if (!mounted) return;
    if (!ok) {
      setState(() => _vozDisponivel = false);
      _snack('Ditado por voz não disponível neste aparelho.'.tr);
      return;
    }
    setState(() => _aOuvir = true);
    try {
      await s.listen(
        onResult: (r) {
          if (!mounted) return;
          final dito = r.recognizedWords.trim();
          _campo.value = TextEditingValue(
            text: dito,
            selection: TextSelection.collapsed(offset: dito.length),
          );
          if (r.finalResult) {
            setState(() => _aOuvir = false);
            // Na rua, com as mãos ocupadas: o que se ditou envia-se logo.
            if (dito.length >= 2) _perguntar(dito);
          }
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
      debugPrint('[AjudaEstafeta] voz listen: $e');
      if (mounted) setState(() => _aOuvir = false);
    }
  }

  Future<void> _pararVoz() async {
    try {
      await _stt?.stop();
    } catch (_) {}
    if (mounted) setState(() => _aOuvir = false);
  }

  Widget _balao(_Mensagem m) {
    final doEstafeta = m.doEstafeta;
    final r = m.resposta;
    return Align(
      alignment: doEstafeta ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: doEstafeta ? context.tema.marca : context.tema.superficie,
          borderRadius: BorderRadius.circular(14),
          border: doEstafeta ? null : Border.all(color: context.tema.divisor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              m.texto,
              style: TextStyle(
                fontSize: 16,
                height: 1.35,
                color: doEstafeta ? context.tema.sobreMarca : context.tema.texto,
              ),
            ),
            if (r != null && r.conversaId != null) ...[
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  Text('Ajudou?'.tr,
                      style: TextStyle(
                          fontSize: 13, color: context.tema.textoSecundario)),
                  IconButton(
                    key: Key('ajuda_util_sim_${r.conversaId}'),
                    tooltip: 'Ajudou'.tr,
                    visualDensity: VisualDensity.compact,
                    onPressed: m.util == null ? () => _avaliar(m, true) : null,
                    icon: Icon(
                      m.util == true
                          ? Icons.thumb_up
                          : Icons.thumb_up_outlined,
                      color: context.tema.marcaTexto,
                    ),
                  ),
                  IconButton(
                    key: Key('ajuda_util_nao_${r.conversaId}'),
                    tooltip: 'Não ajudou'.tr,
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        m.util == null ? () => _avaliar(m, false) : null,
                    icon: Icon(
                      m.util == false
                          ? Icons.thumb_down
                          : Icons.thumb_down_outlined,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (m.passouHumano)
                Row(
                  key: Key('ajuda_passou_${r.conversaId}'),
                  children: [
                    Icon(Icons.check_circle,
                        color: context.tema.marcaTexto, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('Enviado à equipa.'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    TextButton(
                      onPressed: () => _abrirSuporte(m.pergunta),
                      child: Text('Abrir chat'.tr),
                    ),
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: r.passarHumano
                      ? FilledButton.icon(
                          key: Key('ajuda_pessoa_${r.conversaId}'),
                          onPressed: m.aPassar ? null : () => _passarHumano(m),
                          icon: const Icon(Icons.support_agent),
                          label: Text('Falar com uma pessoa'.tr),
                        )
                      : OutlinedButton.icon(
                          key: Key('ajuda_pessoa_${r.conversaId}'),
                          onPressed: m.aPassar ? null : () => _passarHumano(m),
                          icon: const Icon(Icons.support_agent),
                          label: Text('Falar com uma pessoa'.tr),
                        ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Ajuda ao estafeta'.tr),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Pergunta o que precisares sobre a entrega, por escrito ou a falar. Respondo com as regras do Bora e o teu pedido em curso.'
                        .tr,
                    style: TextStyle(
                        fontSize: 15, color: context.tema.textoSecundario),
                  ),
                  const SizedBox(height: 12),
                  if (_mensagens.isEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in AjudaEstafetaScreen.sugestoes)
                          ActionChip(
                            key: Key('ajuda_sugestao_$s'),
                            label: Text(s.tr),
                            onPressed: () => _perguntar(s.tr, s),
                          ),
                      ],
                    ),
                  for (final m in _mensagens) _balao(m),
                  if (_aPerguntar)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: context.tema.superficie,
                border: Border(top: BorderSide(color: context.tema.divisor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('ajuda_campo'),
                      controller: _campo,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 600,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _perguntar(),
                      decoration: InputDecoration(
                        hintText: _aOuvir
                            ? 'A ouvir…'.tr
                            : 'Escreve ou dita a tua pergunta'.tr,
                        counterText: '',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  if (_vozDisponivel)
                    IconButton(
                      key: const Key('ajuda_voz'),
                      tooltip: _aOuvir ? 'Parar'.tr : 'Ditar por voz'.tr,
                      onPressed: _alternarVoz,
                      icon: Icon(_aOuvir ? Icons.stop_circle : Icons.mic,
                          color: context.tema.marcaTexto),
                    ),
                  IconButton(
                    key: const Key('ajuda_enviar'),
                    tooltip: 'Enviar'.tr,
                    onPressed: _aPerguntar ? null : () => _perguntar(),
                    icon: Icon(Icons.send, color: context.tema.marcaTexto),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Atalho para a ajuda por IA. Só aparece com `feature_ajuda_ia_estafeta`
/// ligado. [orderId] = o pedido de onde se abre (cartão da entrega em curso).
class BotaoAjudaEstafeta extends StatefulWidget {
  const BotaoAjudaEstafeta({super.key, this.orderId, this.emCartao = false});

  final String? orderId;

  /// true = linha com texto para a lista do separador "Conta"; false = botão
  /// do cartão da entrega em curso.
  final bool emCartao;

  @override
  State<BotaoAjudaEstafeta> createState() => _BotaoAjudaEstafetaState();
}

class _BotaoAjudaEstafetaState extends State<BotaoAjudaEstafeta> {
  bool _ligado = InterruptoresApp.instance
      .ligadoAgora(InterruptoresApp.ajudaIaEstafeta);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.ajudaIaEstafeta)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  void _abrir() => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AjudaEstafetaScreen(orderId: widget.orderId)));

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    if (widget.emCartao) {
      return Card(
        key: const Key('btn_ajuda_estafeta'),
        margin: const EdgeInsets.only(top: 12),
        child: ListTile(
          leading: Icon(Icons.support_agent, color: context.tema.marcaTexto),
          title: Text('Ajuda ao estafeta'.tr,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
              'Dúvidas na entrega, por escrito ou a falar'.tr),
          trailing: const Icon(Icons.chevron_right),
          onTap: _abrir,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: OutlinedButton.icon(
        key: const Key('btn_ajuda_estafeta'),
        onPressed: _abrir,
        icon: const Icon(Icons.support_agent),
        label: Text('Tenho uma dúvida'.tr),
      ),
    );
  }
}
