// PAINEL ADMIN (PT-BR) — Ajuda por IA do entregador (nota-90 B28, 06/12/2026).
// Na app do estafeta (entregador) aparece "Tenho uma dúvida" no pedido em curso e "Ajuda ao
// estafeta" na aba Conta: ele pergunta por texto ou voz e o robô responde com as regras abaixo e o
// pedido em curso. O robô é SÓ Claude Haiku (custo anotado em ia_gastos, robô edge-ajuda-estafeta);
// sem Claude responde a regra escrita que bate pelas palavras. "Falar com uma pessoa" abre uma
// reclamação (complaints) para a equipe. Aqui o admin:
//   · VÊ as perguntas (quem, pedido, resposta, se foi para pessoa, se ajudou, custo);
//   · LIGA/DESLIGA (platform_settings.feature_ajuda_ia_estafeta, nasce desligado);
//   · CONFIGURA o limite de perguntas por entregador por dia (1 a 200);
//   · EDITA as regras (texto, palavras-chave, ligar/desligar cada uma, "oferece pessoa");
//   · EXPORTA as perguntas em CSV (planilha) para a área de transferência.
// RPCs: admin_ajuda_estafeta_painel / admin_ajuda_estafeta_configurar /
// admin_ajuda_estafeta_regra_gravar
// (supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql). Horas de Lisboa.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// De onde veio cada resposta, em PT-BR.
const Map<String, String> kMotoresAjudaEstafeta = {
  'claude': 'Claude Haiku',
  'regras': 'regra escrita (sem Claude)',
  'sem_regra': 'sem regra: mandou para pessoa',
  'limite': 'limite do dia: mandou para pessoa',
};

String motorAjudaEstafeta(String? m) => kMotoresAjudaEstafeta[m] ?? (m ?? '—');

/// CSV (planilha) das perguntas, separador ';' (o Excel em português abre direto).
String csvAjudaEstafeta(List<Map<String, dynamic>> ultimas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('quando_lisboa;entregador;pedido;pergunta;resposta;tema;origem;foi_para_pessoa;ajudou;custo_usd\n');
  for (final u in ultimas) {
    b.writeln([
      c(u['quando']), c(u['estafeta']), c(u['pedido']), c(u['pergunta']), c(u['resposta']), c(u['tema']),
      c(motorAjudaEstafeta(u['motor'] as String?)), c(u['passou_humano'] == true ? 'sim' : 'não'),
      c(u['util'] == null ? '' : (u['util'] == true ? 'sim' : 'não')), c(u['custo_usd']),
    ].join(';'));
  }
  return b.toString();
}

/// Palavras-chave escritas pelo admin ("a, b, c") → lista limpa.
List<String> palavrasDoTexto(String texto) => [
      for (final p in texto.split(RegExp(r'[,\n]')))
        if (p.trim().isNotEmpty) p.trim().toLowerCase(),
    ];

typedef GravarRegraAjudaFn = Future<Object?> Function(Map<String, dynamic> regra);

class AdminAjudaEstafetaScreen extends StatefulWidget {
  const AdminAjudaEstafetaScreen({super.key, this.ler, this.configurar, this.gravarRegra});

  /// Para testes: lê o painel sem servidor.
  final Future<Object?> Function(int dias)? ler;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, int? maxDia})? configurar;

  /// Para testes: grava uma regra sem servidor.
  final GravarRegraAjudaFn? gravarRegra;

  @override
  State<AdminAjudaEstafetaScreen> createState() => _AdminAjudaEstafetaScreenState();
}

