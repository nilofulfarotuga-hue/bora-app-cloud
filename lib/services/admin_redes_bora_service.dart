// FACEBOOK E INSTAGRAM em "Conversas ao vivo" (missão robo-facebook-2026-12-14).
//
// O robô da página Bora App Guarda responde no Messenger, nos comentários da
// página e dos grupos e no Instagram. Cada mensagem (da pessoa, do robô ou da
// equipa) é uma linha de `redes_bora_mensagens`. O painel:
//   • lista as conversas (agrupadas por `fio`), as mais recentes primeiro;
//   • abre uma conversa e responde como "Equipa Bora": insere uma saída
//     `pendente-envio` na porta por onde a conversa chegou (VPS ou navegador do
//     PC), que a publica e só a marca `confirmado` depois de a ver na página;
//   • liga e desliga o robô e cada canal (RPC `admin_redes_definir`);
//   • exporta para CSV.
// Servidor: supabase/migrations/PROPOSTA_20261214_robo_facebook.sql. Até ser
// aplicada, a tabela não existe e o painel diz isso com calma.
// Textos em PT-BR (painel). Nada de dinheiro.

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Origem do filtro em "Conversas ao vivo".
const String kOrigemRedesBora = 'redes_bora';

const String kTabelaRedesBora = 'redes_bora_mensagens';

/// Os 5 canais (a mesma lista do CHECK da tabela).
const List<String> kCanaisRedes = [
  'facebook_messenger',
  'facebook_comentario',
  'facebook_comentario_grupo',
  'instagram_dm',
  'instagram_comentario',
];

/// O que o painel diz enquanto a migração não está aplicada.
const String kRedesTabelaEmFalta =
    'O robô do Facebook ainda não foi instalado no servidor (proposta robo_facebook).';

/// A tabela (ou a função) ainda não existe? PostgREST: 42P01 / PGRST205
/// (tabela) e PGRST202 / 42883 (função).
bool redesEmFalta(Object e) {
  if (e is PostgrestException) {
    const codigos = {'42P01', 'PGRST205', 'PGRST202', '42883'};
    if (codigos.contains(e.code)) return true;
  }
  final t = e.toString();
  return t.contains('PGRST205') ||
      t.contains('PGRST202') ||
      t.contains('42P01') ||
      t.contains('Could not find the table') ||
      t.contains('Could not find the function');
}

/// "Messenger", "Comentário na página", …
String rotuloCanalRedes(String canal) => switch (canal) {
      'facebook_messenger' => 'Messenger',
      'facebook_comentario' => 'Comentário na página',
      'facebook_comentario_grupo' => 'Comentário em grupo',
      'instagram_dm' => 'Instagram (mensagem)',
      'instagram_comentario' => 'Instagram (comentário)',
      _ => 'Facebook',
    };

/// O estado de uma linha em palavras (null = sem etiqueta).
String? rotuloEstadoRedes(String estado) => switch (estado) {
      'novo' => 'Nova',
      'a-responder' => 'Robô a responder',
      'respondido' => 'Respondida',
      'escalado' => 'Passada à equipa',
      'ignorado' => 'Ignorada pelo robô',
      'spam' => 'Spam',
      'ja-respondido' => 'Já respondida',
      'base' => 'Antiga (não respondida)',
      'pendente-envio' => 'Por publicar',
      'enviado' => 'Enviada (por confirmar)',
      'confirmado' => 'Publicada',
      'erro' => 'Erro',
      _ => null,
    };

/// De onde a mensagem entrou / por onde sai.
String rotuloPortaRedes(String? porta) => switch (porta) {
      'api-vps' => 'API (servidor)',
      'navegador-pc' => 'Navegador do PC',
      'painel' => 'Painel',
      _ => '—',
    };

DateTime? _data(Object? v) =>
    v == null ? null : (v is DateTime ? v : DateTime.tryParse(v.toString()));

String _texto(Object? v) => v == null ? '' : v.toString();

String? _ouNull(Object? v) {
  final t = _texto(v).trim();
  return t.isEmpty ? null : t;
}

/// Uma linha de `redes_bora_mensagens`.
@immutable
class MensagemRedes {
  const MensagemRedes({
    required this.id,
    required this.criadoEm,
    required this.canal,
    required this.direcao,
    required this.fio,
    required this.texto,
    required this.quem,
    required this.estado,
    this.autor,
    this.link,
    this.grupo,
    this.publicacao,
    this.porta,
    this.motor,
    this.erro,
    this.respostaA,
    this.lidaEquipaEm,
    this.escalado = false,
    this.teste = false,
  });

  final int id;
  final DateTime? criadoEm;
  final String canal;

  /// 'entrada' (da pessoa) ou 'saida' (robô ou equipa).
  final String direcao;
  final String fio;
  final String texto;

