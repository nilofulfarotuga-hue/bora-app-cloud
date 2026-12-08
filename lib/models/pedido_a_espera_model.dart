// nota-90 B26 (06/12/2026) — Pedidos à espera (app do estafeta).
// Forma das respostas de estafeta_pedidos_a_espera() e estafeta_fico_com_este()
// (supabase/migrations/PROPOSTA_20261206_nota90_b26_pedidos_a_espera.sql).
import '../l10n/tr.dart';

/// '4,6' -> '4,60 €' (como o estafeta lê).
String eurosEstafeta(num valor) =>
    '${valor.toStringAsFixed(2).replaceAll('.', ',')} €';

/// '2.1' -> '2,1 km'.
String kmEstafeta(num valor) => '${valor.toStringAsFixed(1).replaceAll('.', ',')} km';

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// Um pedido perto à procura de estafeta.
class PedidoAEspera {
  const PedidoAEspera({
    required this.orderId,
    required this.loja,
    this.recolha,
    this.entregaZona,
    this.servico,
    required this.ganho,
    this.gorjeta = 0,
    required this.kmAteRecolha,
    required this.kmEntrega,
    required this.paragens,
    this.precisaCarro = false,
    this.aEsperaSeg = 0,
    this.oferecidoAOutro = false,
    this.ofertaFaltamSeg,
    this.podeFicar = true,
  });

  final String orderId;
  final String loja;
  final String? recolha;
  final String? entregaZona;
  final String? servico;
  final double ganho;
  final double gorjeta;
  final double kmAteRecolha;
  final double kmEntrega;
  final int paragens;
  final bool precisaCarro;
  final int aEsperaSeg;
  final bool oferecidoAOutro;
  final int? ofertaFaltamSeg;
  final bool podeFicar;

  factory PedidoAEspera.fromMap(Map<String, dynamic> m) => PedidoAEspera(
        orderId: '${m['order_id'] ?? ''}',
        loja: (m['loja'] as String?)?.trim().isNotEmpty == true ? m['loja'] as String : 'Pedido',
        recolha: m['recolha'] as String?,
        entregaZona: m['entrega_zona'] as String?,
        servico: m['servico'] as String?,
        ganho: _num(m['ganho']),
        gorjeta: _num(m['gorjeta']),
        kmAteRecolha: _num(m['km_ate_recolha']),
        kmEntrega: _num(m['km_entrega']),
        paragens: _int(m['paragens']) < 2 ? 2 : _int(m['paragens']),
        precisaCarro: m['precisa_carro'] == true,
        aEsperaSeg: _int(m['a_espera_seg']),
        oferecidoAOutro: m['oferecido_a_outro'] == true,
        ofertaFaltamSeg: m['oferta_faltam_seg'] == null ? null : _int(m['oferta_faltam_seg']),
        podeFicar: m['pode_ficar'] != false,
      );

  /// O que o estafeta ganha neste pedido, com a gorjeta (número grande).
  double get ganhoTotal => ganho + gorjeta;

  /// "2 paragens" / "4 paragens".
  String get paragensTexto => '{0} paragens'.trArgs([paragens]);

  /// "à espera há 4 min" (menos de um minuto: "à espera agora").
  String get esperaTexto {
    final min = aEsperaSeg ~/ 60;
    return min < 1 ? 'à espera agora'.tr : 'à espera há {0} min'.trArgs([min]);
  }

  /// O botão "Fico com este" pode ser carregado?
  bool get disponivel => podeFicar && !oferecidoAOutro;
}

/// A lista inteira, com o estado do interruptor e do estafeta.
class ListaPedidosAEspera {
  const ListaPedidosAEspera({
    required this.ok,
    this.ligado = false,
    this.online = true,
    this.semGps = false,
    this.raioKm = 5,
    this.pedidos = const [],
    this.erro,
  });

  final bool ok;
  final bool ligado;
  final bool online;
  final bool semGps;
  final double raioKm;
  final List<PedidoAEspera> pedidos;
  final String? erro;

