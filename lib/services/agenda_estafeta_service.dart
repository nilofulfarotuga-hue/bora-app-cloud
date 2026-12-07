import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// nota-90 B27 (06/12/2026) — Agendar e melhores horas (estafeta).
///
/// O estafeta diz quando vai estar online ("amanhã das 12 às 15"); o admin vê
/// a cobertura do dia seguinte. É só intenção: não liga o estafeta nem mexe no
/// despacho. As melhores horas e zonas vêm do histórico de pedidos de loja
/// (o mesmo do mapa de procura), pelo ponto de recolha, nunca pela morada do
/// cliente. Funções do servidor em
/// `supabase/migrations/PROPOSTA_20261206_nota90_b27_agenda_estafeta.sql`.

/// Um bloco marcado: dia (hora de Lisboa) e horas inteiras [inicio, fim).
@immutable
class MarcacaoAgenda {
  const MarcacaoAgenda({
    required this.id,
    required this.dia,
    required this.horaInicio,
    required this.horaFim,
  });

  final String id;
  final DateTime dia;
  final int horaInicio;
  final int horaFim;

  factory MarcacaoAgenda.fromJson(Map<String, dynamic> j) => MarcacaoAgenda(
        id: '${j['id'] ?? ''}',
        dia: DateTime.tryParse('${j['dia'] ?? ''}') ?? DateTime(2000),
        horaInicio: (j['hora_inicio'] as num?)?.toInt() ?? 0,
        horaFim: (j['hora_fim'] as num?)?.toInt() ?? 0,
      );
}

/// O que o ecrã do estafeta precisa: interruptor, dias à frente e marcações.
@immutable
class AgendaEstafeta {
  const AgendaEstafeta({
    required this.ligado,
    required this.hoje,
    required this.horaAgora,
    required this.maxDias,
    required this.marcacoes,
  });

  final bool ligado;
  final DateTime hoje;
  final int horaAgora;
  final int maxDias;
  final List<MarcacaoAgenda> marcacoes;

  factory AgendaEstafeta.fromJson(Map<String, dynamic> j) => AgendaEstafeta(
        ligado: j['ligado'] == true,
        hoje: DateTime.tryParse('${j['hoje'] ?? ''}') ?? DateTime.now(),
        horaAgora: (j['hora_agora'] as num?)?.toInt() ?? 0,
        maxDias: (j['max_dias'] as num?)?.toInt() ?? 7,
        marcacoes: [
          for (final m in (j['marcacoes'] is List ? j['marcacoes'] as List : const []))
            if (m is Map) MarcacaoAgenda.fromJson(m.cast<String, dynamic>()),
        ],
      );

  /// O dia que o ecrã abre: amanhã (é o que o admin olha).
  DateTime get amanha => DateTime(hoje.year, hoje.month, hoje.day + 1);

  List<MarcacaoAgenda> doDia(DateTime dia) => [
        for (final m in marcacoes)
          if (mesmoDia(m.dia, dia)) m,
      ];
}

/// Uma hora de um dia da semana no histórico.
@immutable
class HoraProcura {
  const HoraProcura({
    required this.diaSemana,
    required this.hora,
    required this.pedidos,
    this.ganhoMedio,
  });

  /// 1 = segunda … 7 = domingo (como `DateTime.weekday`).
  final int diaSemana;
  final int hora;
  final int pedidos;

  /// Ganho médio por pedido entregue nessa hora (euros), se houver.
  final double? ganhoMedio;

  factory HoraProcura.fromJson(Map<String, dynamic> j) => HoraProcura(
        diaSemana: (j['dia_semana'] as num?)?.toInt() ?? 1,
        hora: (j['hora'] as num?)?.toInt() ?? 0,
        pedidos: (j['pedidos'] as num?)?.toInt() ?? 0,
        ganhoMedio: (j['ganho_medio'] as num?)?.toDouble(),
      );
}

/// Uma das zonas com mais pedidos (célula de ~500 m).
@immutable
class ZonaProcura {
  const ZonaProcura({
    required this.lat,
    required this.lng,
    required this.pedidos,
    this.pertoDe,
  });

  final double lat;
  final double lng;
  final int pedidos;

  /// A loja onde mais se recolheu nessa zona (para o estafeta se orientar).
  final String? pertoDe;

  factory ZonaProcura.fromJson(Map<String, dynamic> j) => ZonaProcura(
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        pedidos: (j['pedidos'] as num?)?.toInt() ?? 0,
        pertoDe: (j['perto_de'] as String?)?.trim().isEmpty ?? true ? null : j['perto_de'] as String,
      );
}