  /// 'cliente', 'robo' ou 'equipa'.
  final String quem;
  final String estado;
  final String? autor;
  final String? link;
  final String? grupo;
  final String? publicacao;
  final String? porta;
  final String? motor;
  final String? erro;
  final int? respostaA;
  final DateTime? lidaEquipaEm;

  /// O robô passou à equipa (dinheiro, queixa, …).
  final bool escalado;
  final bool teste;

  bool get entrada => direcao == 'entrada';

  factory MensagemRedes.fromMap(Map<String, dynamic> m) {
    final detalhe = m['detalhe'];
    final id = m['id'];
    final resp = m['resposta_a'];
    return MensagemRedes(
      id: id is int ? id : int.tryParse(_texto(id)) ?? 0,
      criadoEm: _data(m['criado_em']),
      canal: _texto(m['canal']),
      direcao: _texto(m['direcao']),
      fio: _texto(m['fio']),
      texto: _texto(m['texto']),
      quem: _texto(m['quem']).isEmpty ? 'cliente' : _texto(m['quem']),
      estado: _texto(m['estado']),
      autor: _ouNull(m['autor']),
      link: _ouNull(m['link']),
      grupo: _ouNull(m['grupo']),
      publicacao: _ouNull(m['publicacao']),
      porta: _ouNull(m['porta']),
      motor: _ouNull(m['motor']),
      erro: _ouNull(m['erro']),
      respostaA: resp is int ? resp : int.tryParse(_texto(resp)),
      lidaEquipaEm: _data(m['lida_equipa_em']),
      escalado: detalhe is Map && detalhe['escalado'] == true,
      teste: m['teste'] == true,
    );
  }
}

/// Uma conversa (todas as linhas de um `fio`).
@immutable
class FioRedes {
  const FioRedes({required this.fio, required this.mensagens});

  final String fio;

  /// Da mais antiga para a mais recente.
  final List<MensagemRedes> mensagens;

  MensagemRedes get ultima => mensagens.last;

  /// A última mensagem da pessoa (a que a equipa responde).
  MensagemRedes? get ultimaEntrada {
    for (final m in mensagens.reversed) {
      if (m.entrada) return m;
    }
    return null;
  }

  String get canal => (ultimaEntrada ?? ultima).canal;

  String get autor =>
      ultimaEntrada?.autor ??
      mensagens.map((m) => m.autor).whereType<String>().firstOrNull ??
      'Pessoa sem nome';

  String? get link =>
      mensagens.reversed.map((m) => m.link).whereType<String>().firstOrNull;

  String? get grupo =>
      mensagens.reversed.map((m) => m.grupo).whereType<String>().firstOrNull;

  /// Mensagens da pessoa que a equipa ainda não viu.
  int get naoLidas =>
      mensagens.where((m) => m.entrada && m.lidaEquipaEm == null).length;

  /// Precisa da equipa: o robô passou-a, ou uma resposta falhou de vez.
  bool get aEsperaEquipa {
    final e = ultimaEntrada;
    if (e != null && e.estado == 'escalado') return true;
    return mensagens.any((m) => !m.entrada && m.estado == 'erro');
  }
}

