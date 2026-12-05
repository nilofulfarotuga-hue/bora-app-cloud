// PAINEL ADMIN (PT-BR) — Página inicial viva (nota-90-2026-12-05 · B10).
// A página inicial do cliente muda com a hora, o tempo na Guarda e os eventos do
// dia. Aqui o admin: liga e desliga cada parte em separado, vê o tempo que o
// servidor leu, vê o que a página mostra em cada horário (a mesma função pura que
// o app usa: oQueMostrarAgora) e cria, muda, liga e desliga os eventos.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/inicio_vivo.dart';
import '../../services/interruptores_app.dart';
import '../../utils/hora_lisboa.dart';
import '../../utils/inicio_vivo.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// "2026-12-25" → "25/12/2026"; devolve o texto tal como veio se não for uma data.
String diaParaMostrar(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${iso ?? ''}');
  return m == null ? '${iso ?? ''}' : '${m[3]}/${m[2]}/${m[1]}';
}

/// "25/12/2026" → "2026-12-25"; `null` se não for um dia que existe.
String? diaParaGuardar(String texto) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(texto.trim());
  if (m == null) return null;
  final d = int.parse(m[1]!), mes = int.parse(m[2]!), a = int.parse(m[3]!);
  final data = DateTime.utc(a, mes, d);
  if (data.year != a || data.month != mes || data.day != d) return null;
  String dd(int n) => n.toString().padLeft(2, '0');
  return '$a-${dd(mes)}-${dd(d)}';
}

const Map<String, String> _tiposDeEvento = {
  'jogo': 'Jogo do Guarda FC',
  'feriado_nacional': 'Feriado nacional',
  'feriado_municipal': 'Feriado municipal',
  'outro': 'Outro',
};

const Map<String, String> _tiposDeDestino = {
  'categoria': 'Uma categoria',
  'cozinha': 'Um tipo de comida',
  'loja': 'Uma loja (pelo código)',
  'produto': 'Um produto (pelo código)',
  'pesquisa': 'A busca, já com uma palavra',
};

/// As categorias que a função do servidor aceita (admin_inicio_vivo_evento_guardar).
const Map<String, String> _categorias = {
  'restaurantes': 'Restaurantes',
  'supermercados': 'Supermercados',
  'farmacia': 'Farmácia',
  'lojas': 'Lojas',
  'festas': 'Festas',
  'sobremesas': 'Sobremesas',
  'servicos': 'Serviços',
  'limpeza': 'Limpeza',
  'casa': 'Casa',
};

class AdminInicioVivoScreen extends StatefulWidget {
  const AdminInicioVivoScreen({
    super.key,
    this.carregar,
    this.configurar,
    this.guardarEvento,
    this.pedirTempo,
    this.relogio,
  });

  /// Só para testes: respostas sem ir ao servidor.
  final Future<Map<String, dynamic>> Function()? carregar;
  final Future<Map<String, dynamic>> Function(String chave, Object valor)?
      configurar;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> evento)?
      guardarEvento;
  final Future<Map<String, dynamic>> Function()? pedirTempo;

  /// Relógio de Lisboa (para marcar o horário de agora).
  final DateTime Function()? relogio;

  @override
  State<AdminInicioVivoScreen> createState() => _AdminInicioVivoScreenState();
}

class _AdminInicioVivoScreenState extends State<AdminInicioVivoScreen> {
  static const Duration _limite = Duration(seconds: 15);

  final TextEditingController _frio = TextEditingController();
  final TextEditingController _calor = TextEditingController();

  Map<String, dynamic>? _resumo;
  String? _erro;
  String? _erroInterruptor;
  String? _erroLimites;
  String? _avisoTempo;
  String? _erroEvento;
  bool _aGravar = false;
  bool _comPedidos = true;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void dispose() {
    _frio.dispose();
    _calor.dispose();
    super.dispose();
  }

