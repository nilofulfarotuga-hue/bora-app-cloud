import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_theme.dart';

/// Castanho das sombras quentes do v2 claro (nunca preto puro).
const Color _sombraQuente = Color(0xFF3B2A1A);

/// Sistema visual do Bora (nota-90 · B0.1, 05/12/2026).
///
/// TRÊS conjuntos de tokens, lidos por `BoraTema.of(context)` (ou
/// `context.tema`):
///
///  · [BoraTema.v1]       — os valores de HOJE, ao pixel. Cada token vale
///                          exactamente a constante que os ecrãs já usam
///                          (`AppColors`, `Radii`, `Colors.*` do Material).
///  · [BoraTema.v2Claro]  — a direção nova: superfícies quentes (granito e
///                          cal em vez de cinzento frio), cantos e sombras
///                          numa só escala, contraste AA em todos os pares.
///  · [BoraTema.v2Escuro] — o mesmo desenho de noite.
///
/// Quem escolhe o conjunto é `Aparencia` (interruptores `feature_visual_v2`
/// e `feature_modo_escuro` + a escolha da pessoa em Perfil → Aparência).
/// Com os dois interruptores desligados vale sempre [v1].
///
/// REGRA PARA QUEM MIGRA UM ECRÃ: só se troca uma cor/raio/sombra fixa por
/// um token cujo valor em [v1] é IGUAL ao valor fixo que lá estava. As
/// constantes de `AppColors` / `Spacing` / `Radii` não mudam nem saem.
///
/// Contraste: `docs/propostas/nota-90-2026-12-05/b01/DIRECAO-VISUAL.md` tem a
/// tabela; `test/nota90_b01_tema_contraste_test.dart` percorre [paresDeTexto]
/// e falha se algum par dos conjuntos v2 ficar abaixo de AA.
@immutable
class BoraTema extends ThemeExtension<BoraTema> {
  const BoraTema._({
    required this.nome,
    required this.brilho,
    required this.fundo,
    required this.superficie,
    required this.superficie2,
    required this.divisor,
    required this.divisorForte,
    required this.contornoCartao,
    required this.texto,
    required this.textoSecundario,
    required this.textoSuave,
    required this.marca,
    required this.sobreMarca,
    required this.marcaTexto,
    required this.marcaSuave,
    required this.marcaLavada,
    required this.marcaVeu,
    required this.acao,
    required this.sobreAcao,
    required this.barraTopo,
    required this.sobreBarraTopo,
    required this.sobreBarraTopoSuave,
    required this.destaque,
    required this.destaqueForte,
    required this.sobreDestaque,
    required this.destaque2,
    required this.sobreDestaque2,
    required this.nota,
    required this.notaForte,
    required this.notaSuave,
    required this.seloNeutroFundo,
    required this.seloNeutroTexto,
    required this.sucesso,
    required this.sucessoVivo,
    required this.sucessoTexto,
    required this.sucessoFundo,
    required this.sucessoTraco,
    required this.erro,
    required this.erroVivo,
    required this.erroTexto,
    required this.erroForte,
    required this.erroFundo,
    required this.erroTraco,
    required this.aviso,
    required this.avisoVivo,
    required this.avisoTexto,
    required this.avisoTextoForte,
    required this.avisoFundo,
    required this.avisoTraco,
    required this.info,
    required this.infoFundo,
    required this.ouro,
    required this.ouroTexto,
    required this.ouroFundo,
    required this.ouroTraco,
    required this.tintaForte,
    required this.tintaMedia,
    required this.tintaLeve,
    required this.tintaApagada,
    required this.pedra100,
    required this.pedra200,
    required this.pedra300,
    required this.pedra400,
    required this.pedra500,
    required this.pedra600,
    required this.pedra700,
    required this.esqueleto,
    required this.esqueletoBrilho,
    required this.pelicula,
    required this.sombraSm,
    required this.sombraCartao,
    required this.sombraLg,
    required this.sombraNav,
    required this.raioSm,
    required this.raioMd,
    required this.raioLg,
    required this.raioXl,
    required this.raioXxl,
    required this.raioBotao,
    required this.raioCampo,
    required this.respiroCartao,
    required this.entreCartoes,
    required this.escalaToque,
  });

  /// O conjunto do [context]. Sem extensão no tema (testes antigos que montam
  /// um `MaterialApp` simples, ecrãs fora da app), devolve [v1]: nada muda.
  static BoraTema of(BuildContext context) =>
      Theme.of(context).extension<BoraTema>() ?? v1;

  /// O último conjunto lido por `context.tema` (rede de segurança dele).
  static BoraTema _ultimo = v1;

  // ── Identidade ───────────────────────────────────────────────────────────
  /// 'v1', 'v2-claro' ou 'v2-escuro'.
  final String nome;
  final Brightness brilho;

  bool get ehV2 => nome != 'v1';
  bool get escuro => brilho == Brightness.dark;

  // ── Superfícies ──────────────────────────────────────────────────────────
  /// Fundo do ecrã (por trás dos cartões).
  final Color fundo;

  /// Cartões, folhas, campos.
  final Color superficie;

  /// Superfície alternativa (pesquisa, linhas alternadas, blocos recolhidos).
  final Color superficie2;
  final Color divisor;
  final Color divisorForte;

  /// Contorno fino dos cartões. `null` = sem contorno (a sombra separa). No
  /// escuro a sombra não se vê, por isso o cartão ganha um traço.
  final Color? contornoCartao;

  // ── Texto ────────────────────────────────────────────────────────────────
  final Color texto;
  final Color textoSecundario;

  /// Texto de apoio: dicas, marcadores de campo, ícones inativos.
  final Color textoSuave;

  // ── Verde da marca ───────────────────────────────────────────────────────
  /// O verde Bora `#16A34A` como PREENCHIMENTO de coisas grandes e gráficas
  /// (selos, barras de progresso, ícones grandes). Texto por cima: só grande
  /// ou ícone ([sobreMarca], 3:1).
  final Color marca;
  final Color sobreMarca;

  /// Verde usado COMO texto ou ícone em cima de uma superfície clara/escura.
  final Color marcaTexto;

  /// Tinta verde suave (fundo de selos e avisos positivos).
  final Color marcaSuave;

  /// Tinta verde quase branca.
  final Color marcaLavada;

  /// Verde a 12% (círculo por trás de um ícone verde).
  final Color marcaVeu;

  /// Verde de AÇÃO: fundo dos botões principais. Texto por cima: [sobreAcao],
  /// em qualquer tamanho (4,5:1 nos conjuntos v2).
  final Color acao;
  final Color sobreAcao;

