// Painel admin (PT-BR) — o que o robô do WhatsApp da Bora faz sozinho (missão whatsapp-bora-sabe-tudo-2026-12-08
// e adendo 1 do Danilo, 08/12 10:55):
//   • interruptor por tipo de ação (fechar loja, produto indisponível, cancelar, mudar morada, mudar hora, nota);
//   • ações que o robô fez numa loja (fechou o dia, pausou, tirou um produto) com "Desfazer";
//   • pedidos dos clientes pelo WhatsApp (mudar morada/hora, cancelar…), já confirmados por eles, para tratar;
//   • avisos que não saíram (enviada=false) com "Reenviar";
//   • contatos das lojas (quem fala por cada loja e se pode mexer nela), editáveis.
// Tudo por RPC admin_wa_* (is_admin) ou tabelas com RLS só de admin.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa.dart';
import '_admin_rpc_errors.dart';

const _nomesAcoes = {
  'fechar_loja': 'Fechar / pausar loja (aviso do parceiro)',
  'produto_indisponivel': 'Marcar produto indisponível',
  'cancelar': 'Pedido de cancelamento do cliente',
  'mudar_morada': 'Mudar morada de um pedido',
  'mudar_hora': 'Mudar hora de um pedido',
  'nota': 'Nota / telefone num pedido',
};

const _nomesAcaoLoja = {
  'fechar_hoje': 'fechou a loja até o fim do dia',
  'pausar': 'pausou a loja',
  'reabrir': 'reabriu a loja',
  'produto_indisponivel': 'marcou produto indisponível',
};

String _ultimos9(Object? n) {
  final d = (n ?? '').toString().replaceAll(RegExp(r'\D'), '');
  return d.length > 9 ? d.substring(d.length - 9) : d;
}

void _aviso(BuildContext context, String t) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
}

Future<bool> _confirmar(BuildContext context, String titulo, String texto) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
      ],
    ),
  );
  return ok == true;
}

/// Separador "Robô" do ecrã WhatsApp da loja.
class AdminWhatsappRoboTab extends StatefulWidget {
  const AdminWhatsappRoboTab({super.key});

  @override
  State<AdminWhatsappRoboTab> createState() => _AdminWhatsappRoboTabState();
}