  static String _motivo(Object e) {
    if (e is TimeoutException) return 'o servidor demorou demais. Tente de novo.';
    final texto = e is PostgrestException ? e.message : '$e';
    // O servidor responde "codigo_do_erro: frase": mostra-se só a frase.
    final m = RegExp(r'^[a-z_]+:\s*(.+)$', dotAll: true).firstMatch(texto);
    return m == null ? texto : m[1]!;
  }

  static String _graus(Object? v) {
    final n = v is num ? v : num.tryParse('${v ?? ''}');
    if (n == null) return '';
    return n == n.roundToDouble() ? n.round().toString() : '$n';
  }

  void _receber(Map<String, dynamic> r) {
    _resumo = r;
    _frio.text = _graus(r['frio_ate']);
    _calor.text = _graus(r['calor_desde']);
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final r = widget.carregar != null
          ? await widget.carregar!()
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('admin_inicio_vivo_resumo')
              .timeout(_limite) as Map);
      if (mounted) setState(() => _receber(r));
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
    }
  }

  Future<Map<String, dynamic>> _mandarConfigurar(String chave, Object valor) async =>
      widget.configurar != null
          ? await widget.configurar!(chave, valor)
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('admin_inicio_vivo_configurar',
                  params: {'p_chave': chave, 'p_valor': valor})
              .timeout(_limite) as Map);

  Future<void> _mudarInterruptor(String chave, bool ligado) async {
    setState(() {
      _aGravar = true;
      _erroInterruptor = null;
    });
    try {
      final r = await _mandarConfigurar(chave, ligado);
      if (mounted) setState(() => _receber(r));
    } catch (e) {
      if (mounted) {
        setState(() => _erroInterruptor =
            'Não deu para ${ligado ? 'ligar' : 'desligar'}: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _salvarLimite(String chave, TextEditingController campo) async {
    final n = num.tryParse(campo.text.trim().replaceAll(',', '.'));
    if (n == null) {
      setState(() => _erroLimites = 'Escreva os graus em número (exemplo: 10).');
      return;
    }
    setState(() {
      _aGravar = true;
      _erroLimites = null;
    });
    try {
      final r = await _mandarConfigurar(chave, n);
      if (mounted) setState(() => _receber(r));
    } catch (e) {
      if (mounted) {
        setState(() => _erroLimites = 'Não deu para salvar: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _pedirTempo() async {
    setState(() {
      _aGravar = true;
      _avisoTempo = null;
    });
    try {
      final r = widget.pedirTempo != null
          ? await widget.pedirTempo!()
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('inicio_vivo_tempo_pedir')
              .timeout(_limite) as Map);
      if (!mounted) return;
      setState(() => _avisoTempo = r['pedido'] == true
          ? 'Pedido enviado. A leitura nova chega em alguns segundos: puxe a tela para baixo para recarregar.'
          : r['motivo'] == 'desligado'
              ? 'Não pedi: a página viva ou o tempo estão desligados.'
              : 'Não deu para pedir a leitura: ${r['erro'] ?? 'sem resposta do servidor'}.');
    } catch (e) {
      if (mounted) {
        setState(() => _avisoTempo = 'Não deu para pedir a leitura: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<Map<String, dynamic>> _mandarEvento(Map<String, dynamic> evento) async =>
      widget.guardarEvento != null
          ? await widget.guardarEvento!(evento)
          : Map<String, dynamic>.from(await Supabase.instance.client
              .rpc('admin_inicio_vivo_evento_guardar', params: evento)
              .timeout(_limite) as Map);

  static Map<String, dynamic> _parametros(Map<String, dynamic> e, {bool? ativo}) => {
        'p_id': e['id'],
        'p_dia': e['dia'],
        'p_tipo': e['tipo'],
        'p_titulo': e['titulo'],
        'p_subtitulo': e['subtitulo'],
        'p_tipo_destino': e['tipo_destino'],
        'p_destino': e['destino'],
        'p_ativo': ativo ?? e['ativo'] == true,
        'p_titulo_en': e['titulo_en'],
        'p_subtitulo_en': e['subtitulo_en'],
      };

  Future<void> _ligarEvento(Map<String, dynamic> e, bool ativo) async {
    setState(() {
      _aGravar = true;
      _erroEvento = null;
    });
    try {
      final r = await _mandarEvento(_parametros(e, ativo: ativo));
      if (mounted) setState(() => _receber(r));
    } catch (err) {
      if (mounted) {
        setState(() => _erroEvento =
            'Não deu para ${ativo ? 'ligar' : 'desligar'} o evento: ${_motivo(err)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _abrirFicha([Map<String, dynamic>? evento]) async {
    final r = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _FichaEvento(
        evento: evento,
        hoje: '${_resumo?['hoje'] ?? ''}',
        guardar: _mandarEvento,
        motivo: _motivo,
      ),
    );
    if (r != null && mounted) setState(() => _receber(r));
  }

  bool _ligado(String chave) =>
      (_resumo?['interruptores'] as Map?)?[chave] == true;

  /// O tempo que a página está mesmo a usar: ligado no painel e lido há menos de 3 horas.
  TempoGuarda? get _tempoQueVale {
    final t = _resumo?['tempo'];
    if (t is! Map || t['fresco'] != true) return null;
    if (!_ligado(InterruptoresApp.inicioVivoTempo)) return null;
    return TempoGuarda.doServidor(t);
  }

  LimitesDoTempo get _limites =>
      LimitesDoTempo.doServidor(_resumo?['frio_ate'], _resumo?['calor_desde']);

  List<Map<String, dynamic>> get _eventos => [
        for (final e in (_resumo?['eventos'] as List?) ?? const [])
          Map<String, dynamic>.from(e as Map),
      ];

  bool get _temEventoHoje =>
      _ligado(InterruptoresApp.inicioVivoEventos) &&
      _eventos.any((e) => e['dia'] == _resumo?['hoje'] && e['ativo'] == true);

  static String _nomeDaFaixa(FaixaHoraria f) => switch (f) {
        FaixaHoraria.pequenoAlmoco => 'Café da manhã (06:00 às 10:59)',
        FaixaHoraria.almoco => 'Almoço (11:00 às 14:59)',
        FaixaHoraria.lanche => 'Lanche (15:00 às 18:59)',
        FaixaHoraria.jantar => 'Jantar (19:00 às 22:59)',
        FaixaHoraria.noite => 'Noite (23:00 às 05:59)',
      };

  static String _nomeDaSeccao(SeccaoInicio s) => switch (s) {
        SeccaoInicio.evento => 'Faixa do evento do dia',
        SeccaoInicio.habituais => 'Os meus habituais (pedidos repetidos em um toque)',
        SeccaoInicio.tempo => 'Sugestão do tempo',
        SeccaoInicio.destaqueDaHora => 'Destaque do horário',
        SeccaoInicio.paraTi => '"Para ti" (pratos e lojas do próprio cliente)',
        SeccaoInicio.checkin => 'Check-in diário (presença)',
        SeccaoInicio.categorias => 'Categorias',
        SeccaoInicio.receita => 'Receita do dia',
        SeccaoInicio.faixas => 'Faixas (banners: as imagens que passam sozinhas)',
        SeccaoInicio.lojas => 'Lojas (pede outra vez, mais pedidos, todas as lojas)',
      };

  static String _nomeDoTempo(EstadoDoTempo? e) => switch (e) {
        EstadoDoTempo.chuvaEFrio => 'chuva e frio: puxa sopas e pratos quentes',
        EstadoDoTempo.chuva => 'chuva: puxa sopas e pratos quentes',
        EstadoDoTempo.frio => 'frio: puxa sopas e pratos quentes',
        EstadoDoTempo.calor => 'calor: puxa sorvetes e bebidas',
        EstadoDoTempo.ameno => 'ameno: não puxa nada, a sugestão do tempo não aparece',
        null => 'sem leitura que valha: a sugestão do tempo não aparece',
      };

  static String _descreveDestino(Map<String, dynamic> e) {
    final destino = '${e['destino'] ?? ''}';
    return switch ('${e['tipo_destino']}') {
      'categoria' => 'abre a categoria ${_categorias[destino] ?? destino}',
      'cozinha' => 'abre o tipo de comida "$destino"',
      'loja' => 'abre a loja $destino',
      'produto' => 'abre o produto $destino',
      'pesquisa' => 'abre a busca por "$destino"',
      _ => 'abre $destino',
    };
  }

  Widget _interruptor(String chave, String titulo, String explicacao) =>
      SwitchListTile(
        key: Key('inicio_vivo_sw_$chave'),
        title: Text(titulo),
        subtitle: Text(explicacao),
        activeThumbColor: AppColors.primary,
        value: _ligado(chave),
        onChanged: _aGravar ? null : (v) => _mudarInterruptor(chave, v),
      );

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(t,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );

  Widget _campoGraus(String chave, String rotulo, TextEditingController c) => Row(
        children: [
          Expanded(
            child: TextField(
              key: Key('inicio_vivo_campo_$chave'),
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(
                  signed: true, decimal: true),
              decoration: InputDecoration(
                labelText: rotulo,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: Key('inicio_vivo_salvar_$chave'),
            onPressed: _aGravar ? null : () => _salvarLimite(chave, c),
            child: const Text('Salvar'),
          ),
        ],
      );

  Widget _cartaoTempo(Map<String, dynamic> r) {
    final t = r['tempo'];
    final String linha;
    if (t is! Map) {
      linha = 'Ainda não há nenhuma leitura do tempo.';
    } else {
      linha = '${_graus(t['temperatura'])} °C, '
          '${t['chuva'] == true ? 'chovendo' : 'sem chuva'}. '
          'Lido em ${dataHoraLisboa(t['lido_em'])} (hora de Lisboa)'
          '${t['fresco'] == true ? '.' : ': leitura com mais de 3 horas, a página não usa.'}';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(linha, key: const Key('inicio_vivo_tempo_agora')),
            const SizedBox(height: 4),
            Text(
              'Conta como ${_nomeDoTempo(estadoDoTempo(_tempoQueVale, limites: _limites))}.',
              key: const Key('inicio_vivo_tempo_conta_como'),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('inicio_vivo_atualizar_tempo'),
              onPressed: _aGravar ? null : _pedirTempo,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Atualizar agora'),
            ),
            if (_avisoTempo != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_avisoTempo!,
                    key: const Key('inicio_vivo_aviso_tempo'),
                    style: const TextStyle(fontSize: 13)),
              ),
            const SizedBox(height: 12),
            _campoGraus('inicio_vivo_frio_ate_graus',
                'Conta como frio até (°C)', _frio),
            const SizedBox(height: 8),
            _campoGraus('inicio_vivo_calor_desde_graus',
                'Conta como calor a partir de (°C)', _calor),
            if (_erroLimites != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erroLimites!,
                    key: const Key('inicio_vivo_erro_limites'),
                    style: const TextStyle(color: AppColors.error)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cartaoFaixa(FaixaHoraria f, FaixaHoraria agora) {
    final viva = _ligado(InterruptoresApp.inicioVivo);
    final seccoes = viva
        ? oQueMostrarAgora(
            faixa: f,
            temPedidos: _comPedidos,
            tempo: puxaoDoTempo(estadoDoTempo(_tempoQueVale, limites: _limites)),
            temEvento: _temEventoHoje,
            paraTiLigado: _ligado(InterruptoresApp.inicioVivoParaTi),
          )
        : ordemDeSempre;
    return Card(
      key: Key('inicio_vivo_faixa_${f.name}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_nomeDaFaixa(f),
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700)),
                ),
                if (f == agora)
                  const Text('agora',
                      key: Key('inicio_vivo_faixa_agora'),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark)),
              ],
            ),
            if (viva)
              Text('Destaque: "${destaqueDaHora(f).titulo}"',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            for (var i = 0; i < seccoes.length; i++)
              Text('${i + 1}. ${_nomeDaSeccao(seccoes[i])}',
                  style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _linhaEvento(Map<String, dynamic> e) {
    final segunda = '${e['subtitulo'] ?? ''}';
    return Card(
      key: Key('inicio_vivo_evento_${e['id']}'),
      child: ListTile(
        title: Text('${diaParaMostrar(e['dia'])} · ${e['titulo']}'),
        subtitle: Text(
          '${_tiposDeEvento['${e['tipo']}'] ?? e['tipo']}'
          '${segunda.isEmpty ? '' : ' · $segunda'}\n'
          'Ao tocar, ${_descreveDestino(e)}.',
        ),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('inicio_vivo_evento_mudar_${e['id']}'),
              tooltip: 'Mudar',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _aGravar ? null : () => _abrirFicha(e),
            ),
            Switch(
              key: Key('inicio_vivo_evento_ativo_${e['id']}'),
              activeThumbColor: AppColors.primary,
              value: e['ativo'] == true,
              onChanged: _aGravar ? null : (v) => _ligarEvento(e, v),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _resumo;
    final agora = faixaDaHora(
        (widget.relogio ?? () => horaLisboa(DateTime.now()))());
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BoraScreenAppBar(title: 'Página inicial viva'),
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
                        'A página inicial do cliente muda com a hora, com o tempo na Guarda '
                        'e com os eventos do dia, e cumprimenta o cliente pelo nome. '
                        'Tudo o que aparece leva a uma página de venda.',
                        style: TextStyle(
                            fontSize: 14, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          children: [
                            _interruptor(
                              InterruptoresApp.inicioVivo,
                              'Página inicial viva',
                              'Ligado: a página muda com a hora, o tempo e os eventos. '
                                  'Desligado: a página fica exatamente como era antes.',
                            ),
                            _interruptor(
                              InterruptoresApp.inicioVivoTempo,
                              'Tempo na Guarda',
                              'Chuva e frio puxam sopas e pratos quentes; calor puxa sorvetes e bebidas.',
                            ),
                            _interruptor(
                              InterruptoresApp.inicioVivoEventos,
                              'Eventos e feriados',
                              'Uma faixa discreta no dia do evento (feriado, jogo do Guarda FC).',
                            ),
                            _interruptor(
                              InterruptoresApp.inicioVivoParaTi,
                              '"Para ti"',
                              'Pratos e lojas pelos pedidos do próprio cliente. Só aparece para quem já pediu.',
                            ),
                          ],
                        ),
                      ),
                      if (_erroInterruptor != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_erroInterruptor!,
                              key: const Key('inicio_vivo_erro_interruptor'),
                              style: const TextStyle(color: AppColors.error)),
                        ),
                      _titulo('Tempo na Guarda agora'),
                      _cartaoTempo(r),
                      _titulo('O que a página mostra em cada horário'),
                      const Text(
                        'A ordem das partes da página, de cima para baixo, com o tempo e os eventos de hoje.',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<bool>(
                        key: const Key('inicio_vivo_ver_como'),
                        segments: const [
                          ButtonSegment(
                              value: true, label: Text('Cliente que já pediu')),
                          ButtonSegment(
                              value: false,
                              label: Text('Visitante ou cliente novo')),
                        ],
                        selected: {_comPedidos},
                        onSelectionChanged: (s) =>
                            setState(() => _comPedidos = s.first),
                      ),
                      const SizedBox(height: 8),
                      if (!_ligado(InterruptoresApp.inicioVivo))
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'A página viva está desligada: o cliente vê a página de antes, igual em todos os horários.',
                            key: Key('inicio_vivo_aviso_desligada'),
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      for (final f in FaixaHoraria.values) _cartaoFaixa(f, agora),
                      _titulo('Eventos'),
                      const Text(
                        'Feriados, jogos do Guarda FC e outros dias especiais. No dia, a página mostra uma faixa '
                        'com o título; ao tocar, o cliente vai para o destino escolhido. '
                        'Para tirar um evento, desligue: ele fica guardado.',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          key: const Key('inicio_vivo_evento_novo'),
                          onPressed: _aGravar ? null : () => _abrirFicha(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Adicionar evento'),
                        ),
                      ),
                      if (_erroEvento != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_erroEvento!,
                              key: const Key('inicio_vivo_erro_evento'),
                              style: const TextStyle(color: AppColors.error)),
                        ),
                      const SizedBox(height: 8),
                      if (_eventos.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('Nenhum evento da última semana para a frente.'),
                        ),
                      for (final e in _eventos) _linhaEvento(e),
                    ],
                  ),
                ),
    );
  }
}

/// Ficha para criar ou mudar um evento. Fecha devolvendo o resumo novo do servidor.
class _FichaEvento extends StatefulWidget {
  const _FichaEvento({
    required this.evento,
    required this.hoje,
    required this.guardar,
    required this.motivo,
  });

  final Map<String, dynamic>? evento;
  final String hoje;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> evento) guardar;
  final String Function(Object erro) motivo;

  @override
  State<_FichaEvento> createState() => _FichaEventoState();
}

class _FichaEventoState extends State<_FichaEvento> {
  late final Map<String, dynamic> _e = widget.evento ?? const {};
  late final TextEditingController _dia = TextEditingController(
      text: diaParaMostrar(_e['dia'] ?? widget.hoje));
  late final TextEditingController _titulo =
      TextEditingController(text: '${_e['titulo'] ?? ''}');
  late final TextEditingController _segunda =
      TextEditingController(text: '${_e['subtitulo'] ?? ''}');
  late final TextEditingController _tituloEn =
      TextEditingController(text: '${_e['titulo_en'] ?? ''}');
  late final TextEditingController _segundaEn =
      TextEditingController(text: '${_e['subtitulo_en'] ?? ''}');
  late final TextEditingController _destino = TextEditingController(
      text: _e['tipo_destino'] == 'categoria' ? '' : '${_e['destino'] ?? ''}');
  late String _tipo =
      _tiposDeEvento.containsKey(_e['tipo']) ? '${_e['tipo']}' : 'jogo';
  late String _tipoDestino = _tiposDeDestino.containsKey(_e['tipo_destino'])
      ? '${_e['tipo_destino']}'
      : 'categoria';
  late String _categoria =
      _e['tipo_destino'] == 'categoria' && _categorias.containsKey(_e['destino'])
          ? '${_e['destino']}'
          : 'restaurantes';
  late bool _ativo = widget.evento == null || _e['ativo'] == true;
  bool _aGuardar = false;
  String? _erro;

  @override
  void dispose() {
    for (final c in [_dia, _titulo, _segunda, _tituloEn, _segundaEn, _destino]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    final dia = diaParaGuardar(_dia.text);
    final titulo = _titulo.text.trim();
    final destino =
        _tipoDestino == 'categoria' ? _categoria : _destino.text.trim();
    final String? falta = dia == null
        ? 'Escreva o dia assim: 25/12/2026.'
        : titulo.isEmpty
            ? 'Escreva o título do evento.'
            : destino.isEmpty
                ? 'Diga para onde o cliente vai ao tocar: sem destino o evento não aparece.'
                : null;
    if (falta != null) {
      setState(() => _erro = falta);
      return;
    }
    setState(() {
      _aGuardar = true;
      _erro = null;
    });
    try {
      final r = await widget.guardar({
        'p_id': _e['id'],
        'p_dia': dia,
        'p_tipo': _tipo,
        'p_titulo': titulo,
        'p_subtitulo': _segunda.text.trim(),
        'p_tipo_destino': _tipoDestino,
        'p_destino': destino,
        'p_ativo': _ativo,
        'p_titulo_en': _tituloEn.text.trim(),
        'p_subtitulo_en': _segundaEn.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(r);
    } catch (e) {
      if (mounted) {
        setState(() {
          _aGuardar = false;
          _erro = 'Não deu para salvar: ${widget.motivo(e)}';
        });
      }
    }
  }

  Widget _campo(String chave, String rotulo, TextEditingController c,
          {String? ajuda, int? maximo}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          key: Key('evento_campo_$chave'),
          controller: c,
          maxLength: maximo,
          decoration: InputDecoration(
            labelText: rotulo,
            helperText: ajuda,
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.evento == null ? 'Adicionar evento' : 'Mudar evento'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _campo('dia', 'Dia (DD/MM/AAAA)', _dia),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('evento_tipo'),
                isExpanded: true,
                initialValue: _tipo,
                decoration: const InputDecoration(
                    labelText: 'Tipo',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final t in _tiposDeEvento.entries)
                    DropdownMenuItem(value: t.key, child: Text(t.value)),
                ],
                onChanged: (v) => setState(() => _tipo = v ?? _tipo),
              ),
              _campo('titulo', 'Título', _titulo,
                  ajuda: 'Exemplo: Guarda FC joga em casa às 15h', maximo: 60),
              _campo('subtitulo', 'Segunda linha (opcional)', _segunda,
                  maximo: 90),
              _campo('titulo_en', 'Título em inglês (opcional)', _tituloEn,
                  ajuda: 'Para quem usa o app em inglês. Vazio: aparece o título em português.',
                  maximo: 60),
              _campo('subtitulo_en', 'Segunda linha em inglês (opcional)',
                  _segundaEn,
                  maximo: 90),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('evento_tipo_destino'),
                isExpanded: true,
                initialValue: _tipoDestino,
                decoration: const InputDecoration(
                    labelText: 'Ao tocar, o cliente abre',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final t in _tiposDeDestino.entries)
                    DropdownMenuItem(value: t.key, child: Text(t.value)),
                ],
                onChanged: (v) =>
                    setState(() => _tipoDestino = v ?? _tipoDestino),
              ),
              if (_tipoDestino == 'categoria') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('evento_categoria'),
                  isExpanded: true,
                  initialValue: _categoria,
                  decoration: const InputDecoration(
                      labelText: 'Categoria',
                      border: OutlineInputBorder(),
                      isDense: true),
                  items: [
                    for (final c in _categorias.entries)
                      DropdownMenuItem(value: c.key, child: Text(c.value)),
                  ],
                  onChanged: (v) =>
                      setState(() => _categoria = v ?? _categoria),
                ),
              ] else
                _campo(
                  'destino',
                  switch (_tipoDestino) {
                    'cozinha' => 'Tipo de comida (exemplo: pizza)',
                    'loja' => 'Código da loja',
                    'produto' => 'Código do produto',
                    _ => 'Palavra da busca (exemplo: castanhas)',
                  },
                  _destino,
                ),
              SwitchListTile(
                key: const Key('evento_ativo'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Ligado'),
                subtitle: const Text('Desligado, fica guardado mas não aparece.'),
                activeThumbColor: AppColors.primary,
                value: _ativo,
                onChanged: (v) => setState(() => _ativo = v),
              ),
              if (_erro != null)
                Text(_erro!,
                    key: const Key('evento_erro'),
                    style: const TextStyle(color: AppColors.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _aGuardar ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('evento_salvar'),
          onPressed: _aGuardar ? null : _guardar,
          child: Text(_aGuardar ? 'Salvando…' : 'Salvar'),
        ),
      ],
    );
  }
}
