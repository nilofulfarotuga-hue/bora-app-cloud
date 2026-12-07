// nota-90 B20 (06/12/2026) — App do parceiro (PT-PT): "Equipa".
// O dono convida funcionários pelo email e escolhe o que cada um pode fazer:
// aceitar pedidos, mexer no menu, ver dinheiro. Também mostra os convites que
// chegaram para a pessoa com a sessão aberta (para aceitar).
// Tudo passa pelas funções equipa_* (RLS: o funcionário só vê a sua linha).
// Um único laranja no ecrã: o botão "Convidar".
import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../models/equipa_loja.dart';
import '../../../services/equipa_service.dart';

class PartnerEquipaScreen extends StatefulWidget {
  const PartnerEquipaScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    this.dono = true,
    this.service,
  });

  final String restaurantId;
  final String restaurantName;

  /// Só o dono convida, muda permissões e retira.
  final bool dono;
  final EquipaService? service;

  @override
  State<PartnerEquipaScreen> createState() => _PartnerEquipaScreenState();
}

class _PartnerEquipaScreenState extends State<PartnerEquipaScreen> {
  late final EquipaService _svc = widget.service ?? EquipaService();
  bool _carregando = true;
  bool _erro = false;
  List<MembroEquipa> _equipa = const [];
  List<ConviteEquipa> _convites = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = false;
    });
    final convites = await _svc.meusConvites();
    List<MembroEquipa> equipa = const [];
    var erro = false;
    if (widget.dono) {
      try {
        equipa = await _svc.equipaDaLoja(widget.restaurantId);
      } catch (_) {
        erro = true;
      }
    }
    if (!mounted) return;
    setState(() {
      _convites = convites;
      _equipa = equipa;
      _erro = erro;
      _carregando = false;
    });
  }

  void _aviso(String texto, {bool erro = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: erro ? context.tema.erro : context.tema.marca,
    ));
  }

  Future<void> _resultado(ResultadoEquipa r, String okTexto) async {
    if (r.ok) {
      _aviso(okTexto);
      await _carregar();
    } else {
      _aviso(fraseMotivoEquipa(r.motivo).tr, erro: true);
    }
  }

  Future<void> _convidar() async {
    final pedido = await showModalBottomSheet<(String, PermissoesEquipa)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FolhaConvite(),
    );
    if (pedido == null) return;
    final r = await _svc.convidar(widget.restaurantId, pedido.$1, pedido.$2);
    await _resultado(r, 'Convite enviado. A pessoa aceita na app do parceiro.'.tr);
  }

  Future<void> _editar(MembroEquipa m) async {
    final novas = await showModalBottomSheet<PermissoesEquipa>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FolhaPermissoes(email: m.email, inicial: m.permissoes),
    );
    if (novas == null || novas == m.permissoes) return;
    await _resultado(await _svc.atualizar(m.id, novas), 'Permissões gravadas.'.tr);
  }

  Future<void> _retirar(MembroEquipa m) async {
    final sim = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Retirar da equipa?'.tr),
        content: Text('{0} deixa de ter acesso a esta loja.'.trArgs([m.email])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar'.tr)),
          TextButton(
            key: const Key('equipa_retirar_confirmar'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Retirar'.tr,
                style: TextStyle(color: context.tema.erro)),
          ),
        ],
      ),
    );
    if (sim != true) return;
    await _resultado(await _svc.retirar(m.id), 'Retirado da equipa.'.tr);
  }

  Future<void> _aceitar(ConviteEquipa c) async {
    await _resultado(await _svc.aceitar(c.id),
        'Convite aceite. Troca de loja no topo do painel.'.tr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        title: Text('Equipa'.tr),
      ),
      floatingActionButton: widget.dono
          ? FloatingActionButton.extended(
              key: const Key('equipa_convidar'),
              backgroundColor: context.tema.destaque,
              foregroundColor: context.tema.sobreDestaque,
              onPressed: _convidar,
              icon: const Icon(Icons.person_add_alt_1),
              label: Text('Convidar'.tr),
            )
          : null,
      body: _carregando
          ? Center(
              child: CircularProgressIndicator(color: context.tema.marca))
          : RefreshIndicator(
              color: context.tema.marca,
              onRefresh: _carregar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (_convites.isNotEmpty) ...[
                    _Titulo('Convites para ti'.tr),
                    for (final c in _convites) _cartaoConvite(c),
                    const SizedBox(height: 16),
                  ],
                  if (widget.dono) ...[
                    _Titulo('A equipa de {0}'.trArgs([widget.restaurantName])),
                    Text(
                      'Convida quem trabalha contigo pelo email da conta Bora. Escolhe o que cada pessoa pode fazer; podes mudar ou retirar quando quiseres.'
                          .tr,
                      style: TextStyle(color: context.tema.textoSecundario),
                    ),
                    const SizedBox(height: 12),
                    if (_erro)
                      Text(
                        'Não foi possível ler a equipa. Puxa para baixo para tentar de novo.'
                            .tr,
                        style: TextStyle(color: context.tema.erro),
                      )
                    else if (_equipa.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'Ainda não tens ninguém na equipa.'.tr,
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(color: context.tema.textoSecundario),
                        ),
                      ),
                    for (final m in _equipa) _cartaoMembro(m),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _cartaoConvite(ConviteEquipa c) => Card(
        child: ListTile(
          leading: Icon(Icons.mail_outline, color: context.tema.marcaTexto),
          title: Text(c.lojaNome),
          subtitle: Text(_resumoPermissoes(c.permissoes)),
          trailing: FilledButton(
            key: Key('equipa_aceitar_${c.id}'),
            style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
            onPressed: () => _aceitar(c),
            child: Text('Aceitar'.tr),
          ),
        ),
      );

  Widget _cartaoMembro(MembroEquipa m) => Card(
        child: ListTile(
          key: Key('equipa_membro_${m.id}'),
          leading: CircleAvatar(
            backgroundColor: context.tema.marcaSuave,
            child: Icon(
              m.estado == EstadoMembroEquipa.ativo
                  ? Icons.person
                  : Icons.hourglass_empty,
              color: context.tema.marcaTexto,
            ),
          ),
          title: Text(m.email, overflow: TextOverflow.ellipsis),
          subtitle: Text([
            m.estado == EstadoMembroEquipa.ativo
                ? 'Ativo'.tr
                : 'Convite por aceitar'.tr,
            _resumoPermissoes(m.permissoes),
          ].join(' · ')),
          onTap: () => _editar(m),
          trailing: IconButton(
            key: Key('equipa_retirar_${m.id}'),
            tooltip: 'Retirar'.tr,
            icon: const Icon(Icons.person_remove_outlined),
            onPressed: () => _retirar(m),
          ),
        ),
      );
}

String _resumoPermissoes(PermissoesEquipa p) {
  final partes = <String>[
    if (p.pedidos) 'Pedidos'.tr,
    if (p.menu) 'Menu'.tr,
    if (p.dinheiro) 'Dinheiro'.tr,
  ];
  return partes.isEmpty ? 'Sem permissões'.tr : partes.join(', ');
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto,
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: context.tema.texto)),
      );
}