  // ── Barra de topo ────────────────────────────────────────────────────────
  final Color barraTopo;
  final Color sobreBarraTopo;

  /// Segunda linha da barra de topo (subtítulo).
  final Color sobreBarraTopoSuave;

  // ── Laranja: UM elemento por ecrã ────────────────────────────────────────
  /// O ÚNICO destaque do ecrã (o botão que fecha a compra, por exemplo).
  final Color destaque;
  final Color destaqueForte;
  final Color sobreDestaque;

  /// O que em v1 era um SEGUNDO laranja no mesmo ecrã. Em v2 passa ao verde
  /// de ação: o laranja fica só para o destaque único.
  final Color destaque2;
  final Color sobreDestaque2;

  /// Texto de nota/atenção que em v1 era laranja (ex.: "inclui dívida
  /// anterior"). Em v2 é o castanho-âmbar do aviso, que não conta como
  /// laranja e cumpre AA.
  final Color nota;
  final Color notaForte;
  final Color notaSuave;

  /// Selo de loja não parceira (inicial da loja): em v1 laranja a 10% com
  /// letra laranja; em v2 pedra neutra.
  final Color seloNeutroFundo;
  final Color seloNeutroTexto;

  // ── Estados ──────────────────────────────────────────────────────────────
  /// `AppColors.success` em v1.
  final Color sucesso;

  /// `Colors.green` em v1 (ícones e valores positivos).
  final Color sucessoVivo;

  /// `Colors.green.shade700` em v1.
  final Color sucessoTexto;

  /// `Colors.green.shade50` em v1.
  final Color sucessoFundo;

  /// `Colors.green.shade200` em v1.
  final Color sucessoTraco;

  /// `AppColors.error` em v1.
  final Color erro;

  /// `Colors.red` em v1.
  final Color erroVivo;

  /// `Colors.red.shade700` em v1.
  final Color erroTexto;

  /// `Colors.red.shade900` em v1.
  final Color erroForte;

  /// `Colors.red.shade50` em v1.
  final Color erroFundo;

  /// `Colors.red.shade300` em v1.
  final Color erroTraco;

  /// `AppColors.warning` em v1.
  final Color aviso;

  /// `Colors.orange.shade700` em v1.
  final Color avisoVivo;

  /// `Colors.orange.shade800` em v1.
  final Color avisoTexto;

  /// `Colors.orange.shade900` em v1.
  final Color avisoTextoForte;

  /// `Colors.orange.shade50` em v1.
  final Color avisoFundo;

  /// `Colors.orange.shade300` em v1.
  final Color avisoTraco;

  /// `AppColors.info` em v1.
  final Color info;
  final Color infoFundo;

  /// Tokens Bora (moeda): `Colors.amber` em v1.
  final Color ouro;

  /// `Colors.amber.shade700` em v1.
  final Color ouroTexto;

  /// `Colors.amber.shade50` em v1.
  final Color ouroFundo;

  /// `Colors.amber.shade200` em v1.
  final Color ouroTraco;

  // ── Tinta (os pretos translúcidos do Material) ───────────────────────────
  /// `Colors.black87` em v1.
  final Color tintaForte;

  /// `Colors.black54` em v1.
  final Color tintaMedia;

  /// `Colors.black45` em v1.
  final Color tintaLeve;

  /// `Colors.black38` em v1.
  final Color tintaApagada;

  // ── Escala Pedra (os cinzentos do Material; em v2, granito quente) ───────
  /// 100 a 300: preenchimentos e traços. 400: desativado/decorativo.
  /// 500 a 700: texto e ícones (AA nos conjuntos v2).
  final Color pedra100;
  final Color pedra200;
  final Color pedra300;
  final Color pedra400;

  /// `Colors.grey` em v1.
  final Color pedra500;
  final Color pedra600;
  final Color pedra700;

  // ── Carregamento e películas ─────────────────────────────────────────────
  final Color esqueleto;
  final Color esqueletoBrilho;

  /// Véu por trás de folhas e diálogos.
  final Color pelicula;

  // ── UMA escala de sombras ────────────────────────────────────────────────
  final List<BoxShadow> sombraSm;
  final List<BoxShadow> sombraCartao;
  final List<BoxShadow> sombraLg;
  final List<BoxShadow> sombraNav;

  // ── UMA escala de raios ──────────────────────────────────────────────────
  final double raioSm;
  final double raioMd;
  final double raioLg;
  final double raioXl;
  final double raioXxl;
  final double raioBotao;
  final double raioCampo;
  double get raioPill => Radii.pill;

  // ── Respiro ──────────────────────────────────────────────────────────────
  /// Margem interior de um cartão.
  final double respiroCartao;

  /// Espaço entre dois cartões seguidos.
  final double entreCartoes;

  /// Escala de um elemento enquanto está premido.
  final double escalaToque;

