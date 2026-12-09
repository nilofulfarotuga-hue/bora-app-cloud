// Missão ferramentas-bora-2026-12-08 — FERRAMENTAS no painel admin (PT-BR).
// Professora Bora, Tradutor Bora e Em Dia: ligar/desligar cada ferramenta, minutos grátis por dia, convite
// (+minutos para os dois), pagamentos (moedas Bora e pacote de 1 hora: valores autorizados pelo Danilo,
// só se ligam/desligam aqui), uso por dia (pessoas, minutos, traduções, custo estimado) e pessoas com
// bloquear/desbloquear. Lê admin_ferramentas_resumo / admin_ferramentas_pessoas; muda com
// admin_ferramentas_definir / admin_ferramentas_bloquear (exigem admin e ficam auditadas).
// Junta a página antiga da Professora v1 (aparelhos anônimos) num botão.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import 'admin_professora_screen.dart';

class AdminFerramentasScreen extends StatefulWidget {
  const AdminFerramentasScreen({super.key});

  @override
  State<AdminFerramentasScreen> createState() => _AdminFerramentasScreenState();
}

class _AdminFerramentasScreenState extends State<AdminFerramentasScreen> {
  final _sb = Supabase.instance.client;
  Map<String, dynamic>? _resumo;
  List<dynamic> _pessoas = const [];
  String? _erro;
  bool _carregando = true;

  /// Grupos e rótulos das definições (ferramentas_definicoes). O que não estiver aqui aparece em "Outras".
  static const _grupos = <String, List<String>>{
    'Ligar / desligar': ['professora_ligada', 'tradutor_ligado', 'emdia_ligado'],
    'Minutos grátis por dia (por conta)': ['minutos_dia_professora', 'minutos_dia_tradutor_premium', 'traducoes_dia_poupanca'],
    'Indique um amigo (só minutos, não é dinheiro)': ['convite_on', 'convite_minutos'],
    'Pagamentos (valores autorizados pelo Danilo em 08/12)': ['pagar_tokens_on', 'tokens_por_minuto', 'pacote_on', 'pacote_minutos', 'pacote_preco_cents'],
    'Tetos que seguram o custo': ['minutos_dia_total', 'traducoes_dia_total', 'sessoes_dia_pessoa', 'minutos_sessao_max'],
    'Modelos do Gemini e custos estimados': ['modelo_live_professora', 'modelo_live_tradutor', 'modelo_texto_poupanca', 'custo_minuto_live_usd', 'custo_traducao_texto_usd'],
  };

  static const _rotulos = <String, String>{
    'professora_ligada': 'Professora Bora ligada',
    'tradutor_ligado': 'Tradutor Bora ligado',
    'emdia_ligado': 'Cartão do Em Dia visível',
    'minutos_dia_professora': 'Professora: minutos grátis por dia',
    'minutos_dia_tradutor_premium': 'Tradutor voz natural (Gemini Live): minutos grátis por dia',
    'traducoes_dia_poupanca': 'Tradutor modo poupança: traduções por dia (0 = ilimitado)',
    'convite_on': 'Bônus do convite ligado',
    'convite_minutos': 'Minutos extra para os dois (nesse dia)',
    'pagar_tokens_on': 'Pagar minutos com tokens ligado',
    'tokens_por_minuto': 'Tokens por minuto extra (+10 min = 50, +30 min = 150)',
    'pacote_on': 'Pacote de 1 hora ligado',
    'pacote_minutos': 'Minutos do pacote',
    'pacote_preco_cents': 'Preço do pacote (centavos de euro: 199 = 1,99 €)',
    'minutos_dia_total': 'Teto de minutos Live por dia (todas as pessoas)',
    'traducoes_dia_total': 'Teto de traduções do modo poupança por dia (todas)',
    'sessoes_dia_pessoa': 'Ligações ao Gemini por dia por pessoa',
    'minutos_sessao_max': 'Duração máxima de uma ligação (min)',
    'modelo_live_professora': 'Modelo Live da Professora',
    'modelo_live_tradutor': 'Modelo Live do tradutor',
    'modelo_texto_poupanca': 'Modelo de texto do modo poupança',
    'custo_minuto_live_usd': 'Custo estimado por minuto Live (US\$)',
    'custo_traducao_texto_usd': 'Custo estimado por tradução poupança (US\$)',
  };

