/// O QUE A LEI PEDE — os cartões da app (PT-PT), missão cae-cadastro-2026-12-08.
///
///   • [RegrasAtividadeCartao]: a lista "O que falta na tua conta" — código de atividade certo
///     com o caminho nas Finanças, seguro de acidentes de trabalho, direito a trabalhar, carta e
///     mochila — cada um com o botão para enviar ali mesmo, e o prazo quando há.
///   • [RegrasAtividadeAviso]: uma linha no ecrã principal quando falta alguma coisa (toca → ecrã).
///   • [CaeNecessarioInfo]: no cadastro, antes de enviar — "Precisas de atividade aberta nas
///     Finanças com o CAE …" e a lista dos aceites.
///
/// Falha aberta: sem rede ou com erro, nada aparece e nada bloqueia na app (a trava é no servidor).
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_colors.dart';
import '../screens/shared/comprovativo_atividade_screen.dart';
import '../services/regras_atividade_service.dart';
import '../utils/safe_image_picker.dart';

/// Ecrã "O que falta na tua conta" (o aviso do sino e a linha do ecrã principal abrem aqui).
class OQueFaltaNaContaScreen extends StatelessWidget {
  const OQueFaltaNaContaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('O que falta na tua conta')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [RegrasAtividadeCartao(mostrarTudoCerto: true)],
      ),
    );
  }
}

class RegrasAtividadeCartao extends StatefulWidget {
  const RegrasAtividadeCartao({super.key, this.carregar, this.mostrarTudoCerto = false});

  /// Injeção para os testes (por defeito, o servidor).
  final Future<MinhasRegras?> Function()? carregar;

  /// Mostra "Tens tudo em dia" quando não falta nada (no ecrã próprio; nos outros, esconde).
  final bool mostrarTudoCerto;

  @override
  State<RegrasAtividadeCartao> createState() => _RegrasAtividadeCartaoState();
}

class _RegrasAtividadeCartaoState extends State<RegrasAtividadeCartao> {
  MinhasRegras? _r;
  bool _carregou = false;
  String? _aEnviar;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    MinhasRegras? r;
    try {
      r = await (widget.carregar ?? RegrasAtividadeService.minhas)();
    } catch (_) {
      r = null;
    }
    if (!mounted) return;
    setState(() {
      _r = r;
      _carregou = true;
    });
  }

  Future<void> _enviar(ItemRegra item) async {
    if (_aEnviar != null) return; // um de cada vez (PADRAO §3.13)
    if (!item.eDocumentoNovo) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ComprovativoAtividadeScreen()));
      if (mounted) await _carregar();
      return;
    }
    final escolha = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!kIsWeb)
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar foto'),
              onTap: () => Navigator.pop(ctx, 'camara'),
            ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Escolher foto'),
            onTap: () => Navigator.pop(ctx, 'galeria'),
          ),
          if (item.chave != 'mochila_termica')
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Escolher PDF'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
        ]),
      ),
    );
    if (escolha == null || !mounted) return;
    Uint8List? bytes;
    String nome = 'documento';
    try {
      if (escolha == 'pdf') {
        final f = await FilePicker.pickFiles(
            type: FileType.custom, allowedExtensions: const ['pdf'], withData: true);
        final ff = (f == null || f.files.isEmpty) ? null : f.files.first;
        bytes = ff?.bytes;
        nome = ff?.name ?? nome;
      } else {
        final x = await SafeImagePicker.pickImage(
          source: escolha == 'camara' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2200,
          imageQuality: 85,
        );
        if (x != null) {
          bytes = await x.readAsBytes();
          nome = x.name;
        }
      }
    } catch (_) {
      if (mounted) setState(() => _erro = 'Não foi possível abrir o ficheiro. Tenta outra vez.');
      return;
    }
    if (bytes == null || !mounted) return;
    setState(() {
      _aEnviar = item.chave;
      _erro = null;
    });
    try {
      await RegrasAtividadeService.enviarDocumento(tipo: item.chave, bytes: bytes, nomeFicheiro: nome);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enviado. Vamos ver o documento e avisamos-te.')));
      await _carregar();
    } on RegrasAtividadeException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _aEnviar = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (!_carregou || r == null || r.itens.isEmpty) return const SizedBox.shrink();
    if (!r.temFaltas && !widget.mostrarTudoCerto &&
        !r.itens.any((i) => i.estado == EstadoRegra.analise)) {
      return const SizedBox.shrink();
    }
    final cae = <Widget>[
      for (final p in r.papeis)
        if (p.codigos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${_maiuscula(p.rotulo)}: ${textoCaeDoPapel(p.codigos)}',
                key: Key('regras-cae-${p.papel}${p.oficio == null ? '' : '-${p.oficio}'}'),
                style: const TextStyle(fontSize: 13)),
          ),
    ];
    return Card(
      key: const Key('regras-atividade'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: (r.bloqueado ? AppColors.error : AppColors.warning).withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('O que a lei pede para trabalhares',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          if (r.prazoAte != null && r.temFaltas)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                r.bloqueado
                    ? 'O prazo acabou a ${dataPt(r.prazoAte!)}. Enquanto faltar alguma coisa não podes ficar online.'
                    : 'Tens até ${dataPt(r.prazoAte!)} para enviar o que falta.',
                key: const Key('regras-prazo'),
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: r.bloqueado ? AppColors.error : AppColors.textPrimary),
              ),
            ),
          ...cae,
          if (r.caminhoFinancas != null && r.itens.any((i) => i.chave == 'codigo_atividade' && i.estado != EstadoRegra.ok))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(r.caminhoFinancas!, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 8),
          for (final i in r.itens) _linha(i),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: const TextStyle(color: AppColors.error)),
            ),
          if (!r.temFaltas && widget.mostrarTudoCerto)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Não falta nada. Obrigado!', style: TextStyle(color: AppColors.success)),
            ),
        ]),
      ),
    );
  }

  Widget _linha(ItemRegra i) {
    final (icone, cor, estado) = switch (i.estado) {
      EstadoRegra.ok => (Icons.check_circle, AppColors.success, 'Em dia'),
      EstadoRegra.analise => (Icons.hourglass_top, AppColors.info, 'Em análise'),
      EstadoRegra.falta => (Icons.error_outline, AppColors.error, 'Falta'),
    };
    final aEnviar = _aEnviar == i.chave;
    return Padding(
      key: Key('regras-item-${i.chave}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icone, color: cor, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i.rotulo, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(estado, style: TextStyle(fontSize: 12, color: cor, fontWeight: FontWeight.w600)),
            if (i.detalhe != null) Text(i.detalhe!, style: const TextStyle(fontSize: 13)),
          ]),
        ),
        if (i.estado == EstadoRegra.falta) ...[
          const SizedBox(width: 8),
          FilledButton(
            key: Key('regras-enviar-${i.chave}'),
            onPressed: _aEnviar == null ? () => _enviar(i) : null,
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            child: aEnviar
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Enviar'),
          ),
        ],
      ]),
    );
  }
}

