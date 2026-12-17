// Missão organograma-agentes-2026-12-15 (bloco 6) — o organograma dos agentes no painel (/admin/motores, aba Agentes).
//
// Cargo, chefe e motor vêm de .claude/skills/agentes/ORGANOGRAMA.md (a tabela da missão). Teto e substituto vêm de
// agentes_estado (editáveis). Corridas, falhas e gasto de hoje vêm de agentes_corridas (últimos 7 dias). O modo
// substituto vem da última linha do e2e_log, fluxo modo-substituto (o relógio da VPS escreve "ligou"/"desligou").

import '../utils/hora_lisboa.dart';

class CargoAgente {
  const CargoAgente(this.cargo, this.chefe, this.motor);
  final String cargo;
  final String chefe;
  final String motor;
}

/// Espelho da tabela de ORGANOGRAMA.md (15/12/2026). Mudar lá e aqui ao mesmo tempo.
const Map<String, CargoAgente> kOrganograma = {
  'emerson': CargoAgente('Diretor de operações (reparte e cobra)', 'Claude.ai', 'Haiku; Sonnet só na conversa com Danilo/Claude.ai'),
  'atendimento': CargoAgente('Chefe do atendimento, dono da experiência do cliente', 'Emerson', 'Haiku → Sonnet em reclamação, dinheiro ou zanga'),
  'torre': CargoAgente('Pedidos e estafetas a tempo (cidade da Guarda)', 'Emerson', 'Haiku'),
  'apoio-estafeta': CargoAgente('Apoio aos estafetas na rua', 'Emerson', 'Haiku → Sonnet com estafeta zangado ou dinheiro'),
  'recrutador': CargoAgente('Candidatos, documentos, fila de espera, pausas', 'Emerson', 'Haiku'),
  'gestor-parceiros': CargoAgente('Ciclo de vida das lojas e mentor de restaurantes', 'Emerson', 'Haiku → Sonnet a negociar'),
  'mercados': CargoAgente('Catálogo não-parceiro, talão, peso variável', 'Emerson', 'Haiku'),
  'gestor-servicos': CargoAgente('Limpeza, lavagem, reservas, Casa & Manutenção', 'Emerson', 'Haiku'),
  'vendedor': CargoAgente('Prospeção de parceiros', 'Emerson', 'Haiku → Sonnet a escrever para vender'),
  'cobrador': CargoAgente('Fecho semanal dos prestadores e cobranças', 'Claude.ai', 'Haiku (contas em SQL)'),
  // 17/12/2026 (missão equipa-reforco, bloco 2): agente novo
  'financeiro': CargoAgente('Financeiro: contabilista, fecho mensal, faturas de compra, custos e IA, pagamentos estranhos',
      'Emerson', 'Haiku (contas em SQL); Sonnet só para escrever ao contabilista'),
  'burocracia': CargoAgente('Apoios, papelada e prazos oficiais', 'cobrador', 'Haiku'),
  'crescimento': CargoAgente('Números do negócio e metas dos 30 dias', 'Claude.ai', 'Haiku'),
  'fiscal': CargoAgente('Auditor independente + risco/fraude', 'Claude.ai', 'Haiku'),
  'seguranca': CargoAgente('Segredos, acessos, RGPD', 'Claude Code', 'Haiku'),
  'zelador': CargoAgente('Disco, memória e cópias da VPS', 'Claude Code', 'Haiku'),
  'engenheiro': CargoAgente('Consertar e testar (app, painel, CI)', 'Claude Code', 'Haiku → Sonnet a diagnosticar'),
  'lancamentos': CargoAgente('Publicar nas 3 (Play, Apple, web)', 'Claude Code', 'Haiku'),
  'redes': CargoAgente('Calendário das redes (braço do Muse)', 'Muse', 'Haiku'),
  'designer': CargoAgente('Arte das redes, sites e impressos (braço do Muse)', 'Muse', 'Haiku'),
  'vendedor-servicos': CargoAgente('Vende sites, presença digital e assessoria', 'Claude.ai', 'Haiku → Sonnet a negociar'),
  'arquiteto-sites': CargoAgente('Constrói e vigia os sites publicados', 'Claude.ai', 'Haiku → Sonnet a escrever para vender'),
  'gestor-em-dia': CargoAgente('Dono do produto da app Em Dia', 'Claude.ai', 'Haiku'),
  'loja-online': CargoAgente('Loja Online do Bora e Mimo Patudo', 'Claude.ai', 'Haiku'),
  'estudio': CargoAgente('Liga o Bora Studio ao organograma (PC)', 'Claude.ai', 'Haiku'),
  'batedor': CargoAgente('Radar de IA (domingos 10 h)', 'Claude.ai', 'Haiku'),
};

/// Corridas e falhas dos últimos 7 dias e gasto de hoje (dia de Lisboa) de um agente.
class MetricasAgente {
  const MetricasAgente({this.corridas7d = 0, this.falhas7d = 0, this.gastoHojeEur = 0});
  final int corridas7d;
  final int falhas7d;
  final double gastoHojeEur;

  /// Percentagem de corridas sem falha (0-100); nulo quando não houve corridas.
  int? get taxaConclusao => corridas7d == 0 ? null : (((corridas7d - falhas7d) * 100) / corridas7d).round();
}

/// Agrupa linhas de agentes_corridas ({agente, ok, quando, custo_eur}) por agente.
Map<String, MetricasAgente> metricasDasCorridas(List<Map<String, dynamic>> linhas, DateTime agoraUtc) {
  final hoje = paredeLisboa(agoraUtc.toUtc());
  final c = <String, int>{}, f = <String, int>{};
  final g = <String, double>{};
  for (final l in linhas) {
    final a = '${l['agente'] ?? ''}';
    if (a.isEmpty) continue;
    c[a] = (c[a] ?? 0) + 1;
    if (l['ok'] != true) f[a] = (f[a] ?? 0) + 1;
    final q = DateTime.tryParse('${l['quando'] ?? ''}');
    if (q != null) {
      final dia = paredeLisboa(q.toUtc());
      if (dia.year == hoje.year && dia.month == hoje.month && dia.day == hoje.day) {
        g[a] = (g[a] ?? 0) + (num.tryParse('${l['custo_eur'] ?? 0}')?.toDouble() ?? 0);
      }
    }
  }
  return {for (final a in c.keys) a: MetricasAgente(corridas7d: c[a]!, falhas7d: f[a] ?? 0, gastoHojeEur: g[a] ?? 0)};
}

/// Estado do modo substituto (a Claude.ai sem limite), pela última linha do e2e_log fluxo modo-substituto.
class ModoSubstituto {
  const ModoSubstituto({required this.ligado, this.desde, this.detalhe = ''});
  final bool ligado;
  final DateTime? desde;
  final String detalhe;

  static ModoSubstituto daLinha(Map<String, dynamic>? l) {
    if (l == null) return const ModoSubstituto(ligado: false);
    final passo = '${l['passo'] ?? ''}';
    final detalhe = '${l['detalhe'] ?? ''}';
    // As simulações da prova (b5) não contam como estado real.
    if (detalhe.contains('[SIMULACAO')) return const ModoSubstituto(ligado: false);
    return ModoSubstituto(ligado: passo == 'ligou', desde: DateTime.tryParse('${l['created_at'] ?? ''}'), detalhe: detalhe);
  }
}