  LinearGradient get gradienteTopo => LinearGradient(
        colors: [barraTopo, barraTopo],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  LinearGradient get gradientePromo => LinearGradient(
        colors: [destaque, destaqueForte],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  // ═════════════════════════════════════════════════════════════════════════
  // v1 — HOJE. Cada valor é a constante que os ecrãs já usam.
  // ═════════════════════════════════════════════════════════════════════════
  static final BoraTema v1 = BoraTema._(
    nome: 'v1',
    brilho: Brightness.light,
    fundo: AppColors.background,
    superficie: AppColors.surface,
    superficie2: AppColors.surface2,
    divisor: AppColors.divider,
    divisorForte: AppColors.dividerStrong,
    contornoCartao: null,
    texto: AppColors.textPrimary,
    textoSecundario: AppColors.textSecondary,
    textoSuave: AppColors.textSubtle,
    marca: AppColors.primary,
    sobreMarca: Colors.white,
    marcaTexto: AppColors.primary,
    marcaSuave: AppColors.primaryLight,
    marcaLavada: AppColors.primaryWash,
    marcaVeu: AppColors.primary.withValues(alpha: 0.12),
    acao: AppColors.primary,
    sobreAcao: Colors.white,
    barraTopo: AppColors.primary,
    sobreBarraTopo: Colors.white,
    sobreBarraTopoSuave: Colors.white.withValues(alpha: 0.85),
    destaque: AppColors.accent,
    destaqueForte: AppColors.accentDark,
    sobreDestaque: Colors.white,
    destaque2: AppColors.accent,
    sobreDestaque2: Colors.white,
    nota: AppColors.accent,
    notaForte: AppColors.accentDark,
    notaSuave: AppColors.accent.withValues(alpha: 0.10),
    seloNeutroFundo: AppColors.accent.withValues(alpha: 0.10),
    seloNeutroTexto: AppColors.accent,
    sucesso: AppColors.success,
    sucessoVivo: Colors.green,
    sucessoTexto: Colors.green.shade700,
    sucessoFundo: Colors.green.shade50,
    sucessoTraco: Colors.green.shade200,
    erro: AppColors.error,
    erroVivo: Colors.red,
    erroTexto: Colors.red.shade700,
    erroForte: Colors.red.shade900,
    erroFundo: Colors.red.shade50,
    erroTraco: Colors.red.shade300,
    aviso: AppColors.warning,
    avisoVivo: Colors.orange.shade700,
    avisoTexto: Colors.orange.shade800,
    avisoTextoForte: Colors.orange.shade900,
    avisoFundo: Colors.orange.shade50,
    avisoTraco: Colors.orange.shade300,
    info: AppColors.info,
    infoFundo: Colors.blue.shade50,
    ouro: Colors.amber,
    ouroTexto: Colors.amber.shade700,
    ouroFundo: Colors.amber.shade50,
    ouroTraco: Colors.amber.shade200,
    tintaForte: Colors.black87,
    tintaMedia: Colors.black54,
    tintaLeve: Colors.black45,
    tintaApagada: Colors.black38,
    pedra100: Colors.grey.shade100,
    pedra200: Colors.grey.shade200,
    pedra300: Colors.grey.shade300,
    pedra400: Colors.grey.shade400,
    pedra500: Colors.grey,
    pedra600: Colors.grey.shade600,
    pedra700: Colors.grey.shade700,
    esqueleto: AppColors.divider,
    esqueletoBrilho: AppColors.divider,
    pelicula: Colors.black54,
    sombraSm: AppColors.shadowSm,
    sombraCartao: AppColors.shadowCard,
    sombraLg: AppColors.shadowLg,
    sombraNav: AppColors.shadowNav,
    raioSm: Radii.sm,
    raioMd: Radii.md,
    raioLg: Radii.lg,
    raioXl: Radii.xl,
    raioXxl: Radii.xxl,
    raioBotao: 14,
    raioCampo: 12,
    respiroCartao: Spacing.md,
    entreCartoes: Spacing.sm,
    escalaToque: 0.96,
  );

  // ═════════════════════════════════════════════════════════════════════════
  // v2 claro — granito claro e cal. Sombras com um fio de castanho.
  // ═════════════════════════════════════════════════════════════════════════
  static final BoraTema v2Claro = BoraTema._(
    nome: 'v2-claro',
    brilho: Brightness.light,
    fundo: const Color(0xFFF0EDE7),
    superficie: const Color(0xFFFFFDF9),
    superficie2: const Color(0xFFF8F5EF),
    divisor: const Color(0xFFE6E0D6),
    divisorForte: const Color(0xFFD3CBBE),
    contornoCartao: null,
    texto: const Color(0xFF1E1A15),
    textoSecundario: const Color(0xFF5E564C),
    textoSuave: const Color(0xFF6F665B),
    marca: const Color(0xFF16A34A),
    sobreMarca: const Color(0xFFFFFFFF),
    marcaTexto: const Color(0xFF166534),
    marcaSuave: const Color(0xFFDDF3E4),
    marcaLavada: const Color(0xFFEEF8F0),
    marcaVeu: const Color(0xFFDDF3E4),
    acao: const Color(0xFF15803D),
    sobreAcao: const Color(0xFFFFFFFF),
    barraTopo: const Color(0xFF15803D),
    sobreBarraTopo: const Color(0xFFFFFFFF),
    sobreBarraTopoSuave: const Color(0xFFFFFFFF),
    destaque: const Color(0xFFF97316),
    destaqueForte: const Color(0xFFEA580C),
    sobreDestaque: const Color(0xFF2A1505),
    destaque2: const Color(0xFF15803D),
    sobreDestaque2: const Color(0xFFFFFFFF),
    nota: const Color(0xFF92400E),
    notaForte: const Color(0xFF92400E),
    notaSuave: const Color(0xFFFCEFD2),
    seloNeutroFundo: const Color(0xFFE9E3DA),
    seloNeutroTexto: const Color(0xFF5E564C),
    sucesso: const Color(0xFF166534),
    sucessoVivo: const Color(0xFF166534),
    sucessoTexto: const Color(0xFF166534),
    sucessoFundo: const Color(0xFFDDF3E4),
    sucessoTraco: const Color(0xFFB5DDC2),
    erro: const Color(0xFFB91C1C),
    erroVivo: const Color(0xFFB91C1C),
    erroTexto: const Color(0xFFB91C1C),
    erroForte: const Color(0xFF7F1D1D),
    erroFundo: const Color(0xFFFBE7E4),
    erroTraco: const Color(0xFFE8B4AE),
    aviso: const Color(0xFF92400E),
    avisoVivo: const Color(0xFF92400E),
    avisoTexto: const Color(0xFF92400E),
    avisoTextoForte: const Color(0xFF78350F),
    avisoFundo: const Color(0xFFFCEFD2),
    avisoTraco: const Color(0xFFE5C98E),
    info: const Color(0xFF1D4ED8),
    infoFundo: const Color(0xFFE2EBFB),
    ouro: const Color(0xFF92400E),
    ouroTexto: const Color(0xFF92400E),
    ouroFundo: const Color(0xFFFCEFD2),
    ouroTraco: const Color(0xFFE5C98E),
    tintaForte: const Color(0xFF1E1A15),
    tintaMedia: const Color(0xFF5E564C),
    tintaLeve: const Color(0xFF6F665B),
    tintaApagada: const Color(0xFF6F665B),
    pedra100: const Color(0xFFF3EFE9),
    pedra200: const Color(0xFFE9E3DA),
    pedra300: const Color(0xFFD9D1C5),
    pedra400: const Color(0xFFA69C8E),
    pedra500: const Color(0xFF6F665B),
    pedra600: const Color(0xFF5E564C),
    pedra700: const Color(0xFF4A433A),
    esqueleto: const Color(0xFFE6E0D6),
    esqueletoBrilho: const Color(0xFFF5F1EA),
    pelicula: const Color(0x991E1A15),
    sombraSm: const [
      BoxShadow(
          color: Color(0x0F3B2A1A), offset: Offset(0, 1), blurRadius: 2),
    ],
    sombraCartao: [
      BoxShadow(
          color: _sombraQuente.withValues(alpha: 0.05),
          offset: const Offset(0, 1),
          blurRadius: 2),
      BoxShadow(
          color: _sombraQuente.withValues(alpha: 0.07),
          offset: const Offset(0, 6),
          blurRadius: 16),
    ],
    sombraLg: [
      BoxShadow(
          color: _sombraQuente.withValues(alpha: 0.14),
          offset: const Offset(0, 12),
          blurRadius: 32),
    ],
    sombraNav: [
      BoxShadow(
          color: _sombraQuente.withValues(alpha: 0.07),
          offset: const Offset(0, -4),
          blurRadius: 16),
    ],
    raioSm: 10,
    raioMd: 14,
    raioLg: 20,
    raioXl: 24,
    raioXxl: 28,
    raioBotao: 16,
    raioCampo: 14,
    respiroCartao: Spacing.lg,
    entreCartoes: Spacing.md,
    escalaToque: 0.97,
  );

  // ═════════════════════════════════════════════════════════════════════════
  // v2 escuro — granito à noite. A luz vem das superfícies, não da sombra.
  // ═════════════════════════════════════════════════════════════════════════
  static const BoraTema v2Escuro = BoraTema._(
    nome: 'v2-escuro',
    brilho: Brightness.dark,
    fundo: Color(0xFF151311),
    superficie: Color(0xFF1E1B18),
    superficie2: Color(0xFF282420),
    divisor: Color(0xFF37322D),
    divisorForte: Color(0xFF4D463F),
    contornoCartao: Color(0xFF37322D),
    texto: Color(0xFFF4EFE8),
    textoSecundario: Color(0xFFBDB4A8),
    textoSuave: Color(0xFF9A9185),
    marca: Color(0xFF16A34A),
    sobreMarca: Color(0xFFFFFFFF),
    marcaTexto: Color(0xFF4ADE80),
    marcaSuave: Color(0xFF12301F),
    marcaLavada: Color(0xFF0F2418),
    marcaVeu: Color(0xFF12301F),
    acao: Color(0xFF15803D),
    sobreAcao: Color(0xFFFFFFFF),
    barraTopo: Color(0xFF14532D),
    sobreBarraTopo: Color(0xFFFFFFFF),
    sobreBarraTopoSuave: Color(0xFFFFFFFF),
    destaque: Color(0xFFF97316),
    destaqueForte: Color(0xFFEA580C),
    sobreDestaque: Color(0xFF2A1505),
    destaque2: Color(0xFF15803D),
    sobreDestaque2: Color(0xFFFFFFFF),
    nota: Color(0xFFFBBF24),
    notaForte: Color(0xFFFBBF24),
    notaSuave: Color(0xFF3A2A0B),
    seloNeutroFundo: Color(0xFF2E2A25),
    seloNeutroTexto: Color(0xFFBDB4A8),
    sucesso: Color(0xFF4ADE80),
    sucessoVivo: Color(0xFF4ADE80),
    sucessoTexto: Color(0xFF4ADE80),
    sucessoFundo: Color(0xFF12301F),
    sucessoTraco: Color(0xFF1F5236),
    erro: Color(0xFFF87171),
    erroVivo: Color(0xFFF87171),
    erroTexto: Color(0xFFF87171),
    erroForte: Color(0xFFFCA5A5),
    erroFundo: Color(0xFF3B1513),
    erroTraco: Color(0xFF6B2622),
    aviso: Color(0xFFFBBF24),
    avisoVivo: Color(0xFFFBBF24),
    avisoTexto: Color(0xFFFBBF24),
    avisoTextoForte: Color(0xFFFCD34D),
    avisoFundo: Color(0xFF3A2A0B),
    avisoTraco: Color(0xFF6B4E14),
    info: Color(0xFF93C5FD),
    infoFundo: Color(0xFF14253F),
    ouro: Color(0xFFFBBF24),
    ouroTexto: Color(0xFFFBBF24),
    ouroFundo: Color(0xFF3A2A0B),
    ouroTraco: Color(0xFF6B4E14),
    tintaForte: Color(0xFFF4EFE8),
    tintaMedia: Color(0xFFBDB4A8),
    tintaLeve: Color(0xFF9A9185),
    tintaApagada: Color(0xFF9A9185),
    pedra100: Color(0xFF24211D),
    pedra200: Color(0xFF2E2A25),
    pedra300: Color(0xFF403A34),
    pedra400: Color(0xFF6B6359),
    pedra500: Color(0xFF9A9185),
    pedra600: Color(0xFFBDB4A8),
    pedra700: Color(0xFFD6CEC3),
    esqueleto: Color(0xFF2E2A25),
    esqueletoBrilho: Color(0xFF403A34),
    pelicula: Color(0xB3000000),
    sombraSm: [
      BoxShadow(
          color: Color(0x33000000), offset: Offset(0, 1), blurRadius: 2),
    ],
    sombraCartao: [
      BoxShadow(
          color: Color(0x40000000), offset: Offset(0, 4), blurRadius: 12),
    ],
    sombraLg: [
      BoxShadow(
          color: Color(0x66000000), offset: Offset(0, 12), blurRadius: 32),
    ],
    sombraNav: [
      BoxShadow(
          color: Color(0x4D000000), offset: Offset(0, -4), blurRadius: 16),
    ],
    raioSm: 10,
    raioMd: 14,
    raioLg: 20,
    raioXl: 24,
    raioXxl: 28,
    raioBotao: 16,
    raioCampo: 14,
    respiroCartao: Spacing.lg,
    entreCartoes: Spacing.md,
    escalaToque: 0.97,
  );


  // ═════════════════════════════════════════════════════════════════════════
  // CARA NOVA do cliente (07/12/2026, desenho aprovado pelo Danilo; missão
  // fecho-tudo-2026-12-07, bloco A). Vai POR CIMA do v2: só vale nos 4 ecrãs
  // do cliente (Início, Loja, Carrinho, Acompanhar) e só com o interruptor
  // `feature_cara_nova_cliente` ligado (ver widgets/cara_nova). Verde escuro
  // #0F5132, fundo creme #FBF7F1, laranja SÓ no botão principal, títulos em
  // Space Grotesk. Cantos e sombras iguais nos 4 ecrãs.
  // ═════════════════════════════════════════════════════════════════════════
  static final BoraTema caraNovaClaro = v2Claro._derivar(
    nome: 'cara-nova-claro',
    fundo: const Color(0xFFFBF7F1),
    superficie: const Color(0xFFFFFFFF),
    superficie2: const Color(0xFFF5F0E8),
    divisor: const Color(0xFFEFE8DD),
    divisorForte: const Color(0xFFD6CEC2),
    texto: const Color(0xFF1C1917),
    textoSecundario: const Color(0xFF57534E),
    textoSuave: const Color(0xFF6B645C),
    marca: const Color(0xFF0F5132),
    marcaTexto: const Color(0xFF0F5132),
    marcaSuave: const Color(0xFFDDEFE4),
    marcaLavada: const Color(0xFFECFDF3),
    marcaVeu: const Color(0xFFDDEFE4),
    acao: const Color(0xFF0F5132),
    barraTopo: const Color(0xFF0F5132),
    sobreBarraTopoSuave: const Color(0xFFD1FAE5),
    sobreDestaque: const Color(0xFF1C1917),
    destaque2: const Color(0xFF0F5132),
    tintaForte: const Color(0xFF1C1917),
    tintaMedia: const Color(0xFF57534E),
    tintaLeve: const Color(0xFF6B645C),
    tintaApagada: const Color(0xFF6B645C),
    pedra500: const Color(0xFF6B645C),
    pedra600: const Color(0xFF57534E),
    sombraSm: const [
      BoxShadow(
          color: Color(0x0F1C1917), offset: Offset(0, 1), blurRadius: 2),
    ],
    sombraCartao: const [
      BoxShadow(
          color: Color(0x0F1C1917), offset: Offset(0, 1), blurRadius: 2),
      BoxShadow(
          color: Color(0x0F1C1917), offset: Offset(0, 6), blurRadius: 18),
    ],
    sombraLg: const [
      BoxShadow(
          color: Color(0x1A1C1917), offset: Offset(0, 8), blurRadius: 28),
    ],
    raioSm: 10,
    raioMd: 14,
    raioLg: 20,
    raioXl: 22,
    raioXxl: 28,
    raioBotao: 18,
    raioCampo: 14,
  );

  /// A cara nova à noite: o v2 escuro com a barra no verde escuro da marca.
  static final BoraTema caraNovaEscuro = v2Escuro._derivar(
    nome: 'cara-nova-escuro',
    barraTopo: const Color(0xFF0F5132),
    sobreBarraTopoSuave: const Color(0xFFD1FAE5),
    raioXl: 22,
    raioXxl: 28,
    raioBotao: 18,
    raioCampo: 14,
  );

  /// É um dos conjuntos da cara nova do cliente?
  bool get ehCaraNova => nome.startsWith('cara-nova');

  /// A letra dos títulos: Space Grotesk na cara nova, Inter no resto.
  String get letraTitulos => ehCaraNova ? 'SpaceGrotesk' : 'Inter';

  /// Um conjunto novo a partir deste, trocando só o que se pede. Serve para
  /// a cara nova do cliente (07/12/2026) não repetir os ~80 tokens do v2.
  BoraTema _derivar({
    String? nome,
    Brightness? brilho,
    Color? fundo,
    Color? superficie,
    Color? superficie2,
    Color? divisor,
    Color? divisorForte,
    Color? contornoCartao,
    Color? texto,
    Color? textoSecundario,
    Color? textoSuave,
    Color? marca,
    Color? sobreMarca,
    Color? marcaTexto,
    Color? marcaSuave,
    Color? marcaLavada,
    Color? marcaVeu,
    Color? acao,
    Color? sobreAcao,
    Color? barraTopo,
    Color? sobreBarraTopo,
    Color? sobreBarraTopoSuave,
    Color? destaque,
    Color? destaqueForte,
    Color? sobreDestaque,
    Color? destaque2,
    Color? sobreDestaque2,
    Color? nota,
    Color? notaForte,
    Color? notaSuave,
    Color? seloNeutroFundo,
    Color? seloNeutroTexto,
    Color? sucesso,
    Color? sucessoVivo,
    Color? sucessoTexto,
    Color? sucessoFundo,
    Color? sucessoTraco,
    Color? erro,
    Color? erroVivo,
    Color? erroTexto,
    Color? erroForte,
    Color? erroFundo,
    Color? erroTraco,
    Color? aviso,
    Color? avisoVivo,
    Color? avisoTexto,
    Color? avisoTextoForte,
    Color? avisoFundo,
    Color? avisoTraco,
    Color? info,
    Color? infoFundo,
    Color? ouro,
    Color? ouroTexto,
    Color? ouroFundo,
    Color? ouroTraco,
    Color? tintaForte,
    Color? tintaMedia,
    Color? tintaLeve,
    Color? tintaApagada,
    Color? pedra100,
    Color? pedra200,
    Color? pedra300,
    Color? pedra400,
    Color? pedra500,
    Color? pedra600,
    Color? pedra700,
    Color? esqueleto,
    Color? esqueletoBrilho,
    Color? pelicula,
    List<BoxShadow>? sombraSm,
    List<BoxShadow>? sombraCartao,
    List<BoxShadow>? sombraLg,
    List<BoxShadow>? sombraNav,
    double? raioSm,
    double? raioMd,
    double? raioLg,
    double? raioXl,
    double? raioXxl,
    double? raioBotao,
    double? raioCampo,
    double? respiroCartao,
    double? entreCartoes,
    double? escalaToque,
  }) =>
      BoraTema._(
        nome: nome ?? this.nome,
        brilho: brilho ?? this.brilho,
        fundo: fundo ?? this.fundo,
        superficie: superficie ?? this.superficie,
        superficie2: superficie2 ?? this.superficie2,
        divisor: divisor ?? this.divisor,
        divisorForte: divisorForte ?? this.divisorForte,
        contornoCartao: contornoCartao ?? this.contornoCartao,
        texto: texto ?? this.texto,
        textoSecundario: textoSecundario ?? this.textoSecundario,
        textoSuave: textoSuave ?? this.textoSuave,
        marca: marca ?? this.marca,
        sobreMarca: sobreMarca ?? this.sobreMarca,
        marcaTexto: marcaTexto ?? this.marcaTexto,
        marcaSuave: marcaSuave ?? this.marcaSuave,
        marcaLavada: marcaLavada ?? this.marcaLavada,
        marcaVeu: marcaVeu ?? this.marcaVeu,
        acao: acao ?? this.acao,
        sobreAcao: sobreAcao ?? this.sobreAcao,
        barraTopo: barraTopo ?? this.barraTopo,
        sobreBarraTopo: sobreBarraTopo ?? this.sobreBarraTopo,
        sobreBarraTopoSuave: sobreBarraTopoSuave ?? this.sobreBarraTopoSuave,
        destaque: destaque ?? this.destaque,
        destaqueForte: destaqueForte ?? this.destaqueForte,
        sobreDestaque: sobreDestaque ?? this.sobreDestaque,
        destaque2: destaque2 ?? this.destaque2,
        sobreDestaque2: sobreDestaque2 ?? this.sobreDestaque2,
        nota: nota ?? this.nota,
        notaForte: notaForte ?? this.notaForte,
        notaSuave: notaSuave ?? this.notaSuave,
        seloNeutroFundo: seloNeutroFundo ?? this.seloNeutroFundo,
        seloNeutroTexto: seloNeutroTexto ?? this.seloNeutroTexto,
        sucesso: sucesso ?? this.sucesso,
        sucessoVivo: sucessoVivo ?? this.sucessoVivo,
        sucessoTexto: sucessoTexto ?? this.sucessoTexto,
        sucessoFundo: sucessoFundo ?? this.sucessoFundo,
        sucessoTraco: sucessoTraco ?? this.sucessoTraco,
        erro: erro ?? this.erro,
        erroVivo: erroVivo ?? this.erroVivo,
        erroTexto: erroTexto ?? this.erroTexto,
        erroForte: erroForte ?? this.erroForte,
        erroFundo: erroFundo ?? this.erroFundo,
        erroTraco: erroTraco ?? this.erroTraco,
        aviso: aviso ?? this.aviso,
        avisoVivo: avisoVivo ?? this.avisoVivo,
        avisoTexto: avisoTexto ?? this.avisoTexto,
        avisoTextoForte: avisoTextoForte ?? this.avisoTextoForte,
        avisoFundo: avisoFundo ?? this.avisoFundo,
        avisoTraco: avisoTraco ?? this.avisoTraco,
        info: info ?? this.info,
        infoFundo: infoFundo ?? this.infoFundo,
        ouro: ouro ?? this.ouro,
        ouroTexto: ouroTexto ?? this.ouroTexto,
        ouroFundo: ouroFundo ?? this.ouroFundo,
        ouroTraco: ouroTraco ?? this.ouroTraco,
        tintaForte: tintaForte ?? this.tintaForte,
        tintaMedia: tintaMedia ?? this.tintaMedia,
        tintaLeve: tintaLeve ?? this.tintaLeve,
        tintaApagada: tintaApagada ?? this.tintaApagada,
        pedra100: pedra100 ?? this.pedra100,
        pedra200: pedra200 ?? this.pedra200,
        pedra300: pedra300 ?? this.pedra300,
        pedra400: pedra400 ?? this.pedra400,
        pedra500: pedra500 ?? this.pedra500,
        pedra600: pedra600 ?? this.pedra600,
        pedra700: pedra700 ?? this.pedra700,
        esqueleto: esqueleto ?? this.esqueleto,
        esqueletoBrilho: esqueletoBrilho ?? this.esqueletoBrilho,
        pelicula: pelicula ?? this.pelicula,
        sombraSm: sombraSm ?? this.sombraSm,
        sombraCartao: sombraCartao ?? this.sombraCartao,
        sombraLg: sombraLg ?? this.sombraLg,
        sombraNav: sombraNav ?? this.sombraNav,
        raioSm: raioSm ?? this.raioSm,
        raioMd: raioMd ?? this.raioMd,
        raioLg: raioLg ?? this.raioLg,
        raioXl: raioXl ?? this.raioXl,
        raioXxl: raioXxl ?? this.raioXxl,
        raioBotao: raioBotao ?? this.raioBotao,
        raioCampo: raioCampo ?? this.raioCampo,
        respiroCartao: respiroCartao ?? this.respiroCartao,
        entreCartoes: entreCartoes ?? this.entreCartoes,
        escalaToque: escalaToque ?? this.escalaToque,
      );

  static List<BoraTema> get todos => [v1, v2Claro, v2Escuro];

  /// Pares texto/fundo que o desenho PROMETE. `minimo` é a razão de contraste
  /// WCAG AA: 4,5 para texto normal, 3,0 para texto grande (>= 18,66 px
  /// negrito ou 24 px) e ícones. O teste de contraste percorre esta lista
  /// para os conjuntos v2.
  List<ParDeContraste> get paresDeTexto => [
        ParDeContraste('texto', texto, 'fundo', fundo, 4.5),
        ParDeContraste('texto', texto, 'superficie', superficie, 4.5),
        ParDeContraste('texto', texto, 'superficie2', superficie2, 4.5),
        ParDeContraste(
            'textoSecundario', textoSecundario, 'fundo', fundo, 4.5),
        ParDeContraste(
            'textoSecundario', textoSecundario, 'superficie', superficie, 4.5),
        ParDeContraste('textoSecundario', textoSecundario, 'superficie2',
            superficie2, 4.5),
        ParDeContraste('textoSuave', textoSuave, 'fundo', fundo, 4.5),
        ParDeContraste('textoSuave', textoSuave, 'superficie', superficie, 4.5),
        ParDeContraste(
            'textoSuave', textoSuave, 'superficie2', superficie2, 4.5),
        ParDeContraste('marcaTexto', marcaTexto, 'fundo', fundo, 4.5),
        ParDeContraste('marcaTexto', marcaTexto, 'superficie', superficie, 4.5),
        ParDeContraste(
            'marcaTexto', marcaTexto, 'superficie2', superficie2, 4.5),
        ParDeContraste('marcaTexto', marcaTexto, 'marcaSuave', marcaSuave, 4.5),
        ParDeContraste(
            'marcaTexto', marcaTexto, 'marcaLavada', marcaLavada, 4.5),
        ParDeContraste('marcaTexto', marcaTexto, 'marcaVeu', marcaVeu, 4.5),
        ParDeContraste('sobreAcao', sobreAcao, 'acao', acao, 4.5),
        ParDeContraste('sobreMarca', sobreMarca, 'marca', marca, 3.0),
        ParDeContraste('marca', marca, 'superficie', superficie, 3.0),
        ParDeContraste(
            'sobreBarraTopo', sobreBarraTopo, 'barraTopo', barraTopo, 4.5),
        ParDeContraste('sobreBarraTopoSuave', sobreBarraTopoSuave, 'barraTopo',
            barraTopo, 4.5),
        ParDeContraste('sobreDestaque', sobreDestaque, 'destaque', destaque, 4.5),
        ParDeContraste('sobreDestaque', sobreDestaque, 'destaqueForte',
            destaqueForte, 4.5),
        ParDeContraste(
            'sobreDestaque2', sobreDestaque2, 'destaque2', destaque2, 4.5),
        ParDeContraste('nota', nota, 'fundo', fundo, 4.5),
        ParDeContraste('nota', nota, 'superficie', superficie, 4.5),
        ParDeContraste('nota', nota, 'notaSuave', notaSuave, 4.5),
        ParDeContraste('notaForte', notaForte, 'superficie', superficie, 4.5),
        ParDeContraste('seloNeutroTexto', seloNeutroTexto, 'seloNeutroFundo',
            seloNeutroFundo, 4.5),
        for (final (n, c) in [
          ('sucesso', sucesso),
          ('sucessoVivo', sucessoVivo),
          ('sucessoTexto', sucessoTexto),
        ]) ...[
          ParDeContraste(n, c, 'fundo', fundo, 4.5),
          ParDeContraste(n, c, 'superficie', superficie, 4.5),
          ParDeContraste(n, c, 'sucessoFundo', sucessoFundo, 4.5),
        ],
        for (final (n, c) in [
          ('erro', erro),
          ('erroVivo', erroVivo),
          ('erroTexto', erroTexto),
          ('erroForte', erroForte),
        ]) ...[
          ParDeContraste(n, c, 'fundo', fundo, 4.5),
          ParDeContraste(n, c, 'superficie', superficie, 4.5),
          ParDeContraste(n, c, 'erroFundo', erroFundo, 4.5),
        ],
        for (final (n, c) in [
          ('aviso', aviso),
          ('avisoVivo', avisoVivo),
          ('avisoTexto', avisoTexto),
          ('avisoTextoForte', avisoTextoForte),
        ]) ...[
          ParDeContraste(n, c, 'fundo', fundo, 4.5),
          ParDeContraste(n, c, 'superficie', superficie, 4.5),
          ParDeContraste(n, c, 'avisoFundo', avisoFundo, 4.5),
        ],
        ParDeContraste('info', info, 'fundo', fundo, 4.5),
        ParDeContraste('info', info, 'superficie', superficie, 4.5),
        ParDeContraste('info', info, 'infoFundo', infoFundo, 4.5),
        ParDeContraste('ouro', ouro, 'superficie', superficie, 4.5),
        ParDeContraste('ouro', ouro, 'ouroFundo', ouroFundo, 4.5),
        ParDeContraste('ouroTexto', ouroTexto, 'ouroFundo', ouroFundo, 4.5),
        for (final (n, c) in [
          ('sucessoFundo', sucessoFundo),
          ('erroFundo', erroFundo),
          ('avisoFundo', avisoFundo),
          ('infoFundo', infoFundo),
          ('ouroFundo', ouroFundo),
          ('marcaSuave', marcaSuave),
          ('notaSuave', notaSuave),
        ]) ...[
          ParDeContraste('texto', texto, n, c, 4.5),
          ParDeContraste('textoSecundario', textoSecundario, n, c, 4.5),
        ],
        // Etiqueta neutra e blocos de pedra clara com texto por cima.
        ParDeContraste(
            'textoSecundario', textoSecundario, 'pedra200', pedra200, 4.5),
        ParDeContraste('texto', texto, 'pedra100', pedra100, 4.5),
        ParDeContraste('texto', texto, 'pedra200', pedra200, 4.5),
        ParDeContraste('texto', texto, 'pedra300', pedra300, 4.5),
        for (final (n, c) in [
          ('tintaForte', tintaForte),
          ('tintaMedia', tintaMedia),
          ('tintaLeve', tintaLeve),
          ('tintaApagada', tintaApagada),
          ('pedra500', pedra500),
          ('pedra600', pedra600),
          ('pedra700', pedra700),
        ]) ...[
          ParDeContraste(n, c, 'fundo', fundo, 4.5),
          ParDeContraste(n, c, 'superficie', superficie, 4.5),
          ParDeContraste(n, c, 'superficie2', superficie2, 4.5),
        ],
        // O botão de ação tem de se destacar do que o rodeia (WCAG 1.4.11).
        ParDeContraste('acao', acao, 'fundo', fundo, 3.0),
        ParDeContraste('acao', acao, 'superficie', superficie, 3.0),
      ];

  /// `ThemeExtension` pede-o; os conjuntos são fixos, não se editam em runtime.
  @override
  BoraTema copyWith() => this;

  /// A troca de conjunto é um corte limpo a meio da animação do tema: nenhuma
  /// cor intermédia entre o claro e o escuro é desenhada com valores que o
  /// desenho não escolheu.
  @override
  BoraTema lerp(covariant ThemeExtension<BoraTema>? other, double t) {
    if (other is! BoraTema) return this;
    return t < 0.5 ? this : other;
  }

  @override
  String toString() => 'BoraTema($nome)';
}

/// Um par texto/fundo prometido por um conjunto de [BoraTema].
@immutable
class ParDeContraste {
  const ParDeContraste(
      this.nomeTexto, this.corTexto, this.nomeFundo, this.corFundo, this.minimo);

  final String nomeTexto;
  final Color corTexto;
  final String nomeFundo;
  final Color corFundo;

  /// 4,5 (texto normal) ou 3,0 (texto grande e ícones).
  final double minimo;

  /// Razão de contraste WCAG 2.x entre as duas cores (1 a 21).
  double get razao => razaoDeContraste(corTexto, corFundo);

  bool get cumpre => razao >= minimo;

  @override
  String toString() =>
      '$nomeTexto sobre $nomeFundo = ${razao.toStringAsFixed(2)}:1 (mínimo $minimo)';
}

/// Razão de contraste WCAG 2.x. Uma cor de texto translúcida é primeiro
/// assente sobre o fundo (é isso que o olho vê).
double razaoDeContraste(Color texto, Color fundo) {
  final assente = Color.alphaBlend(texto, fundo);
  final a = assente.computeLuminance();
  final b = fundo.computeLuminance();
  final claro = a > b ? a : b;
  final escuro = a > b ? b : a;
  return (claro + 0.05) / (escuro + 0.05);
}

/// `context.tema` — atalho de `BoraTema.of(context)`.
extension BoraTemaDoContexto on BuildContext {
  /// O conjunto deste ecrã. Nunca rebenta: se o ecrã já saiu da árvore (um
  /// aviso mostrado depois de uma espera, por exemplo) e a leitura do tema
  /// falhar, devolve o último conjunto lido — uma cor nunca pode partir um
  /// fluxo (pagamento incluído).
  BoraTema get tema {
    try {
      return BoraTema._ultimo = BoraTema.of(this);
    } catch (_) {
      return BoraTema._ultimo;
    }
  }
}

/// O `ThemeData` de cada conjunto.
///
///  · v1: o `AppTheme.lightTheme` de sempre, só com a extensão pendurada
///    (uma extensão não desenha nada: o aspeto fica igual ao pixel).
///  · v2: montado a partir dos tokens, com as MESMAS medidas do v1 (altura
///    dos botões, margens dos campos) para nenhum ecrã mudar de tamanho.
///
/// Guarda-se um por conjunto: o `MaterialApp` recebe sempre o MESMO objeto e
/// não volta a animar o tema cada vez que a app se redesenha.
ThemeData temaDados(BoraTema t) => _temasFeitos[t] ??= _fazTemaDados(t);

final Map<BoraTema, ThemeData> _temasFeitos = <BoraTema, ThemeData>{};

ThemeData _fazTemaDados(BoraTema t) {
  if (!t.ehV2) {
    return AppTheme.lightTheme.copyWith(extensions: <ThemeExtension>[t]);
  }
  final base = AppTheme.lightTheme;
  final esquema = (t.escuro ? const ColorScheme.dark() : const ColorScheme.light())
      .copyWith(
    primary: t.acao,
    onPrimary: t.sobreAcao,
    secondary: t.destaque,
    onSecondary: t.sobreDestaque,
    surface: t.fundo,
    onSurface: t.texto,
    error: t.erro,
    onError: t.escuro ? const Color(0xFF2A0D0B) : Colors.white,
    // erros-visitante-2026-12-15: sem isto, o copyWith herdava os "containers"
    // do ColorScheme.light() de fábrica — turquesa (0xFF03DAC6) e roxo
    // (0xFF6200EE) — e os botões "Agendar" e "Jantar" (SegmentedButton) e os
    // IconButton.filledTonal saíam turquesa. Cores da marca: verde e laranja.
    primaryContainer: t.marcaLavada,
    onPrimaryContainer: t.marcaTexto,
    secondaryContainer: t.marcaLavada,
    onSecondaryContainer: t.marcaTexto,
    tertiary: t.destaque,
    onTertiary: t.sobreDestaque,
    tertiaryContainer: t.marcaLavada,
    onTertiaryContainer: t.marcaTexto,
  );
  OutlineInputBorder contorno(Color cor, [double largura = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.raioCampo)),
        borderSide: BorderSide(color: cor, width: largura),
      );
  final forma = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(t.raioBotao)),
  );
  return ThemeData(
    useMaterial3: false,
    brightness: t.brilho,
    fontFamily: 'Inter',
    primaryColor: t.acao,
    scaffoldBackgroundColor: t.fundo,
    canvasColor: t.superficie,
    cardColor: t.superficie,
    dividerColor: t.divisor,
    disabledColor: t.pedra400,
    hintColor: t.textoSuave,
    unselectedWidgetColor: t.textoSecundario,
    colorScheme: esquema,
    extensions: <ThemeExtension>[t],
    iconTheme: IconThemeData(color: t.textoSecundario),
    primaryIconTheme: IconThemeData(color: t.sobreBarraTopo),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: t.barraTopo,
      foregroundColor: t.sobreBarraTopo,
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          color: t.sobreBarraTopo,
          letterSpacing: 0,
          fontFamily: t.letraTitulos),
      iconTheme: IconThemeData(color: t.sobreBarraTopo),
      actionsIconTheme: IconThemeData(color: t.sobreBarraTopo),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: t.acao,
        foregroundColor: t.sobreAcao,
        disabledBackgroundColor: t.pedra300,
        disabledForegroundColor: t.pedra600,
        minimumSize: const Size(88, 52),
        shape: forma,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.marcaTexto,
        minimumSize: const Size(88, 52),
        side: BorderSide(color: t.marcaTexto, width: 1.5),
        shape: forma,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: t.marcaTexto),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.superficie,
      border: contorno(t.divisorForte),
      enabledBorder: contorno(t.divisorForte),
      focusedBorder: contorno(t.marcaTexto, 2),
      errorBorder: contorno(t.erro),
      focusedErrorBorder: contorno(t.erro, 2),
      labelStyle: TextStyle(color: t.textoSecundario),
      hintStyle: TextStyle(color: t.textoSuave),
      prefixIconColor: t.marcaTexto,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      // Avisos de campo com mais de uma linha (erros-visitante-2026-12-15:
      // "Telemóvel inválido… (ex.: 9…" saía cortado em Criar conta).
      errorMaxLines: 3,
      helperMaxLines: 3,
    ),
    cardTheme: CardThemeData(
      elevation: t.escuro ? 0 : 1,
      shadowColor: _sombraQuente.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.raioLg)),
        side: t.contornoCartao == null
            ? BorderSide.none
            : BorderSide(color: t.contornoCartao!),
      ),
      color: t.superficie,
      margin: EdgeInsets.zero,
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      selectedItemColor: t.marcaTexto,
      unselectedItemColor: t.textoSuave,
      backgroundColor: t.superficie,
      elevation: 8,
      type: BottomNavigationBarType.fixed,
      selectedLabelStyle:
          const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.superficie,
      modalBackgroundColor: t.superficie,
      modalBarrierColor: t.pelicula,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(t.raioXxl)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.raioXl)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: t.textoSecundario,
      textColor: t.texto,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.superficie2,
      selectedColor: t.marcaSuave,
      disabledColor: t.pedra200,
      labelStyle: TextStyle(color: t.texto, fontFamily: 'Inter'),
      secondaryLabelStyle: TextStyle(color: t.marcaTexto, fontFamily: 'Inter'),
      side: BorderSide(color: t.divisor),
      shape: const StadiumBorder(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((estados) {
        if (estados.contains(WidgetState.selected)) return t.marca;
        return null;
      }),
      trackColor: WidgetStateProperty.resolveWith((estados) {
        if (estados.contains(WidgetState.selected)) {
          return t.marca.withValues(alpha: 0.4);
        }
        return null;
      }),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.marca),
    dividerTheme: DividerThemeData(color: t.divisor, space: 1, thickness: 1),
    // Os mesmos tamanhos e pesos do v1 (nenhum ecrã muda de medida); só a cor.
    // Na cara nova do cliente os títulos vão em Space Grotesk.
    textTheme: TextTheme(
      headlineLarge: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: t.texto,
          fontFamily: t.letraTitulos),
      headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: t.texto,
          fontFamily: t.letraTitulos),
      headlineSmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: t.texto,
          fontFamily: t.letraTitulos),
      titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: t.texto,
          fontFamily: t.letraTitulos),
      titleMedium: TextStyle(
          fontSize: 16, fontWeight: FontWeight.w600, color: t.texto),
      titleSmall: TextStyle(
          fontSize: 14, fontWeight: FontWeight.w600, color: t.texto),
      bodyLarge: TextStyle(fontSize: 16, color: t.texto),
      bodyMedium: TextStyle(fontSize: 14, color: t.texto),
      bodySmall: TextStyle(fontSize: 12, color: t.textoSecundario),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.escuro ? t.superficie2 : t.texto,
      contentTextStyle:
          TextStyle(color: t.escuro ? t.texto : t.superficie, fontFamily: 'Inter'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.raioSm)),
      ),
    ),
  );
}