  factory ListaPedidosAEspera.fromMap(Object? r) {
    if (r is! Map) return const ListaPedidosAEspera(ok: false, erro: 'sem_resposta');
    final m = Map<String, dynamic>.from(r);
    final lista = m['pedidos'] is List ? m['pedidos'] as List : const [];
    return ListaPedidosAEspera(
      ok: m['ok'] == true,
      ligado: m['ligado'] == true,
      online: m['online'] != false,
      semGps: m['sem_gps'] == true,
      raioKm: m['raio_km'] == null ? 5 : _num(m['raio_km']),
      pedidos: [
        for (final p in lista)
          if (p is Map) PedidoAEspera.fromMap(Map<String, dynamic>.from(p)),
      ],
      erro: m['error'] as String?,
    );
  }

  /// Frase para o ecrã quando não há lista (null = há lista para mostrar).
  String? get aviso {
    if (!ok) return 'Não foi possível ler os pedidos agora. Tenta outra vez daqui a pouco.'.tr;
    if (!ligado) return 'Os pedidos livres perto estão desligados neste momento.'.tr;
    if (!online) return 'Fica online para ver os pedidos livres perto de ti.'.tr;
    if (semGps) return 'Ainda não temos a tua localização. Liga o GPS e tenta outra vez.'.tr;
    if (pedidos.isEmpty) {
      return 'Não há pedidos livres até {0} de ti. Estás em dia!'.trArgs([kmEstafeta(raioKm)]);
    }
    return null;
  }
}

/// Resposta de "Fico com este".
class ResultadoFicoComEste {
  const ResultadoFicoComEste({required this.ok, this.erro, this.faltamSeg});

  final bool ok;
  final String? erro;
  final int? faltamSeg;

  factory ResultadoFicoComEste.fromMap(Object? r) {
    if (r is! Map) return const ResultadoFicoComEste(ok: false, erro: 'sem_resposta');
    final m = Map<String, dynamic>.from(r);
    return ResultadoFicoComEste(
      ok: m['ok'] == true,
      erro: m['error'] as String?,
      faltamSeg: m['faltam_seg'] == null ? null : _int(m['faltam_seg']),
    );
  }

  /// Mensagem para o estafeta (PT-PT).
  String get mensagem {
    if (ok) return 'É teu! O pedido já está na tua lista.'.tr;
    switch (erro) {
      case 'ja_tem_estafeta':
        return 'Outro estafeta ficou com este pedido primeiro.'.tr;
      case 'oferecido_a_outro':
        return 'Este pedido está a ser oferecido a outro estafeta. Tenta daqui a {0} s.'
            .trArgs([faltamSeg ?? 30]);
      case 'estafeta_ocupado':
        return 'Já tens pedidos que chegue. Acaba uma entrega primeiro.'.tr;
      case 'estafeta_offline':
        return 'Fica online para ficares com pedidos.'.tr;
      case 'precisa_carro':
        return 'Este pedido precisa de carro.'.tr;
      case 'longe_demais':
        return 'Este pedido já está longe demais de ti.'.tr;
      case 'estafeta_sem_nif_atividade':
        return 'Confirma o NIF e a atividade aberta nas Finanças em A minha conta.'.tr;
      case 'desligado':
        return 'Os pedidos livres perto estão desligados neste momento.'.tr;
      case 'pedido_inexistente':
        return 'Este pedido já não existe. A lista foi atualizada.'.tr;
      case 'pedido_indisponivel':
        return 'Este pedido não está disponível para ti.'.tr;
      default:
        return 'Não foi possível ficar com o pedido. Tenta outra vez.'.tr;
    }
  }

  /// Este erro quer dizer que o pedido já não está disponível para ninguém aqui
  /// (a lista deve recarregar).
  bool get pedidoSaiu => erro == 'ja_tem_estafeta' || erro == 'pedido_inexistente' || erro == 'longe_demais';
}
