// nota-90 B34 (06/12/2026) — painel "Qualquer prato da Guarda" (PT-BR, só o
// Danilo usa).
//
// Quando o cliente pede ao Amigo Bora um prato que nenhuma loja do Bora tem
// (caso da Bruna, cozido à portuguesa, 20/11), o Amigo procura na Guarda o
// restaurante que faz (places-proxy / Google), diz o preço aproximado e abre um
// Favor já preenchido. Aqui o admin:
//   - LIGA/DESLIGA a função (platform_settings.feature_prato_da_cidade, pela
//     RPC admin_update_setting, a mesma da tela Definições) e escolhe quantos
//     restaurantes o Amigo vê (prato_cidade_max_resultados);
//   - EDITA o preço aproximado por nível de preço do Google
//     (prato_cidade_nivel_preco_cents) e os PREÇOS DE REFERÊNCIA de pratos
//     (tabela prato_cidade_referencias, RLS is_admin());
//   - VÊ cada pesquisa do Amigo (tabela prato_cidade_pesquisas) e EXPORTA em CSV.
// Nada disto muda valor cobrado ou pago: o preço aproximado só preenche a
// estimativa do Favor; se o preço real passar do combinado (teto da compra),
// o estafeta pede aprovação ao cliente antes de pagar.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '_admin_rpc_errors.dart';

const String kPratoCidadeChave = 'feature_prato_da_cidade';
const String kPratoCidadeMax = 'prato_cidade_max_resultados';
const String kPratoCidadeNiveis = 'prato_cidade_nivel_preco_cents';

/// Valores de recurso do preço por nível do Google (iguais ao servidor).
const Map<String, int> kPratoCidadeNiveisRecurso = {
  '0': 800,
  '1': 900,
  '2': 1300,
  '3': 2000,
  '4': 3000,
};

/// Rótulo PT-BR de cada nível de preço do Google.
const Map<String, String> kPratoCidadeNiveisRotulo = {
  '0': 'Nível 0 (grátis/muito barato)',
  '1': 'Nível 1 (barato)',
  '2': 'Nível 2 (normal)',
  '3': 'Nível 3 (caro)',
  '4': 'Nível 4 (muito caro)',
};

class PratoReferencia {
  const PratoReferencia({
    required this.id,
    required this.prato,
    required this.precoCents,
    this.restaurante,
    required this.ativo,
  });
  final String id;
  final String prato;
  final int precoCents;
  final String? restaurante;
  final bool ativo;

  factory PratoReferencia.fromMap(Map<String, dynamic> m) => PratoReferencia(
        id: '${m['id'] ?? ''}',
        prato: '${m['prato'] ?? ''}',
        precoCents: (m['preco_cents'] as num?)?.toInt() ?? 0,
        restaurante: (m['restaurante'] as String?)?.trim().isEmpty ?? true
            ? null
            : (m['restaurante'] as String).trim(),
        ativo: m['ativo'] != false,
      );
}

class PratoPesquisa {
  const PratoPesquisa({
    required this.id,
    required this.prato,
    required this.criadoEm,
    required this.restaurantes,
    this.precoCents,
    this.fonte,
  });
  final String id;
  final String prato;
  final String? criadoEm;
  final List<String> restaurantes;
  final int? precoCents;
  final String? fonte;

  factory PratoPesquisa.fromMap(Map<String, dynamic> m) {
    final r = m['resultados'];
    return PratoPesquisa(
      id: '${m['id'] ?? ''}',
      prato: '${m['prato'] ?? ''}',
      criadoEm: m['criado_em']?.toString(),
      restaurantes: [
        if (r is List)
          for (final x in r)
            if (x is Map && '${x['nome'] ?? ''}'.trim().isNotEmpty) '${x['nome']}'.trim(),
      ],
      precoCents: (m['preco_aprox_cents'] as num?)?.toInt(),
      fonte: m['fonte_preco'] as String?,
    );
  }

