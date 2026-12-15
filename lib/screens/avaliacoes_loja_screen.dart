import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../l10n/bora_lang.dart';
import '../l10n/tr.dart';
import '../models/avaliacao_loja.dart';
import '../stores/avaliacoes_loja_store.dart';
import '../widgets/avaliacoes/etiqueta_mais_gostado.dart';
import '../widgets/bora/bora_empty_placeholder.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/lista_estado.dart';
import '../widgets/private_bucket_image.dart';
import 'client_login_screen.dart';

/// Nota com uma casa decimal, com vírgula em português ("4,6").
String notaComUmaCasa(double nota) {
  final s = nota.toStringAsFixed(1);
  return BoraLang.isEnglish ? s : s.replaceAll('.', ',');
}

/// Página de avaliações de uma loja PARA O CLIENTE (nota-90 · B6, 05/12/2026).
///
/// Mostra a nota da comida separada da nota da entrega, o resumo por IA (se o
/// servidor o mandar), os pratos "Mais gostado" e as avaliações dos outros
/// clientes com estrelas, data, primeiro nome, comentário, foto e a resposta
/// da loja. Cada avaliação tem "Denunciar".
///
/// O que aparece é decidido no servidor (`avaliacoes_loja_cliente`): uma
/// avaliação privada, escondida ou denunciada nunca chega aqui.
class AvaliacoesLojaScreen extends StatefulWidget {
  const AvaliacoesLojaScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    this.store,
    this.pedirConta,
  });

  final String restaurantId;
  final String restaurantName;

  /// Só para testes: uma store já montada com uma porta de brincar.
  @visibleForTesting
  final AvaliacoesLojaStore? store;

  /// Abre "Entrar ou criar conta" e devolve se entrou. Só os testes o trocam.
  @visibleForTesting
  final Future<bool> Function(BuildContext context)? pedirConta;

  @override
  State<AvaliacoesLojaScreen> createState() => _AvaliacoesLojaScreenState();
}

class _AvaliacoesLojaScreenState extends State<AvaliacoesLojaScreen> {
  late final AvaliacoesLojaStore _store;

  @override
  void initState() {
    super.initState();
    _store = widget.store ??
        AvaliacoesLojaStore(restaurantId: widget.restaurantId);
    _store.carregar();
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  Future<void> _entrarNaConta() async {
    final pedir = widget.pedirConta;
    final bool entrou;
    if (pedir != null) {
      entrou = await pedir(context);
    } else {
      final navegador = Navigator.of(context);
      entrou = await navegador.push<bool>(
            MaterialPageRoute<bool>(
              fullscreenDialog: true,
              builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
            ),
          ) ==
          true;
    }
    if (entrou && mounted) await _store.carregar();
  }

  Future<void> _denunciar(AvaliacaoLoja a) async {
    final enviada = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolhaDenuncia(store: _store, avaliacao: a),
    );
    if (enviada != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Obrigado. A avaliação fica escondida até a nossa equipa a analisar.'
              .tr,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Avaliações'.tr),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          switch (_store.estado) {
            case EstadoAvaliacoesLoja.aCarregar:
              return const ListaACarregar();
            case EstadoAvaliacoesLoja.erro:
              return ListaComErro(
                onRetry: _store.carregar,
                message: _store.erro == ErroAvaliacoesLoja.tempo
                    ? 'As avaliações estão a demorar a chegar. Verifica a ligação e tenta outra vez.'
                        .tr
                    : 'Não foi possível carregar as avaliações. Tenta outra vez.'
                        .tr,
              );
            case EstadoAvaliacoesLoja.precisaConta:
              return Center(
                key: const Key('avaliacoes-precisa-conta'),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BoraEmptyPlaceholder(
                        icon: Icons.lock_outline_rounded,
                        title: 'Entra na tua conta para ler as avaliações.'.tr,
                        message:
                            'As avaliações são de clientes que já pediram aqui; mostramo-las a quem tem conta.'
                                .tr,
                      ),
                      const SizedBox(height: 16),
                      BoraPrimaryButton(
                        label: 'Entrar ou criar conta'.tr,
                        onPressed: _entrarNaConta,
                      ),
                    ],
                  ),
                ),
              );
            case EstadoAvaliacoesLoja.desligado:
              return BoraEmptyPlaceholder(
                icon: Icons.star_outline_rounded,
                title: 'As avaliações ainda não estão disponíveis.'.tr,
                message: 'Volta a tentar mais tarde.'.tr,
              );
            case EstadoAvaliacoesLoja.pronto:
              return RefreshIndicator(
                color: context.tema.marca,
                onRefresh: _store.carregar,
                child: _Corpo(
                  nomeDaLoja: widget.restaurantName,
                  store: _store,
                  aoDenunciar: _denunciar,
                ),
              );
          }
        },
      ),
    );
  }
}

