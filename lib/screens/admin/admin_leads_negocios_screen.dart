// Painel admin (PT-BR) — Leads de negócios (missão radar-pendentes-2026-12-15, bloco A9).
//
// Os negócios que o script `ferramentas/caca-negocios` achou no Google Maps, por nicho, com a
// marca de quem não tem site. Aqui se vê, filtra, anota, muda o estado, apaga e exporta.
// Não existe envio: quem quiser falar com o negócio liga ou escreve por fora.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';

typedef LeadsRpc = Future<dynamic> Function(String nome, Map<String, dynamic> params);

class AdminLeadsNegociosScreen extends StatefulWidget {
  const AdminLeadsNegociosScreen({super.key, this.rpc});

  /// Só para os testes: troca a ida ao servidor.
  final LeadsRpc? rpc;

  @override
  State<AdminLeadsNegociosScreen> createState() => _AdminLeadsNegociosScreenState();
}

class _AdminLeadsNegociosScreenState extends State<AdminLeadsNegociosScreen> {
  bool _carregando = true;
  String? _erro;
  List<Map<String, dynamic>> _todos = const [];
  String? _nicho;
  String? _site;
  String? _estado;

  static const _sites = <String, String>{
    'sem_site': 'sem site',
    'partido': 'site com problema',
    'so_redes': 'só redes sociais',
    'por_ver': 'site por conferir',
    'ok': 'com site',
  };

  static const _estados = <String, String>{
    'novo': 'novo',
    'interessa': 'interessa',
    'contactado': 'já contatado',
    'cliente': 'cliente',
    'nao_interessa': 'não interessa',
  };

