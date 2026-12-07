// "Lista mais barata da Guarda" (nota-90 B33, 06/12/2026).
//
// O cliente escreve a lista (ou tira foto) e o Bora compara os supermercados
// da Guarda: a loja mais barata para a lista toda, ou a lista dividida por
// duas lojas na mesma volta (+1,50 € pela loja a mais).
//
// Dinheiro: NADA se calcula aqui. Os preços, os totais, a taxa da loja a mais
// e a poupança vêm do servidor (`lista_mais_barata`), em cêntimos, e são os
// mesmos do cartão do produto (PricingService.applyMarkup do lado do servidor
// com a mesma conta). O carrinho enche-se pelo caminho normal da loja
// (`encherCarrinhoDaLista`). Um laranja só: "Pôr tudo no carrinho".
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/descobrir.dart';
import '../../../models/lista_barata.dart';
import '../../../models/partner_product.dart';
import '../../../models/restaurant_model.dart';
import '../../../services/lista_barata_service.dart';
import '../../../stores/restaurant_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/lista_pronta_carrinho.dart';
import '../../../utils/safe_image_picker.dart';
import '../../../widgets/bora/bora_accent_button.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../descobrir/encher_carrinho_da_lista.dart';

class ListaBarataScreen extends StatefulWidget {
  const ListaBarataScreen({
    super.key,
    this.fonte,
    this.lojas,
    this.produto,
    this.temOpcoes,
    this.encher,
  });

  /// De onde se compara. Por omissão, o servidor.
  final ListaBarataFonte? fonte;

  /// As lojas da app (para abrir o carrinho certo). Por omissão, as do
  /// `RestaurantStore`.
  final List<RestaurantModel>? lojas;

  /// Linha do servidor → produto. Por omissão, `RestaurantStore.produtoDeLinha`.
  final PartnerProduct? Function(Map<String, dynamic> linha)? produto;

  /// O produto tem grupos de opções? Por omissão, `RestaurantStore.temOpcoes`.
  final bool Function(String productId)? temOpcoes;

  /// Enche o carrinho. Por omissão, `encherCarrinhoDaLista`.
  final Future<bool> Function(
    BuildContext context,
    RestaurantModel mercado,
    List<EscolhaLista> escolhas,
  )? encher;

  @override
  State<ListaBarataScreen> createState() => _ListaBarataScreenState();
}

class _ListaBarataScreenState extends State<ListaBarataScreen> {
  final TextEditingController _texto = TextEditingController();
  ResultadoListaBarata? _resultado;
  String? _erro;
  String? _avisoFoto;
  bool _aComparar = false;
  bool _aLerFoto = false;
  bool _aEncher = false;
  String _origem = 'escrito';

  ListaBarataFonte get _fonte => widget.fonte ?? ListaBarataService.instance;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _comparar() async {
    if (_aComparar) return;
    final itens = lerListaEscrita(_texto.text);
    FocusScope.of(context).unfocus();
    if (itens.isEmpty) {
      setState(() {
        _resultado = null;
        _erro = 'Escreve pelo menos um produto, um por linha.'.tr;
      });
      return;
    }
    setState(() {
      _aComparar = true;
      _erro = null;
      _resultado = null;
    });
    try {
      final r = await _fonte.comparar(itens, origem: _origem);
      if (!mounted) return;
      setState(() {
        _aComparar = false;
        if (r.ok) {
          _resultado = r;
        } else {
          _erro = _textoDoErro(r.erro);
        }
      });
    } catch (e) {
      debugPrint('[ListaBarata] comparar: $e');
      if (!mounted) return;
      setState(() {
        _aComparar = false;
        _erro =
            'Não conseguimos comparar agora. Vê a tua ligação e tenta outra vez.'
                .tr;
      });
    }
  }

  String _textoDoErro(String? erro) => switch (erro) {
        'desligado' =>
          'A lista mais barata não está disponível de momento.'.tr,
        'limite_do_dia' =>
          'Já fizeste muitas comparações hoje. Volta amanhã.'.tr,
        'lista_grande' => 'A lista tem demasiados produtos (máximo {0}).'
            .trArgs([kListaBarataMaxItens]),
        'lista_vazia' => 'Escreve pelo menos um produto, um por linha.'.tr,
        'sem_lojas' => 'Não há supermercados abertos de momento.'.tr,
        _ =>
          'Não conseguimos comparar agora. Vê a tua ligação e tenta outra vez.'
              .tr,
      };

