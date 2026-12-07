import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';

/// Chama uma RPC do Supabase. Nos testes entra uma função falsa.
typedef ChamarRpcCaminhoCasa = Future<Object?> Function(String funcao, Map<String, dynamic> params);

/// Destino que o estafeta marcou (casa ou outro sítio).
@immutable
class DestinoCaminhoCasa {
  const DestinoCaminhoCasa({required this.lat, required this.lng, this.nome});

  final double lat;
  final double lng;
  final String? nome;

  static DestinoCaminhoCasa? fromMap(Object? m) {
    if (m is! Map) return null;
    final lat = m['lat'];
    final lng = m['lng'];
    if (lat is! num || lng is! num) return null;
    final nome = (m['nome'] ?? m['destino_nome']) as String?;
    return DestinoCaminhoCasa(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      nome: (nome ?? '').trim().isEmpty ? null : nome!.trim(),
    );
  }
}

/// Estado do modo "A caminho de casa" para o estafeta com sessão.
@immutable
class EstadoCaminhoCasa {
  const EstadoCaminhoCasa({
    required this.ok,
    this.ligado = false,
    this.erro,
    this.vezesDia = 2,
    this.usadasHoje = 0,
    this.validadeMin = 90,
    this.ativo,
    this.faltamMin,
    this.validoAte,
    this.ultimoDestino,
  });

  final bool ok;

  /// Interruptor `feature_caminho_casa` no servidor.
  final bool ligado;
  final String? erro;
  final int vezesDia;
  final int usadasHoje;
  final int validadeMin;

  /// Destino do modo ligado agora (null = desligado).
  final DestinoCaminhoCasa? ativo;
  final int? faltamMin;
  final DateTime? validoAte;

  /// Último destino usado (para "Usar o último destino").
  final DestinoCaminhoCasa? ultimoDestino;

  int get restamHoje => (vezesDia - usadasHoje).clamp(0, vezesDia);
  bool get estaAtivo => ativo != null;

  factory EstadoCaminhoCasa.fromMap(Object? r) {
    if (r is! Map) return const EstadoCaminhoCasa(ok: false, erro: 'rede');
    final m = Map<String, dynamic>.from(r);
    if (m['ok'] != true) return EstadoCaminhoCasa(ok: false, erro: m['error'] as String? ?? 'rede');
    final ativo = m['ativo'];
    int n(Object? v, int recurso) => v is num ? v.toInt() : recurso;
    return EstadoCaminhoCasa(
      ok: true,
      ligado: m['ligado'] == true,
      vezesDia: n(m['vezes_dia'], 2),
      usadasHoje: n(m['usadas_hoje'], 0),
      validadeMin: n(m['validade_min'], 90),
      ativo: DestinoCaminhoCasa.fromMap(ativo),
      faltamMin: ativo is Map && ativo['faltam_min'] is num ? (ativo['faltam_min'] as num).toInt() : null,
      validoAte: ativo is Map ? DateTime.tryParse('${ativo['valido_ate'] ?? ''}')?.toLocal() : null,
      ultimoDestino: DestinoCaminhoCasa.fromMap(m['ultimo_destino']),
    );
  }
}

/// Resposta de marcar/parar.
@immutable
class ResultadoCaminhoCasa {
  const ResultadoCaminhoCasa({required this.ok, this.erro, this.trocouDestino = false, this.vezesDia});

  final bool ok;
  final String? erro;
  final bool trocouDestino;
  final int? vezesDia;

  factory ResultadoCaminhoCasa.fromMap(Object? r) {
    if (r is! Map) return const ResultadoCaminhoCasa(ok: false, erro: 'rede');
    return ResultadoCaminhoCasa(
      ok: r['ok'] == true,
      erro: r['error'] as String?,
      trocouDestino: r['trocou_destino'] == true,
      vezesDia: r['vezes_dia'] is num ? (r['vezes_dia'] as num).toInt() : null,
    );
  }

  /// Texto para o estafeta (PT-PT, traduzido).
  String get mensagem {
    if (ok) {
      return trocouDestino
          ? 'Destino trocado. Continuas a caminho de casa.'.tr
          : 'Ligado! Recebes primeiro os pedidos nesse sentido.'.tr;
    }
    switch (erro) {
      case 'limite_do_dia':
        return 'Já usaste as {0} vezes de hoje. Amanhã há mais.'.trArgs([vezesDia ?? 2]);
      case 'desligado':
        return '"A caminho de casa" está desligado neste momento.'.tr;
      case 'destino_invalido':
        return 'Não encontrámos esse destino. Escreve a morada de outra forma.'.tr;
      case 'nao_e_estafeta':
        return 'Só estafetas aprovados podem usar isto.'.tr;
      default:
        return 'Não foi possível guardar agora. Tenta outra vez.'.tr;
    }
  }
}

/// nota-90 B25 (06/12/2026) — A caminho de casa.
///
/// O servidor decide tudo: o interruptor `feature_caminho_casa`, as vezes por
/// dia (2), quanto tempo dura (90 min) e, no despacho, a regra "no sentido do
/// destino" (`_caminho_casa_no_sentido`). Só muda a ORDEM dos estafetas para
/// cada pedido: nunca tira pedidos a ninguém. A app só mostra e pede.
class CaminhoCasaService {
  CaminhoCasaService({ChamarRpcCaminhoCasa? chamar}) : _chamar = chamar ?? _rpc;

  final ChamarRpcCaminhoCasa _chamar;

  static Future<Object?> _rpc(String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client.rpc(funcao, params: params);

  Future<EstadoCaminhoCasa> estado() async {
    try {
      return EstadoCaminhoCasa.fromMap(await _chamar('estafeta_caminho_casa_estado', const {}));
    } catch (e) {
      debugPrint('[CaminhoCasa] estado: $e');
      return const EstadoCaminhoCasa(ok: false, erro: 'rede');
    }
  }

  Future<ResultadoCaminhoCasa> marcar(DestinoCaminhoCasa d) async {
    try {
      return ResultadoCaminhoCasa.fromMap(await _chamar('estafeta_caminho_casa_marcar', {
        'p_lat': d.lat,
        'p_lng': d.lng,
        'p_nome': d.nome,
      }));
    } catch (e) {
      debugPrint('[CaminhoCasa] marcar: $e');
      return const ResultadoCaminhoCasa(ok: false, erro: 'rede');
    }
  }

  Future<ResultadoCaminhoCasa> parar() async {
    try {
      return ResultadoCaminhoCasa.fromMap(await _chamar('estafeta_caminho_casa_parar', const {}));
    } catch (e) {
      debugPrint('[CaminhoCasa] parar: $e');
      return const ResultadoCaminhoCasa(ok: false, erro: 'rede');
    }
  }
}
