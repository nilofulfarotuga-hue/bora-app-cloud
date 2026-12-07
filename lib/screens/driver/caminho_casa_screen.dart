import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../config/maps_config.dart';
import '../../l10n/tr.dart';
import '../../services/caminho_casa_service.dart';
import '../../services/interruptores_app.dart';
import '../../services/place_autocomplete_service.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Procura as coordenadas de um destino escrito à mão. Nos testes entra uma falsa.
typedef ProcurarDestinoCaminhoCasa = Future<DestinoCaminhoCasa?> Function(String texto);

Future<DestinoCaminhoCasa?> _procurarNoMapa(String texto) async {
  final r = await createPlaceAutocompleteService(googleApiKey).geocodeTolerante(texto);
  if (r == null) return null;
  return DestinoCaminhoCasa(lat: r.coords.latitude, lng: r.coords.longitude, nome: texto.trim());
}

String _hora(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// nota-90 B25 (06/12/2026) — A caminho de casa.
///
/// O estafeta escreve para onde vai (casa ou outro sítio) e, durante o tempo do
/// modo (90 min por omissão), recebe PRIMEIRO os pedidos que o levam nesse
/// sentido. Os outros pedidos continuam a chegar como sempre: é uma preferência
/// do despacho, nunca um bloqueio. Duas vezes por dia (o servidor conta).
/// Interruptor `feature_caminho_casa` (nasce desligado).
class CaminhoCasaScreen extends StatefulWidget {
  const CaminhoCasaScreen({super.key, this.service, this.procurar});

  final CaminhoCasaService? service;
  final ProcurarDestinoCaminhoCasa? procurar;

  @override
  State<CaminhoCasaScreen> createState() => _CaminhoCasaScreenState();
}

class _CaminhoCasaScreenState extends State<CaminhoCasaScreen> {
  late final CaminhoCasaService _service = widget.service ?? CaminhoCasaService();
  final TextEditingController _campo = TextEditingController();
  EstadoCaminhoCasa? _estado;
  bool _aGuardar = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final e = await _service.estado();
    if (mounted) setState(() => _estado = e);
  }

  void _aviso(String t, {bool bom = false}) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      key: const Key('caminho_casa_aviso'),
      content: Text(t, style: const TextStyle(fontSize: 16)),
      backgroundColor: bom ? context.tema.marca : null,
    ));
  }

  Future<void> _ligar(DestinoCaminhoCasa? pronto) async {
    if (_aGuardar) return;
    setState(() => _aGuardar = true);
    var destino = pronto;
    if (destino == null) {
      final texto = _campo.text.trim();
      if (texto.length < 3) {
        setState(() => _aGuardar = false);
        _aviso('Escreve a morada para onde vais.'.tr);
        return;
      }
      try {
        destino = await (widget.procurar ?? _procurarNoMapa)(texto);
      } catch (_) {
        destino = null;
      }
      if (destino == null) {
        if (!mounted) return;
        setState(() => _aGuardar = false);
        _aviso('Não encontrámos esse destino. Escreve a morada de outra forma.'.tr);
        return;
      }
    }
    final r = await _service.marcar(destino);
    if (!mounted) return;
    setState(() => _aGuardar = false);
    _aviso(r.mensagem, bom: r.ok);
    if (r.ok) _campo.clear();
    await _carregar();
  }

  Future<void> _parar() async {
    if (_aGuardar) return;
    setState(() => _aGuardar = true);
    final r = await _service.parar();
    if (!mounted) return;
    setState(() => _aGuardar = false);
    _aviso(r.ok ? 'Desligado. Voltas a receber os pedidos pela ordem normal.'.tr : r.mensagem, bom: r.ok);
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'A caminho de casa'.tr),
      body: e == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                key: const Key('caminho_casa_lista'),
                padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(context).viewPadding.bottom),
                children: [
                  if (!e.ok)
                    _Texto('Não foi possível ler o teu estado agora. Tenta outra vez daqui a pouco.'.tr,
                        chave: 'caminho_casa_erro')
                  else if (!e.ligado)
                    _Texto('"A caminho de casa" está desligado neste momento.'.tr, chave: 'caminho_casa_desligado')
                  else ...[
                    Text(
                      'Marca para onde vais e recebes primeiro os pedidos nesse sentido. Os outros pedidos continuam a chegar como sempre.'
                          .tr,
                      style: const TextStyle(fontSize: 16, height: 1.35),
                    ),
                    const SizedBox(height: 16),
                    if (e.estaAtivo) _cartaoAtivo(e) else _cartaoMarcar(e),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _cartaoAtivo(EstadoCaminhoCasa e) {
    final ativo = e.ativo!;
    return Card(
      key: const Key('caminho_casa_ativo'),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.home_rounded, color: context.tema.marcaTexto, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(ativo.nome ?? 'O teu destino'.tr,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              e.validoAte != null
                  ? 'Ligado até às {0} (faltam {1} min).'.trArgs([_hora(e.validoAte!), e.faltamMin ?? 0])
                  : 'Ligado.'.tr,
              key: const Key('caminho_casa_ate'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton(
                key: const Key('caminho_casa_parar'),
                onPressed: _aGuardar ? null : _parar,
                child: Text('Parar'.tr, style: const TextStyle(fontSize: 17)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartaoMarcar(EstadoCaminhoCasa e) {
    final ultimo = e.ultimoDestino;
    final podeUsar = e.restamHoje > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          podeUsar
              ? 'Hoje ainda podes usar {0} de {1} vezes.'.trArgs([e.restamHoje, e.vezesDia])
              : 'Já usaste as {0} vezes de hoje. Amanhã há mais.'.trArgs([e.vezesDia]),
          key: const Key('caminho_casa_restam'),
          style: TextStyle(fontSize: 15, color: context.tema.textoSecundario),
        ),
        if (podeUsar) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('caminho_casa_campo'),
            controller: _campo,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _ligar(null),
            decoration: InputDecoration(
              labelText: 'Para onde vais?'.tr,
              hintText: 'Morada de casa ou outro sítio'.tr,
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const Key('caminho_casa_ligar'),
              style: FilledButton.styleFrom(
                backgroundColor: context.tema.acao,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _aGuardar ? null : () => _ligar(null),
              child: _aGuardar
                  ? SizedBox(
                      width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.tema.sobreAcao))
                  : Text('Ligar por {0} min'.trArgs([e.validadeMin]),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ),
          if (ultimo != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('caminho_casa_ultimo'),
              onPressed: _aGuardar ? null : () => _ligar(ultimo),
              icon: const Icon(Icons.history),
              label: Text('Usar o último destino: {0}'.trArgs([ultimo.nome ?? 'sem nome'.tr])),
            ),
          ],
        ],
      ],
    );
  }
}

class _Texto extends StatelessWidget {
  const _Texto(this.texto, {required this.chave});
  final String texto;
  final String chave;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
        child: Text(texto,
            key: Key(chave), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, height: 1.35)),
      );
}

/// Atalho no cartão do topo do ecrã do estafeta (ao lado de "Onde há mais
/// pedidos"). Some com `feature_caminho_casa` desligado.
class BotaoCaminhoCasa extends StatefulWidget {
  const BotaoCaminhoCasa({super.key});

  @override
  State<BotaoCaminhoCasa> createState() => _BotaoCaminhoCasaState();
}

class _BotaoCaminhoCasaState extends State<BotaoCaminhoCasa> {
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.caminhoCasa);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance.ligado(InterruptoresApp.caminhoCasa).then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return InkWell(
      key: const Key('btn_caminho_casa'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CaminhoCasaScreen())),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.home_outlined, color: context.tema.marcaTexto, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text('A caminho de casa'.tr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