class _AdminWhatsappRoboTabState extends State<AdminWhatsappRoboTab> {
  final _sb = Supabase.instance.client;
  Map<String, dynamic> _interruptores = {};
  List<Map<String, dynamic>> _acoes = [];
  List<Map<String, dynamic>> _pedidos = [];
  List<Map<String, dynamic>> _presos = [];
  List<Map<String, dynamic>> _contatos = [];
  bool _loading = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final s = await _sb.from('whatsapp_settings').select('value').eq('key', 'robo_acoes').maybeSingle();
      final a = await _sb
          .from('whatsapp_acoes_robo')
          .select('id, criado_em, numero, restaurant_id, loja_nome, acao, produto_nome, mensagem, teste, desfeita_em, depois')
          .order('criado_em', ascending: false)
          .limit(100);
      final p = await _sb
          .from('whatsapp_pedidos_cliente')
          .select('id, criado_em, numero, order_id, tipo, pedido, estado, teste, nota_equipa')
          .order('criado_em', ascending: false)
          .limit(100);
      final m = await _sb
          .from('whatsapp_messages')
          .select('id, numero, texto, decisao, entrega_estado, entrega_erro, created_at')
          .eq('direcao', 'saida')
          .eq('enviada', false)
          .gte('created_at', DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String())
          .order('created_at', ascending: false)
          .limit(100);
      final c = await _sb
          .from('loja_contactos')
          .select('id, restaurant_id, telefone, nome, papel, pode_operar, ativo, origem, restaurants(name)')
          .order('restaurant_id');
      setState(() {
        _interruptores = Map<String, dynamic>.from((s?['value'] as Map?) ?? {});
        _acoes = List<Map<String, dynamic>>.from(a);
        _pedidos = List<Map<String, dynamic>>.from(p);
        _presos = List<Map<String, dynamic>>.from(m);
        _contatos = List<Map<String, dynamic>>.from(c);
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _erro = humanizeAdminRpcError(e);
        _loading = false;
      });
    }
  }

  Future<void> _rpc(String fn, Map<String, dynamic> params, String ok) async {
    try {
      final r = await _sb.rpc(fn, params: params);
      if (!mounted) return;
      if (r is Map && r['ok'] == false) {
        _aviso(context, 'Não deu: ${r['erro'] ?? 'erro'}');
      } else {
        _aviso(context, ok);
      }
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      _aviso(context, humanizeAdminRpcError(e));
    }
  }

  Future<void> _editarContato([Map<String, dynamic>? c]) async {
    final loja = TextEditingController(text: c?['restaurant_id']?.toString() ?? '');
    final tel = TextEditingController(text: c?['telefone']?.toString() ?? '');
    final nome = TextEditingController(text: c?['nome']?.toString() ?? '');
    var podeOperar = c?['pode_operar'] != false;
    var ativo = c?['ativo'] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(c == null ? 'Novo contato de loja' : 'Editar contato de loja'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('wa_contato_loja'),
                  controller: loja,
                  enabled: c == null,
                  decoration: const InputDecoration(labelText: 'ID da loja (ex.: farmacia-se-guarda)'),
                ),
                TextField(
                  key: const Key('wa_contato_tel'),
                  controller: tel,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Telefone (WhatsApp)'),
                ),
                TextField(
                  key: const Key('wa_contato_nome'),
                  controller: nome,
                  decoration: const InputDecoration(labelText: 'Nome da pessoa'),
                ),
                SwitchListTile(
                  value: podeOperar,
                  onChanged: (v) => set(() => podeOperar = v),
                  title: const Text('Pode fechar a loja / tirar produtos pelo WhatsApp'),
                ),
                SwitchListTile(
                  value: ativo,
                  onChanged: (v) => set(() => ativo = v),
                  title: const Text('Ativo'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final dados = {
      'telefone': tel.text.trim(),
      'nome': nome.text.trim().isEmpty ? null : nome.text.trim(),
      'pode_operar': podeOperar,
      'ativo': ativo,
      'atualizado_em': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      if (c == null) {
        await _sb.from('loja_contactos').insert({...dados, 'restaurant_id': loja.text.trim(), 'origem': 'painel'});
      } else {
        await _sb.from('loja_contactos').update(dados).eq('id', c['id']);
      }
      if (!mounted) return;
      _aviso(context, 'Contato salvo.');
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      _aviso(context, humanizeAdminRpcError(e));
    }
  }

  Widget _titulo(String t, [String? ajuda]) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            if (ajuda != null) Text(ajuda, style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_erro != null) {
      return Center(child: Text('Não foi possível carregar. $_erro', style: const TextStyle(color: AppColors.error)));
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _titulo('O que o robô pode fazer sozinho', 'Desligado = o robô não faz e passa para a equipe.'),
          for (final e in _nomesAcoes.entries)
            SwitchListTile(
              key: Key('wa_robo_acao_${e.key}'),
              title: Text(e.value),
              value: _interruptores[e.key] != false,
              onChanged: (v) => _rpc('admin_wa_robo_acoes_definir', {'p_tipo': e.key, 'p_ligado': v},
                  v ? 'Ligado: ${e.value}' : 'Desligado: ${e.value}'),
            ),
          _titulo('Ações do robô nas lojas', 'Fechou, pausou ou tirou produto por aviso de um contato da loja.'),
          if (_acoes.isEmpty) const ListTile(title: Text('Nenhuma ação ainda.')),
          for (final a in _acoes) _acaoTile(a),
          _titulo('Pedidos dos clientes pelo WhatsApp', 'Já confirmados pelo cliente. Trate no pedido e marque aqui.'),
          if (_pedidos.isEmpty) const ListTile(title: Text('Nenhum pedido ainda.')),
          for (final p in _pedidos) _pedidoTile(p),
          _titulo('Avisos que não saíram (últimos 7 dias)', 'Reenviar só se ainda fizer sentido para o cliente.'),
          if (_presos.isEmpty) const ListTile(title: Text('Nenhum aviso preso.')),
          for (final m in _presos) _presoTile(m),
          _titulo('Contatos das lojas', 'Quem fala por cada loja no WhatsApp. Só estes podem fechar a loja pelo robô.'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('wa_contato_novo'),
                onPressed: () => _editarContato(),
                icon: const Icon(Icons.add),
                label: const Text('Adicionar contato'),
              ),
            ),
          ),
          for (final c in _contatos)
            ListTile(
              dense: true,
              leading: Icon(c['ativo'] == true ? Icons.store : Icons.store_outlined,
                  color: c['ativo'] == true ? AppColors.primary : AppColors.textSubtle),
              title: Text('${(c['restaurants'] as Map?)?['name'] ?? c['restaurant_id']} · ${c['nome'] ?? 'sem nome'}'),
              subtitle: Text('${c['telefone']} · ${c['pode_operar'] == true ? 'pode mexer na loja' : 'só fala'}'
                  '${c['ativo'] == true ? '' : ' · DESATIVADO'} · origem: ${c['origem']}'),
              trailing: const Icon(Icons.edit, size: 18),
              onTap: () => _editarContato(c),
            ),
        ],
      ),
    );
  }

  Widget _acaoTile(Map<String, dynamic> a) {
    final desfeita = a['desfeita_em'] != null;
    final o = _nomesAcaoLoja[a['acao']] ?? a['acao'];
    return ListTile(
      title: Text('${a['teste'] == true ? '[TESTE] ' : ''}${a['loja_nome'] ?? a['restaurant_id']}: $o'
          '${a['produto_nome'] != null ? ' (${a['produto_nome']})' : ''}'),
      subtitle: Text('${dataHoraLisboa(a['criado_em'])} · contato ${a['numero']}\n"${a['mensagem'] ?? ''}"'),
      isThreeLine: true,
      trailing: desfeita
          ? const Text('Desfeita', style: TextStyle(color: AppColors.textSubtle))
          : TextButton(
              key: Key('wa_desfazer_${a['id']}'),
              onPressed: () async {
                if (await _confirmar(context, 'Desfazer esta ação?', 'A loja volta a ficar como estava antes.')) {
                  await _rpc('admin_wa_desfazer_acao', {'p_id': a['id']}, 'Ação desfeita.');
                }
              },
              child: const Text('Desfazer'),
            ),
    );
  }

  Widget _pedidoTile(Map<String, dynamic> p) {
    final pendente = p['estado'] == 'pendente';
    return ListTile(
      title: Text('${p['teste'] == true ? '[TESTE] ' : ''}${p['tipo']} · pedido ${(p['order_id'] ?? '').toString().padRight(8).substring(0, 8)}'),
      subtitle: Text('${dataHoraLisboa(p['criado_em'])} · cliente ${p['numero']} · ${p['estado']}\n${p['pedido']}'),
      isThreeLine: true,
      trailing: pendente
          ? PopupMenuButton<String>(
              onSelected: (v) => _rpc('admin_wa_pedido_cliente_estado', {'p_id': p['id'], 'p_estado': v},
                  v == 'feito' ? 'Marcado como feito.' : 'Marcado como recusado.'),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'feito', child: Text('Feito')),
                PopupMenuItem(value: 'recusado', child: Text('Recusado')),
              ],
            )
          : null,
      onTap: p['order_id'] == null ? null : () => Navigator.pushNamed(context, '/admin/orders/${p['order_id']}'),
    );
  }

  Widget _presoTile(Map<String, dynamic> m) {
    return ListTile(
      title: Text('Para ${m['numero']} · ${m['decisao'] ?? ''}'),
      subtitle: Text('${dataHoraLisboa(m['created_at'])} · ${m['entrega_estado'] ?? 'na fila'}'
          '${m['entrega_erro'] != null ? ' · ${m['entrega_erro']}' : ''}\n${m['texto'] ?? ''}'),
      isThreeLine: true,
      trailing: m['entrega_estado'] == 'reenviada'
          ? const Text('Reenviada', style: TextStyle(color: AppColors.textSubtle))
          : TextButton(
              key: Key('wa_reenviar_${m['id']}'),
              onPressed: () async {
                if (await _confirmar(context, 'Reenviar este aviso?', '${m['texto'] ?? ''}')) {
                  await _rpc('admin_wa_reenviar_aviso', {'p_id': m['id']}, 'Aviso voltou para a fila de envio.');
                }
              },
              child: const Text('Reenviar'),
            ),
    );
  }
}

