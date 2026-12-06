// Sons do app (missão sons-bora-2026-12-05). PT-BR.
//
// Cada tipo de aviso do Bora tem o seu som. Aqui o Danilo:
//  - vê a tabela: que som toca em cada aviso;
//  - ouve cada som (botão ▶);
//  - manda um teste para o celular de um entregador, prestador, parceiro ou
//    cliente ("Testar no celular de…") e vê o resultado (aparelhos, enviados,
//    plataformas);
//  - vê e liga/desliga o interruptor do alerta crítico do iPhone.
//
// Servidor: RPC `admin_sons_aparelhos` (quem tem aparelhos), Edge Function
// `testar-toque` (admin + userId + som), `admin_list_settings` e
// `admin_update_setting` (interruptor `ios_alerta_critico_ativo`).
// A lista dos sons é o enum `SomBora` (lib/services/incoming_job_alert.dart).

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/incoming_job_alert.dart' show SomBora;
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';

/// Chave do interruptor do alerta crítico do iPhone (platform_settings).
const String kChaveAlertaCriticoIos = 'ios_alerta_critico_ativo';

/// Uma linha da tabela "que som toca em quê" (texto do painel, PT-BR).
class SomDoAppInfo {
  const SomDoAppInfo(this.nome, this.resumo, this.quando);

  /// Nome do som para o painel.
  final String nome;

  /// Como é o som (duração, voz).
  final String resumo;

  /// Os avisos que tocam este som.
  final List<String> quando;
}

/// A tabela do pedido do Danilo (05/12/2026), em português do painel.
const Map<SomBora, SomDoAppInfo> kSonsDoApp = <SomBora, SomDoAppInfo>{
  SomBora.chamada: SomDoAppInfo(
    'Chamada de trabalho',
    '24 segundos, em repetição, com a voz "Bora!". Toca como alarme.',
    <String>[
      'Pedido novo para o entregador',
      'Favor novo e pedido de aprovação de preço do Favor',
      'Oferta de limpeza, de lavagem e de casa e manutenção',
      'Pedido passado ou reservado para o entregador pelo suporte',
      'Botão "Testar o toque" do entregador',
    ],
  ),
  SomBora.chamadaParceiro: SomDoAppInfo(
    'Pedido novo na loja',
    '24 segundos, em repetição, só música. Toca como alarme.',
    <String>[
      'Pedido novo na loja e novo aviso de pedido por aceitar',
      'Lembrete de pedido agendado (hora de começar a preparar)',
      'Reserva de mesa nova ou à espera de resposta',
      'Marcação nova do parceiro de serviços',
      'Receita nova na farmácia',
    ],
  ),
  SomBora.cancelado: SomDoAppInfo(
    'Cancelado',
    'Som curto, toca uma vez.',
    <String>[
      'Pedido retirado do entregador',
      'Pedido cancelado (cliente e parceiro)',
      'Marcação e reserva canceladas',
      'Limpeza, lavagem e serviço de casa cancelados',
    ],
  ),
  SomBora.mensagem: SomDoAppInfo(
    'Mensagem',
    'Som curto, toca uma vez.',
    <String>[
      'Mensagem nova no chat',
      'Mensagem da equipe Bora',
    ],
  ),
  SomBora.pronto: SomDoAppInfo(
    'Pedido pronto',
    'Som curto, toca uma vez.',
    <String>[
      'Entregador: o pedido ficou pronto na loja',
      'Parceiro: o entregador está chegando ou chegou',
    ],
  ),
  SomBora.gorjeta: SomDoAppInfo(
    'Gorjeta e pagamento',
    'Som curto, toca uma vez.',
    <String>[
      'Gorjeta recebida',
      'Recibo do acerto da semana',
      'Extrato do parceiro',
    ],
  ),
  SomBora.aviso: SomDoAppInfo(
    'Aviso',
    'Som curto, toca uma vez.',
    <String>[
      'Estado do pedido para o cliente (aceito, a caminho…)',
      'Compra finalizada',
      'Avaliação baixa na loja',
      'Lembretes, restaurante do dia e promoções',
      'Entregador desligado ou sem sinal',
      'Lembrete de acerto por regularizar',
    ],
  ),
  SomBora.jaEsta: SomDoAppInfo(
    'Já está!',
    'Som curto com a voz "Já está!", toca uma vez.',
    <String>[
      'Cliente: o pedido foi entregue',
    ],
  ),
};

