// lib/widgets/home/faixa_partilha_convite.dart
//
// Missão partilha-no-inicio-2026-12-15 (pedido do Danilo, 15/12/2026 13:35):
// "No lugar desse 'chega a hora, ganha €1', um botão: partilhe seu link e
// ganhe €5 — o cliente está a ver e já envia para alguém."
//
// A faixa escura "Partilha o teu link e ganha 5 €." do Início (cara nova), no
// sítio da "Chega a horas ou ganhas 1 €". O botão "Partilhar o meu link" abre
// LOGO a partilha do telemóvel com a mensagem e o link pessoal (um toque, em
// vez dos dois de antes). Tocar no resto do cartão abre o ecrã do convite.
//
// Só apresentação: os valores vêm do servidor (`convite_regras`) e quem paga,
// quanto e quando é o servidor. A mensagem e o link são os mesmos do ecrã do
// convite ([mensagemDoConvite], [LinkConvite.de]).
//
// Só aparece a cliente com conta (nunca ao visitante nem à sessão de
// convidado: sem conta não se chama o servidor), com o convite por link
// ligado no painel e as regras ativas. Sem isso não ocupa espaço.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/convite.dart';
import '../../screens/referral_screen.dart';
import '../../services/convite_service.dart';
import '../../utils/euros.dart';
import '../../utils/origem_partilha.dart';

/// A partilha do sistema: mensagem, assunto e de onde sai a folha.
typedef PartilharConvite = Future<void> Function(
    String mensagem, String assunto, Rect origem);

/// Cêntimos em euros "redondos" para a faixa: 500 → "5 €", 1000 → "10 €";
/// com cêntimos fica o formato de sempre ("2,50 €"). O espaço antes do "€" é
/// inquebrável, para o símbolo nunca ficar sozinho na linha de baixo.
String eurosDaFaixaConvite(int cents) =>
    (cents % 100 == 0 ? '${cents ~/ 100} €' : eurCents(cents))
        .replaceAll(' €', '\u00A0€');

/// O título grande da faixa, com o prémio de quem convida (do servidor).
String tituloDaFaixaConvite(ConviteRegras r) {
  final premio = r.premioConvidaCents;
  if (premio != null && premio > 0) {
    return 'Partilha o teu link e ganha {0}.'
        .trArgs([eurosDaFaixaConvite(premio)]);
  }
  return 'Partilha o teu link e ganha Bora Tokens.'.tr;
}

/// A linha por baixo do título. Sem os três números do servidor, não promete
/// valor nenhum.
String textoDaFaixaConvite(ConviteRegras r) {
  final convida = r.premioConvidaCents;
  final amigo = r.premioAmigoCents;
  final minimo = r.minimoCents;
  if (convida != null &&
      convida > 0 &&
      amigo != null &&
      amigo > 0 &&
      minimo != null) {
    if (convida == amigo) {
      return 'Quando o teu amigo receber o 1.º pedido (de {1} ou mais), tu ganhas {0} em Bora Tokens e ele também.'
          .trArgs([eurosDaFaixaConvite(convida), eurosDaFaixaConvite(minimo)]);
    }
    return 'Quando o teu amigo receber o 1.º pedido (de {1} ou mais), tu ganhas {0} em Bora Tokens e ele ganha {2}.'
        .trArgs([
      eurosDaFaixaConvite(convida),
      eurosDaFaixaConvite(minimo),
      eurosDaFaixaConvite(amigo),
    ]);
  }
  return 'Quando o teu amigo receber o 1.º pedido, os dois recebem Bora Tokens.'
      .tr;
}

class FaixaPartilhaConvite extends StatefulWidget {
  const FaixaPartilhaConvite({
    super.key,
    required this.temConta,
    this.entrada,
    this.partilhar,
    this.abrirConvite,
  });

  /// Cliente com conta aberta (não visitante nem sessão de convidado). Sem
  /// conta a faixa não aparece e não se chama o servidor.
  final bool temConta;

  /// Por omissão, [ConviteEntrada.instance].
  final ConviteEntrada? entrada;

  /// Só para testes: a partilha do sistema. Por omissão, `Share.share`.
  final PartilharConvite? partilhar;

  /// Só para testes: o que faz o toque no cartão. Por omissão, abre o
  /// [ReferralScreen].
  final VoidCallback? abrirConvite;

  @override
  State<FaixaPartilhaConvite> createState() => _FaixaPartilhaConviteState();
}

class _FaixaPartilhaConviteState extends State<FaixaPartilhaConvite> {
  final GlobalKey _botao = GlobalKey();
  ConviteRegras? _regras;
  bool _aPreparar = false;

