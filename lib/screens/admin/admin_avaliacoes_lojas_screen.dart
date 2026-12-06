// Moderação das avaliações das lojas (nota-90 · B6, 05/12/2026).
// O cliente passou a ler as avaliações dos outros e a poder denunciar. Aqui o
// Danilo vê as denúncias, esconde ou repõe uma avaliação, liga/desliga a
// página do cliente e escolhe quantos votos um prato precisa para levar a
// etiqueta "Mais gostado". Tudo pelas funções admin_avaliacoes_moderacao,
// admin_moderar_avaliacao e admin_update_setting (nada escreve direto nas tabelas).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/private_bucket_image.dart';

class AdminAvaliacoesLojasScreen extends StatefulWidget {
  const AdminAvaliacoesLojasScreen({super.key});

  @override
  State<AdminAvaliacoesLojasScreen> createState() =>
      _AdminAvaliacoesLojasScreenState();
}

class _AdminAvaliacoesLojasScreenState
    extends State<AdminAvaliacoesLojasScreen> {
  static const _chaveLigado = 'feature_avaliacoes_cliente';
  static const _chaveMinVotos = 'avaliacoes_mais_gostado_min_votos';
  static const _espera = Duration(seconds: 15);

  static const _filtros = <String, String>{
    'denunciadas': 'Denunciadas',
    'escondidas': 'Escondidas',
    'todas': 'Todas',
  };

  static const _motivos = <String, String>{
    'ofensiva': 'Linguagem ofensiva',
    'falsa': 'Avaliação falsa ou enganosa',
    'spam': 'Propaganda (spam)',
    'dados_pessoais': 'Mostra dados pessoais de alguém',
    'outro': 'Outro motivo',
  };

  static const _estadosDenuncia = <String, String>{
    'pendente': 'por analisar',
    'procedente': 'aceita (avaliação escondida)',
    'improcedente': 'recusada (avaliação reposta)',
  };

  String _filtro = 'denunciadas';
  List<Map<String, dynamic>> _linhas = const [];
  bool _aCarregar = true;
  String? _erro;
  final Set<String> _aModerar = <String>{};

  bool? _ligado;
  int? _minVotos;
  bool _aGravarDefinicao = false;
  String? _erroDefinicao;

  @override
  void initState() {
    super.initState();
    _lerDefinicoes();
    _carregar();
  }

  Future<void> _lerDefinicoes() async {
    try {
      final linhas = await Supabase.instance.client
          .from('platform_settings')
          .select('key, value')
          .inFilter('key', const [_chaveLigado, _chaveMinVotos]).timeout(
              _espera);
      bool? ligado;
      int? minVotos;
      for (final l in (linhas as List)) {
        final v = l['value'];
        if (l['key'] == _chaveLigado) {
          ligado = v == true || '$v'.replaceAll('"', '') == 'true';
        } else if (l['key'] == _chaveMinVotos) {
          minVotos = v is num ? v.toInt() : int.tryParse('$v'.replaceAll('"', ''));
        }
      }
      if (!mounted) return;
      setState(() {
        _ligado = ligado;
        _minVotos = minVotos;
        _erroDefinicao = (ligado == null)
            ? 'Esta função ainda não foi instalada no servidor (falta aplicar a migração do bloco B6).'
            : null;
      });
    } catch (e) {
      debugPrint('[AdminAvaliacoesLojas] definições: $e');
      if (!mounted) return;
      setState(() => _erroDefinicao =
          'Não consegui ler as configurações. Puxe a tela para baixo para tentar de novo.');
    }
  }

  Future<void> _gravarDefinicao(String chave, Object valor) async {
    if (_aGravarDefinicao) return;
    setState(() {
      _aGravarDefinicao = true;
      _erroDefinicao = null;
    });
    try {
      await Supabase.instance.client.rpc('admin_update_setting',
          params: {'p_key': chave, 'p_value': valor}).timeout(_espera);
      if (!mounted) return;
      setState(() {
        if (chave == _chaveLigado) _ligado = valor as bool;
        if (chave == _chaveMinVotos) _minVotos = valor as int;
      });
    } catch (e) {
      debugPrint('[AdminAvaliacoesLojas] gravar $chave: $e');
      if (!mounted) return;
      setState(() => _erroDefinicao =
          'Não consegui gravar a configuração. Tente de novo.');
    } finally {
      if (mounted) setState(() => _aGravarDefinicao = false);
    }
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final r = await Supabase.instance.client.rpc(
          'admin_avaliacoes_moderacao',
          params: {'p_filtro': _filtro, 'p_limite': 200}).timeout(_espera);
      if (!mounted) return;
      setState(() {
        _linhas = [
          for (final l in (r as List?) ?? const [])
            Map<String, dynamic>.from(l as Map),
        ];
        _aCarregar = false;
      });
    } catch (e) {
      debugPrint('[AdminAvaliacoesLojas] $e');
      if (!mounted) return;
      setState(() {
        _erro = 'Não consegui carregar as avaliações. Toque em "Tentar de novo".';
        _aCarregar = false;
      });
    }
  }

  Future<void> _moderar(Map<String, dynamic> a, {required bool esconder}) async {
    final id = a['id']?.toString();
    if (id == null || _aModerar.contains(id)) return;
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(esconder ? 'Esconder esta avaliação?' : 'Repor esta avaliação?'),
        content: Text(esconder
            ? 'Ela some para todos os clientes e deixa de contar na nota da loja. As denúncias desta avaliação ficam fechadas como aceitas. Dá para repor depois.'
            : 'Ela volta a aparecer para os clientes e a contar na nota da loja. As denúncias desta avaliação ficam fechadas como recusadas. Denúncias novas não a escondem de novo sozinhas: ficam aqui para você analisar.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              key: const Key('admin_avaliacao_confirmar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(esconder ? 'Esconder' : 'Repor')),
        ],
      ),
    );
    if (confirmado != true || !mounted) return;
    setState(() {
      _aModerar.add(id);
      _erro = null;
    });
    try {
      await Supabase.instance.client.rpc('admin_moderar_avaliacao',
          params: {'p_rating_id': id, 'p_esconder': esconder}).timeout(_espera);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(esconder
              ? 'Avaliação escondida dos clientes.'
              : 'Avaliação reposta: os clientes voltam a vê-la.')));
      await _carregar();
    } catch (e) {
      debugPrint('[AdminAvaliacoesLojas] moderar: $e');
      if (!mounted) return;
      setState(() => _erro =
          'Não consegui ${esconder ? 'esconder' : 'repor'} a avaliação. Tente de novo.');
    } finally {
      if (mounted) setState(() => _aModerar.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BoraScreenAppBar(title: 'Avaliações das lojas'),
      body: RefreshIndicator(
        onRefresh: () async {
          await _lerDefinicoes();
          await _carregar();
        },
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            _cartaoDefinicoes(),
            const SizedBox(height: Spacing.lg),
            Wrap(
              spacing: Spacing.sm,
              children: [
                for (final f in _filtros.entries)
                  ChoiceChip(
                    key: Key('admin_avaliacoes_filtro_${f.key}'),
                    label: Text(f.value),
                    selected: _filtro == f.key,
                    onSelected: (_) {
                      if (_filtro == f.key) return;
                      setState(() => _filtro = f.key);
                      _carregar();
                    },
                  ),
              ],
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              switch (_filtro) {
                'denunciadas' =>
                  'Avaliações que um cliente denunciou e ainda ninguém analisou. Enquanto estão aqui, os clientes não as veem. Duas exceções continuam visíveis: quando a denúncia é do dono da loja e quando você já tinha reposto a avaliação.',
                'escondidas' =>
                  'Avaliações que o admin escondeu (flagged_inappropriate = sinalizada como imprópria). Não aparecem para ninguém de fora.',
                _ =>
                  'Todas as avaliações feitas às lojas, incluindo as privadas (só a equipe Bora vê) e as escondidas.',
              },
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: Spacing.md),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Spacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_erro!,
                          key: const Key('admin_avaliacoes_erro'),
                          style: const TextStyle(color: AppColors.error)),
                    ),
                    TextButton(
                        onPressed: _carregar,
                        child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            if (_aCarregar)
              const Padding(
                padding: EdgeInsets.all(Spacing.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_linhas.isEmpty && _erro == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.xxl),
                child: Text(
                  switch (_filtro) {
                    'denunciadas' => 'Nenhuma denúncia por analisar.',
                    'escondidas' => 'Nenhuma avaliação escondida.',
                    _ => 'Ainda não há avaliações de lojas.',
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              )
            else
              for (final a in _linhas) _cartaoAvaliacao(a),
          ],
        ),
      ),
    );
  }

  Widget _cartaoDefinicoes() {
    final min = _minVotos ?? 5;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('admin_avaliacoes_interruptor'),
              value: _ligado ?? false,
              onChanged: (_ligado == null || _aGravarDefinicao)
                  ? null
                  : (v) => _gravarDefinicao(_chaveLigado, v),
              activeThumbColor: AppColors.primary,
              title: const Text('Clientes podem ler as avaliações das lojas'),
              subtitle: const Text(
                  'Liga a página de avaliações no app do cliente: ler, denunciar, dar polegar aos pratos e a etiqueta "Mais gostado" (chave feature_avaliacoes_cliente).'),
            ),
            ListTile(
              title: const Text('Votos mínimos para "Mais gostado"'),
              subtitle: const Text(
                  'Um prato só leva a etiqueta com pelo menos este número de polegares (para cima e para baixo somados) e 70% para cima. No máximo 3 pratos por loja.'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const Key('admin_avaliacoes_min_menos'),
                    tooltip: 'Diminuir',
                    onPressed: (_minVotos == null || _aGravarDefinicao || min <= 1)
                        ? null
                        : () => _gravarDefinicao(_chaveMinVotos, min - 1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('$min',
                      key: const Key('admin_avaliacoes_min_valor'),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800)),
                  IconButton(
                    key: const Key('admin_avaliacoes_min_mais'),
                    tooltip: 'Aumentar',
                    onPressed: (_minVotos == null || _aGravarDefinicao || min >= 100)
                        ? null
                        : () => _gravarDefinicao(_chaveMinVotos, min + 1),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            ),
            if (_erroDefinicao != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 0, Spacing.lg, Spacing.sm),
                child: Text(_erroDefinicao!,
                    key: const Key('admin_avaliacoes_erro_definicao'),
                    style: const TextStyle(color: AppColors.error)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _etiqueta(String texto, Color cor) => Container(
        padding: const EdgeInsets.symmetric(
            horizontal: Spacing.sm, vertical: Spacing.xxs),
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Text(texto,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: cor)),
      );

  Widget _cartaoAvaliacao(Map<String, dynamic> a) {
    final id = a['id']?.toString() ?? '';
    final estrelas = (a['estrelas'] as num?)?.toInt() ?? 0;
    final comentario = (a['comentario'] as String?)?.trim() ?? '';
    final resposta = (a['resposta'] as String?)?.trim() ?? '';
    final foto = (a['foto'] as String?)?.trim() ?? '';
    final privada = a['privada'] == true;
    final escondida = a['escondida'] == true;
    final pendentes = (a['denuncias_pendentes'] as num?)?.toInt() ?? 0;
    final denuncias = [
      for (final d in (a['denuncias'] as List?) ?? const [])
        Map<String, dynamic>.from(d as Map),
    ];
    // Só esconde a denúncia por analisar que o servidor marcou "esconde" (a do
    // dono da loja e a de uma avaliação já reposta ficam registadas e mais nada).
    final escondidaPorDenuncia = denuncias
        .any((d) => d['estado'] == 'pendente' && d['esconde'] != false);
    final ocupado = _aModerar.contains(id);
    return Card(
      key: Key('admin_avaliacao_$id'),
      margin: const EdgeInsets.only(bottom: Spacing.md),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${a['loja'] ?? '?'}',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                Text('${a['data'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
            const SizedBox(height: Spacing.xs),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  Icon(i <= estrelas ? Icons.star : Icons.star_border,
                      size: 16, color: AppColors.warning),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: Text('Cliente: ${a['cliente'] ?? 'sem nome'}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                ),
              ],
            ),
            const SizedBox(height: Spacing.sm),
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.xs,
              children: [
                if (pendentes > 0)
                  _etiqueta(
                      pendentes == 1
                          ? '1 denúncia por analisar'
                          : '$pendentes denúncias por analisar',
                      AppColors.error),
                if (escondida) _etiqueta('Escondida', AppColors.textSecondary),
                if (privada)
                  _etiqueta('Privada (só a equipe Bora vê)', AppColors.info),
                if (!escondida && !privada && !escondidaPorDenuncia)
                  _etiqueta(
                      pendentes == 0
                          ? 'Visível para os clientes'
                          : 'Continua visível para os clientes',
                      AppColors.success),
              ],
            ),
            if (comentario.isNotEmpty) ...[
              const SizedBox(height: Spacing.sm),
              Text(comentario),
            ],
            if (foto.isNotEmpty) ...[
              const SizedBox(height: Spacing.sm),
              PrivateBucketImage(
                urlOrPath: foto,
                height: 140,
                width: double.infinity,
                borderRadius: BorderRadius.circular(Radii.md),
                tituloAmpliada: 'Foto da avaliação',
              ),
            ],
            if (resposta.isNotEmpty) ...[
              const SizedBox(height: Spacing.sm),
              Text('Resposta da loja: $resposta',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary)),
            ],
            if (denuncias.isNotEmpty) ...[
              const Divider(height: Spacing.xxl),
              const Text('Denúncias',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              for (final d in denuncias)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '• ${_motivos[d['motivo']] ?? d['motivo']}'
                        '${((d['detalhe'] as String?) ?? '').trim().isEmpty ? '' : ': "${(d['detalhe'] as String).trim()}"'}'
                        ' — ${d['data'] ?? ''} (${_estadosDenuncia[d['estado']] ?? d['estado']})',
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (d['esconde'] == false)
                        Padding(
                          padding: const EdgeInsets.only(left: Spacing.md),
                          child: Text(
                            d['do_dono'] == true
                                ? 'Denúncia do dono da loja — não escondeu'
                                : 'Avaliação já reposta por você — não escondeu de novo',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.info),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: Spacing.md),
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.sm,
              children: [
                if (!escondida)
                  FilledButton.tonalIcon(
                    key: Key('admin_avaliacao_esconder_$id'),
                    onPressed:
                        ocupado ? null : () => _moderar(a, esconder: true),
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: const Text('Esconder dos clientes'),
                  ),
                if (escondida || pendentes > 0)
                  OutlinedButton.icon(
                    key: Key('admin_avaliacao_repor_$id'),
                    onPressed:
                        ocupado ? null : () => _moderar(a, esconder: false),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: Text(switch ((pendentes > 0 && !escondida,
                        escondidaPorDenuncia)) {
                      (true, true) => 'Recusar denúncia e repor',
                      (true, false) => 'Recusar denúncia',
                      _ => 'Repor',
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
