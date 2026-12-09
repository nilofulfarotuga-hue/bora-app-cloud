// lib/screens/ferramentas_screen.dart
//
// Categoria "Ferramentas" do cliente (missão ferramentas-bora-2026-12-08, PT-PT): três cartões grandes com
// imagem — Professora Bora, Tradutor Bora e Em Dia. Cada cartão some com o seu interruptor desligado no
// painel ("Ferramentas"). A Professora e o Tradutor abrem num separador do navegador dentro da app, já com
// a conta Bora (bilhete de uso único); o Em Dia abre a página de descarregar da app dele.
// "Entrar noutro aparelho" mostra um código de 6 números (10 min) para usar no computador ou noutro
// telemóvel.
import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../services/ferramentas_service.dart';

class FerramentasScreen extends StatefulWidget {
  const FerramentasScreen({super.key, this.servico});

  final FerramentasService? servico;

  @override
  State<FerramentasScreen> createState() => _FerramentasScreenState();
}

class _FerramentasScreenState extends State<FerramentasScreen> {
  late final FerramentasService _srv = widget.servico ?? FerramentasService();
  FerramentasEstado? _estado;
  Ferramenta? _aAbrir;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    final e = await _srv.estado();
    if (mounted) setState(() => _estado = e);
  }

  Future<void> _abrir(Ferramenta f) async {
    if (_aAbrir != null) return;
    setState(() => _aAbrir = f);
    final ok = await _srv.abrir(f);
    if (!mounted) return;
    setState(() => _aAbrir = null);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir. Verifica a internet e tenta de novo.'.tr)),
      );
    }
    unawaited(_carregar()); // os minutos podem ter mudado
  }

  Future<void> _codigoOutroAparelho() async {
    final codigo = await _srv.criarBilhete('codigo');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _CodigoFolha(codigo: codigo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    final comSessao = _srv.temSessao;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Ferramentas'.tr)),
      body: e == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                key: const ValueKey('ferramentas-lista'),
                padding: const EdgeInsets.all(Spacing.lg),
                children: [
                  Text(
                    'Ferramentas do dia a dia, grátis com a tua conta Bora.'.tr,
                    style: const TextStyle(fontSize: 15, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: Spacing.lg),
                  if (!e.algumaLigada)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Spacing.xxl),
                      child: Text('As ferramentas voltam em breve.'.tr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, color: AppColors.textSecondary)),
                    ),
                  if (e.professoraLigada)
                    _CartaoFerramenta(
                      chave: 'ferramenta-professora',
                      titulo: 'Professora Bora'.tr,
                      texto: 'Aprende a falar inglês, espanhol, francês e mais, só com a voz.'.tr,
                      icone: Icons.record_voice_over_rounded,
                      imagem: 'assets/ferramentas/professora.webp',
                      cores: const [Color(0xFF16A34A), Color(0xFF0E7A37)],
                      minutos: comSessao ? e.professoraRestanteMin : null,
                      aAbrir: _aAbrir == Ferramenta.professora,
                      onTap: () => _abrir(Ferramenta.professora),
                    ),
                  if (e.tradutorLigado)
                    _CartaoFerramenta(
                      chave: 'ferramenta-tradutor',
                      titulo: 'Tradutor Bora'.tr,
                      texto: 'Fala na tua língua e o telemóvel traduz em voz alta para a outra pessoa.'.tr,
                      icone: Icons.translate_rounded,
                      imagem: 'assets/ferramentas/tradutor.webp',
                      cores: const [Color(0xFF0F766E), Color(0xFF115E59)],
                      minutos: comSessao ? e.tradutorRestanteMin : null,
                      minutosNota: 'Modo poupança sempre grátis'.tr,
                      aAbrir: _aAbrir == Ferramenta.tradutor,
                      onTap: () => _abrir(Ferramenta.tradutor),
                    ),
                  if (e.emDiaLigado)
                    _CartaoFerramenta(
                      chave: 'ferramenta-emdia',
                      titulo: 'Em Dia',
                      texto: 'Contas, prazos e papéis da casa sempre em dia.'.tr,
                      icone: Icons.event_available_rounded,
                      imagem: 'assets/ferramentas/emdia.webp',
                      cores: const [Color(0xFF1E3A8A), Color(0xFF1E40AF)],
                      aAbrir: _aAbrir == Ferramenta.emDia,
                      onTap: () => _abrir(Ferramenta.emDia),
                    ),
                  if (comSessao && (e.professoraLigada || e.tradutorLigado)) ...[
                    const SizedBox(height: Spacing.sm),
                    OutlinedButton.icon(
                      key: const ValueKey('ferramentas-outro-aparelho'),
                      onPressed: _codigoOutroAparelho,
                      icon: const Icon(Icons.devices_other_rounded),
                      label: Text('Entrar noutro aparelho'.tr),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    ),
                  ],
                  if (!comSessao)
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.md),
                      child: Text(
                        'Entra na tua conta Bora para usar os minutos grátis de cada dia.'.tr,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _CartaoFerramenta extends StatelessWidget {
  const _CartaoFerramenta({
    required this.chave,
    required this.titulo,
    required this.texto,
    required this.icone,
    required this.imagem,
    required this.cores,
    required this.onTap,
    this.minutos,
    this.minutosNota,
    this.aAbrir = false,
  });

  final String chave;
  final String titulo;
  final String texto;
  final IconData icone;
  final String imagem;
  final List<Color> cores;
  final VoidCallback onTap;
  final int? minutos;
  final String? minutosNota;
  final bool aAbrir;

  @override
  Widget build(BuildContext context) {
    final min = minutos;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      child: Semantics(
        button: true,
        label: titulo,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.xl),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(chave),
            onTap: aAbrir ? null : onTap,
            child: Ink(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: cores, begin: Alignment.topLeft, end: Alignment.bottomRight),
              ),
              child: ConstrainedBox(
                // cresce com o texto (letra grande no telemóvel) em vez de cortar
                constraints: const BoxConstraints(minHeight: 168),
                child: Stack(
                  children: [
                    // imagem original (quando existe); sem ela fica o desenho com o ícone grande
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: 150,
                      // esbate a aresta esquerda da imagem para se fundir com o fundo do cartão
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (r) => const LinearGradient(
                          colors: [Colors.transparent, Colors.white],
                          stops: [0, 0.45],
                        ).createShader(r),
                        child: Image.asset(
                          imagem,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Center(
                            child: Icon(icone, size: 92, color: Colors.white.withValues(alpha: 0.28)),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(Spacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(Radii.md),
                            ),
                            child: Icon(icone, color: Colors.white, size: 28),
                          ),
                          const SizedBox(height: Spacing.lg),
                          Text(titulo,
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1)),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(right: 120),
                            child: Text(texto,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.92))),
                          ),
                          if (min != null || minutosNota != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              [
                                if (min != null)
                                  (min > 0 ? '{0} min grátis hoje'.trArgs(['$min']) : 'Minutos grátis de hoje acabaram'.tr),
                                if (minutosNota != null) minutosNota!,
                              ].join(' · '),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (aAbrir)
                      const Positioned(
                        right: 16,
                        top: 16,
                        child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CodigoFolha extends StatelessWidget {
  const _CodigoFolha({required this.codigo});

  final String? codigo;

  @override
  Widget build(BuildContext context) {
    final c = codigo;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Entrar noutro aparelho'.tr,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: Spacing.md),
            if (c == null)
              Text('Não foi possível criar o código. Tenta de novo.'.tr,
                  textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary))
            else ...[
              Text(
                'No computador ou noutro telemóvel, abre a Professora ou o Tradutor, toca em "Tenho um código" e escreve:'.tr,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: Spacing.lg),
              SelectableText(
                '${c.substring(0, 3)} ${c.substring(3)}',
                key: const ValueKey('ferramentas-codigo'),
                style: const TextStyle(
                    fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: 6, color: AppColors.primary),
              ),
              const SizedBox(height: Spacing.sm),
              Text('Válido durante 10 minutos, uma só vez.'.tr,
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }
}
