// FACEBOOK E INSTAGRAM em "Conversas ao vivo" (missão robo-facebook-2026-12-14).
//
//   • [PainelRedesBora] — o separador "Facebook e Instagram" da lista: liga e
//     desliga o robô e cada canal, exporta CSV e lista as conversas (Messenger,
//     comentários da página e dos grupos, Instagram), as mais recentes primeiro.
//     Atualiza sozinho: tempo real + de 15 em 15 s.
//   • [AdminConversaRedesScreen] — uma conversa: as mensagens da pessoa, do robô
//     e da equipa, com o estado de cada resposta ("Por publicar", "Publicada",
//     "Erro"), e "Enviar como Equipa Bora".
// Dados: lib/services/admin_redes_bora_service.dart. Textos em PT-BR (painel).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../services/admin_redes_bora_service.dart';
import 'admin_conversas_ao_vivo_screen.dart' show quandoConversa;

IconData iconeCanalRedes(String canal) => switch (canal) {
      'facebook_messenger' => Icons.chat_bubble_outline,
      'facebook_comentario' => Icons.comment_outlined,
      'facebook_comentario_grupo' => Icons.groups_outlined,
      'instagram_dm' => Icons.send_outlined,
      'instagram_comentario' => Icons.photo_camera_outlined,
      _ => Icons.forum_outlined,
    };

/// "Pessoa: " / "Robô: " / "Equipa: ".
String prefixoQuemRedes(String quem) => switch (quem) {
      'robo' => 'Robô: ',
      'equipa' => 'Equipa: ',
      _ => 'Pessoa: ',
    };

// ─────────────────────────────────────────────────────────────────────────
// Lista
// ─────────────────────────────────────────────────────────────────────────

class PainelRedesBora extends StatefulWidget {
  const PainelRedesBora({
    super.key,
    this.servico = const AdminRedesBoraService(),
    this.aoVivo = true,
  });

  final AdminRedesBoraService servico;

  /// Tempo real + relógio (os testes desligam).
  final bool aoVivo;

  @override
  State<PainelRedesBora> createState() => _PainelRedesBoraState();
}

