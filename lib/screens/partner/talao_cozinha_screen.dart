// nota-90 B19 (06/12/2026) — Talão de cozinha na app do parceiro (PT-PT).
// Ecrã de definições (imprimir sozinho ao aceitar, largura do rolo, cópias),
// pré-visualização do talão de teste, imprimir e ficheiro ESC/POS.
// Também o cartão do separador "Loja" e o botão "Imprimir talão" do pedido.
// Tudo some com o interruptor `feature_talao_cozinha` desligado.
import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/order_model.dart';
import '../../services/talao_cozinha.dart';
import '../../services/talao_cozinha_service.dart';

/// Pré-visualização do talão: papel branco, letra de máquina.
class PreVisualizacaoTalao extends StatelessWidget {
  const PreVisualizacaoTalao({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('talao_pre_visualizacao'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Text(
          texto,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontFamilyFallback: ['Courier New', 'Courier'],
            fontSize: 12,
            height: 1.25,
            color: Colors.black87,
          ),
        ),
      ),
    );
  }
}

class TalaoCozinhaScreen extends StatefulWidget {
  const TalaoCozinhaScreen({
    super.key,
    required this.restaurantId,
    required this.loja,
    this.servico,
  });

  final String restaurantId;
  final String loja;

  /// Para testes.
  final TalaoCozinhaService? servico;

  @override
  State<TalaoCozinhaScreen> createState() => _TalaoCozinhaScreenState();
}

class _TalaoCozinhaScreenState extends State<TalaoCozinhaScreen> {
  TalaoCozinhaService get _svc => widget.servico ?? TalaoCozinhaService.instance;
  PreferenciasTalao _pref = const PreferenciasTalao();
  String? _rodape;
  bool _aImprimir = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final p = await _svc.preferencias();
    final r = await _svc.rodape();
    if (!mounted) return;
    setState(() {
      _pref = p;
      _rodape = r;
    });
  }

  Future<void> _mudar(PreferenciasTalao p) async {
    setState(() => _pref = p);
    await _svc.guardar(p);
  }

  TalaoCozinha get _teste => TalaoCozinha.deTeste(loja: widget.loja, rodape: _rodape);

  Future<void> _imprimirTeste() async {
    setState(() => _aImprimir = true);
    final ok = await _svc.imprimir(_teste, restaurantId: widget.restaurantId, pref: _pref);
    if (!mounted) return;
    setState(() => _aImprimir = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Talão de teste enviado para a impressão.'.tr
          : 'A impressão foi cancelada ou falhou.'.tr),
    ));
  }

  Future<void> _ficheiroTeste() async {
    final ok = await _svc.ficheiroEscPos(_teste, restaurantId: widget.restaurantId);
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Não foi possível criar o ficheiro.'.tr),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Talão de cozinha'.tr)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Cada pedido aceite pode sair num talão para a cozinha: pratos, opções e nota do cliente, sem preços.'
                .tr,
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              side: BorderSide(color: context.tema.pedra300),
            ),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('talao_automatico'),
                  value: _pref.automatico,
                  onChanged: (v) => _mudar(_pref.copiar(automatico: v)),
                  activeThumbColor: context.tema.marca,
                  title: Text('Imprimir sozinho ao aceitar'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Neste aparelho. No navegador abre a janela de impressão; basta confirmar.'.tr,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('Largura do rolo'.tr)),
                      SegmentedButton<LarguraPapel>(
                        segments: const [
                          ButtonSegment(value: LarguraPapel.mm58, label: Text('58 mm')),
                          ButtonSegment(value: LarguraPapel.mm80, label: Text('80 mm')),
                        ],
                        selected: {_pref.largura},
                        onSelectionChanged: (s) => _mudar(_pref.copiar(largura: s.first)),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(child: Text('Cópias'.tr)),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 1, label: Text('1')),
                          ButtonSegment(value: 2, label: Text('2')),
                          ButtonSegment(value: 3, label: Text('3')),
                        ],
                        selected: {_pref.copias},
                        onSelectionChanged: (s) => _mudar(_pref.copiar(copias: s.first)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('Talão de teste'.tr,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          PreVisualizacaoTalao(texto: talaoEmTexto(_teste, largura: _pref.largura)),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('talao_imprimir_teste'),
            onPressed: _aImprimir ? null : _imprimirTeste,
            icon: const Icon(Icons.print_outlined),
            label: Text('Imprimir talão de teste'.tr),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('talao_ficheiro_teste'),
            onPressed: _ficheiroTeste,
            icon: const Icon(Icons.download_outlined),
            label: Text('Ficheiro para impressora térmica (ESC/POS)'.tr),
          ),
          const SizedBox(height: 8),
          Text(
            'Impressora térmica Bluetooth no Android: instale uma app de impressão (por exemplo, RawBT) e escolha-a ao partilhar o ficheiro.'
                .tr,
            style: TextStyle(fontSize: 12, color: context.tema.pedra700),
          ),
        ],
      ),
    );
  }
}

/// Cartão do separador "Loja": abre o ecrã do talão. Some com o interruptor
/// desligado.
class TalaoCozinhaCartao extends StatefulWidget {
  const TalaoCozinhaCartao({super.key, required this.restaurantId, required this.loja});

  final String restaurantId;
  final String loja;

  @override
  State<TalaoCozinhaCartao> createState() => _TalaoCozinhaCartaoState();
}

class _TalaoCozinhaCartaoState extends State<TalaoCozinhaCartao> {
  late final Future<bool> _ligado = TalaoCozinhaService.instance.ligado();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _ligado,
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            side: BorderSide(color: context.tema.pedra300),
          ),
          child: ListTile(
            key: const ValueKey('talao_cartao'),
            leading: Icon(Icons.receipt_long_outlined, color: context.tema.marcaTexto),
            title: Text('Talão de cozinha'.tr,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('Impressão automática, impressora e talão de teste'.tr,
                style: const TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => TalaoCozinhaScreen(
                restaurantId: widget.restaurantId,
                loja: widget.loja,
              ),
            )),
          ),
        );
      },
    );
  }
}

/// Botão "Imprimir talão" no cartão de um pedido aceite. Some com o
/// interruptor desligado.
class BotaoImprimirTalao extends StatefulWidget {
  const BotaoImprimirTalao({
    super.key,
    required this.order,
    required this.loja,
    required this.restaurantId,
  });

  final OrderModel order;
  final String loja;
  final String restaurantId;

  @override
  State<BotaoImprimirTalao> createState() => _BotaoImprimirTalaoState();
}

class _BotaoImprimirTalaoState extends State<BotaoImprimirTalao> {
  late final Future<bool> _ligado = TalaoCozinhaService.instance.ligado();
  bool _aImprimir = false;

  Future<void> _imprimir() async {
    setState(() => _aImprimir = true);
    final svc = TalaoCozinhaService.instance;
    final t = talaoDoPedido(widget.order, loja: widget.loja, rodape: await svc.rodape());
    final ok = await svc.imprimir(t, restaurantId: widget.restaurantId, orderId: widget.order.id);
    if (!mounted) return;
    setState(() => _aImprimir = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('A impressão foi cancelada ou falhou.'.tr),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _ligado,
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: ValueKey('talao_imprimir_${widget.order.id}'),
            onPressed: _aImprimir ? null : _imprimir,
            icon: const Icon(Icons.print_outlined, size: 18),
            label: Text('Imprimir talão'.tr),
          ),
        );
      },
    );
  }
}
