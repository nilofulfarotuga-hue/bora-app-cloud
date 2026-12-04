// Painel (PT-BR) — Viagens dos estafetas (pedidos agrupados) — missão
// viagem-varios-pedidos-2026-12-03, Bloco 4.
//
// Por entregador: as paragens por ordem (recolha, compra, entrega), com a letra e
// a cor de cada pedido, atraso, hora prevista e quem escolheu a ordem (sistema,
// entregador ou painel). Botões: reordenar, voltar à ordem automática, marcar
// entregue sem código (admin_marcar_entregue_sem_codigo, com motivo) e os alertas
// de talão que parece de outro pedido. As 4 definições da viagem editam-se aqui.
// Fontes: admin_viagens_estafetas, admin_viagem_reordenar,
// admin_viagem_ordem_automatica, admin_viagem_guardar_definicao,
// admin_viagem_talao_alertas, admin_viagem_talao_alerta_visto (só admin).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/viagem_model.dart';
import '../../widgets/viagem_widgets.dart';

String _regraPtBr(String? r) => switch (r) {
      'aceitacao' => 'Ordem de aceitação (o primeiro pedido está atrasado)',
      'guarda_recolhido' => 'Entrega primeiro a comida já recolhida (para não passar do prazo)',
      'admin' => 'Ordem definida no painel',
      _ => 'Caminho mais rápido pela estrada (tempos do Google com trânsito)',
    };

String _quemPtBr(String? q) => switch (q) {
      'estafeta' => 'o entregador',
      'admin' => 'o painel',
      _ => 'o sistema',
    };

String _hora(DateTime? t) => t == null
    ? '—'
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class AdminViagensEstafetasScreen extends StatefulWidget {
  const AdminViagensEstafetasScreen({super.key});

  @override
  State<AdminViagensEstafetasScreen> createState() => _AdminViagensEstafetasScreenState();
}

class _AdminViagensEstafetasScreenState extends State<AdminViagensEstafetasScreen> {
  List<Map<String, dynamic>> _estafetas = const [];
  List<Map<String, dynamic>> _alertas = const [];
  Map<String, dynamic> _definicoes = const {};
  String? _erro;
  bool _aCarregar = true;