  /// De onde veio o preço, em PT-BR.
  String get fonteRotulo => switch (fonte) {
        'referencia_loja' => 'referência do restaurante',
        'referencia_prato' => 'referência do prato',
        'nivel_preco' => 'nível de preço do Google',
        'padrao' => 'valor padrão',
        _ => '—',
      };
}

/// Definições da função (o que vem de platform_settings).
class PratoCidadeDefinicoes {
  const PratoCidadeDefinicoes({
    required this.ligado,
    required this.maxResultados,
    required this.niveis,
  });
  final bool ligado;
  final int maxResultados;
  final Map<String, int> niveis;

  static PratoCidadeDefinicoes deLinhas(Map<String, dynamic> m) {
    final niveis = Map<String, int>.of(kPratoCidadeNiveisRecurso);
    final n = m[kPratoCidadeNiveis];
    if (n is Map) {
      for (final k in niveis.keys.toList()) {
        final v = n[k];
        if (v is num && v > 0) niveis[k] = v.toInt();
      }
    }
    final max = m[kPratoCidadeMax];
    return PratoCidadeDefinicoes(
      ligado: m[kPratoCidadeChave] == true || '${m[kPratoCidadeChave]}' == 'true',
      maxResultados: max is num ? max.toInt().clamp(1, 5) : 3,
      niveis: niveis,
    );
  }
}

/// A porta do painel. Em teste troca-se por uma de mentira.
abstract class PratoCidadeApi {
  Future<PratoCidadeDefinicoes> definicoes();
  Future<void> gravarDefinicao(String chave, Object valor);
  Future<List<PratoReferencia>> referencias();
  Future<void> gravarReferencia({
    String? id,
    required String prato,
    required int precoCents,
    String? restaurante,
    required bool ativo,
  });
  Future<List<PratoPesquisa>> pesquisas();
}

class PratoCidadeSupabase implements PratoCidadeApi {
  PratoCidadeSupabase([SupabaseClient? c]) : _c = c;
  final SupabaseClient? _c;
  SupabaseClient get _sb => _c ?? Supabase.instance.client;
  static const _tempo = Duration(seconds: 15);

  @override
  Future<PratoCidadeDefinicoes> definicoes() async {
    final rows = await _sb
        .from('platform_settings')
        .select('key, value')
        .inFilter('key', [kPratoCidadeChave, kPratoCidadeMax, kPratoCidadeNiveis])
        .timeout(_tempo);
    return PratoCidadeDefinicoes.deLinhas(
        {for (final r in rows) '${r['key']}': r['value']});
  }

  @override
  Future<void> gravarDefinicao(String chave, Object valor) async {
    await _sb.rpc('admin_update_setting',
        params: {'p_key': chave, 'p_value': valor}).timeout(_tempo);
  }

  @override
  Future<List<PratoReferencia>> referencias() async {
    final rows = await _sb
        .from('prato_cidade_referencias')
        .select('id, prato, preco_cents, restaurante, ativo')
        .order('prato')
        .limit(500)
        .timeout(_tempo);
    return rows.map(PratoReferencia.fromMap).toList();
  }

  @override
  Future<void> gravarReferencia({
    String? id,
    required String prato,
    required int precoCents,
    String? restaurante,
    required bool ativo,
  }) async {
    final linha = {
      'prato': prato,
      'preco_cents': precoCents,
      'restaurante': restaurante,
      'ativo': ativo,
      'atualizado_em': DateTime.now().toUtc().toIso8601String(),
    };
    // Lê de volta: com a RLS, um gravar sem permissão não dá erro, só muda 0 linhas.
    final r = id == null
        ? await _sb.from('prato_cidade_referencias').insert(linha).select('id').timeout(_tempo)
        : await _sb
            .from('prato_cidade_referencias')
            .update(linha)
            .eq('id', id)
            .select('id')
            .timeout(_tempo);
    if (r.isEmpty) throw Exception('nada foi gravado (sem permissão de admin?)');
  }