  ConviteEntrada get _entrada => widget.entrada ?? ConviteEntrada.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  @override
  void didUpdateWidget(covariant FaixaPartilhaConvite antes) {
    super.didUpdateWidget(antes);
    if (antes.temConta != widget.temConta) {
      // O build vem a seguir: basta esquecer as regras de antes.
      _regras = null;
      unawaited(_carregar());
    }
  }

  Future<void> _carregar() async {
    if (!widget.temConta) return;
    final entrada = _entrada;
    if (!await entrada.ligado()) return;
    final regras = await entrada.api.regras();
    if (!mounted || !widget.temConta || !regras.ativo) return;
    setState(() => _regras = regras);
  }

  void _avisar(String texto) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _partilhar() async {
    if (_aPreparar) return;
    setState(() => _aPreparar = true);
    final entrada = _entrada;
    ConviteEstado estado;
    try {
      // `convite_meu_estado` cria o código se o cliente ainda não o tem.
      estado = await entrada.api.meuEstado(aparelho: await entrada.aparelho());
    } catch (e) {
      // O erro técnico vai para o registo, nunca para o ecrã.
      debugPrint('[FaixaPartilhaConvite] meuEstado falhou: $e');
      if (!mounted) return;
      setState(() => _aPreparar = false);
      _avisar('Não foi possível preparar o teu link. Tenta outra vez.'.tr);
      return;
    }
    if (!mounted) return;
    final regras = estado.regras.ativo ? estado.regras : _regras!;
    final mensagem = mensagemDoConvite(regras, LinkConvite.de(estado.codigo));
    final assunto = 'Convite Bora App'.tr;
    try {
      // Com origem, para o iPad/iOS 26 não fecharem a app (app-15-11).
      final origem = origemDaPartilha(_botao.currentContext ?? context);
      final partilhar = widget.partilhar;
      if (partilhar != null) {
        await partilhar(mensagem, assunto, origem);
      } else {
        await Share.share(mensagem,
            subject: assunto, sharePositionOrigin: origem);
      }
    } catch (e) {
      // Sem folha de partilha (por exemplo, alguns navegadores): copia.
      debugPrint('[FaixaPartilhaConvite] partilha falhou: $e');
      await Clipboard.setData(ClipboardData(text: mensagem));
      if (mounted) _avisar('Mensagem copiada — cola no WhatsApp/SMS!'.tr);
    } finally {
      if (mounted) setState(() => _aPreparar = false);
    }
  }

  void _abrirConvite() {
    final abrir = widget.abrirConvite;
    if (abrir != null) {
      abrir();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReferralScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final regras = _regras;
    if (!widget.temConta || regras == null) return const SizedBox.shrink();
    final t = context.tema;
    // O mesmo cartão escuro da faixa da garantia (FaixaGarantiaPontualidade).
    final fundo = t.escuro ? t.superficie2 : t.texto;
    final letra = t.escuro ? t.texto : t.superficie;
    return Padding(
      key: const Key('faixa_partilha_convite'),
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      child: Material(
        color: fundo,
        borderRadius: BorderRadius.circular(t.raioXl),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('faixa_partilha_convite_cartao'),
          onTap: _abrirConvite,
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: t.marcaSuave,
                    borderRadius: BorderRadius.circular(t.raioPill),
                  ),
                  child: Text(
                    'Indica e ganha'.tr,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.marcaTexto,
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  tituloDaFaixaConvite(regras),
                  style: TextStyle(
                    fontFamily: t.letraTitulos,
                    fontSize: 22,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    color: letra,
                  ),
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  textoDaFaixaConvite(regras),
                  style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: letra.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: Spacing.md),
                // O que se vê primeiro: um botão grande, verde da marca (o
                // laranja do Início é só do botão principal).
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: _botao,
                    onPressed: _aPreparar ? null : _partilhar,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.primary,
                      disabledForegroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(52),
                      padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.lg, vertical: Spacing.md),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(t.raioBotao),
                      ),
                      // A letra da app (o `textStyle` do botão substitui o
                      // do tema; sem isto caía na letra do sistema).
                      textStyle: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    icon: _aPreparar
                        ? const SizedBox(
                            key: Key('faixa_partilha_convite_espera'),
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.4, color: Colors.white),
                          )
                        : const Icon(Icons.share_rounded, size: 22),
                    label: Text(
                      'Partilhar o meu link'.tr,
                      key: const Key('faixa_partilha_convite_botao'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
