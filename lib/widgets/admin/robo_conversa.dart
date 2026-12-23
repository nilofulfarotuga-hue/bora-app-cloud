// Missão vigias-painel-2026-12-23 (bloco 4) — FALAR COM O ROBÔ (PT-BR).
// Caixa de conversa que aparece na ficha de cada robô (prédio) e no canto do painel (dono-do-painel). O robô responde
// pelo próprio registo (admin_robo_perguntar, sem IA); se for ordem, cria a tarefa no despacho e mostra o número; se for
// "mostra as contas da Jyosmi", abre o ecrã. Se não sabe, pergunta ao Assistente IA do admin que já existe, dentro do
// limite diário (platform_settings robo_conversa_limite_dia); sem limite, diz que não sabe.

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../stores/painel_novo_store.dart';

class MensagemRobo {
  const MensagemRobo({required this.deQuem, required this.texto, this.tarefaId, this.abrir, this.abrirParams = const {}, this.pelaIa = false});
  final String deQuem; // 'danilo' | 'robo'
  final String texto;
  final int? tarefaId;
  final String? abrir;
  final Map<String, dynamic> abrirParams;
  final bool pelaIa;
}

/// Abre a conversa numa folha de baixo.
Future<void> abrirConversaComRobo(BuildContext context, {required String agente, required String nome, String contexto = '', PainelNovoStore? store}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: RoboConversa(agente: agente, nome: nome, contexto: contexto, store: store),
    ),
  );
}

class RoboConversa extends StatefulWidget {
  const RoboConversa({super.key, required this.agente, required this.nome, this.contexto = '', this.store});

  final String agente, nome, contexto;
  final PainelNovoStore? store;

  @override
  State<RoboConversa> createState() => _RoboConversaState();
}

class _RoboConversaState extends State<RoboConversa> {
  late final PainelNovoStore _store = widget.store ?? PainelNovoStore();
  final _texto = TextEditingController();
  final _rolar = ScrollController();
  final List<MensagemRobo> _mensagens = [];
  bool _aEnviar = false;

  static const List<String> sugestoes = ['O que fizeste hoje?', 'Porque estás parado?', 'O que falhou?', 'Quanto custaste esta semana?'];

  @override
  void initState() {
    super.initState();
    _mensagens.add(MensagemRobo(deQuem: 'robo', texto: 'Sou ${widget.nome}. Pergunta o que fiz, porque estou parado, o que falhou ou quanto custei. Se me deres uma ordem (faz, trata, corrige), crio a tarefa e digo o número.'));
  }

  @override
  void dispose() {
    _texto.dispose();
    _rolar.dispose();
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  Future<void> _enviar([String? pronto]) async {
    final t = (pronto ?? _texto.text).trim();
    if (t.isEmpty || _aEnviar) return;
    setState(() {
      _mensagens.add(MensagemRobo(deQuem: 'danilo', texto: t));
      _aEnviar = true;
    });
    _texto.clear();
    _descer();
    try {
      final r = await _store.perguntarAoRobo(widget.agente, t, contexto: widget.contexto);
      if (!mounted) return;
      setState(() => _mensagens.add(MensagemRobo(deQuem: 'robo', texto: r.texto, tarefaId: r.tarefaId, abrir: r.abrir, abrirParams: r.abrirParams, pelaIa: r.pelaIa)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _mensagens.add(MensagemRobo(deQuem: 'robo', texto: 'Não consegui responder: $e')));
    } finally {
      if (mounted) setState(() => _aEnviar = false);
      _descer();
    }
  }

  void _descer() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_rolar.hasClients) _rolar.animateTo(_rolar.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Row(children: [
          const Icon(Icons.smart_toy_outlined, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('Falar com ${widget.nome}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          controller: _rolar,
          padding: const EdgeInsets.all(12),
          itemCount: _mensagens.length,
          itemBuilder: (_, i) => _Bolha(m: _mensagens[i], aoAbrir: (rota, params) => Navigator.of(context).pushNamed(rota, arguments: params.isEmpty ? null : params)),
        ),
      ),
      if (_aEnviar) const LinearProgressIndicator(minHeight: 2),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final s in sugestoes)
            Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(label: Text(s, style: const TextStyle(fontSize: 12)), onPressed: _aEnviar ? null : () => _enviar(s))),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('robo-conversa-caixa'),
              controller: _texto,
              enabled: !_aEnviar,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(hintText: 'Escreve aqui (ex.: "o que fizeste hoje?")', border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)), contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
              onSubmitted: (_) => _enviar(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(key: const Key('robo-conversa-enviar'), onPressed: _aEnviar ? null : () => _enviar(), icon: const Icon(Icons.send)),
        ]),
      ),
    ]);
  }
}

class _Bolha extends StatelessWidget {
  const _Bolha({required this.m, required this.aoAbrir});
  final MensagemRobo m;
  final void Function(String rota, Map<String, dynamic> params) aoAbrir;

  @override
  Widget build(BuildContext context) {
    final meu = m.deQuem == 'danilo';
    return Align(
      alignment: meu ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
        decoration: BoxDecoration(color: meu ? AppColors.primary : AppColors.surface2, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.texto, style: TextStyle(color: meu ? Colors.white : AppColors.textPrimary, fontSize: 14)),
          if (m.tarefaId != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Chip(avatar: const Icon(Icons.assignment_turned_in_outlined, size: 16), label: Text('Tarefa número ${m.tarefaId}'))),
          if (m.abrir != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: FilledButton.tonalIcon(onPressed: () => aoAbrir(m.abrir!, m.abrirParams), icon: const Icon(Icons.open_in_new, size: 16), label: Text('Abrir ${m.abrir}'))),
          if (m.pelaIa) const Padding(padding: EdgeInsets.only(top: 4), child: Text('respondido pela IA do painel', style: TextStyle(fontSize: 10, color: AppColors.textSubtle))),
        ]),
      ),
    );
  }
}

/// O que se manda à IA quando o registo não chega: o lugar do robô no prédio, em texto.
String contextoDoRobo(Map<String, Object?> lugar) {
  final partes = <String>[];
  void p(String k, String r) {
    final v = lugar[k];
    if (v != null && '$v'.isNotEmpty) partes.add('$r: $v');
  }
  p('nome', 'nome'); p('papel', 'papel'); p('chefe', 'chefe'); p('estado', 'estado'); p('estado_cena', 'na cena');
  p('motivo_dormir', 'motivo'); p('ultimo_sinal', 'último sinal'); p('fonte_sinal', 'fonte do sinal'); p('horario', 'horário');
  p('corridas_7d', 'corridas em 7 dias'); p('falhas_7d', 'falhas em 7 dias'); p('chumbos_fiscal_7d', 'chumbos do fiscal'); p('custo_7d_eur', 'custo 7 dias (€)');
  final t = lugar['tarefa'];
  if (t is Map) partes.add('última tarefa: #${t['id']} ${t['titulo']} (${t['estado']}): ${t['resultado'] ?? ''}');
  return partes.join('\n');
}