  @override
  Future<List<PratoPesquisa>> pesquisas() async {
    final rows = await _sb
        .from('prato_cidade_pesquisas')
        .select('id, prato, resultados, preco_aprox_cents, fonte_preco, criado_em')
        .order('criado_em', ascending: false)
        .limit(300)
        .timeout(_tempo);
    return rows.map(PratoPesquisa.fromMap).toList();
  }
}

/// CSV (separador ';') das pesquisas, para o botão Exportar.
String csvPesquisasPratoCidade(List<PratoPesquisa> ps) {
  final linhas = <String>[
    AdminExportService.linhaCsv(
        ['Quando (Lisboa)', 'Prato', 'Restaurantes encontrados', 'Preço aproximado', 'De onde veio o preço']),
    for (final p in ps)
      AdminExportService.linhaCsv([
        dataHoraLisboa(p.criadoEm),
        p.prato,
        p.restaurantes.join(' / '),
        p.precoCents == null ? '' : eurCents(p.precoCents!),
        p.fonteRotulo,
      ]),
  ];
  return linhas.join('\r\n');
}

/// Lê "14,50" / "14.5" / "14" → cêntimos (null se não for um preço válido).
int? centsDeTexto(String t) {
  final v = double.tryParse(t.trim().replaceAll('€', '').replaceAll(',', '.').trim());
  if (v == null) return null;
  final c = (v * 100).round();
  return c >= 50 && c <= 20000 ? c : null;
}

class AdminPratoCidadeScreen extends StatefulWidget {
  const AdminPratoCidadeScreen({super.key, this.api, this.exportar});

  /// Só para testes: troca o servidor por uma porta de mentira.
  final PratoCidadeApi? api;

  /// Só para testes: recebe o CSV em vez de descarregar.
  final Future<void> Function(String csv)? exportar;

  @override
  State<AdminPratoCidadeScreen> createState() => _AdminPratoCidadeScreenState();
}

