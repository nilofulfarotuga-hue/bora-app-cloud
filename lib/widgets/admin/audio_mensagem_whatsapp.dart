// 17/12/2026 (missão equipa-reforco, bloco 7) — nota de voz do WhatsApp no painel admin (PT-BR).
//
// O servidor do PC guarda cada nota de voz (recebida ou enviada) no Storage privado `whatsapp-audios` e escreve em
// whatsapp_messages.media_url "storage:whatsapp-audios/<mês>/<ficheiro>". Aqui pede-se um link assinado (signed URL,
// um endereço temporário de 1 hora) e toca-se com o audioplayers. Mensagens antigas só têm o caminho do PC: mostra-se
// que o áudio ficou no computador, sem botão.
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// Devolve (bucket, caminho) de um media_url "storage:<bucket>/<caminho>"; null se não for do Storage.
(String, String)? storageDeMediaUrl(String? mediaUrl) {
  final m = mediaUrl ?? '';
  if (!m.startsWith('storage:')) return null;
  final resto = m.substring('storage:'.length);
  final i = resto.indexOf('/');
  if (i <= 0 || i >= resto.length - 1) return null;
  return (resto.substring(0, i), resto.substring(i + 1));
}

class AudioMensagemWhatsapp extends StatefulWidget {
  const AudioMensagemWhatsapp({super.key, required this.mediaUrl, required this.saida, this.transcricao, this.obterUrl});

  final String? mediaUrl;
  final bool saida;
  final String? transcricao;

  /// Para testes: troca o pedido do link assinado ao Supabase.
  final Future<String> Function(String bucket, String caminho)? obterUrl;

  @override
  State<AudioMensagemWhatsapp> createState() => _AudioMensagemWhatsappState();
}

class _AudioMensagemWhatsappState extends State<AudioMensagemWhatsapp> {
  final AudioPlayer _player = AudioPlayer();
  bool _aTocar = false;
  bool _aCarregar = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _aTocar = false);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<String> _url(String bucket, String caminho) async {
    if (widget.obterUrl != null) return widget.obterUrl!(bucket, caminho);
    return Supabase.instance.client.storage.from(bucket).createSignedUrl(caminho, 3600);
  }

  Future<void> _tocarOuParar() async {
    final s = storageDeMediaUrl(widget.mediaUrl);
    if (s == null) return;
    if (_aTocar) {
      await _player.stop();
      if (mounted) setState(() => _aTocar = false);
      return;
    }
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final url = await _url(s.$1, s.$2);
      await _player.play(UrlSource(url));
      if (mounted) setState(() => _aTocar = true);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para tocar o áudio ($e).');
    } finally {
      if (mounted) setState(() => _aCarregar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final noStorage = storageDeMediaUrl(widget.mediaUrl) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (noStorage)
            IconButton(
              key: const ValueKey('wa_audio_tocar'),
              tooltip: _aTocar ? 'Parar' : 'Ouvir a nota de voz',
              onPressed: _aCarregar ? null : _tocarOuParar,
              icon: _aCarregar
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_aTocar ? Icons.stop_circle : Icons.play_circle_fill, color: AppColors.primary, size: 28),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(Icons.mic_none, color: AppColors.textSubtle),
            ),
          Flexible(
            child: Text(
              widget.saida
                  ? 'Resposta em áudio (nota de voz gerada pelo robô)'
                  : (noStorage ? 'Nota de voz do cliente' : 'Nota de voz guardada só no computador da loja (anterior a 17/12)'),
              key: const ValueKey('wa_audio_rotulo'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        if (widget.transcricao != null && widget.transcricao!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: SelectableText(
              'Transcrição (o que o robô ouviu): ${widget.transcricao}',
              key: const ValueKey('wa_audio_transcricao'),
              style: const TextStyle(fontSize: 13),
            ),
          ),
        if (_erro != null) Text(_erro!, style: const TextStyle(fontSize: 11, color: AppColors.error)),
      ],
    );
  }
}