class _Corpo extends StatelessWidget {
  const _Corpo({
    required this.nomeDaLoja,
    required this.store,
    required this.aoDenunciar,
  });

  final String nomeDaLoja;
  final AvaliacoesLojaStore store;
  final void Function(AvaliacaoLoja) aoDenunciar;

  @override
  Widget build(BuildContext context) {
    final r = store.resumo;
    final lista = store.avaliacoes;
    return ListView(
      key: const Key('avaliacoes_loja_lista'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        if (nomeDaLoja.trim().isNotEmpty) ...[
          Text(
            nomeDaLoja,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: context.tema.texto,
            ),
          ),
          const SizedBox(height: Spacing.md),
        ],
        _CartaoNotas(resumo: r),
        if (r.resumoIa != null) ...[
          const SizedBox(height: Spacing.md),
          _CartaoResumoIa(texto: r.resumoIa!, data: r.resumoData),
        ],
        if (r.maisGostados.isNotEmpty) ...[
          const SizedBox(height: Spacing.xl),
          _Titulo('Os pratos mais gostados'.tr),
          const SizedBox(height: Spacing.sm),
          for (final p in r.maisGostados) _LinhaMaisGostado(prato: p),
        ],
        const SizedBox(height: Spacing.xl),
        _Titulo('O que dizem os clientes'.tr),
        const SizedBox(height: Spacing.xs),
        Text(
          'Só avalia quem recebeu um pedido desta loja.'.tr,
          style: TextStyle(fontSize: 13, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.md),
        if (lista.isEmpty)
          Padding(
            key: const Key('avaliacoes_loja_vazio'),
            padding: const EdgeInsets.symmetric(vertical: Spacing.xxl),
            child: Text(
              'Ainda sem avaliações públicas.'.tr,
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: 15, color: context.tema.textoSecundario),
            ),
          )
        else
          for (final a in lista)
            _CartaoAvaliacao(
              key: ValueKey('avaliacao_${a.id}'),
              avaliacao: a,
              aoDenunciar: () => aoDenunciar(a),
            ),
        if (store.erroAoCarregarMais)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text(
              'Não foi possível carregar mais avaliações. Tenta outra vez.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.tema.erro),
            ),
          ),
        if (store.temMais)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: OutlinedButton(
              key: const Key('avaliacoes_loja_ver_mais'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: context.tema.marcaTexto,
              ),
              onPressed: store.aCarregarMais ? null : store.carregarMais,
              child: Text(store.aCarregarMais
                  ? 'A carregar…'.tr
                  : 'Ver mais avaliações'.tr),
            ),
          ),
        const SizedBox(height: Spacing.xxxl),
      ],
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Text(
        texto,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: context.tema.texto,
        ),
      );
}

BoxDecoration _cartao() => BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(Radii.lg),
      boxShadow: AppColors.shadowSm,
    );

