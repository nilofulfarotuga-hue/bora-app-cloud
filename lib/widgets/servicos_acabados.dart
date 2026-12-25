import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/servico_acabado.dart';
import '../screens/client/avaliar_servico_screen.dart';
import '../screens/client/casa/casa_regras.dart';
import '../screens/servico_aviso_destino.dart';
import '../stores/servicos_acabados_store.dart';
import '../utils/euros.dart';
import 'bora/bora.dart';

String nomeDoServicoAcabado(ServicoAcabado s) => switch (s.categoria) {
      'lavagem' => 'Lavagem Auto'.tr,
      'limpeza' => 'Limpeza'.tr,
      'marcacao' => s.titulo.isEmpty ? 'Marcação'.tr : s.titulo,
      _ => s.titulo.isEmpty ? 'Casa e manutenção'.tr : s.titulo.tr,
    };

IconData _icone(String categoria) => switch (categoria) {
      'lavagem' => Icons.local_car_wash_outlined,
      'limpeza' => Icons.cleaning_services_outlined,
      'marcacao' => Icons.event_available_outlined,
      _ => Icons.handyman_outlined,
    };

Future<void> _avaliar(BuildContext context, ServicoAcabado s) =>
    AvaliarServicoScreen.abrir(context,
        categoria: s.categoria,
        id: s.id,
        profissional: s.profissional,
        porConfirmar: s.porConfirmar);

/// Botão "Avaliar" do topo do acompanhamento das três categorias. Depois de
/// avaliado mostra a nota dada.
class AvaliarServicoTopo extends StatelessWidget {
  const AvaliarServicoTopo({
    super.key,
    required this.categoria,
    required this.id,
    required this.porConfirmar,
    this.nota,
    this.profissional = '',
    this.aoAvaliar,
  });

  final String categoria;
  final String id;
  final bool porConfirmar;

  /// A nota que o próprio pedido traz; nula = pergunta-se à lista dos acabados.
  final int? nota;
  final String profissional;

  /// Chamado quando a nota ficou gravada (o ecrã volta a ler o pedido).
  final VoidCallback? aoAvaliar;

  @override
  Widget build(BuildContext context) {
    final dada = nota ??
        context.watch<ServicosAcabadosStore?>()?.procurar(categoria, id)?.nota;
    if (dada != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Spacing.lg),
        child: Text('A tua avaliação: {0} de 5'.trArgs([dada]),
            key: const Key('avaliacao_dada'),
            textAlign: TextAlign.center,
            style: TextStyle(
                color: context.tema.textoSecundario,
                fontWeight: FontWeight.w600)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      child: BoraPrimaryButton(
        key: const Key('avaliar_topo'),
        label: 'Avaliar'.tr,
        icon: Icons.star,
        onPressed: () async {
          final ok = await AvaliarServicoScreen.abrir(context,
              categoria: categoria,
              id: id,
              profissional: profissional,
              porConfirmar: porConfirmar);
          if (ok) aoAvaliar?.call();
        },
      ),
    );
  }
}

/// Cartões "Por avaliar" no topo do separador Pedidos. Ficam até o cliente
/// avaliar ou tocar em "Agora não".
class CartoesPorAvaliar extends StatelessWidget {
  const CartoesPorAvaliar({super.key, required this.servicos});

  final List<ServicoAcabado> servicos;

  @override
  Widget build(BuildContext context) {
    final cor = context.tema;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Por avaliar'.tr,
            style: TextStyle(fontWeight: FontWeight.w800, color: cor.texto)),
        const SizedBox(height: Spacing.sm),
        for (final s in servicos)
          Card(
            key: ValueKey('por-avaliar-${s.id}'),
            margin: const EdgeInsets.only(bottom: Spacing.sm),
            color: cor.superficie,
            child: Padding(
              padding: const EdgeInsets.all(Spacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(_icone(s.categoria), color: cor.marcaTexto),
                    const SizedBox(width: Spacing.md),
                    Expanded(
                      child: Text(
                          [
                            nomeDoServicoAcabado(s),
                            if (s.profissional.isNotEmpty) s.profissional,
                          ].join(' · '),
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: cor.texto)),
                    ),
                  ]),
                  const SizedBox(height: Spacing.sm),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => unawaited(_avaliar(context, s)),
                        icon: const Icon(Icons.star, size: 18),
                        label: Text('Avaliar'.tr),
                      ),
                    ),
                    const SizedBox(width: Spacing.sm),
                    TextButton(
                      onPressed: () => unawaited(context
                          .read<ServicosAcabadosStore>()
                          .agoraNao(s.categoria, s.id)),
                      child: Text('Agora não'.tr),
                    ),
                  ]),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Um serviço acabado na lista dos pedidos: estado, valor, nota e gorjeta. O
/// toque abre o acompanhamento, onde está o recibo.
class ServicoAcabadoCartao extends StatelessWidget {
  const ServicoAcabadoCartao({super.key, required this.servico});

  final ServicoAcabado servico;

  @override
  Widget build(BuildContext context) {
    final s = servico;
    final cor = context.tema;
    final estado = s.cancelado
        ? 'Cancelado'.tr
        : s.porConfirmar
            ? 'Concluído, falta confirmar'.tr
            : 'Concluído'.tr;
    return Card(
      key: ValueKey('servico-acabado-${s.id}'),
      margin: EdgeInsets.zero,
      color: cor.superficie,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(_icone(s.categoria), color: cor.marcaTexto),
            title: Text(nomeDoServicoAcabado(s),
                style:
                    TextStyle(fontWeight: FontWeight.w700, color: cor.texto)),
            subtitle: Text('$estado · ${casaQuandoTexto(s.quando)}',
                style: TextStyle(color: cor.textoSecundario)),
            trailing: s.cancelado
                ? Icon(Icons.chevron_right, color: cor.textoSuave)
                : Text(eurCents(s.totalCents),
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: cor.texto)),
            onTap: () =>
                unawaited(abrirServicoDoCliente(context, s.categoria, s.id)),
          ),
          if (s.nota != null || s.gorjetaCents > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Spacing.lg, 0, Spacing.lg, Spacing.md),
              child: Row(children: [
                if (s.nota != null) ...[
                  const Icon(Icons.star, size: 16, color: AppColors.accent),
                  const SizedBox(width: Spacing.xs),
                  Text('{0} de 5'.trArgs([s.nota!]),
                      style: TextStyle(color: cor.textoSecundario)),
                  const SizedBox(width: Spacing.md),
                ],
                if (s.gorjetaCents > 0)
                  Text('Gorjeta {0}'.trArgs([eurCents(s.gorjetaCents)]),
                      style: TextStyle(color: cor.textoSecundario)),
              ]),
            ),
          if (s.podeAvaliar)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Spacing.md, 0, Spacing.md, Spacing.sm),
              child: OutlinedButton.icon(
                onPressed: () => unawaited(_avaliar(context, s)),
                icon: const Icon(Icons.star_border, size: 18),
                label: Text('Avaliar'.tr),
              ),
            ),
        ],
      ),
    );
  }
}
