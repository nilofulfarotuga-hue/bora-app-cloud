// nota-90 · Adendo 2 (05/12/2026) — painel do convite por link (PT-BR).
//
// Aba "Link" do ecrã de convites: liga/desliga o convite por link, mostra e
// deixa editar os valores e tetos (com motivo, pela função de dinheiro que já
// existia), o funil (cliques → contas criadas → primeiros pedidos → tokens
// pagos) por pessoa, e os convites que não foram pagos, com o motivo.
//
// Não há fila de aprovação: quem decide é o servidor. "Reavaliar" só pede ao
// servidor que olhe outra vez para um convite em espera, com as mesmas regras
// e os mesmos tetos.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/definicoes_publicas.dart';
import '../../utils/euros.dart';
import '_admin_rpc_errors.dart';

const String kChaveConviteLink = 'feature_convite_link';

/// Um valor de dinheiro ou teto do programa de convites.
class ValorConvite {
  const ValorConvite(this.chave, this.rotulo, this.explicacao,
      {this.emCentavos = false});

  final String chave;
  final String rotulo;
  final String explicacao;
  final bool emCentavos;
}

const List<ValorConvite> kValoresConvite = [
  ValorConvite('referral_referrer_reward_cents', 'Prêmio de quem convida',
      'Em centavos (500 = 5,00 €). É pago em Bora Tokens.',
      emCentavos: true),
  ValorConvite('referral_invited_reward_cents', 'Prêmio do amigo',
      'Em centavos (500 = 5,00 €). É pago em Bora Tokens.',
      emCentavos: true),
  ValorConvite('referral_min_first_order_cents', 'Valor mínimo do 1º pedido',
      'Em centavos (1000 = 10,00 €). Abaixo disso o convite não é pago.',
      emCentavos: true),
  ValorConvite('referral_invite_expires_days', 'Validade do convite (dias)',
      'Dias que o amigo tem para receber o 1º pedido depois de criar a conta.'),
  ValorConvite('referral_max_pagos_mes_por_pessoa',
      'Teto por pessoa (convites pagos por mês)',
      'Depois desse número, os convites da pessoa ficam em espera. Com 0, nenhum convite é pago (todos ficam em espera).'),
  ValorConvite('referral_teto_global_mes_cents', 'Teto geral do mês',
      'Em centavos, somando todo mundo. 0 = sem teto geral.',
      emCentavos: true),
  ValorConvite('referral_teto_tokens_por_premio',
      'Trava de segurança (máximo de tokens por prêmio)',
      'Nenhum prêmio passa desse número de tokens, mesmo que o valor em centavos seja digitado errado. Para aumentar o prêmio é preciso aumentar também esta trava.'),
  ValorConvite('referral_cliques_max_dia_por_codigo',
      'Máximo de cliques contados por código por dia',
      'Só para a contagem de cliques não ser inflada.'),
];

