import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/etiquetas_dieta.dart';
import '../models/sugestao_menu_ia.dart';
import '../services/interruptores_app.dart';
import '../services/menu_ia_service.dart';

/// nota-90 B17 (06/12/2026) — cartão "Descrição com IA" no ecrã do prato (app
/// do parceiro). A IA sugere a descrição e as etiquetas; o parceiro lê,
/// corrige e aprova. Enquanto não aprovar, o cliente continua a ver o que já
/// estava no prato. A foto do prato nunca é mexida.
///
/// Só aparece com o interruptor `feature_menu_ia_descricoes` ligado e num prato
/// já guardado.
class DescricaoIaCartao extends StatefulWidget {
  const DescricaoIaCartao({
    super.key,
    required this.productId,
    required this.restaurantId,
    required this.aoAprovar,
    this.servico,
  });

  final String productId;
  final String restaurantId;

  /// Chamado depois de o servidor gravar: o ecrã atualiza o campo da
  /// descrição e as etiquetas para não as gravar por cima com as antigas.
  final void Function(String descricao, List<String> etiquetas) aoAprovar;

  final MenuIaService? servico;

  @override
  State<DescricaoIaCartao> createState() => _DescricaoIaCartaoState();
}

class _DescricaoIaCartaoState extends State<DescricaoIaCartao> {
  late final MenuIaService _servico = widget.servico ?? MenuIaService();
  final TextEditingController _texto = TextEditingController();
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.menuIaDescricoes);
  bool _aTrabalhar = false;
  SugestaoMenuIa? _sugestao;
  Set<String> _etiquetas = <String>{};
  String? _mensagem;

  @override
  void initState() {
    super.initState();
    _arrancar();
  }

  Future<void> _arrancar() async {
    final ligado = await InterruptoresApp.instance.ligado(InterruptoresApp.menuIaDescricoes);
    if (!mounted) return;
    setState(() => _ligado = ligado);
    if (!ligado) return;
    final s = await _servico.pendente(widget.productId);
    if (!mounted || s == null) return;
    _mostrar(s);
  }

  void _mostrar(SugestaoMenuIa s) {
    setState(() {
      _sugestao = s;
      _texto.text = s.descricaoSugerida;
      _etiquetas = s.etiquetasSugeridas.toSet();
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _pedir() async {
    setState(() {
      _aTrabalhar = true;
      _mensagem = null;
    });
    final r = await _servico.pedir(widget.productId, widget.restaurantId);
    if (!mounted) return;
    setState(() {
      _aTrabalhar = false;
      _mensagem = r.mensagem;
    });
    if (r.sugestao != null) _mostrar(r.sugestao!);
  }

  Future<void> _aprovar() async {
    final s = _sugestao;
    if (s == null) return;
    setState(() => _aTrabalhar = true);
    final etiquetas = normalizarEtiquetas(_etiquetas);
    final erro = await _servico.aprovar(s.id, _texto.text, etiquetas);
    if (!mounted) return;
    setState(() {
      _aTrabalhar = false;
      _mensagem = erro ?? 'Aprovado. Os clientes já veem a descrição nova.'.tr;
      if (erro == null) _sugestao = null;
    });
    if (erro == null) widget.aoAprovar(_texto.text.trim(), etiquetas);
  }

  Future<void> _rejeitar() async {
    final s = _sugestao;
    if (s == null) return;
    setState(() => _aTrabalhar = true);
    final erro = await _servico.rejeitar(s.id);
    if (!mounted) return;
    setState(() {
      _aTrabalhar = false;
      _mensagem = erro ?? 'Sugestão deitada fora. O prato ficou como estava.'.tr;
      if (erro == null) _sugestao = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final s = _sugestao;
    return Container(
      key: const Key('cartao_descricao_ia'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryWash,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome, size: 18, color: AppColors.primary),
            const SizedBox(width: 6),
            Text('Descrição com IA'.tr,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 4),
          Text(
            'A IA sugere a descrição e as etiquetas. Só aparece aos clientes depois de aprovares. A foto do prato não é alterada.'.tr,
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSubtle),
          ),
          const SizedBox(height: 8),
          if (s == null)
            OutlinedButton.icon(
              key: const Key('btn_pedir_descricao_ia'),
              onPressed: _aTrabalhar ? null : _pedir,
              icon: _aTrabalhar
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text('Sugerir descrição com IA'.tr),
            )
          else ...[
            Text('Sugestão por aprovar (os clientes ainda não a veem)'.tr,
                key: const Key('descricao_ia_pendente'),
                style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              key: const Key('campo_descricao_ia'),
              controller: _texto,
              maxLines: 4,
              minLines: 2,
              maxLength: 600,
              decoration: InputDecoration(
                labelText: 'Corrige à vontade'.tr,
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: AppColors.surface,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in kEtiquetasDieta)
                  FilterChip(
                    key: Key('etiqueta_ia_$t'),
                    label: Text(kEtiquetasDietaTexto[t] ?? t,
                        style: const TextStyle(fontSize: 13)),
                    selected: _etiquetas.contains(t),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _etiquetas.add(t);
                      } else {
                        _etiquetas.remove(t);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [
              FilledButton.icon(
                key: const Key('btn_aprovar_descricao_ia'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: _aTrabalhar ? null : _aprovar,
                icon: const Icon(Icons.check, size: 18),
                label: Text('Aprovar'.tr),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const Key('btn_rejeitar_descricao_ia'),
                onPressed: _aTrabalhar ? null : _rejeitar,
                child: Text('Deitar fora'.tr),
              ),
            ]),
          ],
          if (_mensagem != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_mensagem!,
                  key: const Key('descricao_ia_mensagem'), style: theme.textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}