  Future<void> _foto(ImageSource fonte) async {
    if (_aLerFoto) return;
    setState(() {
      _aLerFoto = true;
      _avisoFoto = null;
    });
    try {
      // imageQuality/maxWidth fazem o image_picker devolver JPEG (também no
      // iPhone, onde a câmara grava HEIC) e uma foto leve.
      final x = await SafeImagePicker.pickImage(
        source: fonte,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (x == null || !mounted) return;
      final Uint8List bytes = await x.readAsBytes();
      final nome = x.name.toLowerCase();
      final mime = nome.endsWith('.png')
          ? 'image/png'
          : nome.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      final leitura = await _fonte.lerFoto(bytes, mime);
      if (!mounted) return;
      if (leitura.ok && leitura.itens.isNotEmpty) {
        final atual = _texto.text.trim();
        final novo = escreverLista(leitura.itens);
        setState(() {
          _texto.text = atual.isEmpty ? novo : '$atual\n$novo';
          _origem = 'foto';
          _avisoFoto =
              'Lemos {0} produtos. Confirma a lista e toca em "Comparar preços".'
                  .trArgs([leitura.itens.length]);
        });
      } else {
        setState(() => _avisoFoto = switch (leitura.motivo) {
              'racao_esgotada' =>
                'Já usaste as leituras de fotos de hoje. Escreve a lista à mão.'
                    .tr,
              'desligado' =>
                'A lista mais barata não está disponível de momento.'.tr,
              _ when leitura.ok =>
                'Não encontrámos produtos na foto. Escreve a lista à mão.'.tr,
              _ => 'Não conseguimos ler a foto. Escreve a lista à mão.'.tr,
            });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      final semAcesso = e.code.contains('denied') || e.code.contains('access');
      setState(() => _avisoFoto = semAcesso
          ? 'A app não tem acesso à câmara ou às fotos. Permite o acesso nas definições do telemóvel.'
              .tr
          : 'Não conseguimos ler a foto. Escreve a lista à mão.'.tr);
    } finally {
      if (mounted) setState(() => _aLerFoto = false);
    }
  }

  RestaurantModel? _lojaDaApp(String? id) {
    if (id == null) return null;
    final lojas = widget.lojas ?? context.read<RestaurantStore>().restaurants;
    for (final r in lojas) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> _porNoCarrinho(String lojaId) async {
    final r = _resultado;
    final loja = r?.loja(lojaId);
    final mercado = _lojaDaApp(lojaId);
    if (r == null || loja == null || _aEncher) return;
    if (mercado == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text('Esta loja não está disponível de momento.'.tr)));
      return;
    }
    final parse =
        widget.produto ?? context.read<RestaurantStore>().produtoDeLinha;
    final temOpcoes =
        widget.temOpcoes ?? context.read<RestaurantStore>().temOpcoes;
    final escolhas = <EscolhaLista>[
      for (final l in loja.linhas)
        if (parse(l.produto) case final p?)
          if (podeEntrarDireto(p, temOpcoes: temOpcoes))
            EscolhaLista(produto: p, unidades: l.unidades),
    ];
    setState(() => _aEncher = true);
    try {
      await (widget.encher ?? encherCarrinhoDaLista)(context, mercado, escolhas);
    } catch (e) {
      debugPrint('[ListaBarata] carrinho: $e');
    } finally {
      if (mounted) setState(() => _aEncher = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _resultado;
    final umaLoja = r?.umaLoja;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Lista mais barata'.tr),
      bottomNavigationBar: r == null || umaLoja == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, Spacing.sm, Spacing.lg, Spacing.md),
                child: BoraAccentButton(
                  key: const Key('lista_barata_por_no_carrinho'),
                  label: 'Pôr tudo no carrinho do {0}'
                      .trArgs([r.nomeDaLoja(umaLoja)]),
                  icon: Icons.shopping_cart_outlined,
                  loading: _aEncher,
                  onPressed: _aEncher ? null : () => _porNoCarrinho(umaLoja),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.lg, Spacing.lg, Spacing.xxxl),
        children: [
          Text(
            'Escreve a tua lista, um produto por linha, e nós vemos em que supermercado da Guarda fica mais barata.'
                .tr,
            style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
          ),
          const SizedBox(height: Spacing.md),
          TextField(
            key: const Key('lista_barata_texto'),
            controller: _texto,
            minLines: 5,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.none,
            onChanged: (_) {
              if (_resultado != null || _erro != null) {
                setState(() {
                  _resultado = null;
                  _erro = null;
                });
              }
            },
            decoration: InputDecoration(
              hintText: 'leite meio gordo 1l\n2x arroz agulha 1kg\nbananas'.tr,
              helperText:
                  'Para levar mais do que um, escreve 2x antes do produto.'.tr,
              filled: true,
              fillColor: context.tema.superficie,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(context.tema.raioLg),
              ),
            ),
          ),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.sm,
            children: [
              OutlinedButton.icon(
                key: const Key('lista_barata_camara'),
                onPressed: _aLerFoto ? null : () => _foto(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text('Tirar foto à lista'.tr),
              ),
              OutlinedButton.icon(
                key: const Key('lista_barata_galeria'),
                onPressed: _aLerFoto ? null : () => _foto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text('Escolher foto'.tr),
              ),
            ],
          ),
          if (_aLerFoto) ...[
            const SizedBox(height: Spacing.sm),
            Row(children: [
              const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: Spacing.sm),
              Text('A ler a lista da foto…'.tr),
            ]),
          ],
          if (_avisoFoto != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              _avisoFoto!,
              key: const Key('lista_barata_aviso_foto'),
              style:
                  TextStyle(fontSize: 13, color: context.tema.textoSecundario),
            ),
          ],
          const SizedBox(height: Spacing.md),
          FilledButton.icon(
            key: const Key('lista_barata_comparar'),
            style: FilledButton.styleFrom(
              backgroundColor: context.tema.acao,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _aComparar ? null : _comparar,
            icon: _aComparar
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: context.tema.sobreAcao))
                : const Icon(Icons.compare_arrows),
            label: Text('Comparar preços'.tr),
          ),
          if (_erro != null) ...[
            const SizedBox(height: Spacing.md),
            Text(
              _erro!,
              key: const Key('lista_barata_erro'),
              style: TextStyle(fontSize: 14, color: context.tema.erro),
            ),
          ],
          if (r != null) ..._resultadoWidgets(r),
        ],
      ),
    );
  }

  List<Widget> _resultadoWidgets(ResultadoListaBarata r) {
    if (r.umaLoja == null) {
      return [
        const SizedBox(height: Spacing.lg),
        Text(
          'Não encontrámos estes produtos nos supermercados. Experimenta escrever de outra maneira.'
              .tr,
          key: const Key('lista_barata_sem_resultado'),
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
        ),
      ];
    }
    final duas = r.duasLojas;
    final out = <Widget>[
      const SizedBox(height: Spacing.lg),
      _Recomendado(resultado: r),
      const SizedBox(height: Spacing.lg),
      Text('Total em cada supermercado'.tr,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      const SizedBox(height: Spacing.sm),
      for (final l in r.lojas)
        if (l.cobertura > 0)
          _LinhaLoja(
            key: Key('lista_barata_loja_${l.id}'),
            loja: l,
            nItens: r.nItens,
            melhor: l.id == r.umaLoja,
          ),
    ];
    if (r.dividir && duas != null) {
      out
        ..add(const SizedBox(height: Spacing.lg))
        ..add(Text(
          'Dividido por duas lojas (em breve)'.tr,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ));
      for (final id in duas.lojas) {
        final loja = r.loja(id);
        final partes = duas.partes[id] ?? const <int>[];
        out.add(_ParteDaLoja(
          key: Key('lista_barata_parte_$id'),
          titulo: r.nomeDaLoja(id),
          linhas: [
            for (final l in loja?.linhas ?? const <LinhaLojaBarata>[])
              if (partes.contains(l.i)) l,
          ],
          nomeDoItem: r.nomeDoItem,
        ));
      }
      out.add(Padding(
        padding: const EdgeInsets.only(top: Spacing.sm),
        child: Text(
          'Encomendar das duas lojas numa só entrega ainda não está disponível na app. Por agora podes levar tudo no {0}.'
              .trArgs([r.nomeDaLoja(r.umaLoja)]),
          key: const Key('lista_barata_dividir_em_breve'),
          style: TextStyle(fontSize: 13, color: context.tema.textoSecundario),
        ),
      ));
    }
    final uma = r.loja(r.umaLoja);
    if (uma != null) {
      out
        ..add(const SizedBox(height: Spacing.lg))
        ..add(_ParteDaLoja(
          key: const Key('lista_barata_uma_loja'),
          titulo: 'Tudo no {0}'.trArgs([uma.nome]),
          linhas: uma.linhas,
          nomeDoItem: r.nomeDoItem,
        ));
    }
    if (r.naoEncontrados.isNotEmpty) {
      out
        ..add(const SizedBox(height: Spacing.md))
        ..add(Text(
          'Não encontrámos: {0}'.trArgs([r.naoEncontrados.join(', ')]),
          key: const Key('lista_barata_nao_encontrados'),
          style: TextStyle(fontSize: 13, color: context.tema.textoSecundario),
        ));
    }
    return out;
  }
}