String _maiuscula(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Uma linha no ecrã principal quando falta alguma coisa que a lei pede. Toca → ecrã próprio.
class RegrasAtividadeAviso extends StatefulWidget {
  const RegrasAtividadeAviso({super.key, this.margem = const EdgeInsets.fromLTRB(16, 8, 16, 8), this.carregar});

  final EdgeInsetsGeometry margem;
  final Future<MinhasRegras?> Function()? carregar;

  @override
  State<RegrasAtividadeAviso> createState() => _RegrasAtividadeAvisoState();
}

class _RegrasAtividadeAvisoState extends State<RegrasAtividadeAviso> {
  MinhasRegras? _r;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    MinhasRegras? r;
    try {
      r = await (widget.carregar ?? RegrasAtividadeService.minhas)();
    } catch (_) {
      r = null;
    }
    if (mounted) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (r == null || !r.temFaltas) return const SizedBox.shrink();
    final n = r.emFalta.length;
    final texto = r.bloqueado
        ? 'O prazo acabou: envia o que falta para voltares a ficar online.'
        : r.prazoAte != null
            ? 'Faltam $n ${n == 1 ? 'documento' : 'documentos'} — tens até ${dataPt(r.prazoAte!)}.'
            : 'Faltam $n ${n == 1 ? 'documento' : 'documentos'} que a lei pede.';
    return Card(
      key: const Key('regras-atividade-aviso'),
      margin: widget.margem,
      elevation: 0,
      color: (r.bloqueado ? AppColors.error : AppColors.warning).withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: (r.bloqueado ? AppColors.error : AppColors.warning).withValues(alpha: 0.45)),
      ),
      child: ListTile(
        leading: const Icon(Icons.assignment_late_outlined),
        title: const Text('O que falta na tua conta', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(texto),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const OQueFaltaNaContaScreen()));
          if (mounted) await _carregar();
        },
      ),
    );
  }
}

