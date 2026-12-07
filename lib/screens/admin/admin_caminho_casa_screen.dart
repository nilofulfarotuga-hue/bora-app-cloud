// PAINEL ADMIN (PT-BR) — A caminho de casa do estafeta (nota-90 B25, 06/12/2026).
// O entregador marca para onde vai (casa ou outro lugar) e, enquanto o modo dura, o despacho
// oferece PRIMEIRO a ele os pedidos que o levam nesse sentido. É só preferência na ordem: ninguém
// deixa de receber pedidos e nenhum pedido fica parado. Aqui o admin:
//   · VÊ quem usou, quando, para onde, quanto tempo e quantos pedidos pegou nessa janela;
//   · LIGA/DESLIGA (platform_settings.feature_caminho_casa, nasce desligado);
//   · CONFIGURA vezes por dia (2), duração em minutos (90), avanço mínimo em km (1) e desvio
//     máximo em km (3);
//   · EXPORTA as ativações em CSV (planilha) para a área de transferência.
// RPCs: admin_caminho_casa_painel / admin_caminho_casa_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b25_parte1_caminho_casa.sql). Horas em Lisboa.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// Como cada ativação terminou, em PT-BR.
const Map<String, String> kFimCaminhoCasa = {
  'ativo': 'ainda ligado',
  'expirou': 'acabou o tempo',
  'estafeta': 'desligado pelo entregador',
  'terminado': 'terminado',
};

String fimCaminhoCasa(String? f) => kFimCaminhoCasa[f] ?? (f ?? '—');

/// Recusas do admin_caminho_casa_configurar, em PT-BR (o admin nunca vê o código cru).
const Map<String, String> kErroCaminhoCasa = {
  'unauthorized': 'sessão expirada, entre de novo',
  'forbidden': 'só administradores podem mudar isto',
  'vezes_fora_de_1_a_5': 'vezes por dia tem de ser de 1 a 5',
  'validade_fora_de_15_a_240': 'a duração tem de ser de 15 a 240 minutos',
  'avanco_fora_de_0_2_a_10': 'o avanço mínimo tem de ser de 0,2 a 10 km',
  'desvio_fora_de_0_5_a_15': 'o desvio máximo tem de ser de 0,5 a 15 km',
};

String erroCaminhoCasa(Object? e) => kErroCaminhoCasa[e] ?? 'erro desconhecido (${e ?? '—'})';

/// CSV (planilha) das ativações, separador ';' (o Excel em português abre direto).
String csvCaminhoCasa(List<Map<String, dynamic>> ultimas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('quando_lisboa;estafeta;destino;minutos;fim;pedidos_na_janela\n');
  for (final u in ultimas) {
    b.writeln([
      c(u['quando']), c(u['estafeta']), c(u['destino']), c(u['minutos']),
      c(fimCaminhoCasa(u['fim'] as String?)), c(u['pedidos']),
    ].join(';'));
  }
  return b.toString();
}

/// Um campo numérico editável do painel (chave do RPC, título, limites).
class _CampoNumero {
  const _CampoNumero(this.chave, this.param, this.titulo, this.ajuda, this.min, this.max, {this.inteiro = true});
  final String chave;
  final String param;
  final String titulo;
  final String ajuda;
  final num min;
  final num max;
  final bool inteiro;
}

const List<_CampoNumero> _campos = [
  _CampoNumero('vezes_dia', 'p_vezes_dia', 'Vezes por dia', 'Quantas vezes por dia (hora de Lisboa) o entregador pode ligar (1 a 5).', 1, 5),
  _CampoNumero('validade_min', 'p_validade_min', 'Duração (minutos)', 'Quanto tempo o modo fica ligado (15 a 240 min).', 15, 240),
  _CampoNumero('avanco_min_km', 'p_avanco_min_km', 'Avanço mínimo (km)',
      'Quanto a entrega tem de aproximar o entregador do destino, em linha reta (0,2 a 10 km).', 0.2, 10, inteiro: false),
  _CampoNumero('desvio_max_km', 'p_desvio_max_km', 'Desvio máximo (km)',
      'Quanto a mais ele pode andar (coleta + entrega) face a ir direto para o destino (0,5 a 15 km).', 0.5, 15,
      inteiro: false),
];

class AdminCaminhoCasaScreen extends StatefulWidget {
  const AdminCaminhoCasaScreen({super.key, this.ler, this.configurar});

  /// Para testes: lê o painel sem servidor.
  final Future<Object?> Function(int dias)? ler;

  /// Para testes: grava sem servidor (parâmetros do RPC admin_caminho_casa_configurar).
  final Future<Object?> Function(Map<String, dynamic> params)? configurar;

  @override
  State<AdminCaminhoCasaScreen> createState() => _AdminCaminhoCasaScreenState();
}

class _AdminCaminhoCasaScreenState extends State<AdminCaminhoCasaScreen> {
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
      Supabase.instance.client.rpc('admin_caminho_casa_painel', params: {'p_dias': dias});