class _Recomendado extends StatelessWidget {
  const _Recomendado({required this.resultado});

  final ResultadoListaBarata resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    final duas = r.duasLojas;
    // Em cima fica sempre a opção que se pode encomendar hoje: tudo numa loja.
    // A divisão por duas lojas ainda não se encomenda; aparece só como "em breve".
    final totalUma = r.umaLojaTotalCents ?? r.totalCents ?? 0;
    final poupanca = r.poupancaUmaLojaCents ?? 0;
    final vsUma = r.poupancaVsUmaLojaCents ?? 0;
    return Container(
      key: const Key('lista_barata_recomendado'),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: context.tema.marca),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('O mais barato'.tr,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.tema.marcaTexto)),
          const SizedBox(height: Spacing.xs),
          Text('Tudo no {0}'.trArgs([r.nomeDaLoja(r.umaLoja)]),
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: Spacing.xs),
          Text(
            eurCents(totalUma),
            key: const Key('lista_barata_total'),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          if (r.umaLojaCobertura < r.nItens)
            Text(
              '{0} de {1} produtos da lista.'
                  .trArgs([r.umaLojaCobertura, r.nItens]),
              style: const TextStyle(fontSize: 13),
            ),
          if (poupanca > 0 && r.maisCaraUmaLoja != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              'Poupas {0} em relação ao {1}.'
                  .trArgs([eurCents(poupanca), r.nomeDaLoja(r.maisCaraUmaLoja)]),
              key: const Key('lista_barata_poupanca'),
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.tema.marcaTexto),
            ),
          ],
          if (r.dividir && duas != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              'Em breve: dividir por {0} e {1} numa só entrega, {2} com {3} pela segunda loja.'
                  .trArgs([
                r.nomeDaLoja(duas.lojas[0]),
                r.nomeDaLoja(duas.lojas[1]),
                eurCents(duas.totalCents),
                eurCents(duas.taxaExtraCents),
              ]),
              key: const Key('lista_barata_dividir_resumo'),
              style: const TextStyle(fontSize: 13),
            ),
            if (vsUma > 0)
              Text(
                'Seriam {0} a menos do que levar tudo no {1}.'
                    .trArgs([eurCents(vsUma), r.nomeDaLoja(r.umaLoja)]),
                style: const TextStyle(fontSize: 13),
              ),
          ],
          const SizedBox(height: Spacing.xs),
          Text(
            'A taxa de entrega vê-se no carrinho, como sempre.'.tr,
            style:
                TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
        ],
      ),
    );
  }
}

