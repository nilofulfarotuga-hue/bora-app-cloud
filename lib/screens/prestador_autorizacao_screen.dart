import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/prestador_autorizacao_service.dart';

/// "Autoriza a Bora a cobrar por ti" — ecrã inteiro que aparece ao abrir o lado de prestador (Casa,
/// Limpeza, Lavagem) enquanto a pessoa não autorizou a versão atual do texto (missão
/// recibo-ao-cliente-2026-12-21, bloco 1). Um toque em "Autorizo" grava pessoa, versão, data e hora
/// no servidor. "Agora não" deixa ver os trabalhos já aceites; com o interruptor do painel ligado,
/// trabalhos novos só depois de autorizar. Enquanto não autorizar, a [AutorizacaoEmFaltaFaixa] fica no
/// topo dos 3 ecrãs de prestador com o botão "Autorizar" (o ecrã inteiro só aparece 1 vez por conta).

class PrestadorAutorizacaoScreen extends StatefulWidget {
  const PrestadorAutorizacaoScreen({super.key, required this.estado, this.aceitar});

  final PrestadorAutorizacaoEstado estado;

  /// Para os testes.
  final Future<void> Function(String versao)? aceitar;

  /// Conta que carregou em "Agora não": o ecrã inteiro não volta a abrir sozinho para ela nesta
  /// execução da app (fica a faixa). Outra conta no mesmo aparelho vê-o na mesma.
  static String? _adiadoPara;
  static bool _aVerificar = false;

  /// Muda quando alguém autoriza, para a faixa desaparecer logo.
  static final ValueNotifier<int> mudou = ValueNotifier<int>(0);

  static String _uidAtual() {
    try {
      return Supabase.instance.client.auth.currentUser?.id ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Abre o ecrã; devolve true se a pessoa autorizou.
  static Future<bool> abrir(BuildContext context, PrestadorAutorizacaoEstado e,
      {Future<void> Function(String versao)? aceitar}) async {
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PrestadorAutorizacaoScreen(estado: e, aceitar: aceitar),
    ));
    if (r == true) mudou.value++;
    return r == true;
  }

  /// Chamado no arranque dos 3 ecrãs de prestador. Nunca lança: sem servidor/rede não mostra nada.
  static void verificar(
    BuildContext context, {
    Future<PrestadorAutorizacaoEstado?> Function()? lerEstado,
    String? uid,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final u = uid ?? _uidAtual();
      if (_adiadoPara == u || _aVerificar) return;
      _aVerificar = true;
      try {
        final e = await (lerEstado ?? PrestadorAutorizacaoService.estado)();
        if (e == null || !e.mostrar || !context.mounted) return;
        if (!await abrir(context, e)) _adiadoPara = u;
      } catch (e) {
        debugPrint('PrestadorAutorizacaoScreen.verificar => $e');
      } finally {
        _aVerificar = false;
      }
    });
  }

  @visibleForTesting
  static void repor() {
    _adiadoPara = null;
    _aVerificar = false;
  }

  @override
  State<PrestadorAutorizacaoScreen> createState() => _PrestadorAutorizacaoScreenState();
}

class _PrestadorAutorizacaoScreenState extends State<PrestadorAutorizacaoScreen> {
  bool _aGravar = false;
  String? _erro;

