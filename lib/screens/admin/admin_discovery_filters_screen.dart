import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/ordem_lojas.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Item 30 (paridade-admin-360): config dos filtros de descoberta do cliente
/// ("aberto agora", dietético). Lê/escreve a chave NÃO-financeira
/// platform_settings.discovery_filters via admin_update_setting.
/// 29/10/2026: a app do cliente já mostra os 3 filtros rápidos da lista de
/// restaurantes ("Aberto agora", "Ir buscar", "Entrega grátis") quando estes
/// interruptores estão ligados. Os filtros dietéticos continuam sem efeito
/// (precisam de etiqueta por produto).
/// 05/12/2026 (nota-90 B7): os filtros passaram a aparecer também nas listas
/// de mercados, lojas e farmácias, e este ecrã escolhe a ordem padrão dessas
/// listas (`default_sort`), a que vale enquanto o cliente não escolher outra
/// no botão "Ordenar".
class AdminDiscoveryFiltersScreen extends StatefulWidget {
  const AdminDiscoveryFiltersScreen({super.key});
  @override
  State<AdminDiscoveryFiltersScreen> createState() =>
      _AdminDiscoveryFiltersScreenState();
}

class _AdminDiscoveryFiltersScreenState
    extends State<AdminDiscoveryFiltersScreen> {
  bool _openNow = false;
  bool _takeaway = false;
  bool _freeDelivery = false;
  bool _dietary = false;
  OrdemLojas _ordemPadrao = OrdemLojas.maisPerto;
  List<String> _tags = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Supabase.instance.client
          .from('platform_settings')
          .select('value')
          .eq('key', 'discovery_filters')
          .maybeSingle();
      final v = ((res?['value'] as Map?) ?? {}).cast<String, dynamic>();
      if (mounted) {
        setState(() {
          _openNow = (v['open_now_enabled'] as bool?) ?? false;
          _takeaway = (v['takeaway_enabled'] as bool?) ?? false;
          _freeDelivery = (v['free_delivery_enabled'] as bool?) ?? false;
          _dietary = (v['dietary_enabled'] as bool?) ?? false;
          final padrao = OrdemLojas.daChave(v['default_sort']);
          _ordemPadrao = padrao == null || padrao == OrdemLojas.recomendadas
              ? OrdemLojas.maisPerto
              : padrao;
          _tags = ((v['dietary_tags'] as List?) ?? const [])
              .map((e) => e.toString())
              .toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Supabase.instance.client.rpc('admin_update_setting', params: {
        'p_key': 'discovery_filters',
        'p_value': valorFiltrosDeDescoberta(
          abertoAgora: _openNow,
          irBuscar: _takeaway,
          entregaGratis: _freeDelivery,
          dieta: _dietary,
          etiquetasDieta: _tags,
          ordemPadrao: _ordemPadrao,
        ),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Filtros de descoberta guardados.'),
        backgroundColor: AppColors.primary,
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Erro: $e'),
        backgroundColor: AppColors.error,
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addTag() async {
    final ctrl = TextEditingController();
    final tag = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nova etiqueta dietética'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'ex.: sem_acucar',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Adicionar'),
          ),
        ],
      ),
    );
    if (tag == null || tag.isEmpty || _tags.contains(tag)) return;
    setState(() => _tags = [..._tags, tag]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BoraScreenAppBar(title: 'Filtros de Descoberta'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(color: AppColors.error)))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      child: SwitchListTile(
                        title: const Text('Filtro "Aberto agora"'),
                        subtitle: const Text(
                            'Cliente pode filtrar lojas abertas neste momento'),
                        value: _openNow,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) => setState(() => _openNow = v),
                      ),
                    ),
                    Card(
                      child: SwitchListTile(
                        key: const Key('filtro_ir_buscar_admin'),
                        title: const Text('Filtro "Ir buscar"'),
                        subtitle: const Text(
                            'Cliente pode ver só as lojas que têm retirada no balcão (takeaway)'),
                        value: _takeaway,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) => setState(() => _takeaway = v),
                      ),
                    ),
                    Card(
                      child: SwitchListTile(
                        key: const Key('filtro_entrega_gratis_admin'),
                        title: const Text('Filtro "Entrega grátis"'),
                        subtitle: const Text(
                            'Cliente pode ver só as lojas com entrega grátis configurada'),
                        value: _freeDelivery,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) => setState(() => _freeDelivery = v),
                      ),
                    ),
                    Card(
                      child: Column(
                        children: [
                          SwitchListTile(
                            title: const Text('Filtros dietéticos'),
                            subtitle: const Text(
                                'Cliente pode filtrar por etiquetas dietéticas'),
                            value: _dietary,
                            activeThumbColor: AppColors.primary,
                            onChanged: (v) => setState(() => _dietary = v),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                ..._tags.map((t) => Chip(
                                      label: Text(t),
                                      onDeleted: () => setState(() => _tags =
                                          _tags
                                              .where((x) => x != t)
                                              .toList()),
                                    )),
                                ActionChip(
                                  avatar: const Icon(Icons.add, size: 18),
                                  label: const Text('Adicionar'),
                                  onPressed: _addTag,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ordem padrão das listas de lojas',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Como as listas de mercados, lojas e farmácias '
                              'aparecem para quem ainda não tocou no botão '
                              '"Ordenar". Lojas abertas vêm sempre antes das '
                              'fechadas. A lista de Restaurantes abre em '
                              '"Recomendadas" (cartão Restaurante em primeiro).',
                              style: TextStyle(
                                  color: AppColors.textSecondary, fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<OrdemLojas>(
                              key: const Key('ordem_padrao_admin'),
                              initialValue: _ordemPadrao,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                // "Recomendadas" é só da lista de
                                // Restaurantes (cartão abaixo): não é padrão.
                                for (final o in OrdemLojas.values)
                                  if (o != OrdemLojas.recomendadas)
                                    DropdownMenuItem(
                                      value: o,
                                      child: Text(rotuloOrdemAdmin(o)),
                                    ),
                              ],
                              onChanged: (o) {
                                if (o != null) setState(() => _ordemPadrao = o);
                              },
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Para esconder o botão "Ordenar" de todos os '
                              'clientes: menu Sistema e Configurações > '
                              'Configurações, categoria CLIENTE, chave '
                              'feature_ordenar_lojas (interruptor: true liga, '
                              'false desliga).',
                              style: TextStyle(
                                  color: AppColors.textSecondary, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const CartaoRestauranteEmPrimeiro(),
                    const SizedBox(height: 12),
                    const Text(
                      'Os filtros "Aberto agora", "Ir buscar" e "Entrega grátis" '
                      'aparecem fixos no topo das listas de restaurantes, '
                      'mercados, lojas e farmácias da app do cliente quando '
                      'ligados. Os filtros dietéticos ainda não têm efeito: '
                      'precisam de etiqueta por produto.',
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      icon: _saving
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save),
                      label: const Text('Guardar'),
                      onPressed: _saving ? null : _save,
                    ),
                  ],
                ),
    );
  }
}

/// Nome de cada ordem no painel (PT-BR), com o que ela faz entre parênteses.
String rotuloOrdemAdmin(OrdemLojas ordem) {
  switch (ordem) {
    case OrdemLojas.maisPerto:
      return 'Mais perto (distância até o endereço do cliente)';
    case OrdemLojas.maisRapido:
      return 'Mais rápido (menor tempo de entrega estimado)';
    case OrdemLojas.maisBarato:
      return 'Mais barato (menor taxa de entrega)';
    case OrdemLojas.melhorNota:
      return 'Melhor nota (média das avaliações)';
    case OrdemLojas.maisPedidos:
      return 'Mais pedidos (entregues nos últimos 90 dias)';
    case OrdemLojas.recomendadas:
      return 'Recomendadas (só Restaurantes: parceiros primeiro)';
  }
}

/// O JSON que este ecrã grava em `platform_settings.discovery_filters`. É o
/// mesmo que a app do cliente lê em `ConfigFiltrosLojas.fromJson`.
Map<String, dynamic> valorFiltrosDeDescoberta({
  required bool abertoAgora,
  required bool irBuscar,
  required bool entregaGratis,
  required bool dieta,
  required List<String> etiquetasDieta,
  required OrdemLojas ordemPadrao,
}) =>
    <String, dynamic>{
      'open_now_enabled': abertoAgora,
      'takeaway_enabled': irBuscar,
      'free_delivery_enabled': entregaGratis,
      'dietary_enabled': dieta,
      'dietary_tags': etiquetasDieta,
      'default_sort': ordemPadrao.chave,
    };

/// O JSON de `platform_settings.restaurante_em_primeiro` (parceiros-primeiro,
/// 23/12/2026). É o mesmo que a app lê em `RestauranteEmPrimeiro.fromJson`.
/// [loja] null = limpar (ninguém fixo no topo; os parceiros só rodam).
Map<String, dynamic> valorRestauranteEmPrimeiro({
  required String? loja,
  required DateTime? ate,
}) => <String, dynamic>{
  'loja': loja,
  'ate': loja == null || ate == null
      ? null
      : '${ate.year.toString().padLeft(4, '0')}-'
            '${ate.month.toString().padLeft(2, '0')}-'
            '${ate.day.toString().padLeft(2, '0')}',
};

/// Cartão "Restaurante em primeiro": na lista de Restaurantes da app do
/// cliente (ordem "Recomendadas"), os parceiros vêm à frente; esta loja fica no
/// topo até ao dia escolhido e depois roda com os outros parceiros.
class CartaoRestauranteEmPrimeiro extends StatefulWidget {
  const CartaoRestauranteEmPrimeiro({super.key});

  @override
  State<CartaoRestauranteEmPrimeiro> createState() =>
      _CartaoRestauranteEmPrimeiroState();
}

class _CartaoRestauranteEmPrimeiroState
    extends State<CartaoRestauranteEmPrimeiro> {
  static const _chave = 'restaurante_em_primeiro';

  List<(String, String)> _parceiros = const [];
  String? _loja;
  DateTime? _ate;
  bool _carregando = true;
  bool _gravando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final sb = Supabase.instance.client;
    try {
      final linhas = await sb
          .from('restaurants')
          .select('id, name')
          .eq('is_partner', true)
          // Só os que aparecem na lista de Restaurantes do cliente.
          .or('category.eq.restaurant,extra_categories.cs.{restaurant}')
          .order('name');
      final res = await sb
          .from('platform_settings')
          .select('value')
          .eq('key', _chave)
          .maybeSingle();
      final v = (res?['value'] as Map?) ?? const {};
      final ate = v['ate'] is String
          ? DateTime.tryParse(v['ate'] as String)
          : null;
      if (!mounted) return;
      setState(() {
        _parceiros = [
          for (final l in (linhas as List).cast<Map<String, dynamic>>())
            (l['id'].toString(), (l['name'] ?? l['id']).toString()),
        ];
        final loja = v['loja'];
        _loja = loja is String && _parceiros.any((p) => p.$1 == loja)
            ? loja
            : null;
        _ate = _loja == null ? null : ate;
        _erro = res == null
            ? 'A configuração "$_chave" ainda não existe no servidor: '
                  'salvar dá erro até ela ser criada.'
            : null;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = 'Erro ao carregar: $e');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _gravar({required bool limpar}) async {
    setState(() => _gravando = true);
    try {
      await Supabase.instance.client.rpc(
        'admin_update_setting',
        params: {
          'p_key': _chave,
          'p_value': valorRestauranteEmPrimeiro(
            loja: limpar ? null : _loja,
            ate: limpar ? null : _ate,
          ),
        },
      );
      if (!mounted) return;
      if (limpar) {
        setState(() {
          _loja = null;
          _ate = null;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            limpar
                ? 'Nenhum restaurante fixo no topo: os parceiros só rodam.'
                : 'Restaurante em primeiro salvo.',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  DateTime get _hoje {
    final h = DateTime.now();
    return DateTime(h.year, h.month, h.day);
  }

  /// A data gravada já passou: a loja deixou de estar fixa no topo.
  bool get _vencida => _ate != null && _ate!.isBefore(_hoje);

  Future<void> _escolherData() async {
    final primeiro = _hoje;
    final ultimo = primeiro.add(const Duration(days: 366));
    final atual = _ate;
    final d = await showDatePicker(
      context: context,
      // Data gravada fora dos limites (já passou, ou posta por SQL muito à
      // frente) não pode ser a inicial: o calendário recusa-a.
      initialDate: atual != null &&
              !atual.isBefore(primeiro) &&
              !atual.isAfter(ultimo)
          ? atual
          : primeiro.add(const Duration(days: 14)),
      firstDate: primeiro,
      lastDate: ultimo,
      helpText: 'Fica em primeiro até o dia',
    );
    if (d != null && mounted) setState(() => _ate = d);
  }

  String _dataTexto(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('cartao_restaurante_em_primeiro'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _carregando
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Restaurante em primeiro',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Na lista de Restaurantes do app do cliente (ordem '
                    '"Recomendadas", a de abertura), os parceiros vêm antes '
                    'dos não-parceiros. O restaurante escolhido aqui fica no '
                    'topo até o fim do dia escolhido (horário de Lisboa); '
                    'depois disso, todos os parceiros giram um lugar por dia. '
                    'Lojas fechadas ficam sempre depois das abertas. Se o '
                    'cliente escolher outra ordem no botão "Ordenar", vale a '
                    'escolha dele. Só funciona com o botão "Ordenar" ligado '
                    '(chave feature_ordenar_lojas).',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  if (_erro != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _erro!,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if (_vencida) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'A data salva já passou: este restaurante não está mais '
                      'fixo no topo (gira com os outros parceiros). Escolha '
                      'uma nova data ou toque em Limpar.',
                      key: Key('em_primeiro_vencida'),
                      style: TextStyle(color: AppColors.error, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: const Key('em_primeiro_loja'),
                    initialValue: _loja,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Restaurante parceiro',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Nenhum (só girar)'),
                      ),
                      for (final p in _parceiros)
                        DropdownMenuItem<String?>(
                          value: p.$1,
                          child: Text(p.$2, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _loja = v),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('em_primeiro_data'),
                    onPressed: _loja == null ? null : _escolherData,
                    icon: const Icon(Icons.event),
                    label: Text(
                      _ate == null
                          ? 'Escolher até que dia'
                          : 'Até ${_dataTexto(_ate!)} (inclusive)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('em_primeiro_salvar'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                          ),
                          onPressed: _gravando ||
                                  _loja == null ||
                                  _ate == null ||
                                  _vencida
                              ? null
                              : () => _gravar(limpar: false),
                          icon: const Icon(Icons.save),
                          label: const Text('Salvar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('em_primeiro_limpar'),
                          onPressed: _gravando
                              ? null
                              : () => _gravar(limpar: true),
                          icon: const Icon(Icons.clear),
                          label: const Text('Limpar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