/// Uma pessoa com aparelhos registrados para receber avisos.
class PessoaComAparelhos {
  const PessoaComAparelhos({
    required this.userId,
    required this.nome,
    required this.papel,
    required this.aparelhos,
    required this.android,
    required this.ios,
    required this.web,
    required this.comSonsNovos,
  });

  factory PessoaComAparelhos.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return PessoaComAparelhos(
      userId: (j['user_id'] ?? '').toString(),
      nome: (j['nome'] ?? 'Sem nome').toString(),
      papel: (j['papel'] ?? '').toString(),
      aparelhos: n(j['aparelhos']),
      android: n(j['android']),
      ios: n(j['ios']),
      web: n(j['web']),
      comSonsNovos: n(j['com_sons_novos']),
    );
  }

  final String userId;
  final String nome;
  final String papel;
  final int aparelhos;
  final int android;
  final int ios;
  final int web;
  final int comSonsNovos;

  /// O papel em português do painel.
  String get papelRotulo => switch (papel) {
        'estafeta' => 'Entregador',
        'cleaner' => 'Limpeza',
        'washer' => 'Lavagem',
        'handyman' => 'Casa e manutenção',
        'parceiro' => 'Parceiro',
        'cliente' => 'Cliente',
        _ => 'Prestador',
      };

  /// "2 aparelhos · Android 1 · iPhone 1 · 1 com os sons novos".
  String get resumoAparelhos {
    final partes = <String>[
      aparelhos == 1 ? '1 aparelho' : '$aparelhos aparelhos',
      if (android > 0) 'Android $android',
      if (ios > 0) 'iPhone $ios',
      if (web > 0) 'Web $web',
      comSonsNovos == 0
          ? 'ainda com a versão antiga do app'
          : '$comSonsNovos com os sons novos',
    ];
    return partes.join(' · ');
  }
}

/// O que o servidor respondeu ao teste (Edge Function `testar-toque`).
class ResultadoDoTesteDeSom {
  const ResultadoDoTesteDeSom({
    required this.aparelhos,
    required this.enviados,
    required this.plataformas,
    required this.comAppAntiga,
    this.erro,
  });

  factory ResultadoDoTesteDeSom.fromResposta(Object? d) {
    if (d is! Map) {
      return const ResultadoDoTesteDeSom(
          aparelhos: 0,
          enviados: 0,
          plataformas: <String, int>{},
          comAppAntiga: 0,
          erro: 'O servidor não respondeu ao teste.');
    }
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    final plataformas = <String, int>{};
    final p = d['plataformas'];
    if (p is Map) {
      p.forEach((k, v) => plataformas['$k'] = n(v));
    }
    var antigas = 0;
    final detalhe = d['detalhe'];
    if (detalhe is List) {
      antigas = detalhe
          .where((e) => e is Map && e['erro'] == 'app_antiga')
          .length;
    }
    return ResultadoDoTesteDeSom(
      aparelhos: n(d['aparelhos']),
      enviados: n(d['enviados']),
      plataformas: plataformas,
      comAppAntiga: antigas,
      erro: d['ok'] == false
          ? 'O servidor recusou o teste (${d['error'] ?? d['reason'] ?? 'sem motivo'}).'
          : null,
    );
  }

  final int aparelhos;
  final int enviados;
  final Map<String, int> plataformas;

  /// Aparelhos que não receberam porque ainda têm a versão antiga do app.
  final int comAppAntiga;
  final String? erro;

  static String _plataforma(String p) => switch (p) {
        'android' => 'Android',
        'ios' => 'iPhone',
        'web' => 'Web',
        _ => 'Outro',
      };

