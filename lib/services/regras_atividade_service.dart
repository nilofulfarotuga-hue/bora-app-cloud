/// O QUE A LEI PEDE A CADA PRESTADOR (missão cae-cadastro-2026-12-08).
///
/// Uma verdade só, no servidor:
///   • `activity_codes_allowed` — os códigos de atividade (CAE) certos por papel
///     (leitura pública, para o cadastro mostrar antes de enviar);
///   • `minhas_regras_atividade()` — o que falta à pessoa com sessão: código certo,
///     seguro de acidentes de trabalho, direito a trabalhar, carta, mochila, e o prazo;
///   • `prestador_documento_enviar()` — regista um documento novo, depois de subir o
///     ficheiro para o balde privado `prestador-documentos`, na pasta `<user_id>/`.
///
/// O robô lê os documentos; quem aprova é sempre o Danilo. Falha aberta: sem rede
/// ou com erro, os cartões não aparecem e nada bloqueia do lado da app.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Um código de atividade (CAE) que serve para um papel.
class CodigoAtividade {
  const CodigoAtividade({required this.code, required this.label, this.curto, this.nivel = 'certo'});

  final String code;
  final String label;
  final String? curto;

  /// 'certo' (o que se pede) ou 'aceite' (também serve).
  final String nivel;

  bool get certo => nivel == 'certo';

  factory CodigoAtividade.fromJson(Map<String, dynamic> j) => CodigoAtividade(
        code: (j['code'] ?? '').toString(),
        label: (j['label'] ?? j['label_pt'] ?? '').toString(),
        curto: (j['curto'] ?? j['curto_pt'])?.toString(),
        nivel: (j['nivel'] ?? 'certo').toString(),
      );
}

/// Um papel da pessoa e os códigos que servem para ele.
class PapelRegra {
  const PapelRegra({required this.papel, required this.rotulo, required this.codigos, this.oficio});

  final String papel;
  final String? oficio;
  final String rotulo;
  final List<CodigoAtividade> codigos;

  factory PapelRegra.fromJson(Map<String, dynamic> j) => PapelRegra(
        papel: (j['papel'] ?? '').toString(),
        oficio: j['oficio']?.toString(),
        rotulo: (j['rotulo'] ?? j['papel'] ?? '').toString(),
        codigos: [
          for (final c in (j['codigos'] as List? ?? const []))
            if (c is Map) CodigoAtividade.fromJson(Map<String, dynamic>.from(c)),
        ],
      );
}

enum EstadoRegra { falta, analise, ok }

EstadoRegra estadoRegraDe(String? s) => switch (s) {
      'ok' => EstadoRegra.ok,
      'analise' => EstadoRegra.analise,
      _ => EstadoRegra.falta,
    };

/// Um item do que a lei pede (código, seguro, direito a trabalhar, carta, mochila).
class ItemRegra {
  const ItemRegra({required this.chave, required this.rotulo, required this.estado, this.detalhe});

  /// codigo_atividade | seguro_acidentes_trabalho | direito_trabalhar | carta_conducao | mochila_termica
  final String chave;
  final String rotulo;
  final EstadoRegra estado;
  final String? detalhe;

  /// Os itens que se resolvem com um documento novo (os outros, pelo comprovativo).
  bool get eDocumentoNovo => kTiposDocumentoNovo.contains(chave);

  factory ItemRegra.fromJson(Map<String, dynamic> j) => ItemRegra(
        chave: (j['chave'] ?? '').toString(),
        rotulo: (j['rotulo'] ?? '').toString(),
        estado: estadoRegraDe(j['estado']?.toString()),
        detalhe: () {
          final d = j['detalhe']?.toString().trim();
          return (d == null || d.isEmpty) ? null : d;
        }(),
      );
}

const Set<String> kTiposDocumentoNovo = {
  'seguro_acidentes_trabalho',
  'direito_trabalhar',
  'carta_conducao',
  'mochila_termica',
};