class _PainelRedesBoraState extends State<PainelRedesBora> {
  List<FioRedes> _fios = const [];
  DefinicoesRedes? _defs;
  bool _carregando = true;
  bool _emFalta = false;
  bool _soEspera = false;
  bool _aMudar = false;
  String? _erro;
  int _pedido = 0;
  Timer? _relogio;
  Timer? _folga;
  VoidCallback? _desligar;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
    if (widget.aoVivo) {
      _relogio = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!_emFalta) unawaited(_carregar());
      });
      _desligar = widget.servico.ouvir(() {
        _folga?.cancel();
        _folga = Timer(const Duration(seconds: 1), () {
          if (mounted && !_emFalta) unawaited(_carregar());
        });
      });
    }
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _folga?.cancel();
    _desligar?.call();
    super.dispose();
  }

  Future<void> _carregar() async {
    final pedido = ++_pedido;
    try {
      final fios = await widget.servico.listar();
      DefinicoesRedes? defs;
      try {
        defs = await widget.servico.definicoes();
      } catch (e) {
        debugPrint('[PainelRedesBora] definições: $e');
      }
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _fios = fios;
        _defs = defs ?? _defs;
        _carregando = false;
        _emFalta = false;
        _erro = null;
      });
    } catch (e) {
      debugPrint('[PainelRedesBora] $e');
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _carregando = false;
        _emFalta = redesEmFalta(e);
        _erro = _emFalta
            ? null
            : 'Não consegui carregar as conversas do Facebook agora.';
      });
    }
  }

  void _aviso(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _mudar(
      Future<void> Function() acao, DefinicoesRedes novas, String ok) async {
    if (_aMudar) return;
    final antes = _defs;
    setState(() {
      _aMudar = true;
      _defs = novas;
    });
    try {
      await acao();
      if (mounted) _aviso(ok);
    } catch (e) {
      debugPrint('[PainelRedesBora] mudar: $e');
      if (!mounted) return;
      setState(() => _defs = antes);
      _aviso(redesEmFalta(e)
          ? kRedesTabelaEmFalta
          : 'Não deu certo mudar o robô agora. Tente de novo.');
    } finally {
      if (mounted) setState(() => _aMudar = false);
    }
  }

  Future<void> _ligarRobo(bool v) => _mudar(
        () => widget.servico.ligarRobo(v),
        DefinicoesRedes(ligado: v, canais: _defs?.canais ?? const {}),
        v
            ? 'Robô do Facebook ligado.'
            : 'Robô do Facebook desligado: só regista, não responde.',
      );

  Future<void> _ligarCanal(String canal, bool v) {
    final canais = {
      for (final c in kCanaisRedes) c: _defs?.canalLigado(c) ?? true,
      canal: v,
    };
    return _mudar(
      () => widget.servico.ligarCanais(canais),
      DefinicoesRedes(ligado: _defs?.ligado ?? false, canais: canais),
      '${rotuloCanalRedes(canal)}: ${v ? 'ligado' : 'desligado'}.',
    );
  }

  Future<void> _exportar() async {
    try {
      await AdminExportService.instance.exportCsv(
        filename: 'facebook_instagram_conversas.csv',
        headers: kCabecalhosCsvRedes,
        rows: linhasCsvRedes(_fios),
        subject: 'Conversas do Facebook e Instagram (Bora)',
      );
    } catch (e) {
      debugPrint('[PainelRedesBora] exportar: $e');
      if (mounted) _aviso('Não consegui exportar agora.');
    }
  }

  Future<void> _abrir(FioRedes f) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AdminConversaRedesScreen(
        fio: f.fio,
        titulo: f.autor,
        servico: widget.servico,
        aoVivo: widget.aoVivo,
      ),
    ));
    if (mounted) unawaited(_carregar());
  }

  @override
  Widget build(BuildContext context) {
    final aEsperar =
        _fios.where((f) => f.aEsperaEquipa || f.naoLidas > 0).length;
    final visiveis = _soEspera
        ? _fios.where((f) => f.aEsperaEquipa || f.naoLidas > 0).toList()
        : _fios;
    return Column(
      children: [
        if (!_emFalta) _controlos(aEsperar),
        const Divider(height: 1),
        Expanded(child: _corpo(visiveis)),
      ],
    );
  }

  Widget _controlos(int aEsperar) {
    final d = _defs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const ValueKey('redes_robo_ligado'),
            dense: true,
            title: const Text('Robô do Facebook e Instagram ligado'),
            subtitle: Text(d == null
                ? 'A ler as definições…'
                : d.ligado
                    ? 'Responde sozinho como a página (Haiku nas simples, Sonnet nas complexas)'
                    : 'Desligado: as mensagens ficam registadas, ninguém responde sozinho'),
            value: d?.ligado ?? false,
            onChanged: d == null || _aMudar ? null : _ligarRobo,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final c in kCanaisRedes)
                  FilterChip(
                    key: ValueKey('redes_canal_$c'),
                    avatar: Icon(iconeCanalRedes(c), size: 16),
                    label: Text(rotuloCanalRedes(c)),
                    selected: d?.canalLigado(c) ?? true,
                    onSelected:
                        d == null || _aMudar ? null : (v) => _ligarCanal(c, v),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: SwitchListTile(
                  key: const ValueKey('redes_so_espera'),
                  dense: true,
                  title: const Text('Só à espera da equipa'),
                  subtitle: Text(
                      '${_fios.length} conversas · $aEsperar à espera da equipa'),
                  value: _soEspera,
                  onChanged: (v) => setState(() => _soEspera = v),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('redes_exportar'),
                onPressed: _fios.isEmpty ? null : _exportar,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Exportar CSV'),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ],
      ),
    );
  }

  Widget _corpo(List<FioRedes> fios) {
    if (_carregando && _fios.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_emFalta) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            kRedesTabelaEmFalta,
            key: ValueKey('redes_em_falta'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    if (_erro != null && _fios.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_erro!, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => unawaited(_carregar()),
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: fios.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(
                    child: Text(
                        'Nenhuma conversa do Facebook ou Instagram por aqui.')),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: fios.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) =>
                  FioRedesTile(fio: fios[i], onTap: () => _abrir(fios[i])),
            ),
    );
  }
}

