// nota-90 · Adendo 2 (05/12/2026) — convite por link.
//
// Tudo o que é REGRA vem do servidor (`convite_regras`, `convite_meu_estado`):
// prémio, mínimo do pedido e validade. Aqui só há forma: validar um código,
// ler um código de um endereço (web) ou do link que abre a app
// (`pt.boraapp.bora://convite/<código>`), e montar o link e os endereços de
// partilha.
//
// 06/12/2026: SEM o pacote play_install_referrer (nunca tinha sido compilado
// no Android de produção). O código viaja NO LINK: a página
// boraguarda.com/c/<código> mostra-o, copia-o e abre a app por deep link; quem
// instala primeiro cola-o (ou a app lê-o da área de transferência) no registo.

/// O site institucional, onde vive a página do link (`/c/<código>`).
const String kSiteDoConvite = 'https://boraguarda.com';

/// De onde veio o código que a pessoa usou ao criar conta.
enum OrigemConvite {
  /// Escrito à mão no registo.
  codigo('codigo'),

  /// Android: a app abriu pelo link do convite (deep link) ou leu o código
  /// que a página do link copiou.
  linkAndroid('link_android'),

  /// Lido do endereço `app.boraguarda.com/?c=<código>`.
  linkWeb('link_web'),

  /// iPhone: a app abriu pelo link do convite (deep link) ou leu o código
  /// que a página do link copiou.
  linkIos('link_ios');

  const OrigemConvite(this.servidor);

  /// O valor que o servidor conhece (`referral_antifraude.origem`).
  final String servidor;

  static OrigemConvite deTexto(String? t) => OrigemConvite.values
      .firstWhere((o) => o.servidor == t, orElse: () => OrigemConvite.codigo);
}

/// O que aconteceu ao aplicar um convite ao criar conta.
enum ResultadoConvite {
  aplicado,

  /// O convite por link está desligado no painel.
  desligado,
  codigoInvalido,
  proprioCodigo,

  /// Esta conta já entrou com um convite (conta uma vez só).
  jaTemConvite,

  /// A conta já tem pedidos entregues: o convite é para quem chega agora.
  contaAntiga,

  /// Sem rede, ou o servidor não respondeu a tempo.
  erro;

  static ResultadoConvite deMotivo(String? motivo) {
    switch (motivo) {
      case 'desligado':
        return ResultadoConvite.desligado;
      case 'codigo_invalido':
        return ResultadoConvite.codigoInvalido;
      case 'proprio_codigo':
        return ResultadoConvite.proprioCodigo;
      case 'ja_tem_convite':
        return ResultadoConvite.jaTemConvite;
      case 'conta_antiga':
        return ResultadoConvite.contaAntiga;
      default:
        return ResultadoConvite.erro;
    }
  }
}

/// Um código com o formato de um código de convite (ex.: `BORA-ANA-1A2B`).
abstract final class CodigoConvite {
  static final RegExp _formato = RegExp(r'^[A-Z0-9][A-Z0-9-]{2,31}$');

  /// O código em maiúsculas, ou `null` se o texto não tiver o formato de um
  /// código. É a mesma regra do servidor (`_convite_codigo_norm`).
  static String? normalizar(String? texto) {
    final c = (texto ?? '').trim().toUpperCase();
    return _formato.hasMatch(c) ? c : null;
  }

  /// Formato dos códigos que a Bora gera (`BORA-XXX-XXXX`). A área de
  /// transferência só é aceite com ESTE formato: nunca se guarda outro texto
  /// que a pessoa tenha copiado.
  static final RegExp _gerado = RegExp(r'^BORA-[A-Z]{1,4}-[A-Z0-9]{4}$');

  /// Códigos dos panfletos (21/12/2026). A página do QR copia-os com a forma
  /// que as versões antigas da app já aceitam; aqui mostra-se o código do papel.
  static const Map<String, String> _panfletos = {
    'BORA-UM-5EUR': 'BORA1',
    'BORA-DOIS-5EUR': 'BORA2',
    'BORA-TRES-5EUR': 'BORA3',
  };

  static String? daAreaDeTransferencia(String? texto) {
    final c = (texto ?? '').trim().toUpperCase();
    final panfleto = _panfletos[c];
    if (panfleto != null) return panfleto;
    if (_panfletos.containsValue(c)) return c;
    return _gerado.hasMatch(c) ? c : null;
  }
}

/// Um convite lido de fora (endereço da web ou link que abre a app).
class ConviteLido {
  const ConviteLido(this.codigo, {this.loja});

  final String codigo;

  /// Loja de destino opcional do link (`?loja=<id>`).
  final String? loja;

  static final RegExp _lojaOk = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  static String? _loja(String? t) {
    final v = (t ?? '').trim();
    return _lojaOk.hasMatch(v) ? v : null;
  }

  /// `https://app.boraguarda.com/?c=<código>&loja=<id>`.
  static ConviteLido? daUrl(Uri? url) {
    if (url == null) return null;
    final codigo = CodigoConvite.normalizar(url.queryParameters['c']);
    if (codigo == null) return null;
    return ConviteLido(codigo, loja: _loja(url.queryParameters['loja']));
  }

