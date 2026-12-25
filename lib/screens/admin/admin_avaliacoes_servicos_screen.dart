import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// As horas do lembrete e do fecho automático, por categoria. Todas moram em
/// `platform_settings` e são lidas pelas tarefas agendadas do servidor.
const kHorasFechoServicos = <(String, String)>[
  ('carwash_confirm_reminder_hours', 'Lavagem: lembrar o cliente'),
  ('carwash_auto_confirm_hours', 'Lavagem: fechar sozinha'),
  ('cleaning_confirm_reminder_hours', 'Limpeza: lembrar o cliente'),
  ('cleaning_auto_confirm_hours', 'Limpeza: fechar sozinha'),
  ('casa_lembrete_confirmar_horas', 'Casa: lembrar o cliente'),
  ('casa_auto_confirm_hours', 'Casa: fechar sozinha'),
];

const kCategoriasAvaliacao = <String, String>{
  'lavagem': 'Lavagem',
  'limpeza': 'Limpeza',
  'casa': 'Casa',
  'marcacao': 'Marcações',
};

/// Horas inteiras entre 1 e 168 (uma semana); fora disso, null.
int? lerHorasFecho(String texto) {
  final n = int.tryParse(texto.trim());
  return n == null || n < 1 || n > 168 ? null : n;
}

/// Painel (PT-BR): notas, comentários e gorjetas da Lavagem, da Limpeza, da
/// Casa e das marcações, e as horas do lembrete e do fecho (25/12/2026).
/// O reembolso da gorjeta continua no ecrã Gorjetas.
class AdminAvaliacoesServicosScreen extends StatefulWidget {
  const AdminAvaliacoesServicosScreen({super.key, this.rpc});

  /// Só os testes o trocam.
  final Future<dynamic> Function(String fn, Map<String, dynamic> params)? rpc;

  @override
  State<AdminAvaliacoesServicosScreen> createState() =>
      _AdminAvaliacoesServicosScreenState();
}

class _AdminAvaliacoesServicosScreenState
    extends State<AdminAvaliacoesServicosScreen> {
  String? _categoria;
  bool _soBaixas = false;
  bool _aCarregar = true;
  String? _erro;
  List<Map<String, dynamic>> _linhas = const [];
  final Map<String, int?> _horas = {};

  Future<dynamic> _rpc(String fn, Map<String, dynamic> p) =>
      widget.rpc?.call(fn, p) ?? Supabase.instance.client.rpc(fn, params: p);

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final res = await _rpc('admin_listar_avaliacoes_servicos', {
        'p_categoria': _categoria,
        'p_max_nota': _soBaixas ? 3 : null,
      });
      final horas = await Future.wait([
        for (final (chave, _) in kHorasFechoServicos)
          _rpc('get_setting', {'p_key': chave}),
      ]);
      if (!mounted) return;
      setState(() {
        _linhas = List<Map<String, dynamic>>.from(res as List);
        for (var i = 0; i < horas.length; i++) {
          _horas[kHorasFechoServicos[i].$1] = int.tryParse('${horas[i]}');
        }
        _aCarregar = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = '$e';
        _aCarregar = false;
      });
    }
  }

  Future<void> _mudarHoras(String chave, String titulo) async {
    final campo = TextEditingController(text: '${_horas[chave] ?? ''}');
    final novo = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: campo,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Horas depois de terminar (1 a 168)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(c, campo.text),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (novo == null || !mounted) return;
    final horas = lerHorasFecho(novo);
    var aviso = 'Digite um número de 1 a 168.';
    if (horas != null) {
      try {
        await _rpc('admin_update_setting', {'p_key': chave, 'p_value': horas});
        // Relê: o ecrã mostra o que ficou gravado, não o que se pediu.
        final ficou =
            int.tryParse('${await _rpc('get_setting', {'p_key': chave})}');
        if (!mounted) return;
        setState(() => _horas[chave] = ficou);
        aviso = ficou == horas ? 'Salvo.' : 'O servidor ficou com $ficou h.';
      } catch (e) {
        aviso = 'Não deu para mudar: $e';
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(aviso)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BoraScreenAppBar(title: 'Avaliações dos serviços'),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final (valor, nome) in [
                  (null, 'Todas'),
                  for (final e in kCategoriasAvaliacao.entries) (e.key, e.value),
                ])
                  ChoiceChip(
                    label: Text(nome),
                    selected: _categoria == valor,
                    onSelected: (_) {
                      _categoria = valor;
                      _carregar();
                    },
                  ),
                FilterChip(
                  label: const Text('Só 3 estrelas ou menos'),
                  selected: _soBaixas,
                  onSelected: (v) {
                    _soBaixas = v;
                    _carregar();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_erro != null)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Não deu para carregar'),
                subtitle: Text(_erro!),
                trailing: TextButton(
                    onPressed: _carregar,
                    child: const Text('Tentar de novo')),
              )
            else if (_aCarregar)
              const Center(child: CircularProgressIndicator())
            else if (_linhas.isEmpty)
              const ListTile(title: Text('Nenhuma avaliação ainda.'))
            else
              for (final l in _linhas) _linha(l),
            const Divider(height: 32),
            const ListTile(
              title: Text('Lembrete e fechamento automático'),
              subtitle: Text(
                  'Horas contadas a partir do fim do serviço. O cliente continua '
                  'podendo avaliar depois de fechado.'),
            ),
            for (final (chave, titulo) in kHorasFechoServicos)
              ListTile(
                key: ValueKey(chave),
                title: Text(titulo),
                subtitle: Text(_horas[chave] == null
                    ? 'Ainda não existe no servidor'
                    : '${_horas[chave]} h'),
                trailing: const Icon(Icons.edit_outlined),
                enabled: _horas[chave] != null,
                onTap: () => _mudarHoras(chave, titulo),
              ),
          ],
        ),
      ),
    );
  }

  Widget _linha(Map<String, dynamic> l) {
    final gorjeta = (l['gorjeta_cents'] as num?)?.toInt() ?? 0;
    final comentario = (l['comentario'] as String?) ?? '';
    return Card(
      child: ListTile(
        leading: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('${l['nota']}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const Icon(Icons.star, size: 18, color: AppColors.accent),
        ]),
        title: Text('${l['cliente']} → ${l['profissional']}'),
        subtitle: Text([
          '${kCategoriasAvaliacao[l['categoria']] ?? l['categoria']} · ${dataHoraLisboa(l['quando'])}',
          if (comentario.isNotEmpty) '“$comentario”',
          if (gorjeta > 0)
            'Gorjeta ${eurCents(gorjeta)}${l['gorjeta_estado'] == 'refunded' ? ' (reembolsada)' : ''}',
        ].join('\n')),
      ),
    );
  }
}