/// Nota da comida e nota da entrega, lado a lado, e as barras de 5 a 1.
class _CartaoNotas extends StatelessWidget {
  const _CartaoNotas({required this.resumo});
  final AvaliacoesLoja resumo;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('avaliacoes_loja_notas'),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: _cartao(),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _Nota(
                    key: const Key('nota_comida'),
                    icone: Icons.restaurant_rounded,
                    rotulo: 'Comida e produtos'.tr,
                    media: resumo.mediaComida,
                    total: resumo.total,
                  ),
                ),
                VerticalDivider(width: Spacing.xxl, color: context.tema.divisor),
                Expanded(
                  child: _Nota(
                    key: const Key('nota_entrega'),
                    icone: Icons.delivery_dining_rounded,
                    rotulo: 'Entrega'.tr,
                    media: resumo.mediaEntrega,
                    total: resumo.totalEntrega,
                  ),
                ),
              ],
            ),
          ),
          if (resumo.total > 0) ...[
            const SizedBox(height: Spacing.lg),
            for (final s in const [5, 4, 3, 2, 1])
              _Barra(
                estrelas: s,
                quantas: resumo.distribuicao[s] ?? 0,
                total: resumo.total,
              ),
          ],
        ],
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota({
    super.key,
    required this.icone,
    required this.rotulo,
    required this.media,
    required this.total,
  });

  final IconData icone;
  final String rotulo;
  final double? media;
  final int total;

  @override
  Widget build(BuildContext context) {
    final temNota = media != null && total > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icone, size: 18, color: context.tema.textoSecundario),
            const SizedBox(width: Spacing.xs),
            Flexible(
              child: Text(
                rotulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.tema.textoSecundario,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Spacing.xs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              temNota ? notaComUmaCasa(media!) : '—',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: context.tema.texto,
                height: 1.1,
              ),
            ),
            if (temNota) ...[
              const SizedBox(width: Spacing.xs),
              Icon(Icons.star_rounded, size: 24, color: context.tema.aviso),
            ],
          ],
        ),
        const SizedBox(height: Spacing.xxs),
        Text(
          !temNota
              ? 'Ainda sem nota'.tr
              : total == 1
                  ? '1 avaliação'.tr
                  : '{0} avaliações'.trArgs([total]),
          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
        ),
      ],
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({
    required this.estrelas,
    required this.quantas,
    required this.total,
  });

  final int estrelas;
  final int quantas;
  final int total;

  @override
  Widget build(BuildContext context) {
    final parte = total > 0 ? (quantas / total).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xxs),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text('$estrelas★',
                style: TextStyle(
                    fontSize: 12, color: context.tema.textoSecundario)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: LinearProgressIndicator(
                value: parte,
                minHeight: 8,
                backgroundColor: context.tema.divisor,
                valueColor: AlwaysStoppedAnimation(context.tema.aviso),
              ),
            ),
          ),
          SizedBox(
            width: 36,
            child: Text(
              '$quantas',
              textAlign: TextAlign.end,
              style:
                  TextStyle(fontSize: 12, color: context.tema.textoSecundario),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoResumoIa extends StatelessWidget {
  const _CartaoResumoIa({required this.texto, this.data});
  final String texto;
  final String? data;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('avaliacoes_loja_resumo_ia'),
      width: double.infinity,
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 18, color: context.tema.marcaTexto),
              const SizedBox(width: Spacing.sm),
              Text(
                'Em resumo'.tr,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            texto,
            style: TextStyle(
                fontSize: 14, height: 1.45, color: context.tema.texto),
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            data == null
                ? 'Resumo escrito por IA a partir das avaliações públicas.'.tr
                : 'Resumo escrito por IA a partir das avaliações públicas, em {0}.'
                    .trArgs([data]),
            style:
                TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
        ],
      ),
    );
  }
}

class _LinhaMaisGostado extends StatelessWidget {
  const _LinhaMaisGostado({required this.prato});
  final PratoMaisGostado prato;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              prato.nome,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: context.tema.texto,
              ),
            ),
          ),
          const SizedBox(width: Spacing.sm),
          Text(
            '{0}% gostaram ({1})'.trArgs([prato.percentagem, prato.votos]),
            style:
                TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
          const SizedBox(width: Spacing.sm),
          const EtiquetaMaisGostado(),
        ],
      ),
    );
  }
}

class _CartaoAvaliacao extends StatelessWidget {
  const _CartaoAvaliacao({
    super.key,
    required this.avaliacao,
    required this.aoDenunciar,
  });

  final AvaliacaoLoja avaliacao;
  final VoidCallback aoDenunciar;

