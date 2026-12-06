// PAINEL ADMIN (PT-BR) — Preferências de notificações (nota-90-2026-12-05 · B12).
// O cliente escolhe no Perfil quais avisos quer receber. Aqui o admin vê quantos
// clientes têm cada tipo desligado, a escolha de um cliente, e liga ou desliga a
// função (chave feature_preferencias_notificacoes). Ninguém muda a escolha de um
// cliente por aqui: a escolha é dele.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/preferencias_notificacoes.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

class AdminNotificacoesPreferenciasScreen extends StatefulWidget {
  const AdminNotificacoesPreferenciasScreen({
    super.key,
    this.carregar,
    this.configurar,
    this.procurar,
  });

  /// Só para testes: respostas sem ir ao servidor.
  final Future<Map<String, dynamic>> Function()? carregar;
  final Future<Map<String, dynamic>> Function(bool ligado)? configurar;
  final Future<List<Map<String, dynamic>>> Function(String busca)? procurar;

  @override
  State<AdminNotificacoesPreferenciasScreen> createState() =>
      _AdminNotificacoesPreferenciasScreenState();
}

class _AdminNotificacoesPreferenciasScreenState
    extends State<AdminNotificacoesPreferenciasScreen> {
  static const Duration _limite = Duration(seconds: 15);

  final TextEditingController _busca = TextEditingController();

  Map<String, dynamic>? _resumo;
  String? _erro;
  String? _erroInterruptor;
  bool _aGravar = false;

  List<Map<String, dynamic>>? _fichas;
  String? _erroBusca;
  bool _aProcurar = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final r = widget.carregar != null
          ? await widget.carregar!()
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('admin_notif_preferencias_resumo')
              .timeout(_limite) as Map);
      if (mounted) setState(() => _resumo = r);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
    }
  }

  Future<void> _configurar(bool ligado) async {
    setState(() {
      _aGravar = true;
      _erroInterruptor = null;
    });
    try {
      final r = widget.configurar != null
          ? await widget.configurar!(ligado)
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('admin_notif_preferencias_configurar',
                  params: {'p_ligado': ligado})
              .timeout(_limite) as Map);
      if (mounted) setState(() => _resumo = r);
    } catch (e) {
      if (mounted) {
        setState(() => _erroInterruptor =
            'Não deu para ${ligado ? 'ligar' : 'desligar'}: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _procurar() async {
    final q = _busca.text.trim();
    if (q.length < 2) {
      setState(() {
        _fichas = null;
        _erroBusca = 'Escreva pelo menos 2 letras ou números.';
      });
      return;
    }
    setState(() {
      _aProcurar = true;
      _erroBusca = null;
    });
    try {
      final lista = widget.procurar != null
          ? await widget.procurar!(q)
          : ((await Supabase.instance.client
                  .rpc('admin_notif_preferencias_utilizador',
                      params: {'p_busca': q})
                  .timeout(_limite)) as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
      if (mounted) setState(() => _fichas = lista);
    } catch (e) {
      if (mounted) {
        setState(() {
          _fichas = null;
          _erroBusca = 'Não deu para buscar: ${_motivo(e)}';
        });
      }
    } finally {
      if (mounted) setState(() => _aProcurar = false);
    }
  }

  static String _motivo(Object e) => e is TimeoutException
      ? 'o servidor demorou demais. Tente de novo.'
      : '$e';

  static String _nome(String? categoria) =>
      switch (CategoriaNotificacao.daChave(categoria)) {
        CategoriaNotificacao.pedidos => 'Pedidos',
        CategoriaNotificacao.promocoes => 'Promoções',
        CategoriaNotificacao.lojasFavoritas => 'Novidades das lojas favoritas',
        CategoriaNotificacao.checkin =>
          'Lembretes do check-in (presença diária)',
        CategoriaNotificacao.restauranteDoDia => 'Restaurante do dia',
        null => categoria ?? '',
      };

  @override
  Widget build(BuildContext context) {
    final r = _resumo;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BoraScreenAppBar(title: 'Preferências de notificações'),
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
          : r == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _ler,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'O cliente escolhe no Perfil quais avisos quer receber no celular '
                        '(notificações push: o aviso que aparece na tela mesmo com o app fechado). '
                        'Os avisos de pedidos nunca são desligados.',
                        style: TextStyle(
                            fontSize: 14, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: SwitchListTile(
                          key: const Key('notif_prefs_interruptor'),
                          title: const Text('Tela "Notificações" no app do cliente'),
                          subtitle: const Text(
                            'Ligado: o cliente escolhe tipo a tipo. Desligado: volta o botão único '
                            '"Novidades e promoções" e os robôs de avisos ignoram as escolhas novas.',
                          ),
                          activeThumbColor: AppColors.primary,
                          value: r['ligado'] == true,
                          onChanged: _aGravar ? null : _configurar,
                        ),
                      ),
                      if (_erroInterruptor != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_erroInterruptor!,
                              key: const Key('notif_prefs_erro_interruptor'),
                              style: const TextStyle(color: AppColors.error)),
                        ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _Numero('Clientes', '${r['clientes'] ?? 0}'),
                          _Numero('Com celular registrado para receber avisos',
                              '${r['com_aparelho'] ?? 0}'),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Text('Quantos clientes têm cada tipo desligado',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      const Card(
                        child: ListTile(
                          title: Text('Pedidos'),
                          subtitle: Text(
                              'Sempre ligado: o cliente não consegue desligar.'),
                          trailing: Text('0',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      for (final raw in (r['categorias'] as List?) ?? const [])
                        Builder(builder: (_) {
                          final c = Map<String, dynamic>.from(raw as Map);
                          final desligadas = (c['desligadas'] as num?)?.toInt() ?? 0;
                          final porEscolha = (c['por_escolha'] as num?)?.toInt() ?? 0;
                          final resto = desligadas - porEscolha;
                          final motivoResto = c['categoria'] == 'promocoes'
                              ? 'nunca responderam se querem promoções'
                              : 'porque não aceitaram promoções';
                          return Card(
                            child: ListTile(
                              key: Key('notif_prefs_cat_${c['categoria']}'),
                              title: Text(_nome('${c['categoria']}')),
                              subtitle: Text(
                                '$porEscolha por escolha do próprio cliente'
                                '${resto > 0 ? ' · $resto $motivoResto' : ''}',
                              ),
                              trailing: Text('$desligadas',
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800)),
                            ),
                          );
                        }),
                      const SizedBox(height: 20),
                      const Text('Escolha de um cliente',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('notif_prefs_busca'),
                              controller: _busca,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _procurar(),
                              decoration: const InputDecoration(
                                labelText: 'Nome, e-mail ou telefone',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            key: const Key('notif_prefs_buscar'),
                            onPressed: _aProcurar ? null : _procurar,
                            child: Text(_aProcurar ? 'Buscando…' : 'Buscar'),
                          ),
                        ],
                      ),
                      if (_erroBusca != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_erroBusca!,
                              key: const Key('notif_prefs_erro_busca'),
                              style: const TextStyle(color: AppColors.error)),
                        ),
                      if (_fichas != null && _fichas!.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('Nenhum cliente encontrado.'),
                        ),
                      for (final f in _fichas ?? const <Map<String, dynamic>>[])
                        _Ficha(f, nome: _nome),
                    ],
                  ),
                ),
    );
  }
}

