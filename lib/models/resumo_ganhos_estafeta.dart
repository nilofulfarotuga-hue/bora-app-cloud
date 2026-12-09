/// topo-estafeta-uber (08/12/2026) — o que o topo do ecrã do estafeta mostra,
/// lido da resposta de `meus_ganhos_semana` (a MESMA função do cartão "Ganhos
/// de hoje" e do gráfico do ecrã Ganhos). Só leitura: a app não faz contas de
/// dinheiro, só escolhe o que mostrar.
class UltimaEntrega {
  const UltimaEntrega({
    required this.ganhouCents,
    required this.quandoTxt,
    required this.descricao,
  });

  final int ganhouCents;

  /// "07/12 08:45" (hora de Lisboa, como o servidor a escreve).
  final String quandoTxt;

  /// "Entrega · Tasca do Teste" ou "Favor · …" (texto do servidor).
  final String descricao;

  /// "07/12 às 08:45" — o "às" passa pela tradução no ecrã.
  String get dia => quandoTxt.split(' ').first;
  String get hora {
    final p = quandoTxt.split(' ');
    return p.length > 1 ? p[1] : '';
  }
}

class ResumoGanhosEstafeta {
  const ResumoGanhosEstafeta({
    this.hojeCents,
    this.entregasHoje = 0,
    this.tokensHoje = 0,
    this.ultima,
  });

  /// null = ainda não se leu nada (mostra-se "—", nunca um zero falso).
  final int? hojeCents;
  final int entregasHoje;
  final int tokensHoje;
  final UltimaEntrega? ultima;

  /// Lê a resposta da RPC. Resposta sem `ok` devolve null (fica o que havia).
  static ResumoGanhosEstafeta? daRpc(Object? r) {
    if (r is! Map || r['ok'] != true) return null;
    final hoje = '${r['hoje'] ?? ''}';
    final lista = (r['lista'] is List ? r['lista'] as List : const [])
        .whereType<Map>()
        .toList();
    var entregas = 0;
    var tokens = 0;
    UltimaEntrega? ultima;
    // A lista vem do servidor da mais recente para a mais antiga.
    for (final x in lista) {
      final papel = '${x['papel'] ?? ''}';
      if ('${x['dia'] ?? ''}' == hoje) {
        tokens += _int(x['tokens']);
        if (papel == 'entregas') entregas++;
      }
      if (ultima == null && papel == 'entregas') {
        ultima = UltimaEntrega(
          ganhouCents: _int(x['ganhou_cents']),
          quandoTxt: '${x['quando_txt'] ?? ''}',
          descricao: '${x['descricao'] ?? ''}',
        );
      }
    }
    return ResumoGanhosEstafeta(
      hojeCents: _int(r['hoje_cents']),
      entregasHoje: entregas,
      tokensHoje: tokens,
      ultima: ultima,
    );
  }
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// "€9,32" — igual ao cartão "Ganhos de hoje".
String eurosTopo(int? cents) {
  if (cents == null) return '—';
  return '€${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}';
}