  @override
  Widget build(BuildContext context) {
    final a = avaliacao;
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.md),
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.lg, Spacing.lg, Spacing.xs),
      decoration: _cartao(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  a.autor ?? 'Cliente'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
              ),
              Text(
                a.data,
                style: TextStyle(
                    fontSize: 12, color: context.tema.textoSecundario),
              ),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Semantics(
            label: '{0} de 5 estrelas'.trArgs([a.estrelas]),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 1; i <= 5; i++)
                    Icon(
                      i <= a.estrelas
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 18,
                      color: context.tema.aviso,
                    ),
                ],
              ),
            ),
          ),
          if (a.comentario != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              a.comentario!,
              style: TextStyle(
                  fontSize: 14, height: 1.45, color: context.tema.texto),
            ),
          ],
          if (a.fotoUrl != null) ...[
            const SizedBox(height: Spacing.md),
            PrivateBucketImage(
              key: Key('avaliacao_foto_${a.id}'),
              urlOrPath: a.fotoUrl!,
              height: 180,
              width: double.infinity,
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              tituloAmpliada: 'Foto do prato'.tr,
            ),
          ],
          if (a.etiquetas.isNotEmpty) ...[
            const SizedBox(height: Spacing.sm),
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.xs,
              children: [
                for (final e in a.etiquetas)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: Spacing.sm, vertical: Spacing.xs),
                    decoration: BoxDecoration(
                      color: context.tema.superficie2,
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                    child: Text(e,
                        style: TextStyle(
                            fontSize: 12, color: context.tema.textoSecundario)),
                  ),
              ],
            ),
          ],
          if (a.resposta != null) ...[
            const SizedBox(height: Spacing.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Spacing.md),
              decoration: BoxDecoration(
                color: context.tema.marcaLavada,
                borderRadius: BorderRadius.circular(context.tema.raioSm),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.respostaData == null
                        ? 'Resposta da loja'.tr
                        : 'Resposta da loja · {0}'.trArgs([a.respostaData]),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  const SizedBox(height: Spacing.xs),
                  Text(a.resposta!,
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: context.tema.texto)),
                ],
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: a.minha
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: Spacing.md),
                    child: Text(
                      'A tua avaliação'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.tema.textoSecundario,
                      ),
                    ),
                  )
                : TextButton.icon(
                    key: Key('denunciar_${a.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: context.tema.textoSecundario,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: aoDenunciar,
                    icon: const Icon(Icons.flag_outlined, size: 18),
                    label: Text('Denunciar'.tr),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Folha "Denunciar avaliação": escolher o motivo, dizer mais (opcional) e
/// enviar. O erro aparece aqui dentro, onde a pessoa está.
class _FolhaDenuncia extends StatefulWidget {
  const _FolhaDenuncia({required this.store, required this.avaliacao});

  final AvaliacoesLojaStore store;
  final AvaliacaoLoja avaliacao;

  @override
  State<_FolhaDenuncia> createState() => _FolhaDenunciaState();
}

class _FolhaDenunciaState extends State<_FolhaDenuncia> {
  MotivoDenuncia? _motivo;
  final _detalhe = TextEditingController();
  bool _aEnviar = false;
  String? _erro;

  @override
  void dispose() {
    _detalhe.dispose();
    super.dispose();
  }

  String _rotulo(MotivoDenuncia m) {
    switch (m) {
      case MotivoDenuncia.ofensiva:
        return 'Linguagem ofensiva ou insultos'.tr;
      case MotivoDenuncia.falsa:
        return 'Avaliação falsa ou enganosa'.tr;
      case MotivoDenuncia.spam:
        return 'Publicidade ou spam'.tr;
      case MotivoDenuncia.dadosPessoais:
        return 'Mostra dados pessoais de alguém'.tr;
      case MotivoDenuncia.outro:
        return 'Outro motivo'.tr;
    }
  }

  String _mensagem(String? codigo) {
    switch (codigo) {
      case 'limite_diario':
        return 'Já fizeste muitas denúncias hoje. Tenta amanhã.'.tr;
      case 'propria_avaliacao':
        return 'Não podes denunciar a tua própria avaliação.'.tr;
      case 'convidado':
        return 'Entra na tua conta para denunciar uma avaliação.'.tr;
      case 'avaliacao_nao_encontrada':
        return 'Esta avaliação já não está disponível.'.tr;
      case 'desligado':
        return 'As denúncias estão desligadas de momento.'.tr;
      case 'tempo':
        return 'A denúncia está a demorar a seguir. Verifica a ligação e tenta outra vez.'
            .tr;
    }
    return 'Não foi possível enviar a denúncia. Tenta outra vez.'.tr;
  }

  Future<void> _enviar() async {
    final motivo = _motivo;
    if (motivo == null || _aEnviar) return;
    setState(() {
      _aEnviar = true;
      _erro = null;
    });
    final r = await widget.store
        .denunciar(widget.avaliacao.id, motivo, detalhe: _detalhe.text);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _aEnviar = false;
      _erro = _mensagem(r.codigo);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(Spacing.lg, 0, Spacing.lg,
            Spacing.lg + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Denunciar avaliação'.tr,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: context.tema.texto,
                ),
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                'Diz-nos o que está errado. A avaliação fica escondida até a nossa equipa a analisar.'
                    .tr,
                style: TextStyle(
                    fontSize: 13, color: context.tema.textoSecundario),
              ),
              const SizedBox(height: Spacing.sm),
              for (final m in MotivoDenuncia.values)
                ListTile(
                  key: Key('motivo_${m.dbName}'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 48,
                  enabled: !_aEnviar,
                  selected: _motivo == m,
                  selectedColor: context.tema.texto,
                  leading: Icon(
                    _motivo == m
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: _motivo == m
                        ? context.tema.marca
                        : context.tema.textoSecundario,
                  ),
                  title: Text(_rotulo(m), style: const TextStyle(fontSize: 15)),
                  onTap: () => setState(() {
                    _motivo = m;
                    _erro = null;
                  }),
                ),
              const SizedBox(height: Spacing.sm),
              TextField(
                key: const Key('denuncia_detalhe'),
                controller: _detalhe,
                enabled: !_aEnviar,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: 'Queres dizer mais? (opcional)'.tr,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_erro != null) ...[
                const SizedBox(height: Spacing.sm),
                Text(
                  _erro!,
                  key: const Key('denuncia_erro'),
                  style: TextStyle(fontSize: 13, color: context.tema.erro),
                ),
              ],
              const SizedBox(height: Spacing.md),
              BoraPrimaryButton(
                key: const Key('denuncia_enviar'),
                label: 'Enviar denúncia'.tr,
                loading: _aEnviar,
                onPressed: _motivo == null ? null : _enviar,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