@immutable
class MelhoresHoras {
  const MelhoresHoras({required this.dias, required this.horas, required this.zonas});

  final int dias;
  final List<HoraProcura> horas;
  final List<ZonaProcura> zonas;

  factory MelhoresHoras.fromJson(Map<String, dynamic> j) => MelhoresHoras(
        dias: (j['dias'] as num?)?.toInt() ?? 30,
        horas: [
          for (final h in (j['horas'] is List ? j['horas'] as List : const []))
            if (h is Map) HoraProcura.fromJson(h.cast<String, dynamic>()),
        ],
        zonas: [
          for (final z in (j['zonas'] is List ? j['zonas'] as List : const []))
            if (z is Map) ZonaProcura.fromJson(z.cast<String, dynamic>()),
        ],
      );
}

bool mesmoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// As 24 horas de um dia da semana (as que não aparecem no histórico ficam a 0).
List<HoraProcura> horasDoDiaSemana(Iterable<HoraProcura> todas, int diaSemana) {
  final por = {for (final h in todas) if (h.diaSemana == diaSemana) h.hora: h};
  return [
    for (var h = 0; h < 24; h++)
      por[h] ?? HoraProcura(diaSemana: diaSemana, hora: h, pedidos: 0),
  ];
}

/// As [n] melhores horas de um dia da semana: mais pedidos primeiro; em empate,
/// maior ganho médio; depois a hora mais cedo. Horas sem pedidos não entram.
List<HoraProcura> melhoresHorasDoDia(Iterable<HoraProcura> todas, int diaSemana, {int n = 3}) {
  final l = [
    for (final h in todas)
      if (h.diaSemana == diaSemana && h.pedidos > 0) h,
  ]..sort((a, b) {
      final p = b.pedidos.compareTo(a.pedidos);
      if (p != 0) return p;
      final g = (b.ganhoMedio ?? 0).compareTo(a.ganhoMedio ?? 0);
      if (g != 0) return g;
      return a.hora.compareTo(b.hora);
    });
  return l.take(n).toList();
}

/// Um bloco novo [inicio, fim) choca com algum já marcado nesse dia?
bool sobrepoe(Iterable<MarcacaoAgenda> doDia, int inicio, int fim) =>
    doDia.any((m) => m.horaInicio < fim && m.horaFim > inicio);

/// "12h–15h" (a hora 24 mostra-se como 24h, o fim do dia).
String blocoHoras(int inicio, int fim) =>
    '${inicio.toString().padLeft(2, '0')}h–${fim.toString().padLeft(2, '0')}h';

/// Lê e escreve a agenda do estafeta pelas funções do servidor.
class AgendaEstafetaService {
  AgendaEstafetaService({SupabaseClient? cliente}) : _cliente = cliente;

  final SupabaseClient? _cliente;
  SupabaseClient get _db => _cliente ?? Supabase.instance.client;

  static Map<String, dynamic> _mapa(Object? r) =>
      r is Map ? r.cast<String, dynamic>() : const <String, dynamic>{};

  /// Lança [AgendaErro] se o servidor recusar.
  Future<AgendaEstafeta> minha() async {
    final r = _mapa(await _db.rpc('estafeta_agenda_minha'));
    if (r['ok'] == false) throw AgendaErro('${r['error']}');
    return AgendaEstafeta.fromJson(r);
  }

  /// Devolve null se ficou marcado; senão o código do erro do servidor.
  Future<String?> marcar(DateTime dia, int inicio, int fim) async {
    final r = _mapa(await _db.rpc('estafeta_agenda_marcar', params: {
      'p_dia': '${dia.year.toString().padLeft(4, '0')}-${dia.month.toString().padLeft(2, '0')}-${dia.day.toString().padLeft(2, '0')}',
      'p_hora_inicio': inicio,
      'p_hora_fim': fim,
    }));
    return r['ok'] == true ? null : '${r['error'] ?? 'erro'}';
  }

  Future<String?> cancelar(String id) async {
    final r = _mapa(await _db.rpc('estafeta_agenda_cancelar', params: {'p_id': id}));
    return r['ok'] == true ? null : '${r['error'] ?? 'erro'}';
  }

  Future<MelhoresHoras> melhoresHoras({int dias = 30}) async {
    final r = _mapa(await _db.rpc('estafeta_melhores_horas', params: {'p_dias': dias}));
    if (r['ok'] == false) throw AgendaErro('${r['error']}');
    return MelhoresHoras.fromJson(r);
  }
}

class AgendaErro implements Exception {
  AgendaErro(this.codigo);
  final String codigo;
  @override
  String toString() => 'AgendaErro($codigo)';
}