  Future<void> _autorizo() async {
    setState(() {
      _aGravar = true;
      _erro = null;
    });
    try {
      await (widget.aceitar ?? PrestadorAutorizacaoService.aceitar)(widget.estado.versao);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _aGravar = false;
          _erro = PrestadorAutorizacaoService.mensagemDoErro(e).tr;
        });
      }
    }
  }

  void _lerTudo() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (_, sc) => SingleChildScrollView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          child: Text(widget.estado.textoCompleto,
              key: const Key('autorizacao_texto_completo'),
              style: const TextStyle(fontSize: 15, height: 1.45)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final frases = [
      'O serviço é teu: és tu que o prestas ao cliente e lhe passas o recibo, pelo valor total.'.tr,
      'Autorizas a Bora a divulgar os teus serviços, marcar e receber do cliente em teu nome.'.tr,
      'A Bora fica só com a comissão e passa-te a fatura dela.'.tr,
      'Vês sempre o preço antes de aceitar um trabalho e só aceitas se concordares com ele.'.tr,
    ];
    return PopScope(
      canPop: !_aGravar,
      child: Scaffold(
        key: const Key('prestador_autorizacao'),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.handshake_outlined, size: 48, color: AppColors.primary),
                      const SizedBox(height: 16),
                      Text('Autoriza a Bora a cobrar por ti'.tr,
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 20),
                      for (var i = 0; i < frases.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.check_circle, color: AppColors.primary, size: 22),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(frases[i],
                                    key: Key('autorizacao_frase_$i'),
                                    style: const TextStyle(fontSize: 16, height: 1.35)),
                              ),
                            ],
                          ),
                        ),
                      TextButton(
                        key: const Key('autorizacao_ler_tudo'),
                        onPressed: _lerTudo,
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: Text('Ler tudo'.tr,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.underline)),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_erro != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_erro!,
                            key: const Key('autorizacao_erro'),
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontWeight: FontWeight.w600)),
                      ),
                    SizedBox(
                      height: 56,
                      child: FilledButton(
                        key: const Key('autorizacao_autorizo'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _aGravar ? null : _autorizo,
                        child: _aGravar
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : Text('Autorizo'.tr,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    TextButton(
                      key: const Key('autorizacao_agora_nao'),
                      onPressed: _aGravar ? null : () => Navigator.of(context).pop(false),
                      child: Text(
                          widget.estado.exigir
                              ? 'Agora não (não recebes trabalhos novos)'.tr
                              : 'Agora não'.tr,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faixa no topo dos ecrãs de prestador enquanto a pessoa não autorizou: nunca fica sem caminho para
/// autorizar depois de "Agora não". Volta a ler o estado quando a app regressa ao ecrã.
/// Sem servidor/rede/sessão → não mostra nada.
class AutorizacaoEmFaltaFaixa extends StatefulWidget {
  const AutorizacaoEmFaltaFaixa({super.key, this.margem = EdgeInsets.zero, this.lerEstado, this.aceitar});

  final EdgeInsets margem;

  /// Para os testes.
  final Future<PrestadorAutorizacaoEstado?> Function()? lerEstado;
  final Future<void> Function(String versao)? aceitar;

  @override
  State<AutorizacaoEmFaltaFaixa> createState() => _AutorizacaoEmFaltaFaixaState();
}

class _AutorizacaoEmFaltaFaixaState extends State<AutorizacaoEmFaltaFaixa>
    with WidgetsBindingObserver {
  PrestadorAutorizacaoEstado? _estado;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PrestadorAutorizacaoScreen.mudou.addListener(_ler);
    _ler();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PrestadorAutorizacaoScreen.mudou.removeListener(_ler);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ler();
  }

  Future<void> _ler() async {
    final e = await (widget.lerEstado ?? PrestadorAutorizacaoService.estado)();
    if (mounted) setState(() => _estado = e);
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    if (e == null || !e.mostrar) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: widget.margem,
      child: Card(
        key: const Key('autorizacao_em_falta'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            const Icon(Icons.handshake_outlined, color: Color(0xFFB45309)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                e.exigir
                    ? 'Ainda não autorizaste a Bora a cobrar por ti. Enquanto não autorizares, não recebes trabalhos novos.'.tr
                    : 'Ainda não autorizaste a Bora a cobrar por ti.'.tr,
                style: TextStyle(fontSize: 13.5, height: 1.3, color: cs.onSurface),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('autorizacao_faixa_autorizar'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => PrestadorAutorizacaoScreen.abrir(context, e, aceitar: widget.aceitar),
              child: Text('Autorizar'.tr),
            ),
          ]),
        ),
      ),
    );
  }
}