/// Cabeçalho do ecrã de uma conversa: ações do robô e pedidos deste número, com Desfazer.
class WhatsappRoboDaConversa extends StatefulWidget {
  const WhatsappRoboDaConversa({super.key, required this.numero});
  final String numero;

  @override
  State<WhatsappRoboDaConversa> createState() => _WhatsappRoboDaConversaState();
}

class _WhatsappRoboDaConversaState extends State<WhatsappRoboDaConversa> {
  final _sb = Supabase.instance.client;
  List<Map<String, dynamic>> _acoes = [];
  List<Map<String, dynamic>> _pedidos = [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final n9 = _ultimos9(widget.numero);
      final a = await _sb
          .from('whatsapp_acoes_robo')
          .select('id, criado_em, loja_nome, acao, produto_nome, desfeita_em')
          .eq('numero', n9)
          .order('criado_em', ascending: false)
          .limit(20);
      final p = await _sb
          .from('whatsapp_pedidos_cliente')
          .select('id, criado_em, tipo, pedido, estado')
          .eq('numero', n9)
          .order('criado_em', ascending: false)
          .limit(20);
      if (!mounted) return;
      setState(() {
        _acoes = List<Map<String, dynamic>>.from(a);
        _pedidos = List<Map<String, dynamic>>.from(p);
      });
    } catch (_) {
      // sem ações: o cabeçalho fica vazio, a conversa continua a abrir
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_acoes.isEmpty && _pedidos.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Text('O que o robô fez nesta conversa', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final a in _acoes)
            ListTile(
              dense: true,
              title: Text('${a['loja_nome']}: ${_nomesAcaoLoja[a['acao']] ?? a['acao']}'
                  '${a['produto_nome'] != null ? ' (${a['produto_nome']})' : ''}'),
              subtitle: Text(dataHoraLisboa(a['criado_em'])),
              trailing: a['desfeita_em'] != null
                  ? const Text('Desfeita')
                  : TextButton(
                      onPressed: () async {
                        if (!await _confirmar(context, 'Desfazer esta ação?', 'A loja volta ao que estava.')) return;
                        try {
                          await _sb.rpc('admin_wa_desfazer_acao', params: {'p_id': a['id']});
                          if (context.mounted) _aviso(context, 'Ação desfeita.');
                          await _carregar();
                        } catch (e) {
                          if (context.mounted) _aviso(context, humanizeAdminRpcError(e));
                        }
                      },
                      child: const Text('Desfazer'),
                    ),
            ),
          for (final p in _pedidos)
            ListTile(
              dense: true,
              title: Text('Cliente pediu: ${p['tipo']} · ${p['estado']}'),
              subtitle: Text('${dataHoraLisboa(p['criado_em'])} · ${p['pedido']}'),
            ),
        ],
      ),
    );
  }
}

/// Uma linha curta "quem é" a partir do resultado de admin_wa_quem.
String quemEhTexto(Map<String, dynamic>? q) {
  if (q == null) return '';
  final papel = (q['papel'] ?? 'desconhecido').toString();
  final lojas = (q['lojas_que_representa'] as List?)?.map((l) => (l as Map)['loja']).join(', ');
  final nomes = {
    'dono': 'Dono (seu telefone)',
    'amigo': 'Contato pessoal',
    'parceiro': 'Parceiro',
    'cliente': 'Cliente',
    'estafeta': 'Estafeta',
    'desconhecido': 'Desconhecido',
  };
  return '${nomes[papel] ?? papel}${lojas != null && lojas.isNotEmpty ? ' · $lojas' : ''}';
}
