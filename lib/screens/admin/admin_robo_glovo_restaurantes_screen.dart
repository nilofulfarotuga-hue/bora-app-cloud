import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/auth_admin_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Robô Glovo dos restaurantes (PT-BR) — missão robo-glovo-mcdonalds-2026-12-01.
///
/// Toda segunda-feira à tarde (Lisboa; até 21/12 era 06:30, com a loja fechada) o servidor lê a loja do
/// restaurante no Glovo (McDonald's e Burger King da Guarda) e deixa o catálogo do Bora igual: preço de
/// balcão pela regra única de 21/12 (função do servidor `robo_precos_aplicar`; só sobe, nunca baixa),
/// produto que saiu do Glovo fica escondido, e produto novo só entra
/// se existir no balcão (nome no site oficial da marca). O que não entra sozinho fica em
/// "Por confirmar", com os botões Aprovar e Ignorar.
///
/// Serve também para Burger King e KFC: basta uma linha nova em `robo_glovo_rest_config`.
/// Fonte: RPCs `admin_robo_glovo_rest_estado`, `_ligar`, `_agora` e `_decidir`.
class AdminRoboGlovoRestaurantesScreen extends StatefulWidget {
  const AdminRoboGlovoRestaurantesScreen({super.key, this.carregar});

  /// Para testes: substitui a leitura do servidor.
  final Future<Map<String, dynamic>> Function()? carregar;

  @override
  State<AdminRoboGlovoRestaurantesScreen> createState() => _AdminRoboGlovoRestaurantesScreenState();
}

class _AdminRoboGlovoRestaurantesScreenState extends State<AdminRoboGlovoRestaurantesScreen> {
  late Future<Map<String, dynamic>> _future = _load();
  bool _ocupado = false;
  String? _loja;

