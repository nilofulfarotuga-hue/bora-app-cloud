import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../services/agenda_estafeta_service.dart';
import '../../services/interruptores_app.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/driver/atalho_estafeta_tile.dart';
import 'mapa_procura_estafeta_screen.dart';

/// Nomes dos dias da semana (1 = segunda … 7 = domingo), em PT-PT; passam por
/// `.tr` no ecrã (o par em inglês está em tool/l10n/traducoes).
const List<String> kDiasSemanaCurtos = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const List<String> kDiasSemanaLongos = [
  'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo',
];

/// O que o estafeta lê quando o servidor recusa uma marcação.
String mensagemErroAgenda(String codigo) {
  switch (codigo) {
    case 'sobreposto':
      return 'Já tens uma marcação nessas horas.'.tr;
    case 'limite_do_dia':
      return 'Já tens 4 marcações nesse dia.'.tr;
    case 'dia_fora':
      return 'Esse dia ainda não se pode marcar.'.tr;
    case 'ja_passou':
      return 'Essas horas já passaram.'.tr;
    case 'horas_invalidas':
      return 'A hora de fim tem de ser depois da hora de início.'.tr;
    case 'desligado':
      return 'O agendamento está desligado neste momento.'.tr;
    case 'nao_e_estafeta':
      return 'Só estafetas aprovados podem marcar.'.tr;
    default:
      return 'Não foi possível marcar. Tenta outra vez.'.tr;
  }
}

