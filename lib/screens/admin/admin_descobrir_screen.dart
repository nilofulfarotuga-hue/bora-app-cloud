// Painel admin (PT-BR) da seção "Descobrir" da página inicial do cliente
// (nota-90-2026-12-05, bloco B9). Três abas:
//  - Coleções: liga/desliga a seção inteira e cada coleção, mostra as lojas
//    que cada uma exibe AGORA (na ordem do cliente) e os ajustes;
//  - Lojas da terra: quais lojas são negócio local (coleção "Os da terra");
//  - Listas prontas: as listas de mercado ("Pequeno-almoço"…), criar, editar
//    e desativar.
// Não mexe em preços: uma lista só guarda o que procurar em cada mercado; o
// preço é sempre o do catálogo, calculado pelo carrinho.
import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/descobrir.dart';
import '../../services/admin_descobrir_service.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';

/// Nome de cada coleção no painel (o mesmo que o cliente lê).
String nomeColecaoAdmin(ColecaoDescobrir c) => switch (c) {
      ColecaoDescobrir.aBombarHoje => 'A bombar hoje',
      ColecaoDescobrir.bemAvaliados => 'Bem avaliados',
      ColecaoDescobrir.osDaTerra => 'Os da terra',
      ColecaoDescobrir.baratosEBons => 'Baratos e bons',
      ColecaoDescobrir.novosNoBora => 'Novos no Bora',
      ColecaoDescobrir.paraOFrio => 'Para o frio',
    };

/// A regra de cada coleção, em português simples.
String regraColecaoAdmin(ColecaoDescobrir c, Map<String, dynamic> config) {
  final cfg = _mapa(config[c.chave]);
  String nota() =>
      '${cfg['nota_minima'] ?? 4}'.replaceAll('.0', '').replaceAll('.', ',');
  return switch (c) {
    ColecaoDescobrir.aBombarHoje =>
      'Lojas com mais pedidos nas últimas 24 horas. Com pouco movimento, o '
          'período aumenta sozinho (3 dias, depois 7 dias) e o cliente passa '
          'a ler "A bombar esta semana". O cliente nunca vê quantos pedidos.',
    ColecaoDescobrir.bemAvaliados =>
      'Lojas com nota média a partir de ${nota()}, as melhores primeiro.',
    ColecaoDescobrir.osDaTerra =>
      'Negócios locais da Guarda, não redes. Você escolhe quais na aba '
          '"Lojas da terra".',
    ColecaoDescobrir.baratosEBons =>
      'Lojas de comida com nota a partir de ${nota()} e preços na metade '
          'mais barata.',
    ColecaoDescobrir.novosNoBora =>
      'Lojas que entraram no Bora nos últimos ${cfg['dias'] ?? 60} dias.',
    ColecaoDescobrir.paraOFrio =>
      'Lojas que vendem sopas e pratos quentes (as palavras procuradas '
          'estão nos ajustes, mais abaixo).',
  };
}

Map<String, dynamic> _mapa(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};

/// O texto da caixa de produtos de uma lista: uma linha por produto, no
/// formato `Nome | o que procurar | unidades`.
String textoDeItens(List<ItemListaPronta> itens) => [
      for (final i in itens) '${i.nome} | ${i.pesquisa} | ${i.unidades}',
    ].join('\n');

/// O contrário de [textoDeItens]. Linha vazia é ignorada; sem "o que
/// procurar" usa o nome; sem unidades vale 1 (máximo 20).
List<ItemListaPronta> itensDeTexto(String texto) {
  final out = <ItemListaPronta>[];
  for (final linha in texto.split('\n')) {
    final partes = linha.split('|').map((p) => p.trim()).toList();
    final nome = partes.first;
    if (nome.isEmpty) continue;
    final pesquisa = partes.length > 1 ? partes[1] : '';
    final unidades = partes.length > 2 ? int.tryParse(partes[2]) ?? 1 : 1;
    out.add(ItemListaPronta(
      nome: nome,
      pesquisa: pesquisa.isEmpty ? nome : pesquisa,
      unidades: unidades.clamp(1, 20),
    ));
  }
  return out;
}

/// O identificador de uma lista nova, feito a partir do título
/// ("Pequeno-almoço" → "pequeno-almoco").
String slugDeTitulo(String titulo) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final sb = StringBuffer();
  for (final ch in titulo.trim().toLowerCase().split('')) {
    final i = de.indexOf(ch);
    sb.write(i >= 0 ? para[i] : ch);
  }
  return sb
      .toString()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