class _AdminAjudaEstafetaScreenState extends State<AdminAjudaEstafetaScreen> {
  bool _carregando = true;
  String? _erro;
  int _dias = 7;
  Map<String, dynamic> _r = const {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _lerServidor(int dias) =>
      Supabase.instance.client.rpc('admin_ajuda_estafeta_painel', params: {'p_dias': dias});

  Future<Object?> _configurarServidor({bool? ligado, int? maxDia}) => Supabase.instance.client
      .rpc('admin_ajuda_estafeta_configurar', params: {'p_ligado': ligado, 'p_max_dia': maxDia});

  Future<Object?> _gravarRegraServidor(Map<String, dynamic> r) =>
      Supabase.instance.client.rpc('admin_ajuda_estafeta_regra_gravar', params: {
        'p_tema': r['tema'],
        'p_titulo': r['titulo'],
        'p_palavras': r['palavras'],
        'p_resposta': r['resposta'],
        'p_passa_humano': r['passa_humano'],
        'p_ativa': r['ativa'],
        'p_ordem': r['ordem'],
      });

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await (widget.ler ?? _lerServidor)(_dias);
      if (!mounted) return;
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      setState(() {
        _r = m;
        _erro = m['ok'] == false ? 'Sem acesso: ${m['error']}' : null;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração da ajuda por IA já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _configurar({bool? ligado, int? maxDia}) async {
    try {
      final r = await (widget.configurar ?? _configurarServidor)(ligado: ligado, maxDia: maxDia);
      if (r is Map && r['ok'] == false) {
        _aviso('Não foi salvo: ${r['error']}');
        return;
      }
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar: $e');
    }
  }

  List<Map<String, dynamic>> _lista(String chave) => [
        for (final x in (_r[chave] is List ? _r[chave] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Future<void> _editarLimite() async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => _DialogoLimite(atual: _r['max_dia'] is num ? (_r['max_dia'] as num).toInt() : 40),
    );
    if (v == null || !mounted) return;
    if (v < 1 || v > 200) {
      _aviso('Use um número entre 1 e 200.');
      return;
    }
    await _configurar(maxDia: v);
  }

  Future<void> _editarRegra(Map<String, dynamic>? regra) async {
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _DialogoRegra(regra: regra),
    );
    if (dados == null || !mounted) return;
    try {
      final r = await (widget.gravarRegra ?? _gravarRegraServidor)(dados);
      if (r is Map && r['ok'] == false) {
        _aviso('Regra não salva: ${r['error']}');
        return;
      }
      _aviso('Regra salva.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar a regra: $e');
    }
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvAjudaEstafeta(_lista('ultimas'))));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final totais = _r['totais'] is Map ? Map<String, dynamic>.from(_r['totais'] as Map) : const <String, dynamic>{};
    final regras = _lista('regras');
    final ultimas = _lista('ultimas');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajuda por IA (entregador)'),
        actions: [
          IconButton(
              key: const Key('admin_ajuda_estafeta_exportar'),
              tooltip: 'Exportar CSV',
              onPressed: _carregando ? null : _exportar,
              icon: const Icon(Icons.download_outlined)),
          IconButton(tooltip: 'Atualizar', onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'O entregador pergunta por texto ou voz ("onde deixo o saco?", "o cliente não atende") '
                            'e o robô responde com as regras abaixo e o pedido em curso dele (sem nome, telefone nem '
                            'endereço do cliente; nas notas do cliente e no favor, telefones, e-mails, ruas e códigos postais '
                            'são apagados antes de ir ao robô). Robô: só Claude Haiku, custo em ia_gastos (robô edge-ajuda-estafeta). '
                            'Sem Claude, responde a regra que bate pelas palavras-chave. "Falar com uma pessoa" abre uma '
                            'reclamação para a equipe (Suporte > Reclamações). Não mexe em dinheiro nem no despacho.',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_ajuda_estafeta_interruptor'),
                        title: const Text('Ajuda por IA ligada'),
                        subtitle: const Text(
                            'Interruptor feature_ajuda_ia_estafeta. Desligado = o botão some do app do entregador e o servidor recusa.'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                      ListTile(
                        key: const Key('admin_ajuda_estafeta_limite'),
                        title: Text('Limite: ${_r['max_dia'] ?? 40} perguntas por entregador por dia'),
                        subtitle: const Text('Toque para mudar (1 a 200).'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _editarLimite,
                      ),
                      const Divider(),
                      Row(
                        children: [
                          const Text('Período: '),
                          for (final d in const [1, 7, 30])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(d == 1 ? 'hoje' : '$d dias'),
                                selected: _dias == d,
                                onSelected: (_) {
                                  setState(() => _dias = d);
                                  _carregar();
                                },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Perguntas: ${totais['perguntas'] ?? 0} de ${totais['estafetas'] ?? 0} entregador(es) · '
                        'Claude: ${totais['claude'] ?? 0} · regra escrita: ${totais['regras'] ?? 0} · '
                        'sem regra: ${totais['sem_regra'] ?? 0} · limite: ${totais['limite'] ?? 0}',
                        key: const Key('admin_ajuda_estafeta_totais'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Foram para pessoa: ${totais['passou_humano'] ?? 0} · ajudou: ${totais['ajudou'] ?? 0} · '
                        'não ajudou: ${totais['nao_ajudou'] ?? 0} · custo: US\$ ${totais['custo_usd'] ?? 0}',
                      ),
                      const Divider(),
                      Row(
                        children: [
                          Expanded(
                            child: Text('Regras (${regras.length})',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          TextButton.icon(
                            key: const Key('admin_ajuda_regra_nova'),
                            onPressed: () => _editarRegra(null),
                            icon: const Icon(Icons.add),
                            label: const Text('Nova regra'),
                          ),
                        ],
                      ),
                      for (final g in regras)
                        ListTile(
                          key: Key('admin_ajuda_regra_${g['tema']}'),
                          dense: true,
                          leading: Icon(
                            g['ativa'] == false ? Icons.toggle_off_outlined : Icons.toggle_on,
                            color: g['ativa'] == false ? AppColors.textSubtle : AppColors.primary,
                          ),
                          title: Text('${g['titulo']} · ${g['tema']}'
                              '${g['passa_humano'] == true ? ' · oferece pessoa' : ''}'),
                          subtitle: Text('${g['resposta']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _editarRegra(g),
                        ),
                      const Divider(),
                      const Text('Últimas perguntas (hora de Lisboa)',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      for (final u in ultimas)
                        ListTile(
                          dense: true,
                          title: Text('${u['quando'] ?? ''} · ${u['estafeta'] ?? '—'}'
                              '${u['pedido'] != null ? ' · ${u['pedido']}' : ''}: ${u['pergunta'] ?? ''}'),
                          subtitle: Text('${motorAjudaEstafeta(u['motor'] as String?)}'
                              '${u['tema'] != null ? ' · ${u['tema']}' : ''}'
                              '${u['passou_humano'] == true ? ' · FOI PARA PESSOA' : ''}'
                              '${u['util'] == true ? ' · ajudou' : u['util'] == false ? ' · não ajudou' : ''}'
                              '\n${u['resposta'] ?? ''}'),
                          isThreeLine: true,
                        ),
                      if (ultimas.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Nenhuma pergunta neste período.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}

/// Diálogo do limite por dia. O controlador vive no State do diálogo: só se
/// liberta depois de a animação de fecho acabar.
class _DialogoLimite extends StatefulWidget {
  const _DialogoLimite({required this.atual});

  final int atual;

  @override
  State<_DialogoLimite> createState() => _DialogoLimiteState();
}

class _DialogoLimiteState extends State<_DialogoLimite> {
  late final TextEditingController _ctrl = TextEditingController(text: '${widget.atual}');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Limite de perguntas por dia'),
        content: TextField(
          key: const Key('admin_ajuda_estafeta_limite_campo'),
          controller: _ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            helperText: 'Perguntas por entregador nas últimas 24 h (1 a 200). Passou disso, a app oferece falar com uma pessoa.',
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(int.tryParse(_ctrl.text.trim())),
            child: const Text('Salvar'),
          ),
        ],
      );
}

/// Diálogo de criar/editar uma regra. Devolve os dados prontos para
/// `admin_ajuda_estafeta_regra_gravar`, ou null se cancelar.
class _DialogoRegra extends StatefulWidget {
  const _DialogoRegra({required this.regra});

  final Map<String, dynamic>? regra;

  @override
  State<_DialogoRegra> createState() => _DialogoRegraState();
}

class _DialogoRegraState extends State<_DialogoRegra> {
  late final Map<String, dynamic>? _g = widget.regra;
  late final bool _nova = _g == null;
  late final TextEditingController _tema = TextEditingController(text: _g?['tema']?.toString() ?? '');
  late final TextEditingController _titulo = TextEditingController(text: _g?['titulo']?.toString() ?? '');
  late final TextEditingController _palavras = TextEditingController(
      text: ((_g?['palavras'] as List?) ?? const []).map((e) => e.toString()).join(', '));
  late final TextEditingController _resposta = TextEditingController(text: _g?['resposta']?.toString() ?? '');
  late final TextEditingController _ordem = TextEditingController(text: '${_g?['ordem'] ?? 100}');
  late bool _ativa = _g?['ativa'] != false;
  late bool _passaHumano = _g?['passa_humano'] == true;

  @override
  void dispose() {
    for (final c in [_tema, _titulo, _palavras, _resposta, _ordem]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _dados() => <String, dynamic>{
        'tema': _tema.text.trim().toLowerCase(),
        'titulo': _titulo.text.trim(),
        'palavras': palavrasDoTexto(_palavras.text),
        'resposta': _resposta.text.trim(),
        'passa_humano': _passaHumano,
        'ativa': _ativa,
        'ordem': int.tryParse(_ordem.text.trim()) ?? 100,
      };

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_nova ? 'Nova regra' : 'Editar regra'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('admin_ajuda_regra_tema'),
                controller: _tema,
                enabled: _nova,
                decoration: const InputDecoration(
                    labelText: 'Tema (código)', helperText: 'Letras minúsculas, números e _ (ex.: saco_termico)'),
              ),
              TextField(
                key: const Key('admin_ajuda_regra_titulo'),
                controller: _titulo,
                decoration: const InputDecoration(labelText: 'Título'),
              ),
              TextField(
                key: const Key('admin_ajuda_regra_palavras'),
                controller: _palavras,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Palavras-chave (separadas por vírgula)',
                    helperText: 'Sem acento funciona igual. Usadas quando o Claude não responde.',
                    helperMaxLines: 2),
              ),
              TextField(
                key: const Key('admin_ajuda_regra_resposta'),
                controller: _resposta,
                maxLines: 6,
                maxLength: 1200,
                decoration: const InputDecoration(
                    labelText: 'Resposta (português de Portugal, para o entregador)',
                    helperText: 'O app do entregador é em PT-PT: "tu", "telemóvel", "ecrã".',
                    helperMaxLines: 2),
              ),
              TextField(
                key: const Key('admin_ajuda_regra_ordem'),
                controller: _ordem,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Ordem (empate: a menor ganha)'),
              ),
              SwitchListTile(
                key: const Key('admin_ajuda_regra_ativa'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Regra ligada'),
                value: _ativa,
                onChanged: (v) => setState(() => _ativa = v),
              ),
              SwitchListTile(
                key: const Key('admin_ajuda_regra_pessoa'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Oferece falar com uma pessoa'),
                subtitle: const Text('O botão "Falar com uma pessoa" aparece em destaque.'),
                value: _passaHumano,
                onChanged: (v) => setState(() => _passaHumano = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          TextButton(
            key: const Key('admin_ajuda_regra_salvar'),
            onPressed: () => Navigator.of(context).pop(_dados()),
            child: const Text('Salvar'),
          ),
        ],
      );
}
