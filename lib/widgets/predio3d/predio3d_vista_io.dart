// Android / iPhone / testes: o prédio 3D vive no painel web (web/predio/index.html). Aqui fica um cartaz calmo a dizer
// onde abrir; a lista e os botões do painel funcionam na mesma. (Os testes correm nesta versão.)
import 'package:flutter/material.dart';

import '../../config/app_colors.dart';

class Predio3dVista extends StatelessWidget {
  const Predio3dVista({super.key, required this.dados, required this.aoTocarAgente, this.caminho = 'predio/index.html?painel=1'});

  final Map<String, Object?>? dados;
  final void Function(String agente) aoTocarAgente;
  final String caminho;

  @override
  Widget build(BuildContext context) {
    final n = ((dados?['totais'] as Map?)?['lugares'] ?? '').toString();
    return Container(
      key: const Key('predio3d-cartaz'),
      color: const Color(0xFF0B211B),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.apartment_rounded, size: 44, color: AppColors.primary),
        const SizedBox(height: 8),
        const Text('O prédio em 3D abre no painel web (app.boraguarda.com/#/admin/predio).',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        if (n.isNotEmpty) Text('$n lugares carregados', style: const TextStyle(color: Color(0xFFB9CDC2), fontSize: 12)),
      ]),
    );
  }
}