  /// O link que abre a app no telemóvel:
  ///  - `pt.boraapp.bora://convite/<código>?loja=<id>` (o botão "Abrir na
  ///    app" da página do convite);
  ///  - `https://boraguarda.com/c/<código>` (se um dia o sistema abrir a app
  ///    diretamente pelo link do site).
  /// Qualquer outro link (recuperar a palavra-passe, por exemplo) dá `null`.
  static ConviteLido? doLinkDaApp(Uri? uri) {
    if (uri == null) return null;
    final esquema = uri.scheme.toLowerCase();
    final anfitriao = uri.host.toLowerCase();
    String? bruto;
    if (esquema == 'pt.boraapp.bora' && anfitriao == 'convite') {
      final partes = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      bruto = partes.length == 1 ? partes.single : uri.queryParameters['c'];
    } else if (esquema == 'https' &&
        (anfitriao == 'boraguarda.com' || anfitriao == 'www.boraguarda.com')) {
      final partes = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      if (partes.length == 2 && partes.first == 'c') bruto = partes[1];
    }
    final codigo = CodigoConvite.normalizar(bruto);
    if (codigo == null) return null;
    return ConviteLido(codigo, loja: _loja(uri.queryParameters['loja']));
  }
}

int? _inteiro(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.replaceAll('"', '').trim());
  return null;
}

/// As regras do programa, como o servidor as aplica.
class ConviteRegras {
  const ConviteRegras({
    required this.ativo,
    this.premioConvidaTokens,
    this.premioAmigoTokens,
    this.premioConvidaCents,
    this.premioAmigoCents,
    this.minimoCents,
    this.validadeDias,
  });

  /// O convite por link está ligado no painel.
  final bool ativo;
  final int? premioConvidaTokens;
  final int? premioAmigoTokens;
  final int? premioConvidaCents;
  final int? premioAmigoCents;
  final int? minimoCents;
  final int? validadeDias;

  /// Sem resposta do servidor: nada ligado e nenhum número para mostrar.
  static const ConviteRegras semResposta = ConviteRegras(ativo: false);

  /// Resposta de `convite_regras()`.
  factory ConviteRegras.fromJson(Object? json) {
    if (json is! Map) return semResposta;
    return ConviteRegras(
      ativo: json['ativo'] == true,
      premioConvidaTokens: _inteiro(json['premio_convida_tokens']),
      premioAmigoTokens: _inteiro(json['premio_amigo_tokens']),
      premioConvidaCents: _inteiro(json['premio_convida_cents']),
      premioAmigoCents: _inteiro(json['premio_amigo_cents']),
      minimoCents: _inteiro(json['minimo_cents']),
      validadeDias: _inteiro(json['validade_dias']),
    );
  }

  /// Enquanto a função `convite_regras` não existir no servidor: as mesmas
  /// chaves de `platform_settings` que o servidor lê. Só o mínimo e a validade
  /// (o que o ecrã antigo dizia errado); o prémio fica por mostrar.
  factory ConviteRegras.deDefinicoes(Map<String, dynamic> d) => ConviteRegras(
        ativo: false,
        minimoCents: _inteiro(d['referral_min_first_order_cents']),
        validadeDias: _inteiro(d['referral_invite_expires_days']),
      );
}

/// O que o ecrã "Convidar amigos" mostra.
class ConviteEstado {
  const ConviteEstado({
    required this.codigo,
    required this.amigosEntraram,
    required this.primeirosPedidos,
    required this.aEspera,
    required this.naoContaram,
    required this.tokensGanhos,
    required this.regras,
  });

  final String codigo;
  final int amigosEntraram;
  final int primeirosPedidos;
  final int aEspera;
  final int naoContaram;
  final int tokensGanhos;
  final ConviteRegras regras;

  /// Resposta de `convite_meu_estado()`.
  static ConviteEstado? fromJson(Object? json) {
    if (json is! Map) return null;
    final codigo = CodigoConvite.normalizar(json['codigo'] as String?);
    if (codigo == null) return null;
    return ConviteEstado(
      codigo: codigo,
      amigosEntraram: _inteiro(json['amigos_entraram']) ?? 0,
      primeirosPedidos: _inteiro(json['primeiros_pedidos']) ?? 0,
      aEspera: _inteiro(json['a_espera']) ?? 0,
      naoContaram: _inteiro(json['nao_contaram']) ?? 0,
      tokensGanhos: _inteiro(json['tokens_ganhos']) ?? 0,
      regras: ConviteRegras.fromJson(json['regras']),
    );
  }
}

/// O link pessoal e os endereços de partilha.
abstract final class LinkConvite {
  /// `https://boraguarda.com/c/<código>` (com `?loja=<id>` se houver destino).
  static String de(String codigo, {String? loja}) {
    final base = '$kSiteDoConvite/c/${Uri.encodeComponent(codigo)}';
    return loja == null || loja.isEmpty
        ? base
        : '$base?loja=${Uri.encodeQueryComponent(loja)}';
  }

  static Uri whatsApp(String mensagem) =>
      Uri.parse('https://wa.me/?text=${Uri.encodeComponent(mensagem)}');

  /// O Facebook só aceita o endereço (o texto escreve-o a pessoa).
  static Uri facebook(String link) => Uri.parse(
      'https://www.facebook.com/sharer/sharer.php?u=${Uri.encodeComponent(link)}');

  static Uri email(String assunto, String mensagem) => Uri.parse(
      'mailto:?subject=${Uri.encodeComponent(assunto)}&body=${Uri.encodeComponent(mensagem)}');

  static Uri sms(String mensagem) =>
      Uri.parse('sms:?body=${Uri.encodeComponent(mensagem)}');
}
