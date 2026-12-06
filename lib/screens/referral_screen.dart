import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/convite.dart';
import '../services/convite_service.dart';
import '../utils/origem_partilha.dart';
import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';
import '../utils/hora_lisboa.dart';

/// A mensagem que vai com o link (nota-90 A2). Os números são os do servidor;
/// sem eles, a mensagem não promete valor nenhum.
String mensagemDoConvite(ConviteRegras regras, String link) {
  final premio = regras.premioAmigoCents;
  final minimo = regras.minimoCents;
  if (premio != null && premio > 0 && minimo != null) {
    return 'Experimenta a Bora, a app de entregas da Guarda. Cria conta pelo meu link e ganhas {0} em Bora Tokens quando receberes o teu 1.º pedido (de {1} ou mais): {2}'.trArgs([eurCents(premio), eurCents(minimo), link]);
  }
  return 'Experimenta a Bora, a app de entregas da Guarda. Cria conta pelo meu link e ganhas Bora Tokens quando receberes o teu 1.º pedido: {0}'.trArgs([link]);
}

/// O 3.º passo de "Como funciona", com os números do servidor (antes o ecrã
/// dizia "≥€20" e o servidor aplicava outro mínimo).
String passoDoPremio(ConviteRegras r) {
  final minimo = r.minimoCents;
  final tConvida = r.premioConvidaTokens;
  final tAmigo = r.premioAmigoTokens;
  final cConvida = r.premioConvidaCents;
  final cAmigo = r.premioAmigoCents;
  if (minimo != null &&
      tConvida != null &&
      tAmigo != null &&
      cConvida != null &&
      cAmigo != null) {
    return 'Quando o teu amigo receber o 1.º pedido (de {0} ou mais), tu ganhas {1} Bora Tokens (≈{2}) e ele ganha {3} (≈{4}).'.trArgs([eurCents(minimo), tConvida, eurCents(cConvida), tAmigo, eurCents(cAmigo)]);
  }
  if (minimo != null) {
    return 'Quando o teu amigo receber o 1.º pedido (de {0} ou mais), os dois recebem Bora Tokens.'.trArgs([eurCents(minimo)]);
  }
  return 'Quando o teu amigo receber o 1.º pedido, os dois recebem Bora Tokens.'.tr;
}

/// A nota do fundo (validade e mínimo), ou `null` se o servidor não os deu.
String? notaDasRegras(ConviteRegras r) {
  final dias = r.validadeDias;
  final minimo = r.minimoCents;
  if (dias == null || minimo == null) return null;
  return 'Os convites valem {0} dias. Pedido mínimo de {1}.'.trArgs([dias, eurCents(minimo)]);
}

/// Referral / Convite — Feature 10.
/// Mostra código único do utilizador + botão Share + estatísticas.
/// Backend: RPC `client_get_or_create_referral_code` + tabela `referral_codes`.
///
/// nota-90 A2 (05/12/2026): com o interruptor `feature_convite_link` ligado,
/// mostra o link pessoal, os botões de partilha e o estado dos convites
/// (`convite_meu_estado`). Desligado, fica o ecrã do código de sempre, já com
/// os números lidos do servidor.
class ReferralScreen extends StatefulWidget {
  const ReferralScreen({
    super.key,
    this.entrada,
    this.abrirEndereco,
    this.partilhar,
  });

  /// Por omissão, [ConviteEntrada.instance].
  final ConviteEntrada? entrada;

  /// Abre um endereço noutra app (WhatsApp, Facebook, email, SMS). Por
  /// omissão, `launchUrl` em modo de aplicação externa.
  final Future<bool> Function(Uri endereco)? abrirEndereco;

  /// A partilha do sistema. Por omissão, `Share.share`.
  final Future<void> Function(String mensagem, String assunto)? partilhar;