class AdminDescobrirScreen extends StatefulWidget {
  const AdminDescobrirScreen({super.key, this.fonte});

  /// De onde se lê e grava. Por omissão, o servidor.
  final AdminDescobrirFonte? fonte;

  @override
  State<AdminDescobrirScreen> createState() => _AdminDescobrirScreenState();
}

class _AdminDescobrirScreenState extends State<AdminDescobrirScreen> {
  late final AdminDescobrirFonte _fonte =
      widget.fonte ?? AdminDescobrirService.instance;

  bool _carregando = true;
  bool _ocupado = false;
  String? _erro;

  /// `null` = a seção ainda não foi instalada no servidor.
  bool? _ligado;
  Map<String, dynamic> _config = const {};
  List<ColecaoLojas> _colecoes = const [];
  List<LojaDaTerraAdmin> _lojas = const [];
  List<ListaPronta> _listas = const [];

  final _minimoCtrl = TextEditingController();
  final _termosCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _minimoCtrl.dispose();
    _termosCtrl.dispose();
    super.dispose();
  }

  int get _minimo {
    final v = _config['minimo_lojas'];
    return v is num ? v.toInt() : kMinimoLojasColecao;
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final ligado = await _fonte.ligado();
      if (ligado == null) {
        if (mounted) setState(() => _ligado = null);
        return;
      }
      final config = await _fonte.config();
      final colecoes = await _fonte.colecoes();
      final lojas = await _fonte.lojas();
      final listas = await _fonte.listas();
      if (!mounted) return;
      setState(() {
        _ligado = ligado;
        _config = config;
        _colecoes = colecoes;
        _lojas = lojas;
        _listas = listas;
        _minimoCtrl.text = '$_minimo';
        _termosCtrl.text =
            ((_mapa(config['para_o_frio'])['termos'] as List?) ?? const [])
                .join(', ');
      });
    } catch (e) {
      if (mounted) setState(() => _erro = humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Grava e volta a ler tudo. O erro fica escrito no topo do ecrã.
  Future<void> _gravar(Future<void> Function() acao) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await acao();
      await _carregar();
    } catch (e) {
      if (mounted) setState(() => _erro = humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _ligarColecao(ColecaoDescobrir c, bool valor) => _gravar(() {
        final nova = Map<String, dynamic>.from(_config);
        nova[c.chave] = {..._mapa(_config[c.chave]), 'ligada': valor};
        return _fonte.gravarConfig(nova);
      });

  void _salvarAjustes() => _gravar(() {
        final nova = Map<String, dynamic>.from(_config);
        nova['minimo_lojas'] =
            (int.tryParse(_minimoCtrl.text.trim()) ?? _minimo).clamp(1, 10);
        nova['para_o_frio'] = {
          ..._mapa(_config['para_o_frio']),
          'termos': [
            for (final t in _termosCtrl.text.split(','))
              if (t.trim().isNotEmpty) t.trim().toLowerCase(),
          ],
        };
        return _fonte.gravarConfig(nova);
      });

  Future<void> _editarLista(ListaPronta? lista) async {
    final nova = await showDialog<ListaPronta>(
      context: context,
      builder: (_) => _EditorDeLista(
        lista: lista,
        proximaOrdem: _listas.length + 1,
        slugsUsados: {for (final l in _listas) l.slug},
      ),
    );
    if (nova != null) await _gravar(() => _fonte.gravarLista(nova));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: const BoraScreenAppBar(
          title: 'Descobrir',
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Coleções'),
              Tab(text: 'Lojas da terra'),
              Tab(text: 'Listas prontas'),
            ],
          ),
        ),
        body: _corpo(),
      ),
    );
  }

  Widget _corpo() {
    if (_carregando && _ligado == null && _erro == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_ligado == null) {
      return _Aviso(
        key: const Key('descobrir_admin_por_instalar'),
        texto: _erro ??
            'A seção Descobrir ainda não foi instalada no servidor. Depois '
                'que a migração for aplicada, esta tela mostra as coleções e '
                'as listas.',
        aoTentar: _carregar,
      );
    }
    return Column(
      children: [
        if (_ocupado || _carregando)
          const LinearProgressIndicator(minHeight: 2),
        if (_erro != null)
          Container(
            key: const Key('descobrir_admin_erro'),
            width: double.infinity,
            color: AppColors.error.withValues(alpha: 0.08),
            padding: const EdgeInsets.all(12),
            child: Text(_erro!, style: const TextStyle(color: AppColors.error)),
          ),
        Expanded(
          child: TabBarView(
            children: [_abaColecoes(), _abaLojas(), _abaListas()],
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Aba 1: coleções ─────────────────────────

  Widget _abaColecoes() {
    final nomeDaLoja = {for (final l in _lojas) l.id: l.nome};
    final porChave = {for (final c in _colecoes) c.colecao: c};
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: SwitchListTile(
            key: const Key('descobrir_interruptor'),
            title: const Text('Seção Descobrir ligada'),
            subtitle: const Text(
                'Aparece na página inicial do cliente, depois da Receita do '
                'dia. Desligada, some para todos (interruptor '
                'feature_descobrir).'),
            value: _ligado ?? false,
            activeThumbColor: AppColors.primary,
            onChanged:
                _ocupado ? null : (v) => _gravar(() => _fonte.definirLigado(v)),
          ),
        ),
        for (final c in ColecaoDescobrir.values)
          _cartaoColecao(c, porChave[c], nomeDaLoja),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ajustes',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('descobrir_minimo'),
                  controller: _minimoCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mínimo de lojas para uma coleção aparecer',
                    helperText: 'Com menos lojas do que isto, a coleção some '
                        'sozinha. Padrão: 3.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('descobrir_termos_frio'),
                  controller: _termosCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Palavras de "Para o frio"',
                    helperText: 'Separadas por vírgula. A loja entra se tiver '
                        'um produto com uma destas palavras no nome.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('descobrir_salvar_ajustes'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary),
                  icon: const Icon(Icons.save),
                  label: const Text('Salvar ajustes'),
                  onPressed: _ocupado ? null : _salvarAjustes,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _cartaoColecao(
    ColecaoDescobrir c,
    ColecaoLojas? dados,
    Map<String, String> nomeDaLoja,
  ) {
    final ids = dados?.lojaIds ?? const <String>[];
    final ligada =
        dados?.ligada ?? (_mapa(_config[c.chave])['ligada'] != false);
    final janela = dados?.janelaHoras;
    return Card(
      key: Key('colecao_admin_${c.chave}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: Key('colecao_ligada_${c.chave}'),
            title: Text(nomeColecaoAdmin(c)),
            subtitle: Text(regraColecaoAdmin(c, _config)),
            value: ligada,
            activeThumbColor: AppColors.primary,
            onChanged: _ocupado ? null : (v) => _ligarColecao(c, v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ids.isEmpty
                      ? 'Nenhuma loja entra nesta coleção agora.'
                      : 'Lojas agora, na ordem do cliente: '
                          '${ids.map((id) => nomeDaLoja[id] ?? id).join(', ')}',
                  style: const TextStyle(fontSize: 13),
                ),
                if (c == ColecaoDescobrir.aBombarHoje &&
                    janela != null &&
                    ids.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      janela > 24
                          ? 'Período usado agora: últimas $janela horas (o '
                              'cliente lê "A bombar esta semana").'
                          : 'Período usado agora: últimas 24 horas.',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                if (ids.length < _minimo)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Não aparece para o cliente: precisa de pelo menos '
                      '$_minimo lojas.',
                      key: Key('colecao_poucas_${c.chave}'),
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.error),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────── Aba 2: lojas da terra ───────────────────────

  Widget _abaLojas() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Text(
            'Marque os negócios locais da Guarda. Redes (cadeias nacionais) '
            'ficam desmarcadas. As marcadas entram na coleção "Os da terra".',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        if (_lojas.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Nenhuma loja aprovada.'),
          ),
        for (final l in _lojas)
          Card(
            child: SwitchListTile(
              key: Key('terra_${l.id}'),
              title: Text(l.nome),
              value: l.daTerra,
              activeThumbColor: AppColors.primary,
              onChanged: _ocupado
                  ? null
                  : (v) => _gravar(() => _fonte.marcarDaTerra(l.id, v)),
            ),
          ),
      ],
    );
  }

  // ─────────────────────── Aba 3: listas prontas ───────────────────────

  Widget _abaListas() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Text(
            'Cada lista é um conjunto de produtos que o cliente põe no '
            'carrinho com um toque, no mercado que escolher. A lista não '
            'guarda preço: o preço é sempre o do catálogo do mercado. '
            'Produto com qualquer grupo de opções (tamanho, sabor, extras) nunca entra.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        for (final l in _listas)
          Card(
            child: SwitchListTile(
              key: Key('lista_ativa_${l.slug}'),
              title: Text(l.titulo),
              subtitle: Text(
                  '${l.itens.length == 1 ? '1 produto' : '${l.itens.length} produtos'}: '
                  '${l.itens.map((i) => i.nome).join(', ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              secondary: IconButton(
                key: Key('lista_editar_${l.slug}'),
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _ocupado ? null : () => _editarLista(l),
              ),
              value: l.ativa,
              activeThumbColor: AppColors.primary,
              onChanged: _ocupado
                  ? null
                  : (v) => _gravar(() => _fonte.gravarLista(ListaPronta(
                        id: l.id,
                        slug: l.slug,
                        titulo: l.titulo,
                        descricao: l.descricao,
                        icone: l.icone,
                        itens: l.itens,
                        ordem: l.ordem,
                        ativa: v,
                      ))),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('lista_nova'),
          icon: const Icon(Icons.add),
          label: const Text('Nova lista'),
          onPressed: _ocupado ? null : () => _editarLista(null),
        ),
        const SizedBox(height: 8),
        const Text(
          'Uma lista nunca é apagada: para tirar do ar, desligue-a.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
      ],
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.texto, required this.aoTentar});
  final String texto;
  final VoidCallback aoTentar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(texto, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: aoTentar,
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Janela para criar ou editar uma lista pronta.
class _EditorDeLista extends StatefulWidget {
  const _EditorDeLista({
    required this.lista,
    required this.proximaOrdem,
    required this.slugsUsados,
  });

  final ListaPronta? lista;
  final int proximaOrdem;
  final Set<String> slugsUsados;

  @override
  State<_EditorDeLista> createState() => _EditorDeListaState();
}

class _EditorDeListaState extends State<_EditorDeLista> {
  late final _titulo = TextEditingController(text: widget.lista?.titulo ?? '');
  late final _descricao =
      TextEditingController(text: widget.lista?.descricao ?? '');
  late final _ordem = TextEditingController(
      text: '${widget.lista?.ordem ?? widget.proximaOrdem}');
  late final _itens = TextEditingController(
      text: textoDeItens(widget.lista?.itens ?? const []));
  late String _icone = widget.lista?.icone ?? 'cesto';
  String? _erro;

  static const _icones = {
    'cesto': 'Cesto de compras',
    'cafe': 'Xícara (café da manhã)',
    'panela': 'Panela (refeição)',
    'brasa': 'Churrasqueira',
  };

  @override
  void dispose() {
    _titulo.dispose();
    _descricao.dispose();
    _ordem.dispose();
    _itens.dispose();
    super.dispose();
  }

  void _salvar() {
    final titulo = _titulo.text.trim();
    final itens = itensDeTexto(_itens.text);
    final slug = widget.lista?.slug ?? slugDeTitulo(titulo);
    String? erro;
    if (titulo.isEmpty || slug.isEmpty) {
      erro = 'Escreva o título da lista.';
    } else if (itens.isEmpty) {
      erro = 'Escreva pelo menos um produto.';
    } else if (itens.length > 20) {
      erro = 'No máximo 20 produtos por lista.';
    } else if (widget.lista == null && widget.slugsUsados.contains(slug)) {
      erro = 'Já existe uma lista com este título.';
    }
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    Navigator.of(context).pop(ListaPronta(
      id: widget.lista?.id,
      slug: slug,
      titulo: titulo,
      descricao: _descricao.text.trim(),
      icone: _icone,
      itens: itens,
      ordem: int.tryParse(_ordem.text.trim()) ?? widget.proximaOrdem,
      ativa: widget.lista?.ativa ?? true,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.lista == null ? 'Nova lista' : 'Editar lista'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('lista_campo_titulo'),
                controller: _titulo,
                decoration: const InputDecoration(
                  labelText: 'Título (o cliente lê)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('lista_campo_descricao'),
                controller: _descricao,
                decoration: const InputDecoration(
                  labelText: 'Frase curta por baixo do título',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _icones.containsKey(_icone) ? _icone : 'cesto',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Desenho',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final e in _icones.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _icone = v ?? 'cesto'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ordem,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Posição (1 aparece primeiro)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('lista_campo_itens'),
                controller: _itens,
                minLines: 5,
                maxLines: 12,
                decoration: const InputDecoration(
                  labelText: 'Produtos, um por linha',
                  helperText: 'Nome | o que procurar no mercado | unidades\n'
                      'Ex.: Leite | leite meio gordo | 2',
                  helperMaxLines: 3,
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (_erro != null) ...[
                const SizedBox(height: 12),
                Text(_erro!,
                    key: const Key('lista_editor_erro'),
                    style: const TextStyle(color: AppColors.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('lista_salvar'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: _salvar,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