  Future<dynamic> _rpc(String nome, Map<String, dynamic> params) =>
      widget.rpc != null ? widget.rpc!(nome, params) : Supabase.instance.client.rpc(nome, params: params);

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
      final r = await _rpc('admin_leads_lista', const {});
      if (!mounted) return;
      setState(() {
        _todos = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = _erroSimples(e);
        _carregando = false;
      });
    }
  }

  String _erroSimples(Object e) {
    final t = e.toString();
    if (t.contains('so_admin')) return 'Só o administrador pode ver esta lista.';
    if (t.contains('PGRST202')) return 'A tabela dos leads ainda não foi criada no servidor.';
    if (t.contains('lead_inexistente')) return 'Esse negócio já não está na lista.';
    return 'Não deu certo: $t';
  }

  void _aviso(String texto, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto), backgroundColor: erro ? AppColors.error : null));
  }

  List<Map<String, dynamic>> get _lista => _todos
      .where((l) =>
          (_nicho == null || l['nicho'] == _nicho) &&
          (_site == null || l['site_estado'] == _site) &&
          (_estado == null || l['estado'] == _estado))
      .toList();

  Future<bool> _acao(Map<String, dynamic> l, String acao, [String? valor]) async {
    try {
      await _rpc('admin_leads_acao', {'p_id': l['id'], 'p_acao': acao, 'p_valor': valor});
      await _carregar();
      return true;
    } catch (e) {
      _aviso(_erroSimples(e), erro: true);
      return false;
    }
  }

  Future<void> _notas(Map<String, dynamic> l) async {
    final c = TextEditingController(text: '${l['notas'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Notas sobre ${l['nome']}'),
        content: TextField(controller: c, maxLines: 5, maxLength: 1000, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok == true && await _acao(l, 'notas', c.text)) _aviso('Notas salvas.');
  }

  Future<void> _apagar(Map<String, dynamic> l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar ${l['nome']}?'),
        content: const Text('Some da lista e não dá para desfazer. Se a busca correr de novo, pode voltar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (ok == true && await _acao(l, 'apagar')) _aviso('Apagado.');
  }

  Future<void> _exportar() async {
    final linhas = <List<Object?>>[
      ['nicho', 'nome', 'telefone', 'morada', 'nota', 'avaliacoes', 'site', 'situacao_site', 'estado', 'notas'],
      for (final l in _lista)
        [
          l['nicho'], l['nome'], l['telefone'], l['morada'], l['nota'], l['avaliacoes'], l['site'],
          _sites[l['site_estado']], _estados[l['estado']], l['notas'],
        ],
    ];
    await AdminExportService.instance.exportCsvText(
      filename: 'leads_negocios_${DateTime.now().millisecondsSinceEpoch}.csv',
      csv: linhas.map(AdminExportService.linhaCsv).join('\n'),
    );
    _aviso('Arquivo com ${_lista.length} negócios baixado.');
  }

  Widget _filtro(String rotulo, String? valor, Map<String, String> opcoes, ValueChanged<String?> muda) {
    return DropdownButton<String?>(
      value: valor,
      underline: const SizedBox.shrink(),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text('$rotulo: todos')),
        for (final o in opcoes.entries) DropdownMenuItem<String?>(value: o.key, child: Text(o.value)),
      ],
      onChanged: muda,
    );
  }

  Widget _cartao(Map<String, dynamic> l) {
    final semSite = l['site_estado'] == 'sem_site' || l['site_estado'] == 'partido';
    final site = '${l['site'] ?? ''}';
    final maps = '${l['maps_url'] ?? ''}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${l['nome']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(
            '${l['nicho']} · ${l['nota'] ?? 'sem nota'} (${l['avaliacoes'] ?? 0} avaliações)',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          if ('${l['telefone'] ?? ''}'.isNotEmpty) SelectableText('${l['telefone']}'),
          if ('${l['morada'] ?? ''}'.isNotEmpty) Text('${l['morada']}'),
          Text(
            _sites[l['site_estado']] ?? '${l['site_estado']}',
            style: TextStyle(fontWeight: FontWeight.w700, color: semSite ? AppColors.primary : AppColors.textSecondary),
          ),
          if ('${l['notas'] ?? ''}'.isNotEmpty) Text('Notas: ${l['notas']}'),
          Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            DropdownButton<String>(
              value: '${l['estado']}',
              items: [
                for (final e in _estados.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => v == null || v == l['estado'] ? null : _acao(l, 'estado', v),
            ),
            TextButton(onPressed: () => _notas(l), child: const Text('Notas')),
            if (site.isNotEmpty)
              TextButton(
                onPressed: () => launchUrl(Uri.parse(site), mode: LaunchMode.externalApplication),
                child: const Text('Abrir site'),
              ),
            if (maps.isNotEmpty)
              TextButton(
                onPressed: () => launchUrl(Uri.parse(maps), mode: LaunchMode.externalApplication),
                child: const Text('Ver no mapa'),
              ),
            IconButton(tooltip: 'Apagar', onPressed: () => _apagar(l), icon: const Icon(Icons.delete_outline)),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lista = _lista;
    final nichos = {for (final l in _todos) '${l['nicho']}': '${l['nicho']}'};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Leads de negócios'),
        actions: [
          IconButton(tooltip: 'Atualizar', onPressed: _carregando ? null : _carregar, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Exportar CSV',
            onPressed: lista.isEmpty ? null : _exportar,
            icon: const Icon(Icons.download),
          ),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Padding(padding: const EdgeInsets.all(16), child: Text(_erro!, textAlign: TextAlign.center)),
                    OutlinedButton(onPressed: _carregar, child: const Text('Tentar de novo')),
                  ]),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 24 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    const Text(
                      'Negócios da Guarda achados no Google Maps. Nada é enviado daqui: a lista serve para você '
                      'escolher com quem falar.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    Wrap(spacing: 16, children: [
                      _filtro('Nicho', _nicho, nichos, (v) => setState(() => _nicho = v)),
                      _filtro('Site', _site, _sites, (v) => setState(() => _site = v)),
                      _filtro('Estado', _estado, _estados, (v) => setState(() => _estado = v)),
                    ]),
                    Text('${lista.length} de ${_todos.length} negócios'),
                    const SizedBox(height: 8),
                    if (_todos.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Ainda não há negócios. A busca corre no computador, por nicho.',
                            textAlign: TextAlign.center),
                      ),
                    for (final l in lista) _cartao(l),
                  ],
                ),
    );
  }
}
