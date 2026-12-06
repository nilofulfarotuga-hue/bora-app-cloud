import 'package:flutter/material.dart';

import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/pedido_grupo.dart';
import '../../../services/pedido_grupo_service.dart';
import '../../../utils/euros.dart';
import '../../../widgets/bora/bora_primary_button.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../client_login_screen.dart';
import 'pedido_grupo_entrar_screen.dart' show primeiroNomeDaConta;
import 'pedido_grupo_screen.dart';

/// Abrir um pedido em grupo numa loja (nota-90-2026-12-05 · B13): o nome de
/// quem abre e, se quiser, um prazo para juntar pratos e um limite por pessoa.
/// O limite só serve para o servidor recusar o prato que o passa: ninguém
/// paga nada aqui, e o preço do pedido é o do checkout de sempre.
class PedidoGrupoCriarScreen extends StatefulWidget {
  const PedidoGrupoCriarScreen({
    super.key,
    required this.restaurantId,
    required this.lojaNome,
    this.api,
    this.nomeInicial,
  });

  final String restaurantId;
  final String lojaNome;

  /// Só para testes: servidor a fingir.
  final PedidoGrupoApi? api;
  final String? nomeInicial;

  /// Prazos que se podem escolher, em minutos (`null` = sem prazo).
  static const List<int?> prazos = [null, 15, 30, 60];

  /// Limites por pessoa que se podem escolher, em cêntimos (`null` = sem limite).
  static const List<int?> limites = [null, 1000, 1500, 2000, 3000];

  @override
  State<PedidoGrupoCriarScreen> createState() => _PedidoGrupoCriarScreenState();
}

class _PedidoGrupoCriarScreenState extends State<PedidoGrupoCriarScreen> {
  late final PedidoGrupoApi _api = widget.api ?? const PedidoGrupoService();
  late final TextEditingController _nome = TextEditingController(
      text: widget.nomeInicial ?? primeiroNomeDaConta(context));

  int? _prazoMinutos;
  int? _limiteCents;
  bool _aAbrir = false;
  FalhaPedidoGrupo? _falha;

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  void _irParaOGrupo(String codigo) {
    PedidoGrupoAtivo.instance.guardar(codigo);
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => PedidoGrupoScreen(codigo: codigo, api: widget.api),
    ));
  }

  Future<void> _abrir() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() =>
          _falha = const FalhaPedidoGrupo(RecusaPedidoGrupo.nomeEmFalta));
      return;
    }
    setState(() {
      _aAbrir = true;
      _falha = null;
    });
    try {
      final g = await _api.criar(
        restaurantId: widget.restaurantId,
        nome: nome,
        prazoMinutos: _prazoMinutos,
        limiteCents: _limiteCents,
      );
      if (!mounted) return;
      _irParaOGrupo(g.codigo);
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] abrir o grupo falhou: $f');
      if (!mounted) return;
      setState(() {
        _aAbrir = false;
        _falha = f;
      });
    }
  }

  Future<void> _entrarNaConta() async {
    final entrou = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
      ),
    );
    if (mounted && entrou == true) setState(() => _falha = null);
  }

  String _prazoEmTexto(int? minutos) {
    if (minutos == null) return 'Sem prazo'.tr;
    return minutos == 60 ? '1 hora'.tr : '{0} min'.trArgs([minutos]);
  }

  @override
  Widget build(BuildContext context) {
    const titulo = TextStyle(
        fontWeight: FontWeight.w700, color: AppColors.textPrimary);
    const leve = TextStyle(color: AppColors.textSecondary);
    final falha = _falha;
    final codigoQueJaTenho = falha?.recusa == RecusaPedidoGrupo.jaTensGrupo
        ? PedidoGrupoLink.codigoDe('${falha!.dados['codigo'] ?? ''}')
        : null;
    final faltaConta = falha?.recusa == RecusaPedidoGrupo.sessaoNecessaria ||
        falha?.recusa == RecusaPedidoGrupo.contaNecessaria;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Pedir em grupo'.tr),
      body: ListView(
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          Text(
            widget.lojaNome,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            'Abres o grupo, partilhas o link e cada pessoa junta o que quer no telemóvel dela. No fim revês tudo e pagas tu, num só pedido.'
                .tr,
            style: leve,
          ),
          const SizedBox(height: Spacing.xl),
          TextField(
            key: const Key('pedido_grupo_criar_nome'),
            controller: _nome,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'O teu nome'.tr,
              helperText: 'É o nome que vai nos teus pratos.'.tr,
              counterText: '',
            ),
          ),
          const SizedBox(height: Spacing.xl),
          Text('Prazo para juntar pratos'.tr, style: titulo),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            children: [
              for (final m in PedidoGrupoCriarScreen.prazos)
                ChoiceChip(
                  key: Key('pedido_grupo_prazo_${m ?? 0}'),
                  label: Text(_prazoEmTexto(m)),
                  selected: _prazoMinutos == m,
                  selectedColor: AppColors.primaryLight,
                  onSelected: (_) => setState(() => _prazoMinutos = m),
                ),
            ],
          ),
          const SizedBox(height: Spacing.xl),
          Text('Limite por pessoa'.tr, style: titulo),
          const SizedBox(height: Spacing.xs),
          Text(
            'Quem passar o limite não consegue juntar mais pratos. Conta o preço de catálogo, sem taxas.'
                .tr,
            style: leve,
          ),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            children: [
              for (final c in PedidoGrupoCriarScreen.limites)
                ChoiceChip(
                  key: Key('pedido_grupo_limite_${c ?? 0}'),
                  label: Text(c == null ? 'Sem limite'.tr : eurCents(c)),
                  selected: _limiteCents == c,
                  selectedColor: AppColors.primaryLight,
                  onSelected: (_) => setState(() => _limiteCents = c),
                ),
            ],
          ),
          const SizedBox(height: Spacing.xl),
          if (falha != null) ...[
            Text(
              falha.mensagem,
              key: const Key('pedido_grupo_criar_erro'),
              style: const TextStyle(color: AppColors.error),
            ),
            const SizedBox(height: Spacing.md),
          ],
          if (codigoQueJaTenho != null)
            BoraPrimaryButton(
              key: const Key('pedido_grupo_criar_ver_o_meu'),
              label: 'Ver o meu grupo'.tr,
              onPressed: () => _irParaOGrupo(codigoQueJaTenho),
            )
          else if (faltaConta)
            BoraPrimaryButton(
              key: const Key('pedido_grupo_criar_conta'),
              label: 'Entrar ou criar conta'.tr,
              onPressed: _entrarNaConta,
            )
          else
            BoraPrimaryButton(
              key: const Key('pedido_grupo_criar_botao'),
              label: 'Abrir o grupo'.tr,
              loading: _aAbrir,
              onPressed: _aAbrir ? null : _abrir,
            ),
        ],
      ),
    );
  }
}
