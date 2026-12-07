import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';

/// nota-90 B24 (06/12/2026) — paridade admin da app do estafeta em inglês.
///
/// Na ficha do entregador (estafeta): ver em que idioma ele usa a app, mudar
/// (pela RPC `admin_set_driver_lang`, que fica registrada no
/// `admin_audit_log`) e exportar a lista de idiomas de todos os entregadores
/// em CSV. Ligar/desligar a função inteira é no painel → Definições →
/// `feature_estafeta_ingles`.
///
/// Antes da migração do bloco (coluna `drivers.driver_lang`) o cartão diz
/// isso e não deixa mudar — nunca quebra a ficha.
class AdminIdiomaEstafetaCard extends StatefulWidget {
  const AdminIdiomaEstafetaCard({super.key, required this.userId});

  /// `drivers.user_id` (a conta de login), nunca `drivers.id`.
  final String userId;

  @override
  State<AdminIdiomaEstafetaCard> createState() =>
      _AdminIdiomaEstafetaCardState();
}

class _AdminIdiomaEstafetaCardState extends State<AdminIdiomaEstafetaCard> {
  bool _carregando = true;
  bool _semColuna = false;
  bool _gravando = false;
  String _lang = 'pt';

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final row = await Supabase.instance.client
          .from('drivers')
          .select('driver_lang')
          .eq('user_id', widget.userId)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _lang = (row?['driver_lang'] as String?) ?? 'pt';
        _carregando = false;
      });
    } catch (e) {
      debugPrint('[AdminIdiomaEstafeta] $e');
      if (!mounted) return;
      setState(() {
        _semColuna = true;
        _carregando = false;
      });
    }
  }

  Future<void> _mudar(String lang) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _gravando = true);
    try {
      await Supabase.instance.client.rpc('admin_set_driver_lang',
          params: {'p_user_id': widget.userId, 'p_lang': lang});
      if (!mounted) return;
      setState(() => _lang = lang);
      messenger.showSnackBar(SnackBar(
          content: Text(lang == 'en'
              ? 'Idioma do app mudado para inglês.'
              : 'Idioma do app mudado para português.')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Não consegui mudar o idioma: $e')));
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  Future<void> _exportar() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final linhas = (await Supabase.instance.client
              .from('drivers')
              .select('name, phone, driver_lang')
              .order('name') as List)
          .cast<Map<String, dynamic>>();
      await AdminExportService.instance.exportCsv(
        filename: 'idioma_entregadores_${DateTime.now().millisecondsSinceEpoch}.csv',
        headers: const ['nome', 'telefone', 'idioma do app'],
        rows: [
          for (final l in linhas)
            [
              '${l['name'] ?? ''}',
              '${l['phone'] ?? ''}',
              (l['driver_lang'] as String?) == 'en' ? 'inglês' : 'português',
            ],
        ],
      );
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Não consegui gerar o CSV: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('admin_idioma_estafeta'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.translate, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Idioma do app do entregador (estafeta)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (!_semColuna)
                  IconButton(
                    tooltip: 'Exportar idiomas de todos (CSV)',
                    icon: const Icon(Icons.download),
                    onPressed: _exportar,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_carregando)
              const LinearProgressIndicator()
            else if (_semColuna)
              const Text(
                  'Ainda indisponível: falta aplicar a migração do bloco B24 '
                  '(coluna drivers.driver_lang).')
            else ...[
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'pt', label: Text('Português')),
                  ButtonSegment(value: 'en', label: Text('Inglês')),
                ],
                selected: {_lang},
                onSelectionChanged:
                    _gravando ? null : (sel) => _mudar(sel.first),
              ),
              const SizedBox(height: 6),
              const Text(
                'Vale no próximo login dele, com a função '
                '"feature_estafeta_ingles" ligada em Definições.',
                style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