class _AdminPratoCidadeScreenState extends State<AdminPratoCidadeScreen> {
  late final PratoCidadeApi _api = widget.api ?? PratoCidadeSupabase();
  PratoCidadeDefinicoes? _def;
  List<PratoReferencia> _refs = const [];
  List<PratoPesquisa> _pesq = const [];
  bool _carregando = true;
  bool _aGravar = false;
  String? _erro;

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
      final def = await _api.definicoes();
      // As tabelas só existem depois da migração do bloco: sem elas, listas vazias.
      List<PratoReferencia> refs = const [];
      List<PratoPesquisa> pesq = const [];
      String? aviso;
      try {
        refs = await _api.referencias();
        pesq = await _api.pesquisas();
      } catch (e) {
        aviso = 'As tabelas ainda não existem no banco (migração do B34 por aplicar): ${humanizeAdminRpcError(e)}';
      }
      if (!mounted) return;
      setState(() {
        _def = def;
        _refs = refs;
        _pesq = pesq;
        _erro = aviso;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar: ${humanizeAdminRpcError(e)}';
        _carregando = false;
      });
    }
  }

  void _snack(String t, {bool erro = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), backgroundColor: erro ? AppColors.error : null));
  }

  Future<void> _gravarDef(String chave, Object valor, String ok) async {
    if (_aGravar) return;
    setState(() => _aGravar = true);
    try {
      await _api.gravarDefinicao(chave, valor);
      if (!mounted) return;
      _snack(ok);
      await _carregar();
    } catch (e) {
      if (mounted) _snack('Não deu para gravar: ${humanizeAdminRpcError(e)}', erro: true);
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _editarNiveis() async {
    final def = _def;
    if (def == null) return;
    final ctrls = {
      for (final k in kPratoCidadeNiveisRecurso.keys)
        k: TextEditingController(text: (def.niveis[k]! / 100).toStringAsFixed(2).replaceAll('.', ',')),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Preço aproximado por nível do Google'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                  'Usado só quando o prato não tem preço de referência. Em euros, entre 0,50 e 200,00.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              for (final e in ctrls.entries)
                TextField(
                  key: Key('prato-nivel-${e.key}'),
                  controller: e.value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: kPratoCidadeNiveisRotulo[e.key], suffixText: '€'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok != true) return;
    final novo = <String, int>{};
    for (final e in ctrls.entries) {
      final c = centsDeTexto(e.value.text);
      if (c == null) {
        _snack('${kPratoCidadeNiveisRotulo[e.key]}: use um valor entre 0,50 € e 200,00 €.', erro: true);
        return;
      }
      novo[e.key] = c;
    }
    await _gravarDef(kPratoCidadeNiveis, novo, 'Preços por nível salvos.');
  }

  Future<void> _editarReferencia([PratoReferencia? r]) async {
    final prato = TextEditingController(text: r?.prato ?? '');
    final preco = TextEditingController(
        text: r == null ? '' : (r.precoCents / 100).toStringAsFixed(2).replaceAll('.', ','));
    final rest = TextEditingController(text: r?.restaurante ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r == null ? 'Novo preço de referência' : 'Editar preço de referência'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                key: const Key('prato-ref-prato'),
                controller: prato,
                decoration: const InputDecoration(labelText: 'Prato (ex.: cozido à portuguesa)')),
            TextField(
                key: const Key('prato-ref-preco'),
                controller: preco,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Preço aproximado', suffixText: '€')),
            TextField(
                key: const Key('prato-ref-restaurante'),
                controller: rest,
                decoration: const InputDecoration(
                    labelText: 'Restaurante (opcional; vazio = vale para qualquer um)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              key: const Key('prato-ref-salvar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (ok != true) return;
    final p = prato.text.trim();
    final c = centsDeTexto(preco.text);
    if (p.length < 3 || p.length > 60) {
      _snack('Escreva o nome do prato (3 a 60 letras).', erro: true);
      return;
    }
    if (c == null) {
      _snack('Use um preço entre 0,50 € e 200,00 €.', erro: true);
      return;
    }
    await _gravarRef(() => _api.gravarReferencia(
          id: r?.id,
          prato: p,
          precoCents: c,
          restaurante: rest.text.trim().isEmpty ? null : rest.text.trim(),
          ativo: r?.ativo ?? true,
        ));
  }

  Future<void> _gravarRef(Future<void> Function() f) async {
    if (_aGravar) return;
    setState(() => _aGravar = true);
    try {
      await f();
      if (!mounted) return;
      _snack('Preço de referência salvo.');
      await _carregar();
    } catch (e) {
      if (mounted) _snack('Não deu para gravar: ${humanizeAdminRpcError(e)}', erro: true);
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _exportar() async {
    final csv = csvPesquisasPratoCidade(_pesq);
    final f = widget.exportar;
    if (f != null) {
      await f(csv);
      return;
    }
    await AdminExportService.instance
        .exportCsvText(filename: 'prato_da_cidade_pesquisas.csv', csv: csv);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Qualquer prato da Guarda')),
      body: _corpo(),
    );
  }

  Widget _corpo() {
    if (_carregando) return const Center(child: CircularProgressIndicator());
    final def = _def;
    if (def == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_erro ?? 'Sem dados.', textAlign: TextAlign.center),
            TextButton(onPressed: _carregar, child: const Text('Tentar de novo')),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text(
                  'Quando o cliente pede ao Amigo Bora um prato que nenhuma loja do Bora tem '
                  '(ex.: cozido à portuguesa), o Amigo procura na Guarda o restaurante que faz, '
                  'diz o preço aproximado e abre um Favor já preenchido. O entregador vai buscar, '
                  'paga no balcão e, se o preço real passar do combinado (teto da compra), pede aprovação '
                  'ao cliente no app antes de pagar. Dentro do teto paga sem pedir. '
                  'Não muda nenhum valor cobrado ou pago.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                SwitchListTile(
                  key: const Key('prato-cidade-ligado'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(def.ligado ? 'Ligado' : 'Desligado',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('Desligado: o Amigo oferece o Favor normal, como antes.'),
                  value: def.ligado,
                  activeThumbColor: AppColors.primary,
                  onChanged: _aGravar
                      ? null
                      : (v) => _gravarDef(kPratoCidadeChave, v,
                          v ? 'Ligado: o Amigo já procura o prato na cidade.' : 'Desligado.'),
                ),
                Row(children: [
                  const Expanded(child: Text('Restaurantes que o Amigo vê por pesquisa')),
                  DropdownButton<int>(
                    key: const Key('prato-cidade-max'),
                    value: def.maxResultados,
                    items: [for (var i = 1; i <= 5; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                    onChanged: _aGravar
                        ? null
                        : (v) => v == null ? null : _gravarDef(kPratoCidadeMax, v, 'Salvo.'),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(
                  'Preço por nível do Google: '
                  '${kPratoCidadeNiveisRecurso.keys.map((k) => '$k = ${eurCents(def.niveis[k]!)}').join(' · ')}',
                  style: const TextStyle(fontSize: 13),
                ),
                TextButton.icon(
                  key: const Key('prato-cidade-niveis'),
                  onPressed: _aGravar ? null : _editarNiveis,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar preços por nível'),
                ),
              ]),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.phone_disabled_outlined),
              title: Text('Ligação automática ao restaurante: fora'),
              subtitle: Text(
                  'O atendente de voz da VPS só atende ligações; não liga para fora, e a VPS não '
                  'tem folga para isso. O entregador vê o preço real no balcão e, se passar do '
                  'combinado (teto da compra), pede aprovação ao cliente no app.'),
            ),
          ),
          if (_erro != null)
            Card(
              color: AppColors.warning.withValues(alpha: 0.12),
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_erro!)),
            ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text('Preços de referência (${_refs.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            TextButton.icon(
              key: const Key('prato-ref-novo'),
              onPressed: _aGravar ? null : () => _editarReferencia(),
              icon: const Icon(Icons.add),
              label: const Text('Adicionar'),
            ),
          ]),
          if (_refs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Nenhum preço de referência. Sem eles vale o preço por nível do Google.',
                  style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final r in _refs)
            Card(
              key: Key('prato-ref-${r.id}'),
              child: ListTile(
                title: Text(r.prato),
                subtitle: Text('${eurCents(r.precoCents)} · ${r.restaurante ?? 'qualquer restaurante'}'
                    ' · ${r.ativo ? 'ativo' : 'desligado'}'),
                onTap: _aGravar ? null : () => _editarReferencia(r),
                trailing: Switch(
                  value: r.ativo,
                  activeThumbColor: AppColors.primary,
                  onChanged: _aGravar
                      ? null
                      : (v) => _gravarRef(() => _api.gravarReferencia(
                            id: r.id,
                            prato: r.prato,
                            precoCents: r.precoCents,
                            restaurante: r.restaurante,
                            ativo: v,
                          )),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text('Pesquisas do Amigo (${_pesq.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            TextButton.icon(
              key: const Key('prato-cidade-exportar'),
              onPressed: _pesq.isEmpty ? null : _exportar,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Exportar CSV'),
            ),
          ]),
          if (_pesq.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Nenhuma pesquisa ainda.', style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final p in _pesq)
            Card(
              key: Key('prato-pesquisa-${p.id}'),
              child: ListTile(
                leading: const Icon(Icons.restaurant_outlined),
                title: Text(p.prato),
                subtitle: Text(
                  '${dataHoraLisboa(p.criadoEm)} · '
                  '${p.restaurantes.isEmpty ? 'nenhum restaurante encontrado' : p.restaurantes.join(' / ')}'
                  '${p.precoCents == null ? '' : ' · ~${eurCents(p.precoCents!)} (${p.fonteRotulo})'}',
                ),
              ),
            ),
        ],
      ),
    );
  }
}
