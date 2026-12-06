import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/auth_store.dart';
import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/pedido_grupo.dart';
import '../../../services/destino_pendente.dart';
import '../../../services/pedido_grupo_service.dart';
import '../../../utils/euros.dart';
import '../../../utils/hora_lisboa.dart';
import '../../../widgets/bora/bora_primary_button.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/bora/lista_estado.dart';
import '../../client_login_screen.dart';
import 'pedido_grupo_screen.dart';

/// A conta com que esta pessoa está na app, para o pedido em grupo: precisa
/// de sessão própria (a conta partilhada de demonstração não serve, o
/// servidor recusa-a).
bool temContaParaPedidoGrupo(BuildContext context) {
  final auth = context.read<AuthStore>();
  return auth.userId != null && !auth.isGuestSession;
}

/// O primeiro nome de quem tem sessão, para não o fazer escrever outra vez.
String primeiroNomeDaConta(BuildContext context) =>
    (context.read<AuthStore>().displayName ?? '').trim().split(RegExp(r'\s+')).first;

/// Onde o link do grupo vai dar (nota-90-2026-12-05 · B13).
///
/// Mostra a loja e quem convidou (o servidor só diz isso a quem não tem
/// sessão), pede o nome e junta a pessoa ao grupo. Quem não tem conta entra
/// ou cria-a primeiro, e volta aqui.
class PedidoGrupoEntrarScreen extends StatefulWidget {
  const PedidoGrupoEntrarScreen({
    super.key,
    required this.codigo,
    this.api,
    this.temSessao,
    this.nomeInicial,
    this.pedirLogin,
  });

  final String codigo;

  /// Só para testes: servidor a fingir.
  final PedidoGrupoApi? api;

  /// Só para testes: em vez de perguntar ao `AuthStore`.
  final bool Function()? temSessao;
  final String? nomeInicial;

  /// Só para testes: em vez de abrir o ecrã de entrar.
  final Future<bool> Function()? pedirLogin;

  @override
  State<PedidoGrupoEntrarScreen> createState() =>
      _PedidoGrupoEntrarScreenState();
}

class _PedidoGrupoEntrarScreenState extends State<PedidoGrupoEntrarScreen> {
  late final PedidoGrupoApi _api = widget.api ?? const PedidoGrupoService();
  final TextEditingController _nome = TextEditingController();

  bool _aCarregar = true;
  bool _aEntrar = false;
  EspreitaPedidoGrupo? _espreita;
  FalhaPedidoGrupo? _falha;
  String? _erroDoNome;