/// Uma linha da lista (pública para os testes).
class FioRedesTile extends StatelessWidget {
  const FioRedesTile({super.key, required this.fio, this.onTap, this.agora});

  final FioRedes fio;
  final VoidCallback? onTap;
  final DateTime? agora;

  @override
  Widget build(BuildContext context) {
    final u = fio.ultima;
    final porLer = fio.naoLidas > 0;
    return ListTile(
      key: ValueKey('fio_${fio.fio}'),
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: porLer ? AppColors.primary : AppColors.primaryWash,
        foregroundColor: porLer ? Colors.white : AppColors.primaryDark,
        child: Icon(iconeCanalRedes(fio.canal)),
      ),
      title: Text(
        fio.autor,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            TextStyle(fontWeight: porLer ? FontWeight.w700 : FontWeight.w500),
      ),
      subtitle: Text(
        '${rotuloCanalRedes(fio.canal)}${fio.grupo != null ? ' · ${fio.grupo}' : ''}'
        ' · ${quandoConversa(u.criadoEm, agora: agora)}\n'
        '${prefixoQuemRedes(u.quem)}${u.texto.trim()}',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (fio.aEsperaEquipa)
            const _Etiqueta(
              key: ValueKey('fio_a_espera'),
              texto: 'Passada à equipa',
              fundo: AppColors.accent,
              cor: Colors.white,
            ),
          if (porLer)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _Etiqueta(
                key: const ValueKey('fio_nao_lidas'),
                texto: fio.naoLidas > 99 ? '99+' : '${fio.naoLidas}',
                fundo: AppColors.error,
                cor: Colors.white,
              ),
            ),
        ],
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(
      {super.key, required this.texto, required this.fundo, required this.cor});

  final String texto;
  final Color fundo;
  final Color cor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
            color: fundo, borderRadius: BorderRadius.circular(10)),
        child: Text(texto,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: cor)),
      );
}

// ─────────────────────────────────────────────────────────────────────────
// Uma conversa
// ─────────────────────────────────────────────────────────────────────────

class AdminConversaRedesScreen extends StatefulWidget {
  const AdminConversaRedesScreen({
    super.key,
    required this.fio,
    this.titulo,
    this.servico = const AdminRedesBoraService(),
    this.aoVivo = true,
  });

  final String fio;
  final String? titulo;
  final AdminRedesBoraService servico;

  /// Relógio de 5 s (os testes desligam).
  final bool aoVivo;

  @override
  State<AdminConversaRedesScreen> createState() =>
      _AdminConversaRedesScreenState();
}