/// No cadastro, antes de enviar: o CAE que a pessoa precisa para o papel.
/// [papel]: estafeta | limpeza | lavagem | servicos | casa. [oficio] só na Casa.
class CaeNecessarioInfo extends StatefulWidget {
  const CaeNecessarioInfo({super.key, required this.papel, this.oficio, this.carregar});

  final String papel;
  final String? oficio;
  final Future<List<CodigoAtividade>> Function()? carregar;

  @override
  State<CaeNecessarioInfo> createState() => _CaeNecessarioInfoState();
}

class _CaeNecessarioInfoState extends State<CaeNecessarioInfo> {
  List<CodigoAtividade> _c = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didUpdateWidget(covariant CaeNecessarioInfo old) {
    super.didUpdateWidget(old);
    if (old.papel != widget.papel || old.oficio != widget.oficio) _carregar();
  }

  Map<String, List<CodigoAtividade>> _porOficio = const {};

  Future<void> _carregar() async {
    List<CodigoAtividade> c = const [];
    Map<String, List<CodigoAtividade>> po = const {};
    try {
      if (widget.papel == 'casa' && widget.oficio == null && widget.carregar == null) {
        po = await RegrasAtividadeService.codigosCasaPorOficio();
      } else {
        c = await (widget.carregar ??
            () => RegrasAtividadeService.codigosDoPapel(widget.papel, oficio: widget.oficio))();
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _c = c;
        _porOficio = po;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Casa & Manutenção: o código tem de bater com o ofício — uma linha por ofício.
    final t = _porOficio.isNotEmpty
        ? [
            'O código de atividade tem de bater com o que fazes:',
            for (final e in _porOficio.entries) '• ${e.key}: ${e.value.map((c) => c.code).join(' ou ')}',
          ].join('\n')
        : textoCaeDoPapel(_c);
    if (t.isEmpty) return const SizedBox.shrink();
    return Container(
      key: Key('cae-necessario-${widget.papel}'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.info.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Atividade nas Finanças', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(t),
        const SizedBox(height: 4),
        Text(
          'Sem o código certo não conseguimos aprovar a tua conta. Se já tens atividade aberta com outro '
          'código (por exemplo o 1519), acrescenta este no Portal das Finanças: Atividade > Alteração de '
          'atividade. É grátis e fica feito na hora.'
          '${kPapeisComSeguro.contains(widget.papel) ? ' Também vais precisar do seguro de acidentes de trabalho '
              '(obrigatório por lei para quem trabalha por conta própria).' : ''}',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ]),
    );
  }
}

/// Os papéis a quem se pede o seguro de acidentes de trabalho (o servidor tem a mesma lista em
/// prestador_regras_definicoes.papeis_seguro_at).
const Set<String> kPapeisComSeguro = {'estafeta', 'limpeza', 'lavagem', 'casa'};

/// No ecrã do comprovativo: o CAE certo para cada papel da pessoa (com o ofício, na Casa).
class CaeDosMeusPapeis extends StatefulWidget {
  const CaeDosMeusPapeis({super.key, this.carregar});

  final Future<MinhasRegras?> Function()? carregar;

  @override
  State<CaeDosMeusPapeis> createState() => _CaeDosMeusPapeisState();
}

class _CaeDosMeusPapeisState extends State<CaeDosMeusPapeis> {
  MinhasRegras? _r;

  @override
  void initState() {
    super.initState();
    () async {
      MinhasRegras? r;
      try {
        r = await (widget.carregar ?? RegrasAtividadeService.minhas)();
      } catch (_) {
        r = null;
      }
      if (mounted) setState(() => _r = r);
    }();
  }

  @override
  Widget build(BuildContext context) {
    final papeis = [for (final p in _r?.papeis ?? const <PapelRegra>[]) if (p.codigos.isNotEmpty) p];
    if (papeis.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('atividade-codigo-papeis'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.info.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('O código da atividade', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final p in papeis)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${_maiuscula(p.rotulo)}: ${textoCaeDoPapel(p.codigos)}'),
          ),
        const SizedBox(height: 6),
        Text(
          'Se já tens atividade aberta com outro código (por exemplo o 1519 «Outros prestadores de '
          'serviços»), acrescenta o certo: ${_r?.caminhoFinancas ?? 'no Portal das Finanças, Atividade > Alteração de atividade.'} '
          'Depois envia aqui o comprovativo de início ou de alteração de atividade. O robô lê os códigos e '
          'diz-te logo se falta algum.',
          style: const TextStyle(fontSize: 13),
        ),
      ]),
    );
  }
}