  /// Preços autorizados: o painel mostra, não muda (o servidor também recusa).
  static const _soLeitura = {'tokens_por_minuto', 'pacote_minutos', 'pacote_preco_cents'};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await _sb.rpc('admin_ferramentas_resumo', params: {'p_dias': 14});
      final p = await _sb.rpc('admin_ferramentas_pessoas', params: {'p_limite': 100});
      if (!mounted) return;
      setState(() {
        _resumo = Map<String, dynamic>.from(r as Map);
        _pessoas = (p as List?) ?? const [];
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = humanizeAdminRpcError(e);
        _carregando = false;
      });
    }
  }

  Future<void> _definir(String chave, Object valor) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('admin_ferramentas_definir', params: {'p_chave': chave, 'p_valor': valor});
      messenger.showSnackBar(SnackBar(content: Text('Salvo: ${_rotulos[chave] ?? chave}')));
      await _carregar();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<void> _bloquear(String id, bool bloquear) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('admin_ferramentas_bloquear', params: {'p_user': id, 'p_bloquear': bloquear, 'p_motivo': 'painel'});
      messenger.showSnackBar(SnackBar(content: Text(bloquear ? 'Pessoa bloqueada nas ferramentas' : 'Pessoa desbloqueada')));
      await _carregar();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<void> _editar(String chave, Object? atual) async {
    final texto = atual is String;
    final ctrl = TextEditingController(text: '${atual ?? ''}');
    final novo = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_rotulos[chave] ?? chave),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: texto ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              border: const OutlineInputBorder(), helperText: texto ? 'Formato: models/nome-do-modelo' : null),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Salvar')),
        ],
      ),
    );
    ctrl.dispose();
    if (novo == null || novo.isEmpty) return;
    if (texto) {
      await _definir(chave, novo);
    } else {
      final n = num.tryParse(novo.replaceAll(',', '.'));
      if (n != null && n >= 0) await _definir(chave, n);
    }
  }

  static num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(
        title: 'Ferramentas (Professora, Tradutor, Em Dia)',
        actions: [IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh), tooltip: 'Atualizar')],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Não foi possível carregar: $_erro', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
                    ]),
                  ),
                )
              : RefreshIndicator(onRefresh: _carregar, child: _corpo()),
    );
  }

  Widget _corpo() {
    final r = _resumo ?? const {};
    final dias = (r['dias'] as List?) ?? const [];
    final hoje = dias.isNotEmpty ? Map<String, dynamic>.from(dias.first as Map) : const <String, dynamic>{};
    num soma(String k) => dias.fold<num>(0, (a, d) => a + _n((d as Map)[k]));
    final defs = {
      for (final e in ((r['definicoes'] as List?) ?? const []))
        '${(e as Map)['chave']}': Map<String, dynamic>.from(e),
    };
    final usadas = _grupos.values.expand((x) => x).toSet();
    final outras = defs.keys.where((k) => !usadas.contains(k)).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Ferramentas do cliente, só com conta Bora: Professora Bora (bora-professor.pages.dev), '
          'Tradutor Bora (bora-tradutor.pages.dev) e Em Dia. O custo é do Gemini: minutos Live × custo por minuto '
          '+ traduções do modo poupança × custo por tradução (estimativa).',
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numero('Pessoas (total)', '${r['pessoas_total'] ?? 0}', Icons.people),
          _numero('Pessoas hoje', '${hoje['pessoas'] ?? 0}', Icons.person),
          _numero('Professora hoje (min)', '${hoje['professora_min'] ?? 0}', Icons.record_voice_over),
          _numero('Tradutor voz natural hoje (min)', '${hoje['tradutor_premium_min'] ?? 0}', Icons.translate),
          _numero('Traduções poupança hoje', '${hoje['tradutor_poupanca_pedidos'] ?? 0}', Icons.savings_outlined),
          _numero('Custo hoje', 'US\$ ${hoje['custo_usd'] ?? 0}', Icons.attach_money),
          _numero('Custo 14 dias', 'US\$ ${soma('custo_usd').toStringAsFixed(2)}', Icons.payments_outlined),
          _numero('Convites com bônus (14 d)', '${soma('convites')}', Icons.card_giftcard),
        ]),
        const SizedBox(height: 20),
        const Text('Uso por dia (hora de Lisboa)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Dia')),
              DataColumn(label: Text('Pessoas'), numeric: true),
              DataColumn(label: Text('Professora min'), numeric: true),
              DataColumn(label: Text('Voz natural min'), numeric: true),
              DataColumn(label: Text('Poupança trad.'), numeric: true),
              DataColumn(label: Text('Convites'), numeric: true),
              DataColumn(label: Text('Tokens gastos'), numeric: true),
              DataColumn(label: Text('Pacotes'), numeric: true),
              DataColumn(label: Text('Custo US\$'), numeric: true),
            ],
            rows: [
              for (final d in dias.map((e) => Map<String, dynamic>.from(e as Map)))
                DataRow(cells: [
                  DataCell(Text('${d['dia']}')),
                  DataCell(Text('${d['pessoas']}')),
                  DataCell(Text('${d['professora_min']}')),
                  DataCell(Text('${d['tradutor_premium_min']}')),
                  DataCell(Text('${d['tradutor_poupanca_pedidos']}')),
                  DataCell(Text('${d['convites']}')),
                  DataCell(Text('${d['moedas_gastas']}')),
                  DataCell(Text('${d['pacotes']}')),
                  DataCell(Text('${d['custo_usd']}')),
                ]),
            ],
          ),
        ),
        for (final g in _grupos.entries) ...[
          const SizedBox(height: 20),
          Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          for (final k in g.value)
            if (defs[k] != null) _definicao(k, defs[k]!),
        ],
        if (outras.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text('Outras', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          for (final k in outras) _definicao(k, defs[k]!),
        ],
        const SizedBox(height: 20),
        Text('Pessoas (${_pessoas.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        if (_pessoas.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Ainda ninguém usou as ferramentas.')),
        for (final p in _pessoas.map((e) => Map<String, dynamic>.from(e as Map)))
          Card(
            child: ListTile(
              leading: Icon(p['bloqueado'] == true ? Icons.block : Icons.person,
                  color: p['bloqueado'] == true ? Colors.red : AppColors.primary),
              title: Text('${p['nome'] ?? 'Sem nome'}'),
              subtitle: Text(
                '7 dias: Professora ${p['professora_min_7d']} min · voz natural ${p['tradutor_premium_min_7d']} min · '
                'poupança ${p['poupanca_pedidos_7d']} traduções\n'
                'Último uso ${p['ultimo_uso'] == null ? '-' : dataHoraLisboa(p['ultimo_uso'])}',
              ),
              isThreeLine: true,
              trailing: TextButton(
                onPressed: () => _bloquear('${p['user_id']}', p['bloqueado'] != true),
                child: Text(p['bloqueado'] == true ? 'Desbloquear' : 'Bloquear'),
              ),
            ),
          ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminProfessoraScreen())),
          icon: const Icon(Icons.history),
          label: const Text('Professora v1 (aparelhos anônimos, antes da conta Bora)'),
        ),
      ],
    );
  }

  Widget _definicao(String chave, Map<String, dynamic> d) {
    final v = d['valor'];
    final rotulo = _rotulos[chave] ?? chave;
    final sub = '${d['descricao']} · alterado ${dataHoraLisboa(d['atualizado_em'])}';
    if (v is bool) {
      return SwitchListTile(
        title: Text(rotulo),
        subtitle: Text(sub),
        value: v,
        activeThumbColor: AppColors.primary,
        onChanged: (x) => _definir(chave, x),
      );
    }
    final so = _soLeitura.contains(chave);
    return ListTile(
      title: Text(rotulo),
      subtitle: Text(so ? '$sub · valor autorizado (só muda com novo autorizo)' : sub),
      trailing: Text('$v', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      onTap: so ? null : () => _editar(chave, v),
    );
  }

  Widget _numero(String rotulo, String valor, IconData icone) => Container(
        width: 170,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icone, color: AppColors.primary),
          const SizedBox(height: 6),
          Text(valor, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text(rotulo, style: const TextStyle(color: Colors.black54)),
        ]),
      );
}
