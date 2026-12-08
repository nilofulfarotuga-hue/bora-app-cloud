/// DOCUMENTOS DA LOJA PARCEIRA (missão cae-cadastro-2026-12-08, bloco I). App do parceiro, PT-PT.
///
/// Antes de a loja abrir ao público o servidor pede (fn_conformidade_abrir_loja_parceira):
/// comprovativo de atividade (empresário em nome individual) ou certidão permanente / código de
/// acesso (empresa), comprovativo do IBAN emitido pelo banco, documento do dono ou gerente e de cada
/// sócio com 25% ou mais, e na farmácia o alvará e o registo do INFARMED para dispensa ao domicílio.
/// A lista vem de `parceiro_documentos_estado`; o envio vai por `parceiro_documento_enviar` depois de
/// subir o ficheiro para o balde privado `restaurant-documents`, na pasta do próprio.
/// O robô lê e diz o que está mal; quem fecha a parceria é sempre o Danilo.
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../services/regras_atividade_service.dart' show extensaoDe;
import '../utils/safe_image_picker.dart';

/// Campo da tabela `restaurants` que cada item preenche.
const Map<String, String> kCampoDoItemParceiro = {
  'certidao_permanente': 'activity_doc_url',
  'comprovativo_atividade': 'activity_doc_url',
  'comprovativo_iban': 'iban_doc_url',
  'documento_dono': 'owner_doc_url',
  'alvara_infarmed': 'infarmed_alvara_url',
  'registo_infarmed': 'infarmed_registo_url',
};