/// O motivo do servidor, em português do Brasil.
String motivoConviteEmPtBr(String? motivo) {
  switch (motivo) {
    case 'definicao_em_falta':
      return 'falta configurar um valor do programa';
    case 'sem_telemovel':
      return 'o amigo não tem celular válido na conta';
    case 'teto_mensal_pessoa':
      return 'quem convidou já atingiu o teto de convites pagos do mês';
    case 'teto_global':
      return 'o teto geral do mês foi atingido';
    case 'proprio_convite':
      return 'a pessoa convidou a si mesma';
    case 'conta_demo':
      return 'uma das duas contas é de demonstração ou de teste';
    case 'mesmo_telemovel':
      return 'o amigo tem o mesmo celular de quem convidou';
    case 'telemovel_repetido':
      return 'esse celular já foi usado em outra conta';
    case 'mesmo_aparelho':
      return 'o mesmo aparelho já foi usado em outra conta';
    case 'ja_tratado':
      return 'esse convite já foi resolvido';
    case 'convite_expirado':
      return 'o convite passou da validade';
    case 'sem_pedido':
      return 'ainda não há um 1º pedido entregue que conte';
    // Respostas do "Reavaliar" quando o pedido guardado deixou de contar.
    case 'pedido_reembolsado_ou_cancelado':
      return 'o pedido foi reembolsado ou cancelado';
    case 'pedido_nao_pago':
      return 'o pedido não está pago';
    case 'pedido_nao_entregue':
      return 'o pedido não está entregue';
    case 'pedido_de_teste':
      return 'o pedido é de teste';
    case 'abaixo_do_minimo':
      return 'o pedido ficou abaixo do valor mínimo';
    case null:
    case '':
      return 'sem motivo registrado';
    default:
      return motivo;
  }
}

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class AdminConviteLinkTab extends StatefulWidget {
  const AdminConviteLinkTab({
    super.key,
    this.carregarFunil,
    this.carregarDefinicoes,
    this.gravarInterruptor,
    this.gravarValor,
    this.reavaliar,
  });

  /// Por omissão, `admin_convites_funil(30)`.
  final Future<Map<String, dynamic>> Function()? carregarFunil;

  /// Por omissão, as chaves de `platform_settings`.
  final Future<Map<String, dynamic>> Function()? carregarDefinicoes;

  /// Por omissão, `admin_update_setting`.
  final Future<void> Function(bool ligado)? gravarInterruptor;

  /// Por omissão, `admin_update_money_setting` (pede motivo e audita).
  final Future<void> Function(String chave, int valor, String motivo)?
      gravarValor;

  /// Por omissão, `admin_convite_reavaliar`.
  final Future<Map<String, dynamic>> Function(String inviteId)? reavaliar;

  @override
  State<AdminConviteLinkTab> createState() => _AdminConviteLinkTabState();
}

class _AdminConviteLinkTabState extends State<AdminConviteLinkTab> {
  static const _espera = Duration(seconds: 15);