/// Os três interruptores de permissão, iguais no convite e na edição.
class _Interruptores extends StatelessWidget {
  const _Interruptores({required this.valor, required this.aoMudar});
  final PermissoesEquipa valor;
  final ValueChanged<PermissoesEquipa> aoMudar;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          SwitchListTile.adaptive(
            key: const Key('equipa_perm_pedidos'),
            activeTrackColor: context.tema.marca,
            contentPadding: EdgeInsets.zero,
            title: Text('Aceitar pedidos'.tr),
            subtitle: Text('Ver, aceitar e preparar os pedidos da loja'.tr),
            value: valor.pedidos,
            onChanged: (v) => aoMudar(valor.copyWith(pedidos: v)),
          ),
          SwitchListTile.adaptive(
            key: const Key('equipa_perm_menu'),
            activeTrackColor: context.tema.marca,
            contentPadding: EdgeInsets.zero,
            title: Text('Mexer no menu'.tr),
            subtitle: Text('Produtos, preços e esgotados'.tr),
            value: valor.menu,
            onChanged: (v) => aoMudar(valor.copyWith(menu: v)),
          ),
          SwitchListTile.adaptive(
            key: const Key('equipa_perm_dinheiro'),
            activeTrackColor: context.tema.marca,
            contentPadding: EdgeInsets.zero,
            title: Text('Ver dinheiro'.tr),
            subtitle: Text('Vendas, ganhos e faturas'.tr),
            value: valor.dinheiro,
            onChanged: (v) => aoMudar(valor.copyWith(dinheiro: v)),
          ),
        ],
      );
}

class _FolhaConvite extends StatefulWidget {
  const _FolhaConvite();

  @override
  State<_FolhaConvite> createState() => _FolhaConviteState();
}

class _FolhaConviteState extends State<_FolhaConvite> {
  final _email = TextEditingController();
  PermissoesEquipa _p = const PermissoesEquipa();
  String? _erro;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _enviar() {
    final e = _email.text.trim().toLowerCase();
    if (!emailConviteValido(e)) {
      setState(() => _erro = 'Esse email não parece certo.'.tr);
      return;
    }
    Navigator.pop(context, (e, _p));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Convidar para a equipa'.tr,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('equipa_email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Email da conta Bora'.tr,
                errorText: _erro,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            _Interruptores(valor: _p, aoMudar: (v) => setState(() => _p = v)),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('equipa_enviar_convite'),
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              onPressed: _enviar,
              child: Text('Enviar convite'.tr),
            ),
          ],
        ),
      );
}

class _FolhaPermissoes extends StatefulWidget {
  const _FolhaPermissoes({required this.email, required this.inicial});
  final String email;
  final PermissoesEquipa inicial;

  @override
  State<_FolhaPermissoes> createState() => _FolhaPermissoesState();
}

class _FolhaPermissoesState extends State<_FolhaPermissoes> {
  late PermissoesEquipa _p = widget.inicial;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.email,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            _Interruptores(valor: _p, aoMudar: (v) => setState(() => _p = v)),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('equipa_gravar_permissoes'),
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              onPressed: () => Navigator.pop(context, _p),
              child: Text('Gravar'.tr),
            ),
          ],
        ),
      );
}
