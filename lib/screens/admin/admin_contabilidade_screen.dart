// 17/12/2026 (missão equipa-reforco, bloco 7) — ecrã "Contabilidade" do painel admin (PT-BR).
//
// Mostra o que o agente financeiro do Hermes mantém no livro (claude_ai_memoria, páginas contabilidade-*):
//  · o caderno vivo (decisões com o contabilista, pedidos do Hugo em aberto, documentos enviados, o que falta);
//  · as faturas de compra do mês (página contabilidade-compras-AAAA-MM);
//  · o rascunho do próximo fecho mensal (contabilidade-fecho-AAAA-MM-rascunho) e o rascunho da novidade dos ovos;
//  · as regras fiscais com fontes primárias (regras-fiscais-bora).
// Lê pela RPC admin_contabilidade_paginas() (só admins). Nada aqui envia nada ao contabilista: quem envia é a Claude.ai
// com o "manda" do Danilo. Termos técnicos explicados entre parênteses, como manda o painel.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../utils/hora_lisboa.dart';
import '_admin_rpc_errors.dart';

/// Uma página do livro.
class PaginaContabilidade {
  const PaginaContabilidade({required this.pagina, required this.titulo, required this.conteudo, this.atualizadoEm});
  final String pagina;
  final String titulo;
  final String conteudo;
  final DateTime? atualizadoEm;

  factory PaginaContabilidade.fromJson(Map<String, dynamic> j) => PaginaContabilidade(
        pagina: '${j['pagina'] ?? ''}',
        titulo: '${j['titulo'] ?? j['pagina'] ?? ''}',
        conteudo: '${j['conteudo'] ?? ''}',
        atualizadoEm: DateTime.tryParse('${j['atualizado_em'] ?? ''}'),
      );
}

/// Fonte dos dados (trocável nos testes).
abstract class ContabilidadeApi {
  Future<List<PaginaContabilidade>> carregar();
}

class ContabilidadeSupabase implements ContabilidadeApi {
  @override
  Future<List<PaginaContabilidade>> carregar() async {
    final r = await Supabase.instance.client.rpc('admin_contabilidade_paginas');
    if (r is! Map || r['ok'] != true) {
      throw Exception(r is Map ? '${r['error']}' : 'resposta inesperada');
    }
    return [for (final p in (r['paginas'] as List? ?? const [])) PaginaContabilidade.fromJson(Map<String, dynamic>.from(p))];
  }
}

/// "AAAA-MM" de Lisboa do mês em curso.
String mesAtualLisboa(DateTime agora) {
  final l = horaLisboa(agora);
  return '${l.year}-${l.month.toString().padLeft(2, '0')}';
}

/// Secção 3 do caderno ("PEDIDOS DO HUGO") em linhas: cada linha que começa por "- " até à secção seguinte.
List<String> pedidosDoHugo(String caderno) {
  final linhas = caderno.split('\n');
  var dentro = false;
  final out = <String>[];
  for (final l in linhas) {
    final t = l.trim();
    if (RegExp(r'^3\.\s').hasMatch(t) && t.toUpperCase().contains('PEDIDOS')) {
      dentro = true;
      continue;
    }
    if (dentro && RegExp(r'^\d\.\s').hasMatch(t)) break;
    if (dentro && t.startsWith('- ')) out.add(t.substring(2));
  }
  return out;
}

class AdminContabilidadeScreen extends StatefulWidget {
  const AdminContabilidadeScreen({super.key, this.api, this.relogio});
  final ContabilidadeApi? api;
  final DateTime Function()? relogio;

  @override
  State<AdminContabilidadeScreen> createState() => _AdminContabilidadeScreenState();
}

class _AdminContabilidadeScreenState extends State<AdminContabilidadeScreen> {
  late final ContabilidadeApi _api = widget.api ?? ContabilidadeSupabase();
  late Future<List<PaginaContabilidade>> _future = _api.carregar();

  DateTime _agora() => (widget.relogio ?? DateTime.now)();