  Future<Map<String, dynamic>> _load() async {
    if (widget.carregar != null) return widget.carregar!();
    final res = await Supabase.instance.client.rpc('admin_robo_glovo_rest_estado');
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {};
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  void _aviso(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _rpc(String nome, Map<String, dynamic> params, String ok) async {
    setState(() => _ocupado = true);
    try {
      await Supabase.instance.client.rpc(nome, params: params);
      _aviso(ok);
    } catch (e) {
      _aviso('Erro: $e');
    }
    if (mounted) setState(() => _ocupado = false);
    await _refresh();
  }

  Future<void> _aprovar(Map<String, dynamic> p, List<String> categorias) async {
    String? cat = p['categoria'] as String?;
    final escolhida = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Aprovar "${p['nome']}"?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ao aprovar você confirma que este produto existe no balcão do restaurante. '
                'Ele entra no catálogo com a foto do Glovo e o preço de balcão.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButton<String>(
                key: const Key('robo_rest_categoria'),
                isExpanded: true,
                value: categorias.contains(cat) ? cat : null,
                hint: const Text('Escolha a categoria'),
                items: [for (final c in categorias) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setD(() => cat = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: cat == null ? null : () => Navigator.pop(ctx, cat),
              child: const Text('Aprovar'),
            ),
          ],
        ),
      ),
    );
    if (escolhida == null) return;
    await _rpc('admin_robo_glovo_rest_decidir', {'p_id': p['id'], 'p_aprovar': true, 'p_categoria': escolhida},
        'Aprovado. O produto entra no catálogo em alguns segundos.');
  }

  @override
  Widget build(BuildContext context) {
    if (widget.carregar == null && !AuthAdminService.isAdmin()) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        appBar: BoraScreenAppBar(title: 'Robô Glovo — Restaurantes'),
        body: Center(child: Text('Acesso negado.')),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Robô Glovo — Restaurantes',
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh)],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(padding: const EdgeInsets.all(12), children: [
                Text('Erro ao carregar (admin_robo_glovo_rest_estado): ${snap.error}'),
              ]);
            }
            final d = snap.data ?? const {};
            List<Map<String, dynamic>> lista(String k) => (d[k] is List)
                ? [for (final e in d[k] as List) Map<String, dynamic>.from(e as Map)]
                : const <Map<String, dynamic>>[];
            final lojas = lista('lojas');
            if (lojas.isEmpty) {
              return ListView(padding: const EdgeInsets.all(12), children: const [
                Text('Nenhum restaurante com robô configurado.'),
              ]);
            }
            final loja = lojas.firstWhere((l) => l['loja'] == _loja, orElse: () => lojas.first);
            final id = '${loja['loja']}';
            final ligado = loja['ligado'] == true;
            final categorias = (loja['categorias'] is List)
                ? [for (final c in loja['categorias'] as List) '$c']
                : const <String>[];
            final corridas = lista('corridas').where((c) => c['loja'] == id).toList();
            final pendentes = lista('por_confirmar').where((c) => c['loja'] == id).toList();
            final aCorrer = corridas.any((c) => c['estado'] == 'em_curso');
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (lojas.length > 1)
                  DropdownButton<String>(
                    value: id,
                    items: [
                      for (final l in lojas) DropdownMenuItem(value: '${l['loja']}', child: Text('${l['nome']}')),
                    ],
                    onChanged: (v) => setState(() => _loja = v),
                  ),
                Text(
                  'Toda segunda-feira às ${loja['agenda_hora'] ?? 15}:30 (hora de Lisboa, com a loja aberta) o servidor lê a loja '
                  'do ${loja['nome']} no Glovo (${loja['glovo_slug']}) e deixa o catálogo do Bora igual. Preço de balcão = o maior '
                  'valor que, com os 15%, não passa o preço do Glovo (o preço só sobe, nunca baixa; subida acima de 50% fica '
                  'por confirmar em Robôs de preços). '
                  'Produto que saiu do Glovo fica escondido. Produto novo só entra se existir no balcão '
                  '(nome no site oficial ${loja['site_base'] ?? ''}); senão fica em "Por confirmar". '
                  'Preço mudado à mão no painel não é trocado. No fim chega um resumo no Telegram.',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Lista oficial do balcão: ${loja['balcao_nomes'] ?? 0} nomes, atualizada em '
                  '${dataHoraLisboa(loja['balcao_visto_em'])}. (O site oficial recusa o servidor; a lista '
                  'guarda a última leitura boa e cresce com cada Aprovar.)',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
                  child: SwitchListTile(
                    key: const Key('robo_rest_ligado'),
                    title: Text(ligado ? 'Robô ligado' : 'Robô desligado'),
                    subtitle: Text(ligado
                        ? 'Lê o Glovo uma vez por semana (segunda à tarde).'
                        : 'Não lê o Glovo. O catálogo fica como está.'),
                    value: ligado,
                    onChanged: _ocupado
                        ? null
                        : (v) => _rpc('admin_robo_glovo_rest_ligar', {'p_loja': id, 'p_ligado': v},
                            v ? 'Robô ligado.' : 'Robô desligado: não lê mais o Glovo até ligar de novo.'),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const Key('robo_rest_agora'),
                  onPressed: (_ocupado || !ligado || aCorrer)
                      ? null
                      : () => _rpc('admin_robo_glovo_rest_agora', {'p_loja': id},
                          'Leitura começou. Leva uns 2 minutos; puxe para atualizar.'),
                  icon: const Icon(Icons.sync),
                  label: Text(aCorrer ? 'Lendo o Glovo…' : 'Atualizar agora'),
                ),
                const SizedBox(height: 16),
                Text('Por confirmar (${pendentes.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (pendentes.isEmpty)
                  const Text('Nada à espera de decisão.', style: TextStyle(fontSize: 13)),
                for (final p in pendentes)
                  RoboRestPorConfirmarCard(
                    item: p,
                    ocupado: _ocupado,
                    onAprovar: () => _aprovar(p, categorias),
                    onIgnorar: () => _rpc('admin_robo_glovo_rest_decidir', {'p_id': p['id'], 'p_aprovar': false},
                        'Ignorado. O robô não volta a propor este produto.'),
                  ),
                const SizedBox(height: 16),
                Text(corridas.isEmpty ? 'Ainda não houve leituras.' : 'Últimas leituras',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final c in corridas) RoboRestCorridaCard(corrida: c, nomeLoja: '${loja['nome']}'),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Um produto do Glovo que não entrou sozinho: motivo, preços e os botões Aprovar / Ignorar.
class RoboRestPorConfirmarCard extends StatelessWidget {
  const RoboRestPorConfirmarCard({
    super.key,
    required this.item,
    required this.ocupado,
    required this.onAprovar,
    required this.onIgnorar,
  });
  final Map<String, dynamic> item;
  final bool ocupado;
  final VoidCallback onAprovar;
  final VoidCallback onIgnorar;

  @override
  Widget build(BuildContext context) {
    final p = item;
    String eur(Object? v) => v == null ? '—' : '€ ${(v as num).toStringAsFixed(2).replaceAll('.', ',')}';
    final falhou = p['estado'] == 'falhou';
    final aprovado = p['estado'] == 'aprovado';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
        side: BorderSide(color: falhou ? AppColors.error : Colors.orange),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (p['img'] != null)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    child: Image.network('${p['img']}', width: 48, height: 48, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(width: 48, height: 48)),
                  ),
                ),
              Expanded(
                child: Text('${p['nome']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              'Glovo ${eur(p['preco_glovo'])} → balcão ${eur(p['preco_bora'])} · secção ${p['seccao'] ?? '—'}'
              '${p['categoria'] != null ? ' · categoria ${p['categoria']}' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            Text('Motivo: ${p['motivo']}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            if (falhou && p['nota'] != null)
              Text('Falhou ao entrar: ${p['nota']}', style: const TextStyle(fontSize: 12, color: AppColors.error)),
            if (aprovado) const Text('Aprovado: entrando no catálogo…', style: TextStyle(fontSize: 12)),
            Text('Visto no Glovo em ${dataHoraLisboa(p['visto_em'])}',
                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            if (!aprovado)
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  key: Key('robo_rest_ignorar_${p['id']}'),
                  onPressed: ocupado ? null : onIgnorar,
                  child: const Text('Ignorar'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: Key('robo_rest_aprovar_${p['id']}'),
                  onPressed: ocupado ? null : onAprovar,
                  child: const Text('Aprovar'),
                ),
              ]),
          ],
        ),
      ),
    );
  }
}