  bool _carregando = true;
  bool _gravando = false;
  String? _erro;
  String? _aviso;
  Map<String, dynamic> _funil = const {};
  Map<String, dynamic> _definicoes = const {};

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Map<String, dynamic>> _lerFunil() async {
    final r = await _sb
        .rpc('admin_convites_funil', params: {'p_dias': 30}).timeout(_espera);
    return (r as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> _lerDefinicoes() => lerDefinicoesPublicas([
        kChaveConviteLink,
        for (final v in kValoresConvite) v.chave,
      ]).timeout(_espera);

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final definicoes =
          await (widget.carregarDefinicoes ?? _lerDefinicoes)();
      final funil = await (widget.carregarFunil ?? _lerFunil)();
      if (!mounted) return;
      setState(() {
        _definicoes = definicoes;
        _funil = funil;
      });
    } catch (e) {
      debugPrint('[AdminConviteLink] carregar: $e');
      if (mounted) setState(() => _erro = humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _fazer(Future<String> Function() acao) async {
    setState(() {
      _gravando = true;
      _aviso = null;
    });
    String aviso;
    try {
      aviso = await acao();
    } catch (e) {
      debugPrint('[AdminConviteLink] ação: $e');
      aviso = humanizeAdminRpcError(e);
    }
    if (!mounted) return;
    setState(() {
      _gravando = false;
      _aviso = aviso;
    });
    await _carregar();
  }

  Future<void> _mudarInterruptor(bool ligado) => _fazer(() async {
        final gravar = widget.gravarInterruptor ??
            (bool v) => _sb.rpc('admin_update_setting', params: {
                  'p_key': kChaveConviteLink,
                  'p_value': v,
                }).timeout(_espera);
        await gravar(ligado);
        return ligado
            ? 'Convite por link ligado.'
            : 'Convite por link desligado.';
      });

  Future<void> _editar(ValorConvite v) async {
    final valor = TextEditingController(text: '${_n(_definicoes[v.chave])}');
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(v.rotulo),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(v.explicacao),
          const SizedBox(height: 8),
          const Text(
            'Isto mexe em dinheiro: fica registrado quem mudou, quando e por quê.',
            style: TextStyle(fontSize: 12),
          ),
          TextField(
            key: const ValueKey('convite-valor'),
            controller: valor,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Novo valor'),
          ),
          TextField(
            key: const ValueKey('convite-motivo'),
            controller: motivo,
            decoration: const InputDecoration(
                labelText: 'Motivo (obrigatório, mínimo 3 letras)'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Gravar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final novo = int.tryParse(valor.text.trim());
    if (novo == null || novo < 0) {
      setState(() => _aviso = 'O valor tem de ser um número inteiro, sem sinal.');
      return;
    }
    if (motivo.text.trim().length < 3) {
      setState(() => _aviso = 'Sem motivo (mínimo 3 letras) não gravo o valor.');
      return;
    }
    await _fazer(() async {
      final gravar = widget.gravarValor ??
          (String chave, int n, String m) =>
              _sb.rpc('admin_update_money_setting', params: {
                'p_key': chave,
                'p_value': n,
                'p_reason': m,
              }).timeout(_espera);
      await gravar(v.chave, novo, motivo.text.trim());
      return 'Gravado: ${v.rotulo} = $novo.';
    });
  }

  Future<void> _reavaliar(String inviteId) => _fazer(() async {
        final reavaliar = widget.reavaliar ??
            (String id) async {
              final r = await _sb.rpc('admin_convite_reavaliar',
                  params: {'p_invite_id': id}).timeout(_espera);
              return (r as Map).cast<String, dynamic>();
            };
        final r = await reavaliar(inviteId);
        switch (r['estado']) {
          case 'pago':
            return 'Convite pago agora.';
          case 'a_espera':
            return 'Continua em espera: ${motivoConviteEmPtBr(r['motivo'] as String?)}.';
          case 'nao_conta':
            return 'Não conta: ${motivoConviteEmPtBr(r['motivo'] as String?)}.';
          default:
            return 'Nada mudou: ${motivoConviteEmPtBr(r['motivo'] as String?)}.';
        }
      });

  @override
  Widget build(BuildContext context) {
    if (_carregando && _funil.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final totais =
        (_funil['totais'] as Map?)?.cast<String, dynamic>() ?? const {};
    final mes = (_funil['mes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final valores =
        (_funil['valores'] as Map?)?.cast<String, dynamic>() ?? const {};
    final falta = (valores['falta'] as List?)?.cast<Object?>() ?? const [];
    final porPessoa = ((_funil['por_pessoa'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final atencao = ((_funil['atencao'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final ligado = _definicoes[kChaveConviteLink] == true ||
        '${_definicoes[kChaveConviteLink]}' == 'true';

    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_erro != null)
            _cartao([
              Text(_erro!,
                  key: const ValueKey('convite-admin-erro'),
                  style: const TextStyle(color: Colors.red)),
              const Text(
                  'Se a função ainda não foi instalada no servidor, esta aba fica vazia até lá.',
                  style: TextStyle(fontSize: 12)),
            ]),
          if (_aviso != null)
            _cartao([
              Text(_aviso!, key: const ValueKey('convite-admin-aviso')),
            ]),
          _cartao([
            SwitchListTile(
              key: const ValueKey('convite-admin-interruptor'),
              contentPadding: EdgeInsets.zero,
              value: ligado,
              onChanged: _gravando ? null : _mudarInterruptor,
              title: const Text('Convite por link'),
              subtitle: const Text(
                  'Ligado: o cliente vê o link pessoal, os botões de partilhar e o convite entra sozinho ao criar a conta. Desligado: fica só o código de sempre. Os tetos e as travas contra fraude valem nos dois casos.'),
            ),
          ]),
          _cartao([
            _titulo('Valores e tetos (mexem em dinheiro)'),
            if (falta.isNotEmpty)
              Text(
                'Falta configurar: ${falta.join(', ')}. Enquanto faltar, nenhum convite é pago (ficam em espera).',
                style: const TextStyle(color: Colors.red),
              ),
            for (final v in kValoresConvite)
              ListTile(
                key: ValueKey('convite-admin-${v.chave}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(v.rotulo),
                subtitle: Text(v.explicacao),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    !_definicoes.containsKey(v.chave)
                        ? '—'
                        : v.emCentavos
                            ? eurCents(_n(_definicoes[v.chave]))
                            : '${_n(_definicoes[v.chave])}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    tooltip: 'Editar',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: _gravando || !_definicoes.containsKey(v.chave)
                        ? null
                        : () => _editar(v),
                  ),
                ]),
              ),
            if (valores['premio_convida_tokens'] != null)
              Text(
                'Hoje isso dá ${_n(valores['premio_convida_tokens'])} tokens para quem convida e ${_n(valores['premio_amigo_tokens'])} para o amigo.',
                style: const TextStyle(fontSize: 12),
              ),
          ]),
          _cartao([
            _titulo('Funil dos últimos ${_n(_funil['dias'])} dias'),
            const Text(
                'Funil = o caminho do convite, do clique no link até o prêmio pago.',
                style: TextStyle(fontSize: 12)),
            _linha('Cliques no link', '${_n(totais['cliques'])}'),
            _linha('Contas criadas', '${_n(totais['contas_criadas'])}'),
            _linha('Primeiros pedidos entregues',
                '${_n(totais['primeiros_pedidos'])}'),
            _linha('Convites pagos', '${_n(totais['pagos'])}'),
            _linha('Em espera', '${_n(totais['a_espera'])}'),
            _linha('Não contam', '${_n(totais['nao_contam'])}'),
            const Divider(),
            _linha(
                'Tokens pagos',
                '${_n(totais['tokens_pagos'])} (≈${eurCents(_n(totais['cents_pagos']))})',
                forte: true),
            _linha('Neste mês',
                '${_n(mes['pagos'])} pagos · ${eurCents(_n(mes['cents_pagos']))}'),
          ]),
          _cartao([
            _titulo('Por pessoa'),
            if (porPessoa.isEmpty)
              const Text('Ainda ninguém teve cliques ou convites no período.'),
            for (final p in porPessoa)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${p['nome'] ?? 'Sem nome'} · ${p['codigo'] ?? ''}'),
                subtitle: Text(
                    'Cliques ${_n(p['cliques'])} · Contas criadas ${_n(p['contas_criadas'])} · Primeiros pedidos ${_n(p['primeiros_pedidos'])} · Pagos ${_n(p['pagos'])} · Em espera ${_n(p['a_espera'])} · Não contam ${_n(p['nao_contam'])}'),
                trailing: Text('${_n(p['tokens_pagos'])} tokens',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ]),
          _cartao([
            _titulo('Convites que não foram pagos'),
            const Text(
                'Em espera = pode ser pago depois (por exemplo, no mês seguinte ao teto). Não conta = o mesmo celular ou aparelho já tinha sido usado; não é pago.',
                style: TextStyle(fontSize: 12)),
            if (atencao.isEmpty) const Text('Nenhum.'),
            for (final a in atencao)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                    '${a['quem_convidou'] ?? '?'} convidou ${a['convidado'] ?? '?'}'),
                subtitle: Text(
                    '${a['estado'] == 'a_espera' ? 'Em espera' : 'Não conta'}: ${motivoConviteEmPtBr(a['motivo'] as String?)} · código ${a['codigo'] ?? ''}'),
                trailing: a['estado'] == 'a_espera'
                    ? TextButton(
                        key: ValueKey('convite-reavaliar-${a['invite_id']}'),
                        onPressed: _gravando
                            ? null
                            : () => _reavaliar('${a['invite_id']}'),
                        child: const Text('Reavaliar'),
                      )
                    : null,
              ),
          ]),
        ],
      ),
    );
  }

  Widget _cartao(List<Widget> filhos) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: filhos),
        ),
      );

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
      );

  Widget _linha(String rotulo, String valor, {bool forte = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
              child: Text(rotulo,
                  style: TextStyle(
                      fontWeight:
                          forte ? FontWeight.bold : FontWeight.normal))),
          Text(valor,
              style: TextStyle(
                  fontWeight: forte ? FontWeight.bold : FontWeight.w600)),
        ]),
      );
}