  PaginaContabilidade? _pagina(List<PaginaContabilidade> ps, String nome) {
    for (final p in ps) {
      if (p.pagina == nome) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final mes = mesAtualLisboa(_agora());
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Contabilidade',
        actions: [
          IconButton(
            key: const ValueKey('contab-recarregar'),
            tooltip: 'Recarregar',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _future = _api.carregar()),
          ),
        ],
      ),
      body: FutureBuilder<List<PaginaContabilidade>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Não deu para ler o caderno: ${humanizeAdminRpcError(snap.error!)}',
                    key: const ValueKey('contab-erro'), style: const TextStyle(color: AppColors.error)),
              ),
            );
          }
          final ps = snap.data ?? const [];
          final caderno = _pagina(ps, 'contabilidade-caderno');
          final compras = _pagina(ps, 'contabilidade-compras-$mes');
          final fecho = _pagina(ps, 'contabilidade-fecho-$mes-rascunho');
          final ovos = _pagina(ps, 'contabilidade-ovos-rascunho');
          final regras = _pagina(ps, 'regras-fiscais-bora');
          final pedidos = caderno == null ? const <String>[] : pedidosDoHugo(caderno.conteudo);
          return DefaultTabController(
            length: 5,
            child: Column(
              children: [
                Material(
                  color: Colors.white,
                  child: TabBar(
                    isScrollable: true,
                    labelColor: AppColors.primaryDark,
                    indicatorColor: AppColors.primary,
                    tabs: [
                      const Tab(text: 'Caderno'),
                      Tab(text: 'Pedidos do Hugo (${pedidos.length})'),
                      const Tab(text: 'Faturas de compra do mês'),
                      const Tab(text: 'Próximo fecho'),
                      const Tab(text: 'Regras fiscais'),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(
                    'Tudo isto é escrito pelo agente financeiro (o robô da contabilidade) no livro comum. Nada daqui vai para o '
                    'contabilista sozinho: quem envia é a Claude.ai quando o Danilo diz "manda".',
                    style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
                  ),
                ),
                Expanded(
                  child: TabBarView(children: [
                    _PaginaTexto(key: const ValueKey('contab-caderno'), pagina: caderno,
                        vazio: 'O caderno ainda não foi escrito (página contabilidade-caderno do livro).'),
                    _ListaPedidos(key: const ValueKey('contab-pedidos'), pedidos: pedidos, atualizado: caderno?.atualizadoEm),
                    _PaginaTexto(key: const ValueKey('contab-compras'), pagina: compras,
                        vazio: 'Ainda não há faturas de compra registadas para $mes (página contabilidade-compras-$mes). '
                            'O agente financeiro apanha-as no email da Bora e no Drive.'),
                    _Rascunhos(key: const ValueKey('contab-fecho'), fecho: fecho, ovos: ovos, mes: mes),
                    _PaginaTexto(key: const ValueKey('contab-regras'), pagina: regras,
                        vazio: 'As regras fiscais ainda não estão no livro (página regras-fiscais-bora).'),
                  ]),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PaginaTexto extends StatelessWidget {
  const _PaginaTexto({super.key, required this.pagina, required this.vazio});
  final PaginaContabilidade? pagina;
  final String vazio;

  @override
  Widget build(BuildContext context) {
    if (pagina == null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(vazio, textAlign: TextAlign.center)));
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(pagina!.titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        if (pagina!.atualizadoEm != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 10),
            child: Text('Atualizado em ${dataHoraLisboa(pagina!.atualizadoEm!.toIso8601String())}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          ),
        SelectableText(pagina!.conteudo, style: const TextStyle(fontSize: 14, height: 1.4)),
      ],
    );
  }
}

class _ListaPedidos extends StatelessWidget {
  const _ListaPedidos({super.key, required this.pedidos, this.atualizado});
  final List<String> pedidos;
  final DateTime? atualizado;

  @override
  Widget build(BuildContext context) {
    if (pedidos.isEmpty) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Nenhum pedido do contabilista em aberto no caderno.', textAlign: TextAlign.center)));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: pedidos.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'O que o Hugo Carvalho (DC Consultores) pediu e ainda não ficou fechado. '
              '${atualizado == null ? '' : 'Caderno atualizado em ${dataHoraLisboa(atualizado!.toIso8601String())}.'}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSubtle),
            ),
          );
        }
        return ListTile(
          key: ValueKey('contab-pedido-${i - 1}'),
          leading: const Icon(Icons.assignment_late_outlined, color: AppColors.accent),
          title: SelectableText(pedidos[i - 1]),
        );
      },
    );
  }
}

class _Rascunhos extends StatelessWidget {
  const _Rascunhos({super.key, required this.fecho, required this.ovos, required this.mes});
  final PaginaContabilidade? fecho;
  final PaginaContabilidade? ovos;
  final String mes;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Rascunho do fecho mensal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text(
          'O agente financeiro escreve o rascunho no dia 1 de cada mês (página contabilidade-fecho-AAAA-MM-rascunho). '
          'Passa sempre pela Claude.ai e pelo Danilo antes de ir ao contabilista.',
          style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
        ),
        const SizedBox(height: 8),
        if (fecho == null)
          Text('Ainda não há rascunho para $mes.', key: const ValueKey('contab-fecho-vazio'))
        else
          SelectableText(fecho!.conteudo, style: const TextStyle(fontSize: 14, height: 1.4)),
        const Divider(height: 32),
        const Text('Novidade para o contabilista: os ovos', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text(
          'Decisão do Danilo (17/12/2026): este texto não se envia agora; vai na mesma mensagem do fecho de dezembro.',
          style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
        ),
        const SizedBox(height: 8),
        if (ovos == null)
          const Text('O rascunho dos ovos ainda não está no livro (página contabilidade-ovos-rascunho).',
              key: ValueKey('contab-ovos-vazio'))
        else
          SelectableText(ovos!.conteudo, key: const ValueKey('contab-ovos'), style: const TextStyle(fontSize: 14, height: 1.4)),
      ],
    );
  }
}