  SupabaseClient get _db => Supabase.instance.client;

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
      final r = await _db.rpc('admin_viagens_estafetas');
      final a = await _db.rpc('admin_viagem_talao_alertas');
      if (!mounted) return;
      setState(() {
        final m = Map<String, dynamic>.from(r as Map);
        _estafetas = [
          for (final e in (m['estafetas'] as List? ?? const [])) Map<String, dynamic>.from(e as Map),
        ];
        _definicoes = Map<String, dynamic>.from((m['definicoes'] as Map?) ?? const {});
        _alertas = [for (final x in (a as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _aCarregar = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aCarregar = false;
        _erro = e.toString().contains('PGRST202')
            ? 'As funções da viagem ainda não estão publicadas no servidor (migração 20261203213643).'
            : e.toString();
      });
    }
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _reordenar(String driverUid, Viagem v) async {
    final chaves = [for (final p in v.paragens) p.chave];
    final nova = await showDialog<List<String>>(
      context: context,
      builder: (d) => _ReordenarDialog(viagem: v, chaves: chaves),
    );
    if (nova == null) return;
    try {
      final r = await _db.rpc('admin_viagem_reordenar', params: {'p_driver': driverUid, 'p_chaves': nova});
      if (r is Map && r['ok'] == false) {
        _aviso('${r['mensagem'] ?? r['erro']}');
        return;
      }
      _aviso('Ordem gravada. O app do entregador já mostra a nova ordem.');
      await _carregar();
    } catch (e) {
      _aviso('Erro: $e');
    }
  }

  Future<void> _automatica(String driverUid) async {
    try {
      await _db.rpc('admin_viagem_ordem_automatica', params: {'p_driver': driverUid});
      _aviso('Voltou à ordem automática (caminho mais rápido).');
      await _carregar();
    } catch (e) {
      _aviso('Erro: $e');
    }
  }

  Future<void> _entregueSemCodigo(ViagemPedido p) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Marcar ${p.rotulo} como entregue sem código'),
        content: TextField(
          controller: motivo,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Motivo (obrigatório, fica no registro de auditoria)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Marcar entregue')),
        ],
      ),
    );
    final texto = motivo.text.trim();
    motivo.dispose();
    if (ok != true) return;
    try {
      final r = await _db.rpc('admin_marcar_entregue_sem_codigo', params: {'p_pedido': p.orderId, 'p_motivo': texto});
      _aviso(r is Map && r['ok'] == true ? 'Pedido ${p.letra} entregue.' : 'Não deu: $r');
      await _carregar();
    } catch (e) {
      _aviso('Erro: $e');
    }
  }

  Future<void> _guardarDefinicao(String chave, String texto) async {
    final v = int.tryParse(texto.trim());
    if (v == null) {
      _aviso('Escreva um número inteiro.');
      return;
    }
    try {
      final r = await _db.rpc('admin_viagem_guardar_definicao', params: {'p_key': chave, 'p_valor': v});
      _aviso(r is Map && r['ok'] == true ? 'Definição salva.' : 'Não deu: ${r is Map ? r['erro'] : r}');
      await _carregar();
    } catch (e) {
      _aviso('Erro: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Viagens dos estafetas (pedidos agrupados)'),
        actions: [IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh), tooltip: 'Atualizar')],
      ),
      body: _aCarregar
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Padding(padding: const EdgeInsets.all(16), child: SelectableText(_erro!))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Cada entregador pode levar até 3 pedidos na mesma viagem. A ordem das paragens '
                        'é calculada no servidor (RPC viagem_do_estafeta): primeiro as recolhas, depois as '
                        'entregas, pelo caminho mais rápido; com o primeiro pedido atrasado, pela ordem de '
                        'aceitação. Cada pedido tem uma letra e uma cor fixas (A, B, C).',
                      ),
                      const SizedBox(height: 16),
                      if (_alertas.isNotEmpty) ...[
                        Text('Talão que parece de outro pedido (${_alertas.length})',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        for (final a in _alertas) _alertaCard(a),
                        const SizedBox(height: 16),
                      ],
                      Text('Viagens em andamento (${_estafetas.length})',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      if (_estafetas.isEmpty)
                        const Text('Nenhum entregador com pedidos em andamento agora.'),
                      for (final e in _estafetas) _estafetaCard(e),
                      const SizedBox(height: 24),
                      Text('Definições da viagem', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      _definicao('viagem_max_pedidos', 'Máximo de pedidos por viagem',
                          'O app do entregador avisa acima disso (quem aceita o pedido é o despacho).'),
                      _definicao('viagem_atraso_tolerancia_min', 'Tolerância de atraso (minutos)',
                          'Depois da hora prometida + estes minutos, as entregas seguem a ordem de aceitação.'),
                      _definicao('viagem_prazo_entrega_min', 'Prazo prometido ao cliente (minutos)',
                          'Desde o pedido (ou da hora agendada) até à entrega. Base do "atrasado".'),
                      _definicao('viagem_aviso_longe_m', 'Aviso "longe da morada" (metros)',
                          'A partir desta distância o app pergunta "É mesmo este pedido?" antes de entregar.'),
                    ],
                  ),
                ),
    );
  }

  Widget _definicao(String chave, String titulo, String ajuda) {
    final ctrl = TextEditingController(text: '${_definicoes[chave] ?? ''}'.replaceAll('.0', ''));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(ajuda, style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            ]),
          ),
          SizedBox(
            width: 80,
            child: TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => _guardarDefinicao(chave, ctrl.text), child: const Text('Salvar')),
        ]),
      ),
    );
  }

  Widget _alertaCard(Map<String, dynamic> a) {
    return Card(
      color: const Color(0xFFFFF7ED),
      child: ListTile(
        leading: const Icon(Icons.receipt_long, color: Color(0xFFF97316)),
        title: Text('Talão gravado no pedido ${a['letra'] ?? ''} #${'${a['order_id']}'.substring(0, 8)} '
            'parece ser do pedido ${a['letra_outro'] ?? ''} #${'${a['parece_de']}'.substring(0, 8)}'),
        subtitle: Text('${a['loja'] ?? ''} · ${a['cliente'] ?? ''} · semelhança (pontos de 0 a 1): '
            'este ${a['pontos']?['este']}, outro ${a['pontos']?['outro']}.\n'
            'Corrigir o valor do talão: tela de talões (admin_corrigir_talao). Mover o talão para o outro '
            'pedido mexe no reembolso (dinheiro): espera o "autorizo" do Danilo.'),
        isThreeLine: true,
        trailing: TextButton(
          onPressed: () async {
            await _db.rpc('admin_viagem_talao_alerta_visto', params: {'p_id': a['id']});
            await _carregar();
          },
          child: const Text('Visto'),
        ),
      ),
    );
  }

  Widget _estafetaCard(Map<String, dynamic> e) {
    final v = Viagem.fromJson(Map<String, dynamic>.from((e['viagem'] as Map?) ?? const {}));
    final uid = '${e['driver_uid']}';
    final escolhas = (e['escolhas'] as List?) ?? const [];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.delivery_dining),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${e['nome'] ?? 'Entregador'} · ${v.pedidos.length} pedido(s)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              for (final p in v.pedidos) ...[
                LetraPedido(letra: p.letra, cor: p.cor, tamanho: 24),
                const SizedBox(width: 4),
              ],
            ]),
            const SizedBox(height: 4),
            Text('Regra: ${_regraPtBr(v.regra)}. Paragem atual escolhida por ${_quemPtBr(v.decididoPor)}.',
                style: TextStyle(color: Colors.grey.shade800)),
            if (v.acimaDoMaximo)
              Text('Acima do máximo de ${v.maxPedidos} pedidos por viagem.',
                  style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final p in v.paragens)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: p.atual ? const Color(0xFF16A34A) : Colors.grey.shade300,
                  child: Text('${p.ordem}',
                      style: TextStyle(color: p.atual ? Colors.white : Colors.black87, fontSize: 12)),
                ),
                title: Row(children: [
                  for (final x in p.pedidos) ...[
                    LetraPedido(letra: x.letra, cor: x.cor, tamanho: 20),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      '${p.verbo} · ${p.tipo == TipoParagem.entrega ? p.pedidos.first.cliente : (p.loja ?? '')}'
                      '${p.pedidos.any((x) => x.atrasado) ? ' · ATRASADO' : ''}',
                      style: TextStyle(
                          fontWeight: p.atual ? FontWeight.w800 : FontWeight.w500,
                          color: p.pedidos.any((x) => x.atrasado) ? Colors.red.shade800 : null),
                    ),
                  ),
                ]),
                subtitle: Text('${p.morada ?? ''} · previsão ${p.tempoEstimado ? '~' : ''}${_hora(p.eta)}'
                    '${p.tempoEstimado ? ' (estimativa, sem tempo do Google ainda)' : ''}'),
                trailing: p.tipo == TipoParagem.entrega
                    ? TextButton(
                        onPressed: () => _entregueSemCodigo(p.pedidos.first),
                        child: const Text('Entregue sem código'),
                      )
                    : null,
              ),
            if (escolhas.isNotEmpty) ...[
              const Divider(),
              Text('Últimas escolhas de ordem: ${escolhas.map((x) => '${_quemPtBr((x as Map)['decidido_por'] as String?)} → ${x['paragem'] ?? 'automática'}').join(' · ')}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                onPressed: v.paragens.length < 2 ? null : () => _reordenar(uid, v),
                icon: const Icon(Icons.swap_vert),
                label: const Text('Reordenar'),
              ),
              OutlinedButton.icon(
                onPressed: () => _automatica(uid),
                icon: const Icon(Icons.auto_mode),
                label: const Text('Ordem automática'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _ReordenarDialog extends StatefulWidget {
  const _ReordenarDialog({required this.viagem, required this.chaves});

  final Viagem viagem;
  final List<String> chaves;

  @override
  State<_ReordenarDialog> createState() => _ReordenarDialogState();
}

class _ReordenarDialogState extends State<_ReordenarDialog> {
  late final List<String> _ordem = [...widget.chaves];

  @override
  Widget build(BuildContext context) {
    final porChave = {for (final p in widget.viagem.paragens) p.chave: p};
    return AlertDialog(
      title: const Text('Reordenar paragens'),
      content: SizedBox(
        width: 420,
        height: 360,
        child: Column(children: [
          const Text('Arraste para mudar a ordem. A recolha de um pedido tem de vir antes da entrega dele '
              '(o servidor recusa se não vier).'),
          const SizedBox(height: 8),
          Expanded(
            child: ReorderableListView(
              onReorder: (a, b) => setState(() {
                if (b > a) b -= 1;
                _ordem.insert(b, _ordem.removeAt(a));
              }),
              children: [
                for (final c in _ordem)
                  ListTile(
                    key: ValueKey(c),
                    leading: const Icon(Icons.drag_handle),
                    title: Text('${porChave[c]?.verbo ?? c} ${porChave[c]?.letras ?? ''}'),
                    subtitle: Text(porChave[c]?.morada ?? ''),
                  ),
              ],
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.of(context).pop(_ordem), child: const Text('Salvar ordem')),
      ],
    );
  }
}
