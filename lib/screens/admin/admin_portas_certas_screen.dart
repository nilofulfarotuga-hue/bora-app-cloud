// PAINEL ADMIN (PT-BR) — Porta certa (nota-90-2026-12-05 · B29).
// Na entrega, o entregador guarda o pino exato da porta e uma foto da entrada;
// na próxima entrega no mesmo endereço, o entregador vê o pino e a foto. O
// cliente nunca vê. Aqui o admin vê as portas guardadas (endereço, pino, foto,
// nota e quem guardou por último), procura por endereço, corrige a nota,
// desativa uma porta errada (nada é apagado), exporta em CSV e liga ou desliga
// a função (chave feature_porta_certa).
// Nada aqui mexe em preço, taxa ou pagamento.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/private_bucket_image.dart';

class AdminPortasCertasScreen extends StatefulWidget {
  const AdminPortasCertasScreen({
    super.key,
    this.carregar,
    this.configurar,
    this.editarNota,
    this.desativar,
    this.exportar,
    this.fotoBuilder,
  });

  /// Só para testes: respostas sem ir ao servidor.
  final Future<Map<String, dynamic>> Function(String? pesquisa)? carregar;
  final Future<Map<String, dynamic>> Function(bool ligado)? configurar;
  final Future<Map<String, dynamic>> Function(String id, String nota)?
      editarNota;
  final Future<Map<String, dynamic>> Function(String id, String motivo)?
      desativar;

  /// Só para testes: recebe o CSV em vez de abrir a folha de compartilhar.
  final Future<void> Function(String nomeFicheiro, List<String> colunas,
      List<List<dynamic>> linhas)? exportar;

  /// Só para testes: desenho da foto sem assinar o link.
  final Widget Function(String url)? fotoBuilder;

  /// Colunas do CSV exportado (as mesmas chaves que o servidor devolve).
  static const colunasCsv = [
    'id', 'morada', 'pino_lat', 'pino_lng', 'foto_url', 'nota', 'estafeta',
    'pedido_id', 'ativo', 'criado_em', 'atualizado_em', 'desativada_em',
    'desativada_motivo',
  ];

  static List<List<dynamic>> linhasCsv(List<Map<String, dynamic>> portas) =>
      portas
          .map((p) => [
                ...colunasCsv.map((c) => p[c] ?? ''),
                linkDoPino(p) ?? '',
              ])
          .toList();

  /// Link do Google Maps no pino (para abrir no navegador).
  static String? linkDoPino(Map<String, dynamic> p) {
    final lat = p['pino_lat'];
    final lng = p['pino_lng'];
    if (lat is! num || lng is! num) return null;
    return 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
  }

  @override
  State<AdminPortasCertasScreen> createState() =>
      _AdminPortasCertasScreenState();
}

class _AdminPortasCertasScreenState extends State<AdminPortasCertasScreen> {
  static const Duration _limite = Duration(seconds: 15);

  final _pesquisa = TextEditingController();
  Map<String, dynamic>? _dados;
  String? _erro;
  String? _erroAcao;
  bool _aGravar = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void dispose() {
    _pesquisa.dispose();
    super.dispose();
  }

  String? get _termo {
    final t = _pesquisa.text.trim();
    return t.isEmpty ? null : t;
  }