class ParceiroDocumentosCartao extends StatefulWidget {
  const ParceiroDocumentosCartao({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<ParceiroDocumentosCartao> createState() => _ParceiroDocumentosCartaoState();
}

class _ParceiroDocumentosCartaoState extends State<ParceiroDocumentosCartao> {
  Map<String, dynamic>? _estado;
  String? _aEnviar;
  String? _erro;

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    Map<String, dynamic>? e;
    try {
      final r = await _sb.rpc('parceiro_documentos_estado', params: {'p_restaurant_id': widget.restaurantId})
          .timeout(const Duration(seconds: 12));
      if (r is Map) e = Map<String, dynamic>.from(r);
    } catch (_) {
      e = null; // falha aberta
    }
    if (mounted) setState(() => _estado = e);
  }

  Future<(Uint8List, String)?> _escolher() async {
    if (!mounted) return null;
    final escolha = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher foto'),
              onTap: () => Navigator.pop(ctx, 'foto')),
          ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Escolher PDF'),
              onTap: () => Navigator.pop(ctx, 'pdf')),
        ]),
      ),
    );
    if (escolha == null) return null;
    if (escolha == 'pdf') {
      final f = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], withData: true);
      final ff = (f == null || f.files.isEmpty) ? null : f.files.first;
      return ff?.bytes == null ? null : (ff!.bytes!, ff.name);
    }
    final x = await SafeImagePicker.pickImage(source: ImageSource.gallery, maxWidth: 2200, imageQuality: 85);
    return x == null ? null : (await x.readAsBytes(), x.name);
  }

  Future<String?> _subir(String prefixo) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) throw Exception('A tua sessão terminou. Entra outra vez.');
    final f = await _escolher();
    if (f == null) return null;
    final ext = extensaoDe(f.$1, f.$2);
    if (ext == null) throw Exception('Este ficheiro não serve. Envia uma foto (JPG ou PNG) ou um PDF.');
    final caminho = '$uid/$prefixo-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _sb.storage.from('restaurant-documents').uploadBinary(caminho, f.$1,
        fileOptions: FileOptions(
            contentType: ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg')));
    return caminho;
  }

  Future<void> _enviar(String chave) async {
    if (_aEnviar != null) return;
    setState(() {
      _aEnviar = chave;
      _erro = null;
    });
    try {
      if (chave == 'socios_25') {
        await _socios();
      } else if (chave == 'certidao_permanente' && await _perguntarCodigoCertidao()) {
        // gravado pelo código de acesso
      } else {
        final campo = kCampoDoItemParceiro[chave];
        if (campo == null) return;
        final caminho = await _subir(campo);
        if (caminho == null) return;
        await _sb.rpc('parceiro_documento_enviar',
            params: {'p_restaurant_id': widget.restaurantId, 'p_campo': campo, 'p_valor': caminho});
      }
      await _carregar();
    } catch (e) {
      if (mounted) setState(() => _erro = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _aEnviar = null);
    }
  }

  /// true = gravou o código; false = a pessoa prefere enviar o PDF da certidão.
  Future<bool> _perguntarCodigoCertidao() async {
    if (!mounted) return false;
    final ctrl = TextEditingController();
    final codigo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Certidão permanente'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Escreve o código de acesso (0000-0000-0000) ou envia o PDF da certidão.'),
          TextField(controller: ctrl, decoration: const InputDecoration(hintText: '0000-0000-0000')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Enviar o PDF')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Guardar código')),
        ],
      ),
    );
    if (codigo == null) throw Exception('Cancelado.');
    if (codigo.isEmpty) return false;
    await _sb.rpc('parceiro_documento_enviar', params: {
      'p_restaurant_id': widget.restaurantId,
      'p_campo': 'certidao_permanente_codigo',
      'p_valor': codigo,
    });
    return true;
  }

  Future<void> _socios() async {
    final nenhum = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sócios com 25% ou mais'),
        content: const Text(
            'Como a Uber Eats, pedimos o documento de identificação de cada sócio com 25% ou mais da empresa.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Não há sócios com 25% ou mais')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Adicionar sócio')),
        ],
      ),
    );
    if (nenhum == null || !mounted) return;
    final atuais = [
      for (final s in ((_estado?['socios'] as List?) ?? const [])) if (s is Map) Map<String, dynamic>.from(s)
    ];
    if (nenhum) {
      await _sb.rpc('parceiro_documento_enviar',
          params: {'p_restaurant_id': widget.restaurantId, 'p_campo': 'socios', 'p_valor': '', 'p_socios': []});
      return;
    }
    final nomeCtrl = TextEditingController();
    final pctCtrl = TextEditingController();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sócio'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nomeCtrl, decoration: const InputDecoration(labelText: 'Nome completo')),
          TextField(
              controller: pctCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Percentagem (%)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Escolher o documento')),
        ],
      ),
    );
    if (ok != true || nomeCtrl.text.trim().isEmpty) return;
    final caminho = await _subir('socio');
    if (caminho == null) return;
    atuais.add({'nome': nomeCtrl.text.trim(), 'percentagem': num.tryParse(pctCtrl.text.trim()), 'doc_url': caminho});
    await _sb.rpc('parceiro_documento_enviar',
        params: {'p_restaurant_id': widget.restaurantId, 'p_campo': 'socios', 'p_valor': '', 'p_socios': atuais});
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    if (e == null || e['parceiro'] != true) return const SizedBox.shrink();
    final itens = [for (final i in (e['itens'] as List? ?? const [])) if (i is Map) Map<String, dynamic>.from(i)];
    if (itens.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const Key('parceiro-documentos'),
      margin: const EdgeInsets.only(top: 16),
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: AppColors.warning.withValues(alpha: 0.5))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Documentos da loja', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          const Text('Precisamos destes documentos antes de a loja abrir ao público.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          for (final i in itens) _linha(i),
          if (_erro != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, style: const TextStyle(color: AppColors.error))),
        ]),
      ),
    );
  }

  Widget _linha(Map<String, dynamic> i) {
    final chave = (i['chave'] ?? '').toString();
    final estado = (i['estado'] ?? 'falta').toString();
    final robo = i['robo'] is Map ? Map<String, dynamic>.from(i['robo'] as Map) : null;
    final motivo = (robo != null && robo['decisao'] == 'errado') ? robo['motivo']?.toString() : null;
    final (icone, cor, txt) = switch (estado) {
      'ok' => (Icons.check_circle, AppColors.success, 'Em dia'),
      'analise' => (Icons.hourglass_top, AppColors.info, 'Em análise'),
      _ => (Icons.error_outline, AppColors.error, 'Falta'),
    };
    return Padding(
      key: Key('parceiro-doc-$chave'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icone, color: cor, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((i['rotulo'] ?? chave).toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(txt, style: TextStyle(fontSize: 12, color: cor, fontWeight: FontWeight.w600)),
            if (motivo != null) Text(motivo, style: const TextStyle(fontSize: 13)),
          ]),
        ),
        if (estado == 'falta') ...[
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _aEnviar == null ? () => _enviar(chave) : null,
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            child: _aEnviar == chave
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Enviar'),
          ),
        ],
      ]),
    );
  }
}