  Future<Object?> _gravarServidor(Map<String, dynamic> params) =>
      Supabase.instance.client.rpc('admin_caminho_casa_configurar', params: params);

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await (widget.ler ?? _lerServidor)(_dias);
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração "A caminho de casa" já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar(Map<String, dynamic> params) async {
    try {
      final r = await (widget.configurar ?? _gravarServidor)(params);
      if (r is Map && r['ok'] == false) {
        _aviso('Não foi salvo: ${erroCaminhoCasa(r['error'])}');
        return;
      }
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar: $e');
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  List<Map<String, dynamic>> _lista(String chave) => [
        for (final x in (_r[chave] is List ? _r[chave] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Future<void> _editar(_CampoNumero c) async {
    // O diálogo é dono do controlador (fechá-lo com animação não usa um controlador já descartado).
    final v = await showDialog<num>(
      context: context,
      builder: (_) => _DialogoNumero(campo: c, inicial: '${_r[c.chave] ?? ''}'),
    );
    if (v == null || !mounted) return;
    if (v < c.min || v > c.max || (c.inteiro && v != v.roundToDouble())) {
      _aviso('Use um número entre ${c.min} e ${c.max}${c.inteiro ? ' (sem casas decimais)' : ''}.');
      return;
    }
    await _configurar({c.param: c.inteiro ? v.toInt() : v});
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvCaminhoCasa(_lista('ultimas'))));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final totais = _r['totais'] is Map ? Map<String, dynamic>.from(_r['totais'] as Map) : const {};
    final ultimas = _lista('ultimas');
    return Scaffold(
      appBar: AppBar(
        title: const Text('A caminho de casa (estafeta)'),
        actions: [
          IconButton(
              key: const Key('admin_caminho_casa_exportar'),
              tooltip: 'Exportar CSV',
              onPressed: _carregando ? null : _exportar,
              icon: const Icon(Icons.download_outlined)),
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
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
                            'O entregador escreve para onde vai (casa ou outro lugar). Enquanto o modo dura, '
                            'o despacho (quem recebe a oferta de cada pedido) coloca-o PRIMEIRO nos pedidos que '
                            'o levam nesse sentido. Só muda a ordem: ele continua recebendo os outros pedidos e '
                            'nenhum pedido fica sem entregador por causa disto. Pedido da mesma loja que ele já '
                            'leva continua na frente de tudo. Não muda preços nem ganhos.',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_caminho_casa_interruptor'),
                        title: const Text('A caminho de casa ligado'),
                        subtitle: const Text(
                            'Interruptor feature_caminho_casa. Desligado = o atalho some da app do entregador e o despacho ignora os destinos.'),
                        value: ligado,
                        onChanged: (v) => _configurar({'p_ligado': v}),
                      ),
                      for (final c in _campos)
                        ListTile(
                          key: Key('admin_caminho_casa_${c.chave}'),
                          title: Text('${c.titulo}: ${_r[c.chave] ?? '—'}'),
                          subtitle: Text(c.ajuda),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _editar(c),
                        ),
                      const Divider(),
                      Text('Ligados agora: ${_r['ativos_agora'] ?? 0}',
                          key: const Key('admin_caminho_casa_ativos'),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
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
                        'Ativações: ${totais['ativacoes'] ?? 0} · entregadores: ${totais['estafetas'] ?? 0} · '
                        'pedidos pegos durante o modo: ${totais['pedidos_na_janela'] ?? 0}',
                        key: const Key('admin_caminho_casa_totais'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const Text(
                        'Conta os pedidos criados durante o modo que estão com o entregador agora '
                        '(não entram pedidos criados antes e aceitos durante o modo).',
                        key: Key('admin_caminho_casa_totais_nota'),
                        style: TextStyle(fontSize: 12),
                      ),
                      const Divider(),
                      const Text('Últimas ativações (hora de Lisboa)', style: TextStyle(fontWeight: FontWeight.w800)),
                      for (final u in ultimas)
                        ListTile(
                          dense: true,
                          title: Text('${u['quando'] ?? ''} · ${u['estafeta'] ?? '—'}'),
                          subtitle: Text('${u['destino'] ?? ''} · ${u['minutos'] ?? 0} min · '
                              '${fimCaminhoCasa(u['fim'] as String?)} · ${u['pedidos'] ?? 0} pedido(s)'),
                        ),
                      if (ultimas.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Ninguém ligou "A caminho de casa" neste período.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _DialogoNumero extends StatefulWidget {
  const _DialogoNumero({required this.campo, required this.inicial});
  final _CampoNumero campo;
  final String inicial;

  @override
  State<_DialogoNumero> createState() => _DialogoNumeroState();
}

class _DialogoNumeroState extends State<_DialogoNumero> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.campo;
    return AlertDialog(
      title: Text(c.titulo),
      content: TextField(
        key: Key('admin_caminho_casa_campo_${c.chave}'),
        controller: _ctrl,
        keyboardType: TextInputType.numberWithOptions(decimal: !c.inteiro),
        decoration: InputDecoration(helperText: c.ajuda, helperMaxLines: 3),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        TextButton(
          key: const Key('admin_caminho_casa_salvar'),
          onPressed: () => Navigator.of(context).pop(num.tryParse(_ctrl.text.trim().replaceAll(',', '.'))),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