class _LinhaLoja extends StatelessWidget {
  const _LinhaLoja({
    super.key,
    required this.loja,
    required this.nItens,
    required this.melhor,
  });

  final LojaBarata loja;
  final int nItens;
  final bool melhor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.symmetric(
          horizontal: Spacing.md, vertical: Spacing.sm),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(
            color: melhor ? context.tema.marca : context.tema.divisor),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(loja.nome,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700)),
                Text(
                  '{0} de {1} produtos'.trArgs([loja.cobertura, nItens]),
                  style: TextStyle(
                      fontSize: 12, color: context.tema.textoSecundario),
                ),
              ],
            ),
          ),
          Text(eurCents(loja.totalCents),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _ParteDaLoja extends StatelessWidget {
  const _ParteDaLoja({
    super.key,
    required this.titulo,
    required this.linhas,
    required this.nomeDoItem,
  });

  final String titulo;
  final List<LinhaLojaBarata> linhas;
  final String Function(int i) nomeDoItem;

  @override
  Widget build(BuildContext context) {
    final total = linhas.fold<int>(0, (s, l) => s + l.linhaCents);
    return Container(
      margin: const EdgeInsets.only(top: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(titulo,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              Text(eurCents(total),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          for (final l in linhas)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(nomeDoItem(l.i),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.tema.marcaTexto)),
                        Text(l.nomeProduto,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14)),
                      ],
                    ),
                  ),
                  const SizedBox(width: Spacing.sm),
                  Text(
                    l.unidades > 1
                        ? '{0} × {1}'
                            .trArgs([l.unidades, eurCents(l.precoCents)])
                        : eurCents(l.precoCents),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
