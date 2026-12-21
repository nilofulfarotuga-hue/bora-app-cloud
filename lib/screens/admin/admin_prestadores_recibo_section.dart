import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/recibo_cliente_service.dart';

/// Painel admin (PT-BR) — missão recibo-ao-cliente-2026-12-21, bloco 6. Por prestador de Casa, Limpeza
/// e Lavagem: se autorizou a Bora a cobrar em nome dele (data e versão do texto) e os recibos que passa
/// aos clientes (passados, a vencer, em atraso, valor por confirmar), com o ficheiro de cada um.
/// Também liga/desliga a exigência da autorização e avisa quem ainda não autorizou.
/// Lido de `admin_prestadores_recibo_estado()`; nada é calculado aqui. Servidor sem a função → aviso.
class PrestadorReciboEstado {
  const PrestadorReciboEstado({
    this.userId = '',
    required this.nome,
    required this.categorias,
    this.autorizadoEm,
    this.versao,
    this.passados = 0,
    this.aVencer = 0,
    this.emAtraso = 0,
    this.porConfirmar = 0,
    this.recibos = const [],
  });

  final String userId;
  final String nome;
  final List<String> categorias;
  final DateTime? autorizadoEm;
  final String? versao;
  final int passados;
  final int aVencer;
  final int emAtraso;
  final int porConfirmar;

  /// Caminho do ficheiro de cada recibo já passado.
  final List<String> recibos;

  static String categoriaPt(String c) => switch (c) {
        'limpeza' => 'Limpeza',
        'lavagem' => 'Lavagem',
        'casa' => 'Casa',
        _ => c,
      };

  static ({bool exigir, String versao, List<PrestadorReciboEstado> linhas}) ler(Object? res) {
    if (res is! Map) return (exigir: true, versao: '', linhas: const []);
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    final linhas = (res['prestadores'] is List ? res['prestadores'] as List : const [])
        .whereType<Map>()
        .map((m) => PrestadorReciboEstado(
              userId: (m['user_id'] ?? '').toString(),
              nome: (m['nome'] ?? 'Prestador').toString(),
              categorias: (m['categorias'] is List ? m['categorias'] as List : const [])
                  .map((e) => e.toString())
                  .toList(),
              autorizadoEm: m['autorizado_em'] == null
                  ? null
                  : DateTime.tryParse(m['autorizado_em'].toString())?.toLocal(),
              versao: m['versao']?.toString(),
              passados: n(m['recibos_passados']),
              aVencer: n(m['a_vencer']),
              emAtraso: n(m['em_atraso']),
              porConfirmar: n(m['valor_por_confirmar']),
              recibos: (m['recibos'] is List ? m['recibos'] as List : const [])
                  .whereType<Map>()
                  .map((r) => (r['pdf_path'] ?? '').toString())
                  .where((p) => p.isNotEmpty)
                  .toList(),
            ))
        .toList();
    return (
      exigir: res['exigir'] != false,
      versao: (res['versao'] ?? '').toString(),
      linhas: linhas,
    );
  }
}

class AdminPrestadoresReciboSection extends StatefulWidget {
  const AdminPrestadoresReciboSection({
    super.key,
    this.carregar,
    this.definirExigir,
    this.avisar,
    this.abrir,
  });

  /// Para os testes.
  final Future<Object?> Function()? carregar;
  final Future<Object?> Function(bool exigir)? definirExigir;
  final Future<Object?> Function()? avisar;
  final Future<void> Function(String pdfPath)? abrir;

  @override
  State<AdminPrestadoresReciboSection> createState() => _AdminPrestadoresReciboSectionState();
}

