import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/recibo_cliente_service.dart';
import 'como_passar_recibo.dart';

/// "Passa o recibo verde ao cliente" — depois de cada serviço concluído de Casa e manutenção,
/// Limpeza ou Lavagem (modelo intermediário, Danilo 20/12/2026). Mostra, por serviço, o nome do
/// cliente, o NIF (ou consumidor final), o valor TOTAL e a descrição, e um botão para anexar o PDF.
/// Nada à vista quando não há serviços por tratar ou o servidor ainda não tem as funções.
class PassaReciboAoCliente extends StatefulWidget {
  const PassaReciboAoCliente({super.key, this.carregar});

  /// Para os testes.
  final Future<List<ReciboClientePendente>> Function()? carregar;

  @override
  State<PassaReciboAoCliente> createState() => _PassaReciboAoClienteState();
}

class _PassaReciboAoClienteState extends State<PassaReciboAoCliente> {
  List<ReciboClientePendente> _lista = const [];
  String? _aEnviar;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final l = await (widget.carregar ?? ReciboClienteService.pendentes)();
    if (mounted) setState(() => _lista = l);
  }

  Future<void> _anexar(ReciboClientePendente s) async {
    setState(() => _erro = null);
    try {
      final r = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ReciboClienteService.extensoes,
        withData: true,
      );
      final f = (r == null || r.files.isEmpty) ? null : r.files.first;
      if (f == null) return;
      if (f.bytes == null) {
        setState(() => _erro = 'Não foi possível ler o ficheiro. Tenta outra vez.'.tr);
        return;
      }
      setState(() => _aEnviar = s.bookingId);
      await ReciboClienteService.anexar(
          servico: s, bytes: f.bytes!, nomeFicheiro: f.name);
      if (!mounted) return;
      setState(() {
        _lista = _lista.where((x) => x.bookingId != s.bookingId).toList();
        _aEnviar = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _aEnviar = null;
          _erro = ReciboClienteService.mensagemDoErro(e).tr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_lista.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('passa_recibo_ao_cliente'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Passa o recibo verde ao cliente'.tr,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          Text(
              'Tu prestas o serviço, por isso és tu que passas o recibo ao cliente, pelo valor total. O Bora só fica com a comissão.'
                  .tr,
              style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 8),
          for (final s in _lista)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${s.clienteNome} · ${s.textoValor.tr}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${s.textoNif.tr} · ${s.descricao}',
                            style: const TextStyle(fontSize: 12.5)),
                        if (s.textoPrazo != null)
                          Text(
                            (s.atrasado(DateTime.now())
                                    ? 'Prazo passou a {0}: passa-o hoje.'
                                    : 'Passa até {0}.')
                                .trArgs([s.textoPrazo!]),
                            key: Key('prazo_${s.bookingId}'),
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: s.atrasado(DateTime.now())
                                    ? Theme.of(context).colorScheme.error
                                    : const Color(0xFFB45309)),
                          ),
                        if (s.valorPorConfirmar)
                          Text('A equipa vai confirmar o valor deste recibo. Espera pela mensagem.'.tr,
                              key: Key('valor_por_confirmar_${s.bookingId}'),
                              style: const TextStyle(fontSize: 12.5))
                        else
                          TextButton(
                            key: Key('como_passo_${s.bookingId}'),
                            style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 32),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                            onPressed: () => ComoPassarRecibo.mostrar(context, s),
                            child: Text('Como passo?'.tr),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _aEnviar == s.bookingId
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : OutlinedButton(
                          key: Key('anexar_recibo_${s.bookingId}'),
                          onPressed: _aEnviar == null && !s.valorPorConfirmar ? () => _anexar(s) : null,
                          child: Text('Anexar recibo'.tr),
                        ),
                ],
              ),
            ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_erro!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}
