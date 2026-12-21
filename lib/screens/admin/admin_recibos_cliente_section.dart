import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Painel admin (PT-BR) — fecho-20-12, bloco 6. Casa, Limpeza e Lavagem do carro funcionam como
/// INTERMEDIÁRIO (decisão do Danilo, 20/12/2026; AT, processo 30780): o prestador emite o recibo verde ao
/// CLIENTE pelo total do serviço; a Bora só fatura a comissão ao prestador. Aqui, por prestador: serviços
/// do mês, total, comissão a faturar e recibos aos clientes (anexados ou em falta).
/// Lido de `admin_recibos_cliente_mes(ano, mes)`; nada é calculado aqui. Servidor sem a função → aviso.
class LinhaReciboCliente {
  const LinhaReciboCliente({
    required this.nome,
    required this.categoria,
    required this.servicos,
    required this.totalCents,
    required this.comissaoCents,
    required this.anexados,
    required this.emFalta,
  });

  final String nome;
  final String categoria;
  final int servicos;
  final int totalCents;
  final int comissaoCents;
  final int anexados;
  final int emFalta;

  String get categoriaPt => switch (categoria) {
        'limpeza' => 'Limpeza',
        'lavagem' => 'Lavagem do carro',
        'casa' => 'Casa e manutenção',
        _ => categoria,
      };

  static List<LinhaReciboCliente> ler(Object? res) {
    if (res is! Map || res['prestadores'] is! List) return const [];
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return (res['prestadores'] as List).whereType<Map>().map((m) {
      return LinhaReciboCliente(
        nome: (m['nome'] ?? 'Prestador').toString(),
        categoria: (m['categoria'] ?? '').toString(),
        servicos: n(m['servicos']),
        totalCents: n(m['total_cents']),
        comissaoCents: n(m['comissao_a_faturar_cents']),
        anexados: n(m['recibos_anexados']),
        emFalta: n(m['recibos_em_falta']),
      );
    }).toList();
  }
}

String _eurCents(int c) => '${(c / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

class AdminRecibosClienteSection extends StatefulWidget {
  const AdminRecibosClienteSection(
      {super.key, required this.ano, required this.mes, this.carregar});

  final int ano;
  final int mes;

  /// Para os testes.
  final Future<Object?> Function(int ano, int mes)? carregar;

  @override
  State<AdminRecibosClienteSection> createState() =>
      _AdminRecibosClienteSectionState();
}

class _AdminRecibosClienteSectionState extends State<AdminRecibosClienteSection> {
  List<LinhaReciboCliente>? _linhas;
  bool _indisponivel = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didUpdateWidget(covariant AdminRecibosClienteSection old) {
    super.didUpdateWidget(old);
    if (old.ano != widget.ano || old.mes != widget.mes) _carregar();
  }

  Future<void> _carregar() async {
    try {
      final res = await (widget.carregar?.call(widget.ano, widget.mes) ??
          Supabase.instance.client.rpc('admin_recibos_cliente_mes',
              params: {'p_ano': widget.ano, 'p_mes': widget.mes}));
      if (!mounted) return;
      setState(() {
        _linhas = LinhaReciboCliente.ler(res);
        _indisponivel = false;
      });
    } catch (_) {
      if (mounted) setState(() => _indisponivel = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aviso = const Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Text(
        'Casa, Limpeza e Lavagem funcionam como intermediário: o prestador passa o recibo verde ao '
        'cliente pelo total; a Bora só fatura a comissão ao prestador.',
        style: TextStyle(fontSize: 12.5),
      ),
    );
    if (_indisponivel) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        aviso,
        const Text('Detalhe por prestador ainda não disponível no servidor.',
            key: Key('recibos_cliente_indisponivel'),
            style: TextStyle(color: Color(0xFFB45309), fontSize: 12.5)),
      ]);
    }
    final linhas = _linhas;
    if (linhas == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      aviso,
      if (linhas.isEmpty)
        const Text('Nenhum serviço destas categorias neste mês.',
            style: TextStyle(fontSize: 12.5)),
      for (final l in linhas)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('${l.nome} · ${l.categoriaPt}'),
          subtitle: Text(
              '${l.servicos} serviços · total ${_eurCents(l.totalCents)} · '
              'recibos aos clientes: ${l.anexados} anexados, '
              '${l.emFalta == 0 ? 'nenhum em falta' : '${l.emFalta} em falta'}'),
          trailing: Text(_eurCents(l.comissaoCents),
              key: Key('comissao_${l.nome}'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
    ]);
  }
}