class _AdminPrestadoresReciboSectionState extends State<AdminPrestadoresReciboSection> {
  ({bool exigir, String versao, List<PrestadorReciboEstado> linhas})? _dados;
  bool _indisponivel = false;
  bool _semLigacao = false;
  bool _ocupado = false;
  String? _mensagem;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final res = await (widget.carregar?.call() ??
              Supabase.instance.client.rpc('admin_prestadores_recibo_estado'))
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _dados = PrestadorReciboEstado.ler(res);
        _indisponivel = false;
        _semLigacao = false;
      });
    } catch (e) {
      // Só "função não existe" quer dizer migração por aplicar; o resto é rede/servidor.
      final t = e.toString();
      final semFuncao = t.contains('PGRST202') || t.contains('Could not find the function');
      if (mounted) {
        setState(() {
          _indisponivel = semFuncao;
          _semLigacao = !semFuncao;
        });
      }
    }
  }

  Future<void> _acao(Future<Object?> Function() f, String ok) async {
    setState(() {
      _ocupado = true;
      _mensagem = null;
    });
    try {
      final r = await f().timeout(const Duration(seconds: 15));
      final avisados = r is Map ? r['avisados'] : null;
      _mensagem = avisados == null ? ok : '$ok ($avisados prestadores)';
      await _carregar();
    } catch (e) {
      _mensagem = 'Não deu certo: $e';
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _abrir(String path) async {
    try {
      await (widget.abrir ??
          (p) async {
            final url = await ReciboClienteService.ligacaoDoFicheiro(p);
            await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          })(path);
    } catch (e) {
      if (mounted) setState(() => _mensagem = 'Não foi possível abrir o recibo: $e');
    }
  }

  static String _data(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    if (_indisponivel) {
      return const Text(
          'Autorização dos prestadores ainda não disponível no servidor (migração recibo_ao_cliente por aplicar).',
          key: Key('prestadores_recibo_indisponivel'),
          style: TextStyle(color: Color(0xFFB45309), fontSize: 12.5));
    }
    if (_semLigacao && _dados == null) {
      return Row(children: [
        const Expanded(
          child: Text('Não deu para carregar a autorização dos prestadores (rede ou servidor).',
              key: Key('prestadores_recibo_sem_ligacao'),
              style: TextStyle(color: Color(0xFFB45309), fontSize: 12.5)),
        ),
        TextButton(onPressed: _carregar, child: const Text('Tentar de novo')),
      ]);
    }
    final d = _dados;
    if (d == null) return const SizedBox.shrink();
    final semAutorizar = d.linhas.where((l) => l.autorizadoEm == null).length;
    return Column(
      key: const Key('admin_prestadores_recibo'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          key: const Key('exigir_autorizacao'),
          contentPadding: EdgeInsets.zero,
          value: d.exigir,
          onChanged: _ocupado
              ? null
              : (v) => _acao(
                  () => widget.definirExigir?.call(v) ??
                      Supabase.instance.client
                          .rpc('admin_prestador_autorizacao_definir', params: {'p_exigir': v}),
                  v ? 'Autorização passou a ser exigida' : 'Autorização deixou de ser exigida'),
          title: const Text('Exigir a autorização do prestador',
              style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
              'Ligado: quem não autorizou a versão ${d.versao} não recebe trabalhos novos '
              '(os já aceitos e os pagamentos seguem). Desligado: todos recebem como antes.',
              style: const TextStyle(fontSize: 12)),
        ),
        Row(children: [
          Expanded(
            child: Text('$semAutorizar de ${d.linhas.length} prestadores aprovados ainda não autorizaram.',
                key: const Key('prestadores_sem_autorizar'),
                style: const TextStyle(fontSize: 12.5)),
          ),
          TextButton(
            key: const Key('avisar_prestadores'),
            onPressed: _ocupado || semAutorizar == 0
                ? null
                : () => _acao(
                    () => widget.avisar?.call() ??
                        Supabase.instance.client.rpc('admin_prestador_autorizacao_avisar'),
                    'Notificação enviada'),
            child: const Text('Avisar por notificação'),
          ),
        ]),
        if (_mensagem != null)
          Text(_mensagem!, key: const Key('prestadores_recibo_mensagem'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        for (final (i, l) in d.linhas.indexed)
          ExpansionTile(
            key: ValueKey('prestador_${l.userId.isEmpty ? i : l.userId}'),
            tilePadding: EdgeInsets.zero,
            title: Text('${l.nome} · ${l.categorias.map(PrestadorReciboEstado.categoriaPt).join(', ')}'),
            subtitle: Text(
              '${l.autorizadoEm == null ? 'Não autorizou' : 'Autorizou em ${_data(l.autorizadoEm!)} (${l.versao})'}'
              ' · recibos: ${l.passados} passados, ${l.aVencer} a vencer, ${l.emAtraso} em atraso'
              '${l.porConfirmar > 0 ? ', ${l.porConfirmar} com valor por confirmar' : ''}',
              style: TextStyle(
                  fontSize: 12.5,
                  color: l.emAtraso > 0 || l.autorizadoEm == null ? const Color(0xFFB45309) : null),
            ),
            children: [
              if (l.recibos.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Nenhum recibo anexado ainda.', style: TextStyle(fontSize: 12.5)),
                ),
              for (final p in l.recibos)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_long),
                  title: Text(p.split('/').last),
                  trailing: TextButton(
                    key: Key('abrir_$p'),
                    onPressed: () => _abrir(p),
                    child: const Text('Abrir'),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