/// O que o servidor devolve para a pessoa com sessão.
class MinhasRegras {
  const MinhasRegras({
    required this.papeis,
    required this.itens,
    this.prazoAte,
    this.bloqueado = false,
    this.caminhoFinancas,
  });

  final List<PapelRegra> papeis;
  final List<ItemRegra> itens;
  final DateTime? prazoAte;
  final bool bloqueado;
  final String? caminhoFinancas;

  List<ItemRegra> get emFalta => [for (final i in itens) if (i.estado == EstadoRegra.falta) i];
  bool get temFaltas => emFalta.isNotEmpty;

  factory MinhasRegras.fromJson(Map<String, dynamic> j) => MinhasRegras(
        papeis: [
          for (final p in (j['papeis'] as List? ?? const []))
            if (p is Map) PapelRegra.fromJson(Map<String, dynamic>.from(p)),
        ],
        itens: [
          for (final i in (j['itens'] as List? ?? const []))
            if (i is Map) ItemRegra.fromJson(Map<String, dynamic>.from(i)),
        ],
        prazoAte: DateTime.tryParse((j['prazo_ate'] ?? '').toString()),
        bloqueado: j['bloqueado'] == true,
        caminhoFinancas: j['caminho_financas']?.toString(),
      );
}

/// "Precisas de atividade aberta nas Finanças com o CAE 53202 (entregas ao domicílio)."
/// Função pura (testada). [codigos] já vêm ordenados: os 'certo' primeiro.
String textoCaeDoPapel(List<CodigoAtividade> codigos) {
  final certos = [for (final c in codigos) if (c.certo) c];
  final aceites = [for (final c in codigos) if (!c.certo) c];
  if (certos.isEmpty && aceites.isEmpty) return '';
  String nome(CodigoAtividade c) => '${c.code} (${c.curto ?? c.label})';
  final principal = (certos.isNotEmpty ? certos : aceites);
  final b = StringBuffer('Precisas de atividade aberta nas Finanças com o CAE ');
  b.write(principal.map(nome).join(' ou '));
  b.write('.');
  final outros = certos.isNotEmpty ? aceites : const <CodigoAtividade>[];
  if (outros.isNotEmpty) {
    b.write(' Também aceitamos: ${outros.map(nome).join(', ')}.');
  }
  return b.toString();
}

/// Data em PT (DD/MM/AAAA).
String dataPt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

class RegrasAtividadeService {
  RegrasAtividadeService._();

  static const _tecto = Duration(seconds: 12);

  static SupabaseClient get _sb => Supabase.instance.client;

  /// O que falta à pessoa com sessão. null = sem sessão, sem rede ou erro (falha aberta).
  static Future<MinhasRegras?> minhas() async {
    try {
      final r = await _sb.rpc('minhas_regras_atividade').timeout(_tecto);
      if (r is Map) return MinhasRegras.fromJson(Map<String, dynamic>.from(r));
    } catch (_) {}
    return null;
  }