class _Ficha extends StatelessWidget {
  const _Ficha(this.f, {required this.nome});

  final Map<String, dynamic> f;
  final String Function(String? categoria) nome;

  @override
  Widget build(BuildContext context) {
    final contacto = [
      if ('${f['email'] ?? ''}'.isNotEmpty) '${f['email']}',
      if ('${f['telefone'] ?? ''}'.isNotEmpty) '${f['telefone']}',
    ].join(' · ');
    return Card(
      key: Key('notif_prefs_ficha_${f['user_id']}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${f['nome'] ?? 'Cliente'}',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700)),
            if (contacto.isNotEmpty)
              Text(contacto,
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            for (final c in CategoriaNotificacao.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      c.sempreLigada || f[c.chave] == true
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_off_outlined,
                      size: 18,
                      color: c.sempreLigada || f[c.chave] == true
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(nome(c.chave))),
                    Text(
                      c.sempreLigada
                          ? 'Sempre ligado'
                          : f[c.chave] == true
                              ? 'Ligado'
                              : 'Desligado',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              f['tem_aparelho'] == true
                  ? 'Tem celular registrado para receber avisos.'
                  : 'Sem celular registrado: nenhum aviso chega, seja qual for a escolha.',
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            if (f['promocoes_respondeu_em'] != null)
              Text(
                'Respondeu sobre promoções em ${dataHoraLisboa(f['promocoes_respondeu_em'])}.',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
            if (f['escolheu_em'] != null)
              Text(
                'Última escolha na tela de notificações: ${dataHoraLisboa(f['escolheu_em'])}.',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.titulo, this.valor);

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 200,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: AppColors.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(valor,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(titulo,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}