  Future<Map<String, dynamic>> _rpc(String funcao,
          [Map<String, dynamic>? params]) async =>
      Map<String, dynamic>.from(await Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(_limite) as Map);

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final r = widget.carregar != null
          ? await widget.carregar!(_termo)
          : await _rpc('admin_porta_certa_listar',
              {'p_pesquisa': _termo, 'p_limite': 300});
      if (mounted) setState(() => _dados = r);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
      }
    }
  }

  Future<void> _fazer(
      String oQue, Future<Map<String, dynamic>> Function() acao) async {
    setState(() {
      _aGravar = true;
      _erroAcao = null;
    });
    try {
      final r = await acao();
      if (!mounted) return;
      setState(() => _dados = r);
      // O servidor devolve a lista sem pesquisa: com pesquisa escrita, volta a
      // pedir a lista filtrada para não perder o que o admin estava a ver.
      if (_termo != null) await _ler();
    } catch (e) {
      if (mounted) {
        setState(() => _erroAcao = 'Não deu para $oQue: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _configurar(bool ligado) => _fazer(
      ligado ? 'ligar' : 'desligar',
      () => widget.configurar != null
          ? widget.configurar!(ligado)
          : _rpc('admin_porta_certa_configurar', {'p_ligado': ligado}));

  Future<String?> _pedirTexto({
    required String titulo,
    required String rotulo,
    required String botao,
    String inicial = '',
  }) =>
      showDialog<String>(
        context: context,
        builder: (ctx) => _DialogoTexto(
            titulo: titulo, rotulo: rotulo, botao: botao, inicial: inicial),
      );

  Future<void> _editarNota(Map<String, dynamic> p) async {
    final nota = await _pedirTexto(
      titulo: 'Editar a nota da porta',
      rotulo: 'Nota que o entregador vê (ex.: portão verde)',
      botao: 'Salvar',
      inicial: '${p['nota'] ?? ''}',
    );
    if (nota == null || !mounted) return;
    final id = '${p['id']}';
    await _fazer(
        'salvar a nota',
        () => widget.editarNota != null
            ? widget.editarNota!(id, nota)
            : _rpc('admin_porta_certa_editar_nota',
                {'p_id': id, 'p_nota': nota}));
  }

  Future<void> _desativar(Map<String, dynamic> p) async {
    final motivo = await _pedirTexto(
      titulo: 'Desativar esta porta?',
      rotulo: 'Motivo (obrigatório, ex.: pino errado)',
      botao: 'Desativar',
    );
    if (motivo == null || !mounted) return;
    if (motivo.trim().isEmpty) {
      setState(() => _erroAcao = 'Escreva o motivo para desativar.');
      return;
    }
    final id = '${p['id']}';
    await _fazer(
        'desativar',
        () => widget.desativar != null
            ? widget.desativar!(id, motivo.trim())
            : _rpc('admin_porta_certa_desativar',
                {'p_id': id, 'p_motivo': motivo.trim()}));
  }

  List<Map<String, dynamic>> _portas(Map<String, dynamic> d) =>
      ((d['portas'] as List?) ?? const [])
          .whereType<Map>()
          .map((g) => Map<String, dynamic>.from(g))
          .toList();

  Future<void> _exportar() async {
    final d = _dados;
    if (d == null) return;
    final portas = _portas(d);
    if (portas.isEmpty) return;
    final nome =
        'bora_portas_certas_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    final colunas = [...AdminPortasCertasScreen.colunasCsv, 'link_do_pino'];
    final linhas = AdminPortasCertasScreen.linhasCsv(portas);
    try {
      if (widget.exportar != null) {
        await widget.exportar!(nome, colunas, linhas);
      } else {
        await AdminExportService.instance
            .exportCsv(filename: nome, headers: colunas, rows: linhas);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _erroAcao = 'Não deu para exportar: ${_motivo(e)}');
      }
    }
  }

  static String _motivo(Object e) => e is TimeoutException
      ? 'o servidor demorou demais. Tente de novo.'
      : '$e';

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Porta certa',
        actions: [
          IconButton(
            key: const Key('admin_porta_exportar'),
            tooltip: 'Exportar CSV',
            icon: const Icon(Icons.download),
            onPressed: d == null || _portas(d).isEmpty ? null : _exportar,
          ),
        ],
      ),
      body: _erro != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_erro!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                        onPressed: _ler, child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            )
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _ler,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: _corpo(d),
                  ),
                ),
    );
  }

  List<Widget> _corpo(Map<String, dynamic> d) {
    final portas = _portas(d);
    return [
      const Text(
        'Na entrega, o entregador pode salvar o ponto exato da porta (pino no mapa) '
        'e uma foto da entrada, com uma nota curta. Na próxima entrega no mesmo '
        'endereço, o entregador vê o pino, a foto e a nota no cartão do pedido. '
        'O cliente nunca vê. Não muda nenhum valor cobrado ou pago.',
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 12),
      Card(
        child: SwitchListTile(
          key: const Key('admin_porta_interruptor'),
          title: const Text('Porta certa no app do entregador'),
          subtitle: Text(
            'Ligado: aparece o cartão "Porta certa" no pedido do entregador. '
            'Desligado: some do app e as fotos deixam de abrir para os entregadores. '
            'Mesmo endereço = mesmo texto ou até ${d['raio_metros'] ?? '—'} m de distância; '
            'o pino só é aceito a até ${d['distancia_max_metros'] ?? '—'} m do endereço '
            '(valores em Definições, chaves porta_certa_raio_metros e '
            'porta_certa_distancia_max_metros).',
          ),
          activeThumbColor: AppColors.primary,
          value: d['ligado'] == true,
          onChanged: _aGravar ? null : _configurar,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('admin_porta_pesquisa'),
        controller: _pesquisa,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _ler(),
        decoration: InputDecoration(
          labelText: 'Procurar por endereço',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            tooltip: 'Procurar',
            icon: const Icon(Icons.arrow_forward),
            onPressed: _ler,
          ),
        ),
      ),
      if (_erroAcao != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_erroAcao!,
              key: const Key('admin_porta_erro'),
              style: const TextStyle(color: AppColors.error)),
        ),
      const SizedBox(height: 20),
      Text(
          'Portas ativas: ${d['total_ativas'] ?? 0} · mostrando ${portas.length}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      if (portas.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Nenhuma porta salva ainda.',
              key: Key('admin_porta_vazio'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary)),
        ),
      for (final p in portas) _cartao(p),
    ];
  }

  Widget _cartao(Map<String, dynamic> p) {
    final ativo = p['ativo'] == true;
    final foto = '${p['foto_url'] ?? ''}'.trim();
    final nota = '${p['nota'] ?? ''}'.trim();
    const leve = TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Card(
      key: Key('admin_porta_${p['id']}'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${p['morada'] ?? '—'}',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
                ativo
                    ? 'Ativa · salva por último por ${p['estafeta'] ?? '—'} em ${p['atualizado_em'] ?? '—'}'
                    : 'Desativada em ${p['desativada_em'] ?? '—'} (motivo: ${p['desativada_motivo'] ?? '—'})',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ativo ? AppColors.success : AppColors.textSecondary)),
            Text('Pino: ${p['pino_lat'] ?? '—'}, ${p['pino_lng'] ?? '—'}',
                style: leve),
            if ('${p['pedido_id'] ?? ''}'.isNotEmpty)
              Text('Pedido onde foi salva: ${p['pedido_id']}', style: leve),
            if (nota.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Nota: $nota',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            if (foto.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: widget.fotoBuilder != null
                      ? widget.fotoBuilder!(foto)
                      : PrivateBucketImage(
                          urlOrPath: foto,
                          height: 140,
                          width: double.infinity,
                          tituloAmpliada: 'Foto da entrada',
                        ),
                ),
              ),
            if (ativo)
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      key: Key('admin_porta_editar_${p['id']}'),
                      onPressed: _aGravar ? null : () => _editarNota(p),
                      child: const Text('Editar nota'),
                    ),
                    TextButton(
                      key: Key('admin_porta_desativar_${p['id']}'),
                      onPressed: _aGravar ? null : () => _desativar(p),
                      child: const Text('Desativar',
                          style: TextStyle(color: AppColors.error)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Caixa com um campo de texto (nota ou motivo). O campo vive dentro da caixa,
/// para não ser deitado fora enquanto ela ainda está a fechar.
class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto({
    required this.titulo,
    required this.rotulo,
    required this.botao,
    required this.inicial,
  });

  final String titulo;
  final String rotulo;
  final String botao;
  final String inicial;

  @override
  State<_DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<_DialogoTexto> {
  late final TextEditingController _c =
      TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: TextField(
          key: const Key('admin_porta_texto'),
          controller: _c,
          maxLength: 200,
          autofocus: true,
          decoration: InputDecoration(labelText: widget.rotulo),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Voltar')),
          TextButton(
              key: const Key('admin_porta_texto_ok'),
              onPressed: () => Navigator.of(context).pop(_c.text),
              child: Text(widget.botao)),
        ],
      );
}