  bool get _temSessao =>
      widget.temSessao?.call() ?? temContaParaPedidoGrupo(context);

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _falha = null;
    });
    try {
      final espreita = await _api.espreitar(widget.codigo);
      if (!mounted) return;
      if (_temSessao) {
        // Quem já é do grupo (voltou ao link, ou abriu-o noutro telemóvel)
        // vai direto para o grupo, sem escrever o nome outra vez.
        try {
          await _api.ler(widget.codigo);
          if (!mounted) return;
          return _irParaOGrupo();
        } on FalhaPedidoGrupo catch (f) {
          if (f.recusa != RecusaPedidoGrupo.naoEsDoGrupo) rethrow;
        }
        if (!mounted) return;
        if (_nome.text.isEmpty) {
          _nome.text = widget.nomeInicial ?? primeiroNomeDaConta(context);
        }
      }
      setState(() {
        _espreita = espreita;
        _aCarregar = false;
      });
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] abrir o link falhou: $f');
      if (!mounted) return;
      setState(() {
        _falha = f;
        _aCarregar = false;
      });
    }
  }

  void _irParaOGrupo() {
    PedidoGrupoAtivo.instance.guardar(widget.codigo);
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => PedidoGrupoScreen(codigo: widget.codigo, api: widget.api),
    ));
  }

  Future<void> _entrarNaConta() async {
    final bool entrou;
    if (widget.pedirLogin != null) {
      entrou = await widget.pedirLogin!();
    } else {
      // O registo acaba com popUntil: o destino fica guardado para a home
      // trazer a pessoa de volta a este link.
      await DestinoPendente.guardar('grupo', widget.codigo);
      if (!mounted) return;
      entrou = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
            ),
          ) ==
          true;
      if (entrou) await DestinoPendente.limpar();
    }
    if (mounted && entrou) await _carregar();
  }

  Future<void> _entrarNoGrupo() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _erroDoNome =
          const FalhaPedidoGrupo(RecusaPedidoGrupo.nomeEmFalta).mensagem);
      return;
    }
    setState(() {
      _aEntrar = true;
      _erroDoNome = null;
    });
    try {
      await _api.entrar(widget.codigo, nome);
      if (!mounted) return;
      _irParaOGrupo();
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] entrar falhou: $f');
      if (!mounted) return;
      setState(() {
        _aEntrar = false;
        _erroDoNome = f.mensagem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget corpo;
    if (_aCarregar) {
      corpo = const ListaACarregar();
    } else if (_falha != null) {
      corpo = ListaComErro(onRetry: _carregar, message: _falha!.mensagem);
    } else {
      corpo = _convite(_espreita!);
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Pedido em grupo'.tr),
      body: corpo,
    );
  }

  String? _porqueNaoDa(EspreitaPedidoGrupo e) {
    switch (e.estado) {
      case EstadoPedidoGrupo.aberto:
        return e.prazoPassado
            ? 'O prazo para juntar pratos já passou.'.tr
            : null;
      case EstadoPedidoGrupo.fechado:
      case EstadoPedidoGrupo.pago:
        return 'Este grupo já foi fechado. Já não dá para entrar.'.tr;
      case EstadoPedidoGrupo.cancelado:
        return 'Este grupo foi cancelado por quem o abriu.'.tr;
      case EstadoPedidoGrupo.expirado:
        return 'Este grupo já expirou.'.tr;
    }
  }

  Widget _convite(EspreitaPedidoGrupo e) {
    const leve = TextStyle(color: AppColors.textSecondary);
    final porqueNao = _porqueNaoDa(e);
    String hora(DateTime d) {
      final l = horaLisboa(d);
      return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }

    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        const Icon(Icons.groups_outlined, size: 56, color: AppColors.primary),
        const SizedBox(height: Spacing.md),
        Text(
          '{0} convidou-te para pedir em grupo'.trArgs([e.anfitriaoNome]),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: Spacing.xs),
        Text(e.lojaNome,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary)),
        const SizedBox(height: Spacing.sm),
        Text(
          'Escolhes os teus pratos no teu telemóvel e juntas ao mesmo pedido. Quem abriu o grupo paga no fim.'
              .tr,
          textAlign: TextAlign.center,
          style: leve,
        ),
        if (porqueNao == null && e.prazo != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text(
              'Dá para juntar pratos até às {0}.'.trArgs([hora(e.prazo!)]),
              textAlign: TextAlign.center,
              style: leve,
            ),
          ),
        if (porqueNao == null && e.limitePorPessoaCents != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.xs),
            child: Text(
              'Cada pessoa pode juntar até {0}.'
                  .trArgs([eurCents(e.limitePorPessoaCents!)]),
              textAlign: TextAlign.center,
              style: leve,
            ),
          ),
        const SizedBox(height: Spacing.xl),
        if (porqueNao != null)
          Text(
            porqueNao,
            key: const Key('pedido_grupo_entrar_fechado'),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          )
        else if (!_temSessao) ...[
          Text(
            'Para entrares no grupo precisas de uma conta Bora.'.tr,
            textAlign: TextAlign.center,
            style: leve,
          ),
          const SizedBox(height: Spacing.md),
          BoraPrimaryButton(
            key: const Key('pedido_grupo_entrar_conta'),
            label: 'Entrar ou criar conta'.tr,
            onPressed: _entrarNaConta,
          ),
        ] else ...[
          TextField(
            key: const Key('pedido_grupo_entrar_nome'),
            controller: _nome,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'O teu nome'.tr,
              helperText: 'É o nome que vai nos teus pratos.'.tr,
              errorText: _erroDoNome,
              errorMaxLines: 3,
              counterText: '',
            ),
            onSubmitted: (_) => _entrarNoGrupo(),
          ),
          const SizedBox(height: Spacing.md),
          BoraPrimaryButton(
            key: const Key('pedido_grupo_entrar_botao'),
            label: 'Entrar no grupo'.tr,
            loading: _aEntrar,
            onPressed: _aEntrar ? null : _entrarNoGrupo,
          ),
        ],
      ],
    );
  }
}