  @override
  State<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends State<ReferralScreen> {
  static const _espera = Duration(seconds: 12);

  Map<String, dynamic>? _code;
  List<Map<String, dynamic>> _invites = const [];
  ConviteEstado? _estado;
  ConviteRegras _regras = ConviteRegras.semResposta;
  bool _loading = true;
  String? _error;
  String? _aviso;

  ConviteEntrada get _entrada => widget.entrada ?? ConviteEntrada.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Convite por link ligado: tudo vem de uma só chamada.
      if (await _entrada.ligado()) {
        try {
          final estado = await _entrada.api
              .meuEstado(aparelho: await _entrada.aparelho());
          if (estado.regras.ativo) {
            if (!mounted) return;
            setState(() {
              _estado = estado;
              _regras = estado.regras;
            });
            return;
          }
        } catch (e) {
          debugPrint('[referral] convite por link indisponível: $e');
        }
      }
      final supa = Supabase.instance.client;
      final code = await supa
          .rpc('client_get_or_create_referral_code')
          .timeout(_espera);
      final invites = await supa
          .from('referral_invites')
          .select()
          .eq('referrer_user_id', supa.auth.currentUser!.id)
          .order('created_at', ascending: false)
          .limit(50)
          .timeout(_espera);
      final regras = await _entrada.api.regras();
      if (!mounted) return;
      setState(() {
        _estado = null;
        _regras = regras;
        _code = (code as Map).cast<String, dynamic>();
        _invites = (invites as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
      });
    } catch (e) {
      // app-15-11: o erro técnico vai para o registo, nunca para o ecrã.
      debugPrint('[referral] falha a carregar: $e');
      if (mounted) {
        setState(() =>
            _error = 'Não foi possível carregar. Tente outra vez.'.tr);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Abre o share sheet nativo (WhatsApp, SMS, Mensagens, etc.) com a
  /// mensagem de convite. Em plataformas onde share_plus não está suportado
  /// (web em alguns browsers), o package faz fallback para Clipboard.
  Future<void> _share() async {
    final estado = _estado;
    final code = estado?.codigo ?? _code?['code'] as String?;
    if (code == null) return;
    final message = estado != null
        ? mensagemDoConvite(_regras, LinkConvite.de(code))
        : 'Junta-te ao Bora App e ganhamos os dois €5!\n\nUsa o meu código: {0}\n\nFaz o teu primeiro pedido na app Bora — entrega em Guarda.'.trArgs([code]);
    final assunto = 'Convite Bora App'.tr;
    try {
      final partilhar = widget.partilhar;
      if (partilhar != null) {
        await partilhar(message, assunto);
      } else {
        // app-15-11: com origem, para o iPad/iOS 26 não fecharem a app.
        await Share.share(message,
            subject: assunto, sharePositionOrigin: origemDaPartilha(context));
      }
    } catch (_) {
      // Fallback: copiar para clipboard se o share sheet falhar.
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Mensagem copiada — cola no WhatsApp/SMS!'.tr)),
      );
    }
  }

  void _copy() {
    final code = _code?['code'] as String?;
    if (code == null) return;
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Código copiado!'.tr)),
    );
  }

  Future<void> _copiarLink(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    setState(() => _aviso = 'Link copiado!'.tr);
  }

  /// Abre a app de destino já com a mensagem. Se o aparelho não a tiver, o
  /// link fica copiado e diz-se isso no próprio ecrã.
  Future<void> _abrir(String nome, Uri endereco, String link) async {
    var abriu = false;
    try {
      final abrir = widget.abrirEndereco ??
          (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
      abriu = await abrir(endereco).timeout(_espera);
    } catch (e) {
      debugPrint('[referral] não abriu $nome: $e');
    }
    if (abriu) {
      if (mounted && _aviso != null) setState(() => _aviso = null);
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    setState(() => _aviso =
        'Não foi possível abrir {0}. Copiámos o link: cola-o onde quiseres.'.trArgs([nome]));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Convidar amigos'.tr),
      floatingActionButton: const BoraSupportFab(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(children: [
                    const SizedBox(height: 80),
                    Center(child: Text(_error!,
                        style: const TextStyle(color: AppColors.error))),
                  ])
                : _estado != null
                    ? _buildComLink(_estado!)
                    : _buildBody(),
      ),
    );
  }

  /// nota-90 A2: link pessoal, botões de partilha e estado.
  Widget _buildComLink(ConviteEstado e) {
    final link = LinkConvite.de(e.codigo);
    final mensagem = mensagemDoConvite(_regras, link);
    final nota = notaDasRegras(_regras);
    final tConvida = _regras.premioConvidaTokens;
    final cConvida = _regras.premioConvidaCents;
    // O valor em euros dos tokens ganhos, pela mesma conta do servidor.
    final ganhoCents = (tConvida != null && tConvida > 0 && cConvida != null)
        ? e.tokensGanhos * cConvida / tConvida
        : null;

    Widget botao(String chave, String nome, IconData icone, VoidCallback f) =>
        OutlinedButton.icon(
          key: ValueKey('convite-$chave'),
          onPressed: f,
          icon: Icon(icone, size: 18),
          label: Text(nome),
        );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(Radii.lg),
            boxShadow: AppColors.shadowCard,
          ),
          child: Column(
            children: [
              const Icon(Icons.card_giftcard,
                  size: 48, color: AppColors.primary),
              const SizedBox(height: 8),
              Text(
                'O teu link'.tr,
                style:
                    const TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              SelectableText(
                link,
                key: const ValueKey('convite-link'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Código: {0}'.trArgs([e.codigo]),
                style:
                    const TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  botao('whatsapp', 'WhatsApp', Icons.chat_outlined,
                      () => _abrir('WhatsApp', LinkConvite.whatsApp(mensagem), link)),
                  botao('facebook', 'Facebook', Icons.facebook,
                      () => _abrir('Facebook', LinkConvite.facebook(link), link)),
                  botao('email', 'Email', Icons.email_outlined,
                      () => _abrir('Email', LinkConvite.email('Convite Bora App'.tr, mensagem), link)),
                  botao('sms', 'SMS', Icons.sms_outlined,
                      () => _abrir('SMS', LinkConvite.sms(mensagem), link)),
                  botao('copiar', 'Copiar link'.tr, Icons.link,
                      () => _copiarLink(link)),
                ],
              ),
              const SizedBox(height: 12),
              BoraPrimaryButton(
                key: const ValueKey('convite-partilhar'),
                label: 'Partilhar'.tr,
                icon: Icons.share,
                onPressed: _share,
                expanded: false,
              ),
              if (_aviso != null) ...[
                const SizedBox(height: 12),
                Text(
                  _aviso!,
                  key: const ValueKey('convite-aviso'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textPrimary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _cartao(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Como funciona'.tr,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary),
              ),
              const SizedBox(height: 8),
              _step(1, 'Partilha o teu link com amigos.'.tr),
              _step(2, 'Eles criam conta na Bora pelo teu link.'.tr),
              _step(3, passoDoPremio(_regras)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _cartao(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statRow('Amigos que entraram'.tr, '${e.amigosEntraram}'),
              _statRow('Primeiros pedidos feitos'.tr, '${e.primeirosPedidos}'),
              if (e.aEspera > 0)
                _statRow('À espera de confirmação'.tr, '${e.aEspera}'),
              if (e.naoContaram > 0)
                _statRow('Não contaram'.tr, '${e.naoContaram}'),
              _statRow(
                  'Ganhaste'.tr,
                  ganhoCents == null
                      ? '{0} Bora Tokens'.trArgs([e.tokensGanhos])
                      : '{0} Bora Tokens (≈{1})'.trArgs([e.tokensGanhos, eurCents(ganhoCents)]),
                  bold: true),
              if (e.naoContaram > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Um convite não conta quando o telemóvel ou o aparelho do teu amigo já tinha sido usado noutra conta.'.tr,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSubtle),
                  ),
                ),
            ],
          ),
        ),
        if (nota != null) ...[
          const SizedBox(height: 24),
          _notaDoFundo(nota),
        ],
      ],
    );
  }

  Widget _cartao(Widget filho) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          boxShadow: AppColors.shadowCard,
        ),
        child: filho,
      );

  Widget _notaDoFundo(String nota) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          nota,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
        ),
      );

  Widget _buildBody() {
    final c = _code!;
    final code = c['code'] as String? ?? '—';
    final invitesSent = c['invites_sent'] as int? ?? 0;
    final invitesCompleted = c['invites_completed'] as int? ?? 0;
    final totalEarnedCents = c['total_earned_cents'] as int? ?? 0;
    final nota = notaDasRegras(_regras);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(Radii.lg),
            boxShadow: AppColors.shadowCard,
          ),
          child: Column(
            children: [
              const Icon(Icons.card_giftcard,
                  size: 48, color: AppColors.primary),
              const SizedBox(height: 8),
              Text(
                'O teu código'.tr,
                style:
                    const TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Text(
                code,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy),
                    label: Text('Copiar'.tr),
                  ),
                  const SizedBox(width: 8),
                  BoraPrimaryButton(
                    label: 'Partilhar'.tr,
                    icon: Icons.share,
                    onPressed: _share,
                    expanded: false,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _cartao(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Como funciona'.tr,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary),
              ),
              const SizedBox(height: 8),
              _step(1, 'Partilha o teu código com amigos.'.tr),
              _step(2, 'Eles registam-se na app com o teu código.'.tr),
              _step(3, passoDoPremio(_regras)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _cartao(
          Column(
            children: [
              _statRow('Convites enviados'.tr, '$invitesSent'),
              _statRow('Amigos que pediram'.tr, '$invitesCompleted'),
              _statRow('Total ganho'.tr,
                  eur((totalEarnedCents / 100)),
                  bold: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_invites.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text('Convites recentes'.tr,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary)),
          ),
          ..._invites.map(_inviteTile),
        ],
        if (nota != null) ...[
          const SizedBox(height: 24),
          _notaDoFundo(nota),
        ],
      ],
    );
  }

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: AppColors.primary,
              child: Text('$n',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textPrimary))),
          ],
        ),
      );

  Widget _statRow(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textSecondary)),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                      fontSize: bold ? 18 : 15,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                      color:
                          bold ? AppColors.primary : AppColors.textPrimary)),
            ),
          ],
        ),
      );

  Widget _inviteTile(Map<String, dynamic> inv) {
    final status = inv['status'] as String? ?? 'pending';
    // app-15-11: dia de Lisboa, mostrado como "15/11/2026".
    final created = horaLisboa(DateTime.parse(inv['created_at'] as String));
    final color = status == 'first_order_done'
        ? AppColors.success
        : status == 'signed_up'
            ? AppColors.warning
            : AppColors.textSubtle;
    final label = {
      'pending': 'Convite enviado',
      'signed_up': 'Registou-se',
      'first_order_done': 'Completou 1º pedido',
      'expired': 'Expirado',
    }[status]!;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: AppColors.shadowCard,
      ),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: color, child: const Icon(Icons.person, color: Colors.white)),
        title: Text(inv['invited_email'] as String? ?? 'Amigo'),
        subtitle: Text('$label · ${created.day.toString().padLeft(2, '0')}/${created.month.toString().padLeft(2, '0')}/${created.year}'),
        trailing: status == 'first_order_done'
            ? const Icon(Icons.check_circle, color: AppColors.success)
            : null,
      ),
    );
  }
}