  /// Frase do resultado para o painel.
  String get frase {
    if (erro != null) return erro!;
    if (aparelhos == 0) {
      return 'Essa pessoa não tem nenhum aparelho registrado para avisos.';
    }
    final onde = plataformas.entries
        .where((e) => e.value > 0)
        .map((e) => '${_plataforma(e.key)} ${e.value}')
        .join(', ');
    final base = 'Aparelhos: $aparelhos · Enviados: $enviados'
        '${onde.isEmpty ? '' : ' · Plataformas: $onde'}.';
    if (comAppAntiga > 0) {
      return '$base $comAppAntiga não recebeu porque ainda tem a versão antiga '
          'do app (os sons novos chegam quando atualizar).';
    }
    return base;
  }
}

/// De onde a tela lê e para onde manda (trocável nos testes).
class FonteDosSonsDoApp {
  const FonteDosSonsDoApp();

  Future<List<PessoaComAparelhos>> pessoas(String busca) async {
    final res = await Supabase.instance.client.rpc('admin_sons_aparelhos',
        params: {'p_busca': busca.trim().isEmpty ? null : busca.trim(), 'p_limite': 30});
    return (res as List)
        .map((e) => PessoaComAparelhos.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<ResultadoDoTesteDeSom> testar(String userId, SomBora som) async {
    final res = await Supabase.instance.client.functions
        .invoke('testar-toque', body: {'userId': userId, 'som': som.chave});
    return ResultadoDoTesteDeSom.fromResposta(res.data);
  }

  /// `null` = o interruptor ainda não existe no servidor.
  Future<bool?> alertaCritico() async {
    final res = await Supabase.instance.client
        .rpc('admin_list_settings', params: {'p_category': null});
    for (final e in (res as List)) {
      final m = (e as Map).cast<String, dynamic>();
      if (m['key'] == kChaveAlertaCriticoIos) {
        final v = m['value'];
        return v == true || v == 'true' || v == 1;
      }
    }
    return null;
  }

  Future<void> gravarAlertaCritico(bool ligado) async {
    await Supabase.instance.client.rpc('admin_update_setting',
        params: {'p_key': kChaveAlertaCriticoIos, 'p_value': ligado});
  }
}

class AdminSonsAppScreen extends StatefulWidget {
  const AdminSonsAppScreen({
    super.key,
    this.fonte = const FonteDosSonsDoApp(),
    this.tocar,
    this.parar,
  });

  final FonteDosSonsDoApp fonte;

  /// Testes: como tocar e parar um som (por omissão, o leitor de áudio).
  final Future<void> Function(SomBora som)? tocar;
  final Future<void> Function()? parar;

  @override
  State<AdminSonsAppScreen> createState() => _AdminSonsAppScreenState();
}

class _AdminSonsAppScreenState extends State<AdminSonsAppScreen> {
  AudioPlayer? _leitor;
  StreamSubscription<void>? _fimDoSom;
  SomBora? _tocando;

  final _busca = TextEditingController();
  Timer? _esperaBusca;
  bool _carregandoPessoas = true;
  String? _erroPessoas;
  List<PessoaComAparelhos> _pessoas = const [];
  PessoaComAparelhos? _pessoa;
  SomBora _somDoTeste = SomBora.chamada;
  bool _enviando = false;
  String? _resultado;

  bool? _critico;
  bool _carregandoCritico = true;
  bool _gravandoCritico = false;

  @override
  void initState() {
    super.initState();
    _carregarPessoas();
    _carregarCritico();
  }

  @override
  void dispose() {
    _esperaBusca?.cancel();
    _fimDoSom?.cancel();
    _leitor?.dispose();
    _busca.dispose();
    super.dispose();
  }

  // ── Ouvir ────────────────────────────────────────────────────────────────

  Future<void> _ouvir(SomBora som) async {
    // Segundo toque no mesmo botão: para.
    if (_tocando == som) {
      await _pararSom();
      return;
    }
    setState(() => _tocando = som);
    try {
      if (widget.tocar != null) {
        await widget.tocar!(som);
        return;
      }
      final leitor = _leitor ??= AudioPlayer();
      _fimDoSom ??= leitor.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _tocando = null);
      });
      await leitor.stop();
      await leitor.setReleaseMode(ReleaseMode.stop);
      await leitor.play(AssetSource(som.mp3));
    } catch (e) {
      if (!mounted) return;
      setState(() => _tocando = null);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não deu para tocar o som neste aparelho.')));
    }
  }

  Future<void> _pararSom() async {
    try {
      if (widget.parar != null) {
        await widget.parar!();
      } else {
        await _leitor?.stop();
      }
    } catch (_) {/* já estava parado */}
    if (mounted) setState(() => _tocando = null);
  }

  // ── Testar no celular de… ────────────────────────────────────────────────

  Future<void> _carregarPessoas() async {
    setState(() {
      _carregandoPessoas = true;
      _erroPessoas = null;
    });
    try {
      final lista = await widget.fonte.pessoas(_busca.text);
      if (!mounted) return;
      setState(() {
        _pessoas = lista;
        _carregandoPessoas = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erroPessoas = humanizeAdminRpcError(e);
        _carregandoPessoas = false;
      });
    }
  }

  void _aoMudarBusca(String _) {
    _esperaBusca?.cancel();
    _esperaBusca = Timer(const Duration(milliseconds: 400), _carregarPessoas);
  }

  Future<void> _enviarTeste() async {
    final pessoa = _pessoa;
    if (pessoa == null || _enviando) return;
    setState(() {
      _enviando = true;
      _resultado = null;
    });
    String frase;
    try {
      frase = (await widget.fonte.testar(pessoa.userId, _somDoTeste)).frase;
    } catch (e) {
      frase = 'Não deu para enviar o teste: ${humanizeAdminRpcError(e)}';
    }
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _resultado = frase;
    });
  }

  // ── Alerta crítico do iPhone ─────────────────────────────────────────────

  Future<void> _carregarCritico() async {
    try {
      final v = await widget.fonte.alertaCritico();
      if (!mounted) return;
      setState(() {
        _critico = v;
        _carregandoCritico = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _carregandoCritico = false);
    }
  }

  Future<void> _mudarCritico(bool ligar) async {
    if (_gravandoCritico) return;
    if (ligar) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ligar o alerta crítico do iPhone?'),
          content: const Text(
              'Só ligue depois de a Apple aprovar o pedido de alertas críticos '
              'e de sair uma versão do app com essa licença. Antes disso o '
              'iPhone toca como hoje e nada melhora.\n\n'
              'Com isto ligado, o pedido novo toca no iPhone mesmo com o botão '
              'de silêncio ligado.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Agora não')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Ligar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _gravandoCritico = true);
    try {
      await widget.fonte.gravarAlertaCritico(ligar);
      if (!mounted) return;
      setState(() => _critico = ligar);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ligar
              ? 'Alerta crítico do iPhone ligado.'
              : 'Alerta crítico do iPhone desligado.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
    } finally {
      if (mounted) setState(() => _gravandoCritico = false);
    }
  }

  // ── Tela ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BoraScreenAppBar(title: 'Sons do app'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Cada aviso do Bora tem o seu som, igual no Android, no iPhone e '
            'na web. Toque em ▶ para ouvir. Quem ainda tem a versão antiga do '
            'app continua ouvindo o som antigo até atualizar.',
            style: TextStyle(color: AppColors.textSecondary, height: 1.35),
          ),
          const SizedBox(height: 12),
          for (final som in SomBora.values) _cartaoDoSom(som),
          const SizedBox(height: 20),
          _secaoTestar(),
          const SizedBox(height: 20),
          _secaoCritico(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _cartaoDoSom(SomBora som) {
    final info = kSonsDoApp[som]!;
    final tocando = _tocando == som;
    return Card(
      key: ValueKey('som-${som.chave}'),
      margin: const EdgeInsets.only(bottom: 10),
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconButton(
              key: ValueKey('ouvir-${som.chave}'),
              tooltip: tocando ? 'Parar' : 'Ouvir',
              iconSize: 36,
              color: AppColors.primary,
              icon: Icon(tocando
                  ? Icons.stop_circle_outlined
                  : Icons.play_circle_fill),
              onPressed: () => _ouvir(som),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(info.nome,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(info.resumo,
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  for (final q in info.quando)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('• $q', style: const TextStyle(height: 1.3)),
                    ),
                  const SizedBox(height: 4),
                  Text('Arquivo: ${som.recurso}',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textSubtle)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _secaoTestar() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Testar no celular de…',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
          'Escolha a pessoa e o som. O aviso de teste chega só nos aparelhos '
          'dela. As duas chamadas tocam por 30 segundos e param sozinhas.',
          style: TextStyle(color: AppColors.textSecondary, height: 1.35),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('sons-busca'),
          controller: _busca,
          onChanged: _aoMudarBusca,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Procurar pelo nome',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        if (_carregandoPessoas)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_erroPessoas != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_erroPessoas!,
                style: TextStyle(color: Colors.red.shade700)),
          )
        else if (_pessoas.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Ninguém com aparelho registrado com esse nome.'),
          )
        else
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _pessoas.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final p = _pessoas[i];
                final escolhida = _pessoa?.userId == p.userId &&
                    _pessoa?.papel == p.papel;
                return ListTile(
                  dense: true,
                  selected: escolhida,
                  selectedTileColor: AppColors.primaryWash,
                  leading: Icon(
                      escolhida
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: AppColors.primary),
                  title: Text('${p.nome} · ${p.papelRotulo}'),
                  subtitle: Text(p.resumoAparelhos),
                  onTap: () => setState(() {
                    _pessoa = p;
                    _resultado = null;
                  }),
                );
              },
            ),
          ),
        const SizedBox(height: 12),
        DropdownButtonFormField<SomBora>(
          key: const ValueKey('sons-escolher-som'),
          initialValue: _somDoTeste,
          decoration: const InputDecoration(
            labelText: 'Som do teste',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final s in SomBora.values)
              DropdownMenuItem(value: s, child: Text(kSonsDoApp[s]!.nome)),
          ],
          onChanged: (s) => setState(() {
            _somDoTeste = s ?? _somDoTeste;
            _resultado = null;
          }),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('sons-enviar-teste'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: (_pessoa == null || _enviando) ? null : _enviarTeste,
            icon: _enviando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send),
            label: Text(_pessoa == null
                ? 'Escolha uma pessoa'
                : 'Enviar teste para ${_pessoa!.nome}'),
          ),
        ),
        if (_resultado != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              key: const ValueKey('sons-resultado'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primaryWash,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_resultado!, style: const TextStyle(height: 1.35)),
            ),
          ),
      ],
    );
  }

  Widget _secaoCritico() {
    final ligado = _critico == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Alerta crítico do iPhone',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
          'Faz o pedido novo tocar no iPhone mesmo com o botão de silêncio '
          'ligado (entregadores, prestadores e lojas). Precisa de uma licença '
          'da Apple: fica desligado até ela aprovar.',
          style: TextStyle(color: AppColors.textSecondary, height: 1.35),
        ),
        const SizedBox(height: 6),
        if (_carregandoCritico)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_critico == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
                'O interruptor ainda não existe no servidor (ou não deu para ler).'),
          )
        else
          SwitchListTile(
            key: const ValueKey('sons-alerta-critico'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppColors.primary,
            title: Text(ligado ? 'Ligado' : 'Desligado'),
            subtitle: Text(ligado
                ? 'Os pedidos novos saem como alerta crítico para o iPhone.'
                : 'O iPhone toca como um aviso normal (respeita o silêncio).'),
            value: ligado,
            onChanged: _gravandoCritico ? null : _mudarCritico,
          ),
      ],
    );
  }
}