/// "Hoje", "Amanhã" ou "Ter 08/12".
String rotuloDia(DateTime dia, DateTime hoje) {
  final d = DateTime(dia.year, dia.month, dia.day);
  final h = DateTime(hoje.year, hoje.month, hoje.day);
  final diff = d.difference(h).inDays;
  if (diff == 0) return 'Hoje'.tr;
  if (diff == 1) return 'Amanhã'.tr;
  return '${kDiasSemanaCurtos[d.weekday - 1].tr} '
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

String _euros(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';

/// nota-90 B27 (06/12/2026) — Melhores horas (era "Agendar e melhores horas").
///
/// Separador "O meu horário" (era "Agendar"): o estafeta marca quando vai estar online ("amanhã das
/// 12 às 15"); o admin vê a cobertura do dia seguinte. É só intenção: não o
/// liga sozinho nem mexe nas ofertas.
/// Separador "Melhores horas": pedidos e ganho médio por hora para cada dia
/// da semana, e as zonas com mais pedidos (ao lado do mapa de procura).
/// Interruptor `feature_agenda_estafeta` (nasce desligado).
class AgendaEstafetaScreen extends StatefulWidget {
  const AgendaEstafetaScreen({super.key, this.service, this.separadorInicial = 0});

  final AgendaEstafetaService? service;

  /// 0 = Melhores horas, 1 = O meu horário (marcar).
  final int separadorInicial;

  @override
  State<AgendaEstafetaScreen> createState() => _AgendaEstafetaScreenState();
}

class _AgendaEstafetaScreenState extends State<AgendaEstafetaScreen> {
  late final AgendaEstafetaService _service = widget.service ?? AgendaEstafetaService();

  AgendaEstafeta? _agenda;
  MelhoresHoras? _melhores;
  String? _erro;
  bool _aGravar = false;
  final Set<String> _aDesmarcar = <String>{};
  bool _mapaLigado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.mapaProcuraEstafeta);

  DateTime? _dia;
  int _inicio = 12;
  int _fim = 15;
  int? _diaSemana;

  @override
  void initState() {
    super.initState();
    _carregar();
    InterruptoresApp.instance.ligado(InterruptoresApp.mapaProcuraEstafeta).then((v) {
      if (mounted && v != _mapaLigado) setState(() => _mapaLigado = v);
    });
  }

  Future<void> _carregar() async {
    try {
      final agenda = await _service.minha();
      MelhoresHoras? melhores;
      try {
        melhores = await _service.melhoresHoras();
      } catch (_) {
        melhores = null; // o gráfico é extra: sem ele, a agenda continua.
      }
      if (!mounted) return;
      setState(() {
        _agenda = agenda;
        _melhores = melhores;
        _erro = null;
        _dia ??= agenda.amanha;
        _diaSemana ??= agenda.amanha.weekday;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _erro = 'Não foi possível abrir a agenda agora. Tenta outra vez daqui a pouco.'.tr);
    }
  }

  void _aviso(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _marcar() async {
    final dia = _dia;
    if (dia == null || _aGravar) return;
    if (_fim <= _inicio) {
      _aviso(mensagemErroAgenda('horas_invalidas'));
      return;
    }
    if (sobrepoe(_agenda?.doDia(dia) ?? const [], _inicio, _fim)) {
      _aviso(mensagemErroAgenda('sobreposto'));
      return;
    }
    setState(() => _aGravar = true);
    String? erro;
    try {
      erro = await _service.marcar(dia, _inicio, _fim);
    } catch (_) {
      erro = 'erro';
    }
    if (!mounted) return;
    setState(() => _aGravar = false);
    if (erro != null) {
      _aviso(mensagemErroAgenda(erro));
      return;
    }
    _aviso('Marcado: {0}, {1}. Obrigado!'.trArgs([rotuloDia(dia, _agenda!.hoje), blocoHoras(_inicio, _fim)]));
    await _carregar();
  }

  Future<void> _cancelar(MarcacaoAgenda m) async {
    // Segundo toque enquanto o primeiro ainda corre: ignora (o servidor diria
    // nao_encontrado e o estafeta via "Não foi possível" depois de "Desmarcado.").
    if (!_aDesmarcar.add(m.id)) return;
    String? erro;
    try {
      erro = await _service.cancelar(m.id);
    } catch (_) {
      erro = 'erro';
    }
    if (!mounted) return;
    if (erro != null) {
      _aDesmarcar.remove(m.id);
      _aviso('Não foi possível desmarcar. Tenta outra vez.'.tr);
      return;
    }
    _aviso('Desmarcado.'.tr);
    await _carregar();
    _aDesmarcar.remove(m.id);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.separadorInicial,
      child: Scaffold(
        backgroundColor: context.tema.fundo,
        // topo-estafeta-uber (08/12/2026): era "Agendar e melhores horas", com
        // "Agendar" primeiro. O Danilo achou confuso: abre-se agora no que o
        // estafeta procura (as melhores horas) e marcar fica em "O meu horário".
        appBar: BoraScreenAppBar(
          title: 'Melhores horas'.tr,
          bottom: TabBar(
            labelColor: context.tema.sobreBarraTopo,
            unselectedLabelColor: context.tema.sobreBarraTopo.withValues(alpha: 0.75),
            indicatorColor: context.tema.sobreBarraTopo,
            labelStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            tabs: [
              Tab(key: const Key('agenda_tab_melhores'), text: 'Melhores horas'.tr),
              Tab(key: const Key('agenda_tab_agendar'), text: 'O meu horário'.tr),
            ],
          ),
        ),
        body: _erro != null
            ? _Mensagem(_erro!, chave: const Key('agenda_erro'))
            : _agenda == null
                ? const Center(child: CircularProgressIndicator())
                : !_agenda!.ligado
                    ? _Mensagem('O agendamento está desligado neste momento.'.tr)
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            child: ComoFuncionaEstafeta(
                              key: const Key('agenda_como_funciona'),
                              texto:
                                  'Vê a que horas e em que zonas há mais pedidos em cada dia da semana. Se quiseres, marca quando vais estar online: ajuda a Bora a ter estafetas que cheguem. Não te liga sozinho.'
                                      .tr,
                            ),
                          ),
                          Expanded(
                            child: TabBarView(
                                children: [_separadorMelhores(), _separadorAgendar()]),
                          ),
                        ],
                      ),
      ),
    );
  }

  // ── Agendar ───────────────────────────────────────────────────────────────
  Widget _separadorAgendar() {
    final agenda = _agenda!;
    final dias = [
      for (var i = 0; i <= agenda.maxDias; i++)
        DateTime(agenda.hoje.year, agenda.hoje.month, agenda.hoje.day + i),
    ];
    final dia = _dia ?? agenda.amanha;
    final eHoje = mesmoDia(dia, agenda.hoje);
    final sugestao = _melhores == null
        ? const <HoraProcura>[]
        : melhoresHorasDoDia(_melhores!.horas, dia.weekday);
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Quando vais estar online?'.tr,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            'Ajuda a Bora a saber quantos estafetas vai haver. Não te liga sozinho: no dia, ficas online como sempre.'.tr,
            style: TextStyle(fontSize: 15, color: context.tema.textoSecundario, height: 1.3),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ListView.separated(
              key: const Key('agenda_dias'),
              scrollDirection: Axis.horizontal,
              itemCount: dias.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final d = dias[i];
                return ChoiceChip(
                  key: Key('agenda_dia_$i'),
                  label: Text(rotuloDia(d, agenda.hoje), style: const TextStyle(fontSize: 15)),
                  selected: mesmoDia(d, dia),
                  selectedColor: context.tema.marca.withValues(alpha: 0.18),
                  onSelected: (_) => setState(() => _dia = d),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Das'.tr, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              DropdownButton<int>(
                key: const Key('agenda_inicio'),
                value: _inicio,
                items: [
                  for (var h = eHoje ? agenda.horaAgora : 0; h < 24; h++)
                    DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}h')),
                  if (eHoje && _inicio < agenda.horaAgora)
                    DropdownMenuItem(value: _inicio, child: Text('${_inicio.toString().padLeft(2, '0')}h')),
                ],
                onChanged: (v) => setState(() {
                  _inicio = v ?? _inicio;
                  if (_fim <= _inicio) _fim = (_inicio + 3).clamp(1, 24);
                }),
              ),
              const SizedBox(width: 16),
              Text('às'.tr, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              DropdownButton<int>(
                key: const Key('agenda_fim'),
                value: _fim,
                items: [
                  for (var h = 1; h <= 24; h++)
                    DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}h')),
                ],
                onChanged: (v) => setState(() => _fim = v ?? _fim),
              ),
            ],
          ),
          if (sugestao.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Neste dia da semana, as melhores horas costumam ser: {0}.'.trArgs([
                sugestao.map((h) => '${h.hora.toString().padLeft(2, '0')}h').join(', '),
              ]),
              key: const Key('agenda_sugestao'),
              style: TextStyle(fontSize: 15, color: context.tema.textoSecundario),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const Key('agenda_marcar'),
              style: FilledButton.styleFrom(
                backgroundColor: context.tema.acao,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.tema.raioBotao)),
              ),
              onPressed: _aGravar ? null : _marcar,
              child: _aGravar
                  ? SizedBox(
                      width: 22, height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: context.tema.sobreAcao))
                  : Text('Marcar {0}, {1}'.trArgs([rotuloDia(dia, agenda.hoje), blocoHoras(_inicio, _fim)]),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 24),
          Text('As tuas marcações'.tr,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          if (agenda.marcacoes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Ainda não marcaste nada.'.tr,
                  key: const Key('agenda_vazia'),
                  style: TextStyle(fontSize: 15, color: context.tema.textoSecundario)),
            ),
          for (final m in agenda.marcacoes)
            Card(
              key: Key('agenda_marcacao_${m.id}'),
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: Icon(Icons.event_available_outlined, color: context.tema.marcaTexto),
                title: Text('${rotuloDia(m.dia, agenda.hoje)} · ${blocoHoras(m.horaInicio, m.horaFim)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                trailing: IconButton(
                  key: Key('agenda_desmarcar_${m.id}'),
                  tooltip: 'Desmarcar'.tr,
                  icon: const Icon(Icons.close),
                  onPressed: () => _cancelar(m),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Melhores horas ────────────────────────────────────────────────────────
  Widget _separadorMelhores() {
    final m = _melhores;
    if (m == null) {
      return _Mensagem('Não foi possível ler as melhores horas agora.'.tr);
    }
    final dow = _diaSemana ?? _agenda!.amanha.weekday;
    final horas = horasDoDiaSemana(m.horas, dow);
    final top = melhoresHorasDoDia(m.horas, dow);
    final topHoras = {for (final h in top) h.hora};
    final maximo = horas.fold<int>(0, (a, h) => h.pedidos > a ? h.pedidos : a);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 48,
          child: ListView.separated(
            key: const Key('melhores_dias_semana'),
            scrollDirection: Axis.horizontal,
            itemCount: 7,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ChoiceChip(
              key: Key('melhores_dow_${i + 1}'),
              label: Text(kDiasSemanaCurtos[i].tr, style: const TextStyle(fontSize: 15)),
              selected: dow == i + 1,
              selectedColor: context.tema.marca.withValues(alpha: 0.18),
              onSelected: (_) => setState(() => _diaSemana = i + 1),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          label: 'Gráfico de pedidos por hora'.tr,
          child: SizedBox(
            key: const Key('melhores_grafico'),
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final h in horas)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          key: Key('barra_${h.hora}'),
                          height: maximo == 0 ? 2 : 2 + 118 * h.pedidos / maximo,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: topHoras.contains(h.hora)
                                ? context.tema.marca
                                : context.tema.marca.withValues(alpha: 0.25),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 18,
                          child: h.hora % 3 == 0
                              ? FittedBox(
                                  child: Text('${h.hora}h',
                                      style: TextStyle(fontSize: 11, color: context.tema.textoSecundario)),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('{0}: as melhores horas'.trArgs([kDiasSemanaLongos[dow - 1].tr]),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        if (top.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Ainda não há pedidos suficientes neste dia da semana.'.tr,
                key: const Key('melhores_vazio'),
                style: TextStyle(fontSize: 15, color: context.tema.textoSecundario)),
          ),
        for (final h in top)
          ListTile(
            key: Key('melhor_hora_${h.hora}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.schedule, color: context.tema.marcaTexto),
            title: Text(blocoHoras(h.hora, h.hora + 1),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            subtitle: Text('{0} pedidos nos últimos {1} dias'.trArgs([h.pedidos, m.dias]),
                style: const TextStyle(fontSize: 15)),
            trailing: h.ganhoMedio == null
                ? null
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_euros(h.ganhoMedio!),
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w800, color: context.tema.marcaTexto)),
                      Text('ganho médio'.tr,
                          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario)),
                    ],
                  ),
          ),
        const Divider(height: 32),
        Text('Zonas com mais pedidos'.tr,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        for (var i = 0; i < m.zonas.length; i++)
          ListTile(
            key: Key('melhor_zona_$i'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: context.tema.marca.withValues(alpha: 0.15),
              child: Text('${i + 1}',
                  style: TextStyle(color: context.tema.marcaTexto, fontWeight: FontWeight.w800)),
            ),
            title: Text(
                m.zonas[i].pertoDe == null
                    ? 'Zona {0}'.trArgs([i + 1])
                    : 'Perto de {0}'.trArgs([m.zonas[i].pertoDe]),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            subtitle: Text('{0} pedidos'.trArgs([m.zonas[i].pedidos]),
                style: const TextStyle(fontSize: 15)),
          ),
        if (_mapaLigado) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('melhores_ver_mapa'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const MapaProcuraEstafetaScreen())),
            icon: const Icon(Icons.map_outlined),
            label: Text('Ver no mapa de procura'.tr, style: const TextStyle(fontSize: 16)),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Pedidos de loja dos últimos {0} dias. A zona é a da loja onde se recolhe, nunca a casa do cliente.'.trArgs([m.dias]),
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario, height: 1.3),
        ),
      ],
    );
  }
}

class _Mensagem extends StatelessWidget {
  const _Mensagem(this.texto, {this.chave});
  final String texto;
  final Key? chave;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(texto, key: chave, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ),
      );
}

/// Atalho na grelha do topo do ecrã do estafeta. Some com
/// `feature_agenda_estafeta` desligado.
class BotaoAgendaEstafeta extends StatefulWidget {
  const BotaoAgendaEstafeta({super.key, this.largura});

  /// Largura do ladrilho na grelha (null = largura toda).
  final double? largura;

  @override
  State<BotaoAgendaEstafeta> createState() => _BotaoAgendaEstafetaState();
}

class _BotaoAgendaEstafetaState extends State<BotaoAgendaEstafeta> {
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.agendaEstafeta);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance.ligado(InterruptoresApp.agendaEstafeta).then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    // topo-estafeta-uber (08/12/2026): era "Agendar e melhores horas".
    return AtalhoEstafetaTile(
      key: const Key('btn_agenda_estafeta'),
      largura: widget.largura,
      icone: Icons.event_note_outlined,
      titulo: 'Melhores horas'.tr,
      descricao: 'Quando há mais pedidos e marcar o teu horário'.tr,
      aoTocar: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AgendaEstafetaScreen())),
    );
  }
}