/// Uma leitura do robô: estado, contagens e o que mudou.
class RoboRestCorridaCard extends StatelessWidget {
  const RoboRestCorridaCard({super.key, required this.corrida, required this.nomeLoja});
  final Map<String, dynamic> corrida;
  final String nomeLoja;

  @override
  Widget build(BuildContext context) {
    final c = corrida;
    final estado = '${c['estado']}';
    final (rotulo, cor, icone) = switch (estado) {
      'ok' => ('Concluída', AppColors.success, Icons.check_circle_outline),
      'em_curso' => ('Em andamento', Colors.blue, Icons.sync),
      'abortada' => ('Não aplicada (leitura incompleta)', Colors.orange, Icons.warning_amber),
      _ => ('Erro', AppColors.error, Icons.error_outline),
    };
    final ex = (c['exemplos'] is Map) ? Map<String, dynamic>.from(c['exemplos'] as Map) : const <String, dynamic>{};
    List<Map<String, dynamic>> lista(String k) =>
        (ex[k] is List) ? [for (final e in ex[k] as List) if (e is Map) Map<String, dynamic>.from(e)] : const [];
    List<String> nomes(String k) => (ex[k] is List) ? [for (final e in ex[k] as List) if (e is String) e] : const [];
    String n(Object? v) => v == null ? '—' : '$v';
    String eur(Object? v) => v is num ? '€ ${v.toStringAsFixed(2).replaceAll('.', ',')}' : '€ ${n(v)}';
    final site = (ex['site'] is Map) ? Map<String, dynamic>.from(ex['site'] as Map) : const <String, dynamic>{};
    final fotos = (ex['fotos'] is Map) ? Map<String, dynamic>.from(ex['fotos'] as Map) : const <String, dynamic>{};
    final linhas = <String>[
      if (estado == 'em_curso') 'Fase: ${n(c['fase'])}',
      if (estado != 'em_curso')
        'Produtos no Glovo ${n(c['lidos'])} · conhecidos ${n(c['conhecidos'])} (${n(c['cobertura'])}% encontrados) · '
            '${n(c['pedidos_glovo'])} pedidos ao Glovo',
      if (estado == 'ok')
        'Entraram ${n(c['novos'])} · saíram ${n(c['esgotou'])} · voltaram ${n(c['voltou'])} · '
            'preços subidos ${n(c['mudou_preco'])} · mais baratos no Glovo (não baixei) ${lista('nao_baixou').length} · '
            'por confirmar ${lista('por_confirmar').length} · mudados à mão (não mexi) ${n(c['mao'])} · '
            'saltos suspeitos ${n(c['suspeitos'])}',
      if (fotos.isNotEmpty) 'Fotos copiadas para o Storage: ${n(fotos['copiadas'])}',
      if (site['nota'] != null) 'Site oficial: ${site['nota']} (usada a lista guardada)',
      if (c['erro'] != null) 'Nota: ${c['erro']}',
    ];
    const s = TextStyle(fontSize: 12);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
        side: BorderSide(color: cor),
      ),
      child: ExpansionTile(
        leading: Icon(icone, color: cor),
        title: Text('$nomeLoja · ${dataHoraLisboa(c['iniciada_em'])}'),
        subtitle: Text(
          '$rotulo · ${c['origem'] == 'manual' ? 'pedida no painel' : 'semanal'}\n${linhas.join('\n')}',
          style: s,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in lista('novos'))
                  Text('Entrou: ${p['nome']} — ${eur(p['preco'])} (${p['categoria']})', style: s),
                for (final p in lista('esgotados')) Text('Saiu: ${p['nome']} (${p['porque']})', style: s),
                for (final p in lista('voltaram')) Text('Voltou à venda: ${p['nome']}', style: s),
                for (final p in lista('precos'))
                  Text('Preço subiu: ${p['nome']} — ${eur(p['de'])} → ${eur(p['para'])}', style: s),
                for (final p in lista('nao_baixou'))
                  Text('Mais barato no Glovo, não baixei: ${p['nome']} — fica ${eur(p['base'])} (daria ${eur(p['daria'])})',
                      style: s),
                for (final p in lista('suspeitos'))
                  Text('Salto suspeito (não aplicado): ${p['nome']} — ${eur(p['base'])} → ${eur(p['daria'])}',
                      style: const TextStyle(fontSize: 12, color: Colors.orange)),
                for (final p in lista('por_confirmar')) Text('Por confirmar: ${p['nome']} — ${p['motivo']}', style: s),
                for (final nome in nomes('combos')) Text('Combo/promoção só de internet (não entra): $nome', style: s),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