/// Junta as linhas por `fio`; conversas mais recentes primeiro.
List<FioRedes> agruparFios(Iterable<MensagemRedes> linhas) {
  final porFio = <String, List<MensagemRedes>>{};
  for (final m in linhas) {
    porFio.putIfAbsent(m.fio, () => []).add(m);
  }
  DateTime quando(MensagemRedes m) =>
      m.criadoEm ?? DateTime.fromMillisecondsSinceEpoch(0);
  final fios = porFio.entries.map((e) {
    final ms = [...e.value]..sort((a, b) {
        final c = quando(a).compareTo(quando(b));
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return FioRedes(fio: e.key, mensagens: List.unmodifiable(ms));
  }).toList()
    ..sort((a, b) => quando(b.ultima).compareTo(quando(a.ultima)));
  return fios;
}

/// As definições do robô que o painel muda.
@immutable
class DefinicoesRedes {
  const DefinicoesRedes({required this.ligado, required this.canais});

  final bool ligado;

  /// canal → ligado (falta = ligado).
  final Map<String, bool> canais;

  bool canalLigado(String canal) => canais[canal] ?? true;

  static DefinicoesRedes dasLinhas(List<Map<String, dynamic>> linhas) {
    var ligado = false;
    final canais = <String, bool>{};
    for (final l in linhas) {
      final k = _texto(l['key']);
      final v = l['value'];
      if (k == 'voz_redes_robo_ligado') ligado = v == true || v == 'true';
      if (k == 'voz_redes_canais' && v is Map) {
        v.forEach((c, x) => canais[c.toString()] = x == true);
      }
    }
    return DefinicoesRedes(ligado: ligado, canais: canais);
  }
}

class AdminRedesBoraService {
  const AdminRedesBoraService({this.client});

  final SupabaseClient? client;

  SupabaseClient get _c => client ?? Supabase.instance.client;

  /// As mensagens dos últimos [dias] dias (até [limite] linhas), já em conversas.
  Future<List<FioRedes>> listar({int dias = 14, int limite = 800}) async {
    final desde =
        DateTime.now().toUtc().subtract(Duration(days: dias)).toIso8601String();
    final res = await _c
        .from(kTabelaRedesBora)
        .select()
        .gte('criado_em', desde)
        .order('criado_em', ascending: false)
        .limit(limite);
    return agruparFios((res as List)
        .whereType<Map>()
        .map((m) => MensagemRedes.fromMap(Map<String, dynamic>.from(m))));
  }

  /// Uma conversa inteira.
  Future<FioRedes> conversa(String fio) async {
    final res = await _c
        .from(kTabelaRedesBora)
        .select()
        .eq('fio', fio)
        .order('criado_em', ascending: true)
        .limit(300);
    final ms = (res as List)
        .whereType<Map>()
        .map((m) => MensagemRedes.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    return FioRedes(fio: fio, mensagens: ms);
  }

  /// "Enviar como Equipa Bora": a resposta sai pela porta por onde a conversa
  /// chegou e só fica "Publicada" depois de o robô a ver na página.
  Future<void> responder(FioRedes fio, String texto) async {
    final t = texto.trim();
    if (t.isEmpty) throw ArgumentError('texto_vazio');
    final e = fio.ultimaEntrada ?? fio.ultima;
    await _c.from(kTabelaRedesBora).insert({
      'canal': e.canal,
      'direcao': 'saida',
      'fio': fio.fio,
      'autor': 'Equipa Bora',
      'texto': t,
      'link': e.link ?? fio.link,
      'grupo': e.grupo ?? fio.grupo,
      'publicacao': e.publicacao,
      'resposta_a': fio.ultimaEntrada?.id,
      'quem': 'equipa',
      'porta': e.porta ?? 'navegador-pc',
      'estado': 'pendente-envio',
      'detalhe': {'origem': 'painel'},
    });
  }

  /// Marca como vistas as mensagens da pessoa nesta conversa.
  Future<void> marcarLidas(FioRedes fio) async {
    final ids = fio.mensagens
        .where((m) => m.entrada && m.lidaEquipaEm == null)
        .map((m) => m.id)
        .toList();
    if (ids.isEmpty) return;
    await _c.from(kTabelaRedesBora).update({
      'lida_equipa_em': DateTime.now().toUtc().toIso8601String()
    }).inFilter('id', ids);
  }

  Future<DefinicoesRedes> definicoes() async {
    final res = await _c
        .from('voz_definicoes')
        .select('key, value')
        .inFilter('key', ['voz_redes_robo_ligado', 'voz_redes_canais']);
    return DefinicoesRedes.dasLinhas((res as List)
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList());
  }

  Future<void> ligarRobo(bool ligado) => _c.rpc('admin_redes_definir',
      params: {'p_key': 'voz_redes_robo_ligado', 'p_value': ligado});

  Future<void> ligarCanais(Map<String, bool> canais) =>
      _c.rpc('admin_redes_definir',
          params: {'p_key': 'voz_redes_canais', 'p_value': canais});

  /// Tempo real: qualquer linha nova ou mudada. Devolve como desligar.
  VoidCallback ouvir(void Function() aoMudar) {
    RealtimeChannel? canal;
    try {
      canal = _c
          .channel('admin_redes_bora_${DateTime.now().microsecondsSinceEpoch}')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: kTabelaRedesBora,
          callback: (_) => aoMudar(),
        )
        ..subscribe();
    } catch (e) {
      debugPrint('[AdminRedesBora] tempo real: $e');
    }
    return () {
      try {
        canal?.unsubscribe().ignore();
      } catch (_) {}
    };
  }
}

/// As linhas do CSV (cabeçalhos em [kCabecalhosCsvRedes]). Puro, para testes.
const List<String> kCabecalhosCsvRedes = [
  'quando (UTC)',
  'canal',
  'direção',
  'quem',
  'autor',
  'texto',
  'estado',
  'porta',
  'motor',
  'link',
  'grupo',
  'erro',
  'conversa',
];

List<List<dynamic>> linhasCsvRedes(List<FioRedes> fios) => [
      for (final f in fios)
        for (final m in f.mensagens)
          [
            m.criadoEm?.toUtc().toIso8601String() ?? '',
            rotuloCanalRedes(m.canal),
            m.entrada ? 'entrada' : 'saída',
            m.quem,
            m.autor ?? '',
            m.texto,
            m.estado,
            m.porta ?? '',
            m.motor ?? '',
            m.link ?? '',
            m.grupo ?? '',
            m.erro ?? '',
            m.fio,
          ],
    ];
