import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/assistente_parceiro_model.dart';
import '../../services/assistente_parceiro_service.dart';
import '../../services/interruptores_app.dart';

/// nota-90 B23 (06/12/2026) — Assistente do parceiro (PT-PT).
///
/// O dono pergunta em linguagem simples e recebe a resposta com os números da
/// própria loja (semana passada, a mesma do relatório semanal de segunda, e a
/// semana em curso). Só leitura. Por baixo da resposta ficam sempre os
/// números usados, para o parceiro confirmar.
class AssistenteParceiroScreen extends StatefulWidget {
  const AssistenteParceiroScreen({
    super.key,
    required this.restaurantId,
    this.service,
  });

  final String restaurantId;
  final AssistenteParceiroService? service;

  @override
  State<AssistenteParceiroScreen> createState() => _AssistenteParceiroScreenState();
}

class _AssistenteParceiroScreenState extends State<AssistenteParceiroScreen> {
  late final AssistenteParceiroService _servico =
      widget.service ?? AssistenteParceiroService();
  final _campo = TextEditingController();
  bool _aPensar = false;
  String? _pergunta;
  int? _indice;
  RespostaAssistente? _resposta;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _perguntar(String texto, {int? indice}) async {
    if (_aPensar || texto.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _aPensar = true;
      _pergunta = texto.trim();
      _indice = indice;
      _resposta = null;
    });
    final r = await _servico.perguntar(widget.restaurantId, texto);
    if (!mounted) return;
    setState(() {
      _aPensar = false;
      _resposta = r;
    });
    if (indice == null) _campo.clear();
  }

  @override
  Widget build(BuildContext context) {
    final perguntas = perguntasRapidasAssistente;
    return Scaffold(
      appBar: AppBar(title: Text('Assistente da loja'.tr)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Pergunta sobre a tua loja. Respondo com os teus números da semana passada e desta semana.'.tr,
                    style: TextStyle(fontSize: 16, color: context.tema.textoSecundario),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < perguntas.length; i++)
                        ActionChip(
                          key: Key('assistente_pergunta_$i'),
                          label: Text(perguntas[i]),
                          onPressed: _aPensar
                              ? null
                              : () => _perguntar(perguntas[i], indice: i),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_pergunta != null)
                    Text(_pergunta!,
                        key: const Key('assistente_pergunta_feita'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  if (_aPensar)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_resposta != null) _respostaCartao(_resposta!),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('assistente_campo'),
                      controller: _campo,
                      maxLength: 300,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (t) => _perguntar(t),
                      decoration: InputDecoration(
                        hintText: 'Escreve a tua pergunta'.tr,
                        counterText: '',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('assistente_enviar'),
                    tooltip: 'Perguntar'.tr,
                    color: context.tema.marcaTexto,
                    icon: const Icon(Icons.send),
                    onPressed: _aPensar ? null : () => _perguntar(_campo.text),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _respostaCartao(RespostaAssistente r) {
    final linhas = r.factos?.linhasPara(_indice) ?? const <String>[];
    return Card(
      key: const Key('assistente_resposta'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (r.resposta != null)
              Text(r.resposta!,
                  key: const Key('assistente_resposta_texto'),
                  style: const TextStyle(fontSize: 16, height: 1.35)),
            if (r.aviso != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(r.aviso!,
                    key: const Key('assistente_aviso'),
                    style: TextStyle(fontSize: 14, color: context.tema.textoSecundario)),
              ),
            if (linhas.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Os números da tua loja'.tr,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              for (final l in linhas)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $l', style: const TextStyle(fontSize: 15)),
                ),
            ],
            if (r.resposta != null) ...[
              const SizedBox(height: 8),
              Text(
                'Resposta escrita por IA com os números acima. Pode errar: confirma no extrato.'.tr,
                style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
              ),
            ],
            if (r.racao > 0)
              Text('{0} de {1} perguntas hoje'.trArgs([r.usadas, r.racao]),
                  style: TextStyle(fontSize: 12, color: context.tema.textoSecundario)),
          ],
        ),
      ),
    );
  }
}

/// Cartão de entrada no painel do parceiro (separador do fecho semanal). Só
/// aparece com o interruptor `feature_assistente_parceiro_ia` ligado.
class AssistenteParceiroCartao extends StatefulWidget {
  const AssistenteParceiroCartao({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<AssistenteParceiroCartao> createState() => _AssistenteParceiroCartaoState();
}

class _AssistenteParceiroCartaoState extends State<AssistenteParceiroCartao> {
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.assistenteParceiroIa);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.assistenteParceiroIa)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Card(
      key: const Key('assistente_parceiro_cartao'),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(Icons.auto_awesome, color: context.tema.marcaTexto),
        title: Text('Pergunta ao assistente'.tr,
            style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('"Como correu a semana?" · "Que prato devo pôr em promoção?"'.tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AssistenteParceiroScreen(restaurantId: widget.restaurantId),
          ),
        ),
      ),
    );
  }
}
