// Tempos justos e garantia de pontualidade (05/12/2026, missão nota-90, B15) — painel admin, PT-BR.
//
// Mostra o que o robô mediu por loja, dia e faixa (aceitação, preparação, recolha, total:
// mediana, P80 e nº de entregas), o que cada loja promete agora, as referências públicas
// (editáveis), a % de pedidos no horário nos últimos 7 dias, o estado da garantia (ligada ou
// desligada sozinha e por quê), o custo do mês em tokens e euros, o teto e os pedidos compensados.
//
// Fonte: RPC `admin_tempos_justos_painel()` (só admin). Os dois interruptores e o teto gravam
// pela `admin_update_setting` de sempre (que audita). ATENÇÃO: ligar a garantia faz o servidor
// dar tokens a clientes de pedidos atrasados — o ecrã pede confirmação antes.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../utils/promessa_entrega.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

const _dias = ['Todos os dias', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo'];
const _faixas = {
  'todas': 'O dia todo',
  'manha': 'Manhã',
  'almoco': 'Almoço (12h–15h)',
  'tarde': 'Tarde',
  'jantar': 'Jantar (19h–22h)',
  'noite': 'Noite',
};
const _tipos = {
  'restaurant': 'Restaurantes',
  'supermarket': 'Supermercados',
  'store': 'Lojas',
  'pharmacy': 'Farmácias',
  'festas': 'Festas',
  'beauty': 'Beleza',
};

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String _num(Object? v) => v == null ? '–' : '$v'.replaceAll('.', ',');
String _par(Object? med, Object? p80) => '${_num(med)} / ${_num(p80)}';

/// Por que a garantia está desligada, em português simples (ou null se está ligada).
String? temposJustosMotivoGarantia(Map<String, dynamic> estado) {
  switch (estado['motivo']) {
    case null:
      return null;
    case 'interruptor_desligado':
      return 'O interruptor da garantia está desligado.';
    case 'tempos_justos_desligado':
      return 'Os tempos justos estão desligados: sem promessa gravada não há garantia.';
    case 'faltam_dias_de_dados':
      return 'Desligada sozinha: só há ${_int(estado['dias_dados'])} de ${_int(estado['min_dias'])} dias de dados dos tempos justos.';
    case 'poucos_pedidos':
      return 'Desligada sozinha: só ${_int(estado['pedidos_7d'])} pedidos com promessa nos últimos 7 dias (mínimo ${_int(estado['min_pedidos_7d'])}).';
    case 'abaixo_da_percentagem':
      return 'Desligada sozinha: só ${_num(estado['pct_a_horas'])}% dos pedidos dos últimos 7 dias chegaram no horário (mínimo ${_int(estado['min_pct'])}%).';
    default:
      return 'Desligada: ${estado['motivo']}';
  }
}

/// A frase do custo do mês: "800 tokens (4,00 €) de um teto de 12000 tokens (60,00 €)".
String temposJustosCustoDoMes(Map<String, dynamic> estado) {
  final mes = _int(estado['mes_tokens']);
  final teto = _int(estado['teto_tokens']);
  final fim = estado['teto_atingido'] == true ? ' TETO ATINGIDO: não paga mais neste mês.' : '';
  return '$mes tokens (${eurosDosTokens(mes)}) de um teto de $teto tokens (${eurosDosTokens(teto)}).$fim';
}

/// O estado de um pedido na lista dos compensados, em português simples.
String temposJustosEstadoPedido(Object? estado) {
  switch (estado) {
    case 'pago':
      return 'Pago';
    case 'limite_diario':
      return 'Não pago: o cliente já recebeu hoje';
    case 'teto_mensal':
      return 'Não pago: teto do mês atingido';
    case 'garantia_desligada':
      return 'Não pago: garantia desligada';
    case 'culpa_cliente':
      return 'Não pago: atraso por causa do cliente';
    case 'teste':
      return 'Não pago: pedido de teste';
    case 'demo':
      return 'Não pago: conta de demonstração';
    case 'agendado':
      return 'Não pago: pedido agendado';
    default:
      return 'Não pago ($estado)';
  }
}

class AdminTemposJustosScreen extends StatefulWidget {
  const AdminTemposJustosScreen({super.key, this.carregar, this.gravarDefinicao});

  /// Para testes: troca as chamadas ao servidor.
  final Future<Map<String, dynamic>> Function()? carregar;
  final Future<void> Function(String chave, Object valor)? gravarDefinicao;

  @override
  State<AdminTemposJustosScreen> createState() => _AdminTemposJustosScreenState();
}

class _AdminTemposJustosScreenState extends State<AdminTemposJustosScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final carregar = widget.carregar;
    if (carregar != null) return carregar();
    final r = await Supabase.instance.client.rpc('admin_tempos_justos_painel').timeout(const Duration(seconds: 20));
    return Map<String, dynamic>.from(r as Map);
  }

  void _recarregar() => setState(() => _future = _load());

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _gravar(String chave, Object valor) async {
    try {
      final gravar = widget.gravarDefinicao;
      if (gravar != null) {
        await gravar(chave, valor);
      } else {
        await Supabase.instance.client
            .rpc('admin_update_setting', params: {'p_key': chave, 'p_value': valor}).timeout(const Duration(seconds: 15));
      }
      _recarregar();
    } catch (e) {
      _aviso('Não foi possível salvar: $e');
    }
  }

  Future<void> _mudarGarantia(bool ligar) async {
    if (ligar) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ligar a garantia de pontualidade?'),
          content: const Text(
              'ISSO MEXE EM DINHEIRO. Com a garantia ligada, o servidor dá tokens sozinho ao cliente de cada pedido '
              'entregue com atraso (uma vez por dia por cliente, até o teto do mês).'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ligar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _gravar('feature_garantia_pontualidade', ligar);
  }

  Future<int?> _pedirNumero(String titulo, int atual, {String? ajuda}) async {
    final c = TextEditingController(text: '$atual');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(helperText: ajuda, helperMaxLines: 3),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())), child: const Text('Salvar')),
        ],
      ),
    );
    return v;
  }

  Future<void> _mudarTeto(int atual) async {
    final v = await _pedirNumero('Teto do mês, em tokens', atual, ajuda: '200 tokens = 1 €. 12000 tokens = 60 €.');
    if (v == null || v < 0) return;
    await _gravar('garantia_pontualidade_teto_mensal_tokens', v);
  }

  Future<void> _recalcular() async {
    try {
      await Supabase.instance.client.rpc('tempos_justos_recalcular').timeout(const Duration(seconds: 60));
      _aviso('Tempos recalculados.');
      _recarregar();
    } catch (e) {
      _aviso('Não foi possível recalcular: $e');
    }
  }

  Future<void> _editarReferencia({String? restaurantId, String? tipo, required String nome, int de = 30, int ate = 40}) async {
    final cDe = TextEditingController(text: '$de');
    final cAte = TextEditingController(text: '$ate');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Referência: $nome'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('O tempo que a Glovo ou o Uber Eats mostram para esta loja. A promessa do Bora nunca fica abaixo disto.'),
            const SizedBox(height: Spacing.md),
            TextField(controller: cDe, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'De (minutos)')),
            TextField(controller: cAte, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Até (minutos)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar como conferido')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await Supabase.instance.client.rpc('admin_tempos_justos_referencia_gravar', params: {
        'p_restaurant_id': restaurantId,
        'p_tipo_loja': tipo,
        'p_de_min': int.tryParse(cDe.text.trim()),
        'p_ate_min': int.tryParse(cAte.text.trim()),
        'p_fonte': 'manual',
        'p_conferido': true,
      }).timeout(const Duration(seconds: 15));
      if (r is Map && r['ok'] != true) {
        _aviso(r['error'] == 'minutos_invalidos'
            ? 'Minutos inválidos: o "até" tem de ser maior que o "de" (de 5 a 240).'
            : 'Não foi possível salvar (${r['error']}).');
        return;
      }
      _recarregar();
    } catch (e) {
      _aviso('Não foi possível salvar: $e');
    }
  }

  Future<void> _apagarReferencia(Object? id) async {
    try {
      await Supabase.instance.client
          .rpc('admin_tempos_justos_referencia_apagar', params: {'p_id': id}).timeout(const Duration(seconds: 15));
      _recarregar();
    } catch (e) {
      _aviso('Não foi possível apagar: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Tempos justos e garantia',
        actions: [IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _recarregar)],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || snap.data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Text('Não foi possível carregar. ${snap.error ?? ''}', textAlign: TextAlign.center),
              ),
            );
          }
          return _corpo(snap.data!);
        },
      ),
    );
  }

  List<Map<String, dynamic>> _lista(Object? v) =>
      v is List ? v.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];

  Widget _corpo(Map<String, dynamic> p) {
    final estado = Map<String, dynamic>.from((p['estado'] as Map?) ?? const {});
    final lojas = _lista(p['lojas']);
    final promessas = {for (final x in _lista(p['promessas_agora'])) x['restaurant_id']: x};
    final referencias = _lista(p['referencias']);
    final compensados = _lista(p['compensados']);
    final ultima = p['ultima_corrida'] as Map?;
    final motivo = temposJustosMotivoGarantia(estado);
    final porLoja = <String, List<Map<String, dynamic>>>{};
    for (final l in lojas) {
      porLoja.putIfAbsent('${l['nome']}', () => []).add(l);
    }

    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        _Cartao(
          titulo: 'Interruptores',
          filhos: [
            SwitchListTile(
              key: const Key('tj_interruptor_tempos'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Tempos justos'),
              subtitle: const Text('O cliente vê a promessa em intervalo ("35–45 min · até 13:10"), igual em todas as telas, e ela fica gravada no pedido. Desligado: cada tela mostra o tempo de antes.'),
              value: estado['tempos_justos'] == true,
              onChanged: (v) => _gravar('feature_tempos_justos', v),
            ),
            SwitchListTile(
              key: const Key('tj_interruptor_garantia'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Garantia de pontualidade (mexe em dinheiro)'),
              subtitle: Text('Pedido entregue mais de 15 min depois do fim prometido: ${_int(estado['tokens_por_pedido'])} tokens '
                  '(${eurosDosTokens(_int(estado['tokens_por_pedido']))}) para o cliente, uma vez por dia.'),
              value: estado['interruptor'] == true,
              onChanged: _mudarGarantia,
            ),
          ],
        ),
        _Cartao(
          titulo: 'Estado da garantia',
          filhos: [
            Text(
              motivo ?? 'LIGADA: está pagando os atrasos.',
              key: const Key('tj_estado_garantia'),
              style: TextStyle(fontWeight: FontWeight.w700, color: motivo == null ? AppColors.success : AppColors.error),
            ),
            const SizedBox(height: Spacing.sm),
            Text('Dias de dados dos tempos justos: ${_int(estado['dias_dados'])} (mínimo ${_int(estado['min_dias'])}).'),
            Text('Pedidos no horário nos últimos 7 dias: ${_int(estado['a_horas_7d'])} de ${_int(estado['pedidos_7d'])}'
                '${estado['pct_a_horas'] == null ? '' : ' (${_num(estado['pct_a_horas'])}%)'}. Mínimo para pagar: ${_int(estado['min_pct'])}%.'),
            const SizedBox(height: Spacing.sm),
            Text('Custo deste mês: ${temposJustosCustoDoMes(estado)}', key: const Key('tj_custo_mes')),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _mudarTeto(_int(estado['teto_tokens'])),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Mudar o teto do mês'),
              ),
            ),
            if (_int(p['erros_7d']) > 0)
              Text('Atenção: ${_int(p['erros_7d'])} erro(s) registrados pelo robô nos últimos 7 dias.',
                  style: const TextStyle(color: AppColors.error)),
          ],
        ),
        _Cartao(
          titulo: 'Tempos por loja, dia e faixa',
          filhos: [
            Text(ultima == null
                ? 'O robô ainda não correu. Ele corre sozinho todas as noites.'
                : 'Última corrida do robô: ${_int(ultima['pedidos'])} entregas de ${_int(ultima['lojas'])} lojas.'),
            const Text('Em cada linha: mediana / P80, em minutos. "Recolha" inclui o caminho do entregador até a loja.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _recalcular,
                icon: const Icon(Icons.calculate_outlined, size: 18),
                label: const Text('Recalcular agora'),
              ),
            ),
            for (final e in porLoja.entries)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(_promessaAgora(promessas[e.value.first['restaurant_id']])),
                children: [
                  for (final l in e.value)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${_dias[_int(l['dia_semana']).clamp(0, 7)]} · ${_faixas[l['faixa']] ?? l['faixa']} · ${_int(l['n'])} entregas'),
                      subtitle: Text('Aceitação ${_par(l['aceit_med'], l['aceit_p80'])} · Preparo ${_par(l['prep_med'], l['prep_p80'])} · '
                          'Recolha ${_par(l['recolha_med'], l['recolha_p80'])} · Total ${_par(l['total_med'], l['total_p80'])}'),
                    ),
                ],
              ),
          ],
        ),
        _Cartao(
          titulo: 'Promessa de agora, por loja',
          filhos: [
            const Text('Para um cliente sem morada (sem o tempo de estrada). Lojas sem dados usam a referência.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            for (final x in promessas.values)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${x['nome']}${x['cadeia'] == true ? ' (cadeia)' : ''}'),
                subtitle: Text(_promessaAgora(x)),
                trailing: IconButton(
                  tooltip: 'Referência desta loja',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => _editarReferencia(restaurantId: '${x['restaurant_id']}', nome: '${x['nome']}'),
                ),
              ),
          ],
        ),
        _Cartao(
          titulo: 'Referências (Glovo / Uber Eats)',
          filhos: [
            for (final r in referencias)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(r['tipo_loja'] != null ? 'Tipo: ${_tipos[r['tipo_loja']] ?? r['tipo_loja']}' : '${r['nome']}'),
                subtitle: Text('${_int(r['de_min'])}–${_int(r['ate_min'])} min · fonte: ${r['fonte']} · '
                    '${r['conferido'] == true ? 'conferido' : 'A CONFERIR'} · ${r['atualizado'] ?? ''}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Editar',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _editarReferencia(
                        restaurantId: r['restaurant_id'] as String?,
                        tipo: r['tipo_loja'] as String?,
                        nome: r['tipo_loja'] != null ? (_tipos[r['tipo_loja']] ?? '${r['tipo_loja']}') : '${r['nome']}',
                        de: _int(r['de_min']),
                        ate: _int(r['ate_min']),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Apagar',
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () => _apagarReferencia(r['id']),
                    ),
                  ],
                ),
              ),
          ],
        ),
        _Cartao(
          titulo: 'Pedidos atrasados (compensados ou não)',
          filhos: [
            if (compensados.isEmpty) const Text('Nenhum pedido atrasado avaliado até agora.'),
            for (final c in compensados)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${c['quando']} · ${c['loja'] ?? ''} · ${temposJustosEstadoPedido(c['estado'])}'),
                subtitle: Text('Pedido ${c['order_id']} · ${_num(c['atraso_min'])} min depois do fim prometido'
                    '${_int(c['tokens']) > 0 ? ' · ${_int(c['tokens'])} tokens (${eurosDosTokens(_int(c['tokens']))})' : ''}'),
              ),
          ],
        ),
      ],
    );
  }

  String _promessaAgora(Map<String, dynamic>? x) {
    final pr = x?['promessa'];
    if (pr is! Map) return 'Sem promessa calculada';
    const fontes = {
      'dia_faixa': 'dados deste dia e faixa',
      'faixa': 'dados desta faixa',
      'loja': 'dados da loja inteira',
      'referencia_loja': 'referência da loja',
      'referencia_tipo': 'referência do tipo de loja',
      'omissao': 'conta antiga (sem dados nem referência)',
    };
    return 'Promete agora: ${_int(pr['de_min'])}–${_int(pr['ate_min'])} min (${fontes[pr['fonte']] ?? pr['fonte']})';
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.titulo, required this.filhos});

  final String titulo;
  final List<Widget> filhos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.lg),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: AppColors.shadowCard,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: Spacing.sm),
          ...filhos,
        ],
      ),
    );
  }
}
