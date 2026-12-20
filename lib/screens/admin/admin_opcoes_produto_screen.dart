// Opções/variantes de produto por loja (ronda 04/10/2026, agente admin-geral).
// O parceiro gere as opções (tamanho, extras, molhos) na app dele; o painel não
// as via. Aqui: escolher a loja, ver os grupos de opções de cada produto e
// editar um item (nome, disponível, acréscimo €) — admin_opcao_item_atualizar,
// com auditoria antes/depois.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Escolha de loja reutilizada pelos ecrãs simples (opções, mesas).
class AdminEscolherLoja extends StatefulWidget {
  const AdminEscolherLoja({super.key, required this.onEscolhida, this.valor});
  final ValueChanged<String?> onEscolhida;
  final String? valor;

  @override
  State<AdminEscolherLoja> createState() => _AdminEscolherLojaState();
}

class _AdminEscolherLojaState extends State<AdminEscolherLoja> {
  List<Map<String, dynamic>> _lojas = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await Supabase.instance.client
          .from('restaurants')
          .select('id, name')
          .order('name')
          .limit(1000);
      if (!mounted) return;
      setState(() => _lojas = List<Map<String, dynamic>>.from(rows));
    } catch (e) {
      debugPrint('[AdminEscolherLoja] $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      value: _lojas.any((l) => l['id'] == widget.valor) ? widget.valor : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Loja'),
      items: [
        for (final l in _lojas)
          DropdownMenuItem(
            value: l['id'] as String,
            child: Text('${l['name'] ?? l['id']}',
                overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: widget.onEscolhida,
    );
  }
}

class AdminOpcoesProdutoScreen extends StatefulWidget {
  const AdminOpcoesProdutoScreen({super.key});

  @override
  State<AdminOpcoesProdutoScreen> createState() =>
      _AdminOpcoesProdutoScreenState();
}

class _AdminOpcoesProdutoScreenState extends State<AdminOpcoesProdutoScreen> {
  String? _loja;
  List<Map<String, dynamic>> _grupos = const [];
  bool _loading = false;
  String _filtro = '';

  /// 20/12/2026 (escolhas obrigatórias): produtos disponíveis que parecem
  /// menu/combo e não têm nenhum grupo de escolha (o cliente podia pedir o
  /// menu sem bebida nem acompanhamento).
  List<Map<String, dynamic>> _semGrupos = const [];

  Future<void> _load() async {
    final loja = _loja;
    if (loja == null) return;
    setState(() => _loading = true);
    try {
      final res = await Supabase.instance.client
          .rpc('admin_opcoes_loja', params: {'p_restaurant_id': loja});
      List<Map<String, dynamic>> sem = const [];
      try {
        final r2 = await Supabase.instance.client.rpc('admin_menus_sem_grupos');
        sem = ((r2 as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((m) => m['restaurant_id'] == loja)
            .toList();
      } catch (e) {
        debugPrint('[AdminOpcoesProduto] menus sem grupos: $e');
      }
      if (!mounted) return;
      _semGrupos = sem;
      setState(() {
        _grupos = ((res as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });
    } catch (e) {
      debugPrint('[AdminOpcoesProduto] $e');
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não consegui carregar as opções.')));
    }
  }

  Future<void> _editar(Map<String, dynamic> item) async {
    final nome = TextEditingController(text: '${item['name'] ?? ''}');
    final preco = TextEditingController(
        text: ((item['price_add'] as num?) ?? 0).toStringAsFixed(2));
    var disp = item['is_available'] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Editar opção'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nome,
                decoration: const InputDecoration(labelText: 'Nome')),
            TextField(
              controller: preco,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Acréscimo (€)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Disponível'),
              value: disp,
              onChanged: (v) => setSt(() => disp = v),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Salvar')),
          ],
        ),
      ),
    );
    final novoNome = nome.text.trim();
    final novoPreco = double.tryParse(preco.text.trim().replaceAll(',', '.'));
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await Supabase.instance.client
          .rpc('admin_opcao_item_atualizar', params: {
        'p_item_id': item['id'],
        'p_name': novoNome,
        'p_price_add': novoPreco,
        'p_is_available': disp,
      });
      final m = (res is Map) ? res : const {};
      messenger.showSnackBar(SnackBar(
          content: Text(m['ok'] == true
              ? 'Opção gravada.'
              : (m['erro']?.toString() ?? 'Não consegui gravar.'))));
      await _load();
    } catch (e) {
      debugPrint('[AdminOpcoesProduto] editar: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('Não consegui gravar.')));
    }
  }

  /// 14/12/2026 (estafeta-nao-se-engana, B4): setas ↑/↓ trocam a ordem de dois
  /// grupos do mesmo produto (`sort_order`). É a ordem que o cliente vê na ficha
  /// e o estafeta vê na lista de compras (passos 1, 2, 3…), como no quiosque.
  Future<void> _mover(Map<String, dynamic> g, bool subir) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await Supabase.instance.client.rpc('admin_opcao_grupo_mover',
          params: {'p_group_id': g['id'], 'p_subir': subir});
      final m = (res is Map) ? res : const {};
      if (m['ok'] != true) {
        messenger.showSnackBar(SnackBar(
            content: Text(m['erro']?.toString() ?? 'Não consegui mudar a ordem.')));
      }
      await _load();
    } catch (e) {
      debugPrint('[AdminOpcoesProduto] mover: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('Não consegui mudar a ordem.')));
    }
  }

  Future<void> _esconderMenu(Map<String, dynamic> m) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await Supabase.instance.client.rpc('admin_menu_esconder',
          params: {'p_product_id': m['product_id']});
      final r = (res is Map) ? res : const {};
      messenger.showSnackBar(SnackBar(
          content: Text(r['ok'] == true
              ? 'Produto escondido da loja.'
              : (r['erro']?.toString() ?? 'Não consegui esconder.'))));
      await _load();
    } catch (e) {
      debugPrint('[AdminOpcoesProduto] esconder: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('Não consegui esconder.')));
    }
  }

  /// Copia os grupos de outro produto da mesma loja (o que já tem grupos).
  Future<void> _copiarGrupos(Map<String, dynamic> m) async {
    final comGrupos = <String, String>{};
    for (final g in _grupos) {
      comGrupos['${g['product_id']}'] = '${g['produto']}';
    }
    if (comGrupos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Esta loja não tem outro produto com grupos.')));
      return;
    }
    final origem = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Copiar grupos para "${m['produto']}" de…'),
        children: [
          for (final e in comGrupos.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e.key),
              child: Text(e.value),
            ),
        ],
      ),
    );
    if (origem == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await Supabase.instance.client.rpc('admin_menu_copiar_grupos',
          params: {'p_destino': m['product_id'], 'p_origem': origem});
      final r = (res is Map) ? res : const {};
      messenger.showSnackBar(SnackBar(
          content: Text(r['ok'] == true
              ? 'Grupos copiados (${r['grupos']}).'
              : (r['erro']?.toString() ?? 'Não consegui copiar.'))));
      await _load();
    } catch (e) {
      debugPrint('[AdminOpcoesProduto] copiar: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('Não consegui copiar.')));
    }
  }

  Widget _avisoSemGrupos() {
    return Container(
      key: const Key('menus_sem_grupos'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          '${_semGrupos.length} menu(s)/combo(s) disponíveis SEM escolhas '
          '(bebida, acompanhamento). O cliente pode pedir sem escolher nada. '
          'Esconda o produto ou copie os grupos de outro menu desta loja.',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        for (final m in _semGrupos)
          ListTile(
            key: Key('sem_grupos_${m['product_id']}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${m['produto']}'),
            subtitle: Text('€${((m['preco'] as num?) ?? 0).toStringAsFixed(2)}'),
            trailing: Wrap(spacing: 4, children: [
              TextButton(
                  onPressed: () => _copiarGrupos(m),
                  child: const Text('Copiar grupos')),
              TextButton(
                  onPressed: () => _esconderMenu(m),
                  child: const Text('Esconder')),
            ]),
          ),
      ]),
    );
  }

  /// Lugar do grupo dentro do produto (0 = primeiro) e quantos grupos tem.
  (int, int) _lugar(Map<String, dynamic> g) {
    final doProduto =
        _grupos.where((x) => x['product_id'] == g['product_id']).toList();
    return (doProduto.indexWhere((x) => x['id'] == g['id']), doProduto.length);
  }

  @override
  Widget build(BuildContext context) {
    final f = _filtro.toLowerCase();
    final grupos = f.isEmpty
        ? _grupos
        : _grupos
            .where((g) => '${g['produto']} ${g['name']}'
                .toLowerCase()
                .contains(f))
            .toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Opções de produto',
        actions: [
          IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loja == null ? null : _load),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: AdminEscolherLoja(
            valor: _loja,
            onEscolhida: (v) {
              setState(() => _loja = v);
              _load();
            },
          ),
        ),
        if (_loja != null && _semGrupos.isNotEmpty) _avisoSemGrupos(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Procurar produto ou grupo'),
            onChanged: (v) => setState(() => _filtro = v),
          ),
        ),
        Expanded(
          child: _loja == null
              ? const Center(child: Text('Escolha uma loja.'))
              : _loading
                  ? const Center(child: CircularProgressIndicator())
                  : grupos.isEmpty
                      ? const Center(child: Text('Esta loja não tem opções.'))
                      : ListView.builder(
                          itemCount: grupos.length,
                          itemBuilder: (_, i) {
                            final g = grupos[i];
                            final itens = ((g['itens'] as List?) ?? const [])
                                .map((e) => Map<String, dynamic>.from(e as Map))
                                .toList();
                            final (lugar, total) = _lugar(g);
                            return ExpansionTile(
                              key: Key('grupo_${g['id']}'),
                              leading: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: Key('grupo_subir_${g['id']}'),
                                    tooltip: 'Subir (aparece antes)',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.arrow_upward),
                                    onPressed:
                                        lugar <= 0 ? null : () => _mover(g, true),
                                  ),
                                  IconButton(
                                    key: Key('grupo_descer_${g['id']}'),
                                    tooltip: 'Descer (aparece depois)',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.arrow_downward),
                                    onPressed: lugar < 0 || lugar >= total - 1
                                        ? null
                                        : () => _mover(g, false),
                                  ),
                                ],
                              ),
                              title: Text(
                                  '${g['produto']} — ${lugar >= 0 ? '${lugar + 1}. ' : ''}${g['name']}'),
                              subtitle: Text(
                                  '${g['is_required'] == true ? 'Obrigatório' : 'Opcional'} · '
                                  'escolher ${g['min_choices'] ?? 0} a ${g['max_choices'] ?? '—'} · '
                                  '${itens.length} opções'),
                              children: [
                                for (final it in itens)
                                  ListTile(
                                    dense: true,
                                    title: Text('${it['name']}',
                                        style: TextStyle(
                                            decoration: it['is_available'] == false
                                                ? TextDecoration.lineThrough
                                                : null)),
                                    subtitle: it['is_available'] == false
                                        ? const Text('Indisponível')
                                        : null,
                                    trailing: Text(
                                        '+€${((it['price_add'] as num?) ?? 0).toStringAsFixed(2)}'),
                                    onTap: () => _editar(it),
                                  ),
                              ],
                            );
                          },
                        ),
        ),
      ]),
    );
  }
}
