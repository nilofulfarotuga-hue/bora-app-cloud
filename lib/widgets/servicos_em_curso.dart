import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/carwash_models.dart';
import '../models/casa_models.dart';
import '../models/cleaning_models.dart';
import '../screens/client/casa/casa_chat_screen.dart';
import '../screens/client/casa/casa_regras.dart';
import '../screens/servico_aviso_destino.dart';
import '../stores/carwash_store.dart';
import '../stores/casa_store.dart';
import '../stores/cleaning_store.dart';

/// Serviços do cliente que ainda não acabaram (Casa, Limpeza, Lavagem), no topo
/// do separador Pedidos: quem procura "o meu pedido" encontra-o aqui, com as
/// mensagens e o telefone. Antes só estavam dentro de cada categoria
/// (23/12/2026, cliente da Casa que não achou o telefone do profissional).
///
/// CATEGORIA NOVA = mais um bloco em [_linhas] (PADRAO_BORA 1.30).
class ServicosEmCurso extends StatefulWidget {
  const ServicosEmCurso({super.key});

  @override
  State<ServicosEmCurso> createState() => _ServicosEmCursoState();
}

class _Linha {
  const _Linha({
    required this.categoria,
    required this.id,
    required this.icone,
    required this.titulo,
    required this.estado,
    this.quando,
    this.casa,
    this.porLer = 0,
  });

  final String categoria;
  final String id;
  final IconData icone;
  final String titulo;
  final String estado;
  final DateTime? quando;
  final CasaPedido? casa;
  final int porLer;
}

class _ServicosEmCursoState extends State<ServicosEmCurso> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<CasaStore?>()?.carregarMeusPedidos());
      unawaited(context.read<CleaningStore?>()?.loadMyBookings());
      unawaited(context.read<CarwashStore?>()?.loadMyBookings());
    });
  }

  List<_Linha> _linhas(BuildContext context) {
    final casa = context.watch<CasaStore?>();
    final limpeza = context.watch<CleaningStore?>();
    final lavagem = context.watch<CarwashStore?>();
    final limpezas = [...?limpeza?.activeBookings]
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return [
      for (final p in casa?.pedidosAtivos ?? const <CasaPedido>[])
        _Linha(
          categoria: 'casa',
          id: p.id,
          icone: Icons.handyman_outlined,
          titulo: p.servicoNome.isEmpty ? p.oficioNome : p.servicoNome,
          estado: casaEstadoTr(p.estado),
          quando: p.scheduledAt,
          casa: p,
          porLer: casa?.porLer(p.id) ?? 0,
        ),
      // Só as duas mais próximas: um plano tem dezenas de limpezas marcadas e
      // o resto está no separador Reservas.
      for (final b in limpezas.take(2))
        _Linha(
          categoria: 'limpeza',
          id: b.id,
          icone: Icons.cleaning_services_outlined,
          titulo: 'Limpeza'.tr,
          estado: b.status.labelPt,
          quando: b.scheduledAt,
        ),
      for (final b in lavagem?.activeBookings ?? const <CarwashBooking>[])
        _Linha(
          categoria: 'lavagem',
          id: b.id,
          icone: Icons.local_car_wash_outlined,
          titulo: 'Lavagem Auto'.tr,
          estado:
              kCarwashSteps[b.status.step.clamp(0, kCarwashSteps.length - 1)],
        ),
    ];
  }

  Future<void> _ligar(String telefone) async {
    final uri = Uri.parse('tel:$telefone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Não consegui abrir o telefone. O número é {0}.'
            .trArgs([telefone]))));
  }

  void _mensagens(CasaPedido p) {
    final nome = p.profissional?.nome ?? '';
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CasaChatScreen(
              pedidoId: p.id,
              titulo: nome.isEmpty ? 'O teu profissional'.tr : nome,
              telefone: p.profissional?.phone,
            )));
  }

  @override
  Widget build(BuildContext context) {
    final linhas = _linhas(context);
    if (linhas.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      // Nunca empurra os pedidos de comida para fora do ecrã.
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
      child: ListView(
        shrinkWrap: true,
        padding:
            const EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, 0),
        children: [
          Text('Serviços em curso'.tr,
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: context.tema.texto)),
          const SizedBox(height: Spacing.sm),
          for (final l in linhas) _cartao(l),
        ],
      ),
    );
  }

  Widget _cartao(_Linha l) {
    final casa = l.casa;
    final telefone = casa?.profissional?.phone ?? '';
    final quando = l.quando;
    return Card(
      key: ValueKey('servico-em-curso-${l.id}'),
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      color: context.tema.superficie,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(l.icone, color: context.tema.marcaTexto),
            title: Text(l.titulo,
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: context.tema.texto)),
            subtitle: Text(
              [l.estado, if (quando != null) casaQuandoTexto(quando)]
                  .join(' · '),
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            trailing: Icon(Icons.chevron_right, color: context.tema.textoSuave),
            onTap: () =>
                unawaited(abrirServicoDoCliente(context, l.categoria, l.id)),
          ),
          if (casa != null && casa.podeContactar && casa.profissional != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Spacing.md, 0, Spacing.md, Spacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _mensagens(casa),
                      icon: Badge(
                        isLabelVisible: l.porLer > 0,
                        label: Text('${l.porLer}'),
                        child: const Icon(Icons.chat_bubble_outline),
                      ),
                      label: Text('Mensagens'.tr),
                    ),
                  ),
                  if (telefone.isNotEmpty) ...[
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _ligar(telefone),
                        icon: const Icon(Icons.call),
                        label: Text('Ligar'.tr),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