  /// Os códigos que servem para um papel ('estafeta', 'limpeza', 'lavagem', 'servicos', 'casa'),
  /// para o cadastro mostrar antes de enviar. Lista vazia = sem rede (falha aberta).
  static Future<List<CodigoAtividade>> codigosDoPapel(String papel, {String? oficio}) async {
    try {
      var q = _sb
          .from('activity_codes_allowed')
          .select('code,label_pt,curto_pt,nivel,oficio,ordem')
          .eq('papel', papel)
          .eq('accepted', true)
          .eq('match', 'exato')
          .inFilter('nivel', ['certo', 'aceite']);
      final r = await q.order('ordem').timeout(_tecto);
      final vistos = <String>{};
      final out = <CodigoAtividade>[];
      for (final row in (r as List)) {
        final m = Map<String, dynamic>.from(row as Map);
        final of = m['oficio']?.toString();
        if (oficio != null && of != null && of != oficio) continue;
        final c = CodigoAtividade.fromJson(m);
        if (vistos.add(c.code)) out.add(c);
      }
      out.sort((a, b) => (a.certo == b.certo) ? 0 : (a.certo ? -1 : 1));
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Casa & Manutenção: os códigos certos por ofício ligado ("Montagem de móveis" → [43992, …]).
  static Future<Map<String, List<CodigoAtividade>>> codigosCasaPorOficio() async {
    try {
      final oficios = await _sb
          .from('casa_oficios')
          .select('codigo,nome,ordem')
          .eq('ativo', true)
          .order('ordem')
          .timeout(_tecto);
      final regras = await _sb
          .from('activity_codes_allowed')
          .select('code,label_pt,curto_pt,nivel,oficio,ordem')
          .eq('papel', 'casa')
          .eq('accepted', true)
          .eq('nivel', 'certo')
          .order('ordem')
          .timeout(_tecto);
      final out = <String, List<CodigoAtividade>>{};
      for (final o in (oficios as List)) {
        final m = Map<String, dynamic>.from(o as Map);
        final cods = [
          for (final r in (regras as List))
            if ((r as Map)['oficio'] == m['codigo']) CodigoAtividade.fromJson(Map<String, dynamic>.from(r)),
        ];
        if (cods.isNotEmpty) out[(m['nome'] ?? m['codigo']).toString()] = cods;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Sobe o ficheiro e regista o documento. Lança [RegrasAtividadeException] com a
  /// mensagem em PT-PT quando falha.
  static Future<void> enviarDocumento({
    required String tipo,
    required Uint8List bytes,
    required String nomeFicheiro,
  }) async {
    if (!kTiposDocumentoNovo.contains(tipo)) {
      throw const RegrasAtividadeException('Tipo de documento desconhecido.');
    }
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) {
      throw const RegrasAtividadeException('A tua sessão terminou. Entra outra vez e tenta de novo.');
    }
    final ext = extensaoDe(bytes, nomeFicheiro);
    if (ext == null) {
      throw const RegrasAtividadeException('Este ficheiro não serve. Envia uma foto (JPG ou PNG) ou um PDF.');
    }
    if (bytes.length > 14 * 1024 * 1024) {
      throw const RegrasAtividadeException('O ficheiro é grande demais. Envia uma foto ou um PDF até 14 MB.');
    }
    final caminho = '$uid/$tipo-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await _sb.storage
          .from('prestador-documentos')
          .uploadBinary(caminho, bytes,
              fileOptions: FileOptions(contentType: _mime(ext), upsert: false))
          .timeout(const Duration(seconds: 60));
      final r = await _sb.rpc('prestador_documento_enviar',
          params: {'p_tipo': tipo, 'p_storage_path': caminho}).timeout(_tecto);
      if (r is! Map || r['ok'] != true) {
        throw const RegrasAtividadeException('Não foi possível registar o documento. Tenta outra vez.');
      }
    } on RegrasAtividadeException {
      rethrow;
    } on TimeoutException {
      throw const RegrasAtividadeException('A ligação está lenta. Tenta outra vez daqui a pouco.');
    } catch (_) {
      throw const RegrasAtividadeException('Não foi possível enviar. Verifica a ligação e tenta outra vez.');
    }
  }

  static String _mime(String ext) => switch (ext) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        _ => 'image/jpeg',
      };
}

/// Extensão real pelos primeiros bytes (o nome engana). null = formato que não serve.
String? extensaoDe(Uint8List b, String nome) {
  if (b.length >= 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) return 'pdf';
  if (b.length >= 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return 'jpg';
  if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47) return 'png';
  return null;
}

class RegrasAtividadeException implements Exception {
  const RegrasAtividadeException(this.mensagem);
  final String mensagem;
  @override
  String toString() => mensagem;
}