class _AdminConversaRedesScreenState extends State<AdminConversaRedesScreen> {
  final _texto = TextEditingController();
  FioRedes? _fio;
  bool _carregando = true;
  bool _aEnviar = false;
  bool _marcou = false;
  String? _erro;
  int _pedido = 0;
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
    if (widget.aoVivo) {
      _relogio = Timer.periodic(
          const Duration(seconds: 5), (_) => unawaited(_carregar()));
    }
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _texto.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final pedido = ++_pedido;
    try {
      final f = await widget.servico.conversa(widget.fio);
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _fio = f;
        _carregando = false;
        _erro = null;
      });
      if (!_marcou && f.naoLidas > 0) {
        _marcou = true;
        unawaited(widget.servico.marcarLidas(f).catchError((Object e) {
          debugPrint('[AdminConversaRedes] marcar lidas: $e');
        }));
      }
    } catch (e) {
      debugPrint('[AdminConversaRedes] $e');
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _carregando = false;
        _erro = redesEmFalta(e)
            ? kRedesTabelaEmFalta
            : 'Não consegui abrir a conversa agora.';
      });
    }
  }

  void _aviso(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _enviar() async {
    final f = _fio;
    final t = _texto.text.trim();
    if (f == null || _aEnviar) return;
    if (t.isEmpty) {
      _aviso('Escreva a mensagem antes de enviar.');
      return;
    }
    setState(() => _aEnviar = true);
    try {
      await widget.servico.responder(f, t);
      if (!mounted) return;
      _texto.clear();
      _aviso(
          'Mensagem na fila: o robô publica-a na página e marca "Publicada" quando a vir lá.');
      unawaited(_carregar());
    } catch (e) {
      debugPrint('[AdminConversaRedes] enviar: $e');
      if (mounted) _aviso('Não consegui enviar agora. O texto ficou na caixa.');
    } finally {
      if (mounted) setState(() => _aEnviar = false);
    }
  }

  Future<void> _abrirNoFacebook(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final f = _fio;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.titulo ?? f?.autor ?? 'Conversa'),
        actions: [
          if (f?.link != null)
            IconButton(
              key: const ValueKey('redes_abrir_link'),
              tooltip: 'Abrir no Facebook',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => _abrirNoFacebook(f!.link!),
            ),
        ],
      ),
      body: Column(
        children: [
          if (f != null)
            Container(
              width: double.infinity,
              color: AppColors.primaryWash,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                '${rotuloCanalRedes(f.canal)}${f.grupo != null ? ' · grupo ${f.grupo}' : ''}'
                ' · entrou por ${rotuloPortaRedes((f.ultimaEntrada ?? f.ultima).porta)}',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.primaryDark),
              ),
            ),
          Expanded(child: _corpo(f)),
          if (f != null) _caixa(),
        ],
      ),
    );
  }

  Widget _corpo(FioRedes? f) {
    if (_carregando && f == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (f == null) {
      return Center(
          child: Text(_erro ?? 'Conversa não encontrada.',
              textAlign: TextAlign.center));
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [for (final m in f.mensagens) BalaoRedes(mensagem: m)],
    );
  }

  Widget _caixa() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('redes_texto'),
                  controller: _texto,
                  minLines: 1,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    hintText: 'Responder como a página…',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('redes_enviar'),
                onPressed: _aEnviar ? null : _enviar,
                child: Text(_aEnviar ? 'A enviar…' : 'Enviar como Equipa Bora'),
              ),
            ],
          ),
        ),
      );
}

/// Um balão: a pessoa à esquerda; robô e equipa à direita, com o estado.
class BalaoRedes extends StatelessWidget {
  const BalaoRedes({super.key, required this.mensagem});

  final MensagemRedes mensagem;

  @override
  Widget build(BuildContext context) {
    final m = mensagem;
    final daPagina = !m.entrada;
    final equipa = m.quem == 'equipa';
    final fundo = !daPagina
        ? AppColors.surface
        : equipa
            ? AppColors.primary
            : AppColors.primaryLight;
    final cor = equipa ? Colors.white : AppColors.textPrimary;
    final quem =
        !daPagina ? (m.autor ?? 'Pessoa') : (equipa ? 'Equipa Bora' : 'Robô');
    final estado = rotuloEstadoRedes(m.estado);
    final linhaEstado = [
      quandoConversa(m.criadoEm),
      if (estado != null) estado,
      if (m.escalado) 'passou à equipa',
      if (m.motor != null && !m.entrada) m.motor!,
      if (m.teste) 'teste',
    ].join(' · ');
    return Align(
      key: ValueKey('balao_redes_${m.id}'),
      alignment: daPagina ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: fundo,
            borderRadius: BorderRadius.circular(12),
            border: daPagina ? null : Border.all(color: AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(quem,
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700, color: cor)),
              const SizedBox(height: 2),
              SelectableText(m.texto, style: TextStyle(color: cor)),
              const SizedBox(height: 4),
              Text(linhaEstado,
                  style: TextStyle(
                      fontSize: 10,
                      color:
                          equipa ? Colors.white70 : AppColors.textSecondary)),
              if (m.erro != null && m.estado == 'erro')
                Text('Erro: ${m.erro}',
                    style: TextStyle(
                        fontSize: 10,
                        color: equipa ? Colors.white : AppColors.error)),
            ],
          ),
        ),
      ),
    );
  }
}
