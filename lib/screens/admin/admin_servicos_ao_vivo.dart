import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmap;
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../models/casa_models.dart' show casaEuro;
import 'admin_casa_screen.dart';

/// SERVIÇOS AO VIVO no mapa do painel (Danilo, 23/12/2026): Casa, Limpeza e
/// Lavagem a decorrer, com a última posição do profissional. Os dados vêm de
/// `admin_live_servicos`; a posição só existe entre "A caminho" e o fim.

const String kLegendaServicosAoVivo =
    'Amarelo = casa do cliente (serviço) · Ciano = profissional do serviço';

/// Posição mais velha do que isto diz-se, mas não conta como "agora".
const Duration kServicoPosicaoRecente = Duration(minutes: 5);

/// Até esta distância da morada considera-se que está na casa (erro do GPS).
const int kServicoNaCasaMetros = 150;

const Map<String, String> _estados = {
  'procura': 'Procurando profissional',
  'orcamentos': 'Esperando orçamentos',
  'scheduled': 'Procurando profissional',
  'aceite': 'Aceito, ainda não saiu',
  'accepted': 'Aceito, ainda não saiu',
  'a_caminho': 'A caminho',
  'on_the_way': 'A caminho',
  'chegou': 'Chegou, ainda não iniciou',
  'picked_up': 'Pegou o carro',
  'em_curso': 'Trabalhando',
  'in_progress': 'Trabalhando',
  'delivering': 'Devolvendo o carro',
};

String servicoEstadoTexto(Object? estado) => _estados['$estado'] ?? '$estado';

DateTime? _hora(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// "agora", "há 12 min", "há 2 h 05 min".
String servicoHaQuanto(DateTime quando, DateTime agora) {
  final m = agora.difference(quando).inMinutes;
  if (m < 1) return 'agora';
  if (m < 60) return 'há $m min';
  return 'há ${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
}

/// A resposta à pergunta "ele ainda está lá?".
String servicoOndeEsta(Map<String, dynamic> s, DateTime agora) {
  if (s['a_decorrer'] != true) return 'Localização só a partir de "A caminho"';
  final em = _hora(s['pro_posicao_em']);
  if (em == null || s['pro_lat'] == null) {
    return 'Sem localização (não autorizou, GPS desligado ou app antiga)';
  }
  final m = (s['distancia_m'] as num?)?.round();
  final onde = m == null
      ? 'Posição recebida'
      : m <= kServicoNaCasaMetros
          ? 'Na casa do cliente'
          : m < 1000
              ? 'A $m m da casa'
              : 'A ${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km da casa';
  final quando = servicoHaQuanto(em, agora);
  return agora.difference(em) > kServicoPosicaoRecente
      ? 'Última posição $quando: ${onde.toLowerCase()}'
      : '$onde ($quando)';
}

/// Há quanto tempo está no estado atual, quando se sabe.
String? servicoDesde(Map<String, dynamic> s, DateTime agora) {
  final chave = switch ('${s['estado']}') {
    'aceite' || 'accepted' => 'aceite_em',
    'a_caminho' || 'on_the_way' => 'a_caminho_em',
    'chegou' || 'picked_up' => 'chegou_em',
    'em_curso' || 'in_progress' => 'comecou_em',
    _ => null,
  };
  final h = chave == null ? null : _hora(s[chave]);
  return h == null ? null : servicoHaQuanto(h, agora);
}

/// Pinos dos serviços: a casa e o profissional (uma vez por pessoa, mesmo com
/// vários trabalhos na mesma visita).
Set<gmap.Marker> servicosMarcadores(
  List<Map<String, dynamic>> servicos, {
  required DateTime agora,
}) {
  final pinos = <gmap.Marker>{};
  final pessoas = <String>{};
  for (final s in servicos) {
    final lat = (s['lat'] as num?)?.toDouble();
    final lng = (s['lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      pinos.add(gmap.Marker(
        markerId: gmap.MarkerId('servico_${s['id']}'),
        position: gmap.LatLng(lat, lng),
        icon: gmap.BitmapDescriptor.defaultMarkerWithHue(
            gmap.BitmapDescriptor.hueYellow),
        infoWindow: gmap.InfoWindow(
          title: '${s['servico']} · ${s['cliente_nome'] ?? 'Cliente'}',
          snippet: servicoEstadoTexto(s['estado']),
        ),
      ));
    }
    final pLat = (s['pro_lat'] as num?)?.toDouble();
    final pLng = (s['pro_lng'] as num?)?.toDouble();
    if (pLat != null && pLng != null && pessoas.add('${s['pro_user_id']}')) {
      pinos.add(gmap.Marker(
        markerId: gmap.MarkerId('profissional_${s['pro_user_id']}'),
        position: gmap.LatLng(pLat, pLng),
        icon: gmap.BitmapDescriptor.defaultMarkerWithHue(
            gmap.BitmapDescriptor.hueCyan),
        infoWindow: gmap.InfoWindow(
          title: '${s['pro_nome'] ?? 'Profissional'}',
          snippet: servicoOndeEsta(s, agora),
        ),
      ));
    }
  }
  return pinos;
}

/// A lista dos serviços por baixo do mapa.
class ServicosAoVivoLista extends StatelessWidget {
  const ServicosAoVivoLista({
    super.key,
    required this.servicos,
    required this.agora,
    this.onVerNoMapa,
  });

  final List<Map<String, dynamic>> servicos;
  final DateTime agora;
  final void Function(Map<String, dynamic> servico)? onVerNoMapa;

  static const _icones = {
    'casa': Icons.handyman,
    'limpeza': Icons.cleaning_services,
    'lavagem': Icons.local_car_wash,
  };

  Future<void> _ligar(String numero) =>
      launchUrl(Uri.parse('tel:${numero.replaceAll(' ', '')}'));

  @override
  Widget build(BuildContext context) {
    if (servicos.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(Spacing.lg),
        child: Text('Nenhum serviço de casa, limpeza ou lavagem agora nem nas próximas 24 horas.'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(Spacing.md),
      itemCount: servicos.length,
      separatorBuilder: (_, __) => const Divider(height: Spacing.lg),
      itemBuilder: (context, i) {
        final s = servicos[i];
        final desde = servicoDesde(s, agora);
        final marcado = _hora(s['scheduled_at'])?.toLocal();
        final telPro = '${s['pro_telefone'] ?? ''}';
        final telCli = '${s['cliente_telefone'] ?? ''}';
        const fino = TextStyle(fontSize: 13, color: AppColors.textSecondary);
        return Column(
          key: Key('servico_vivo_${s['id']}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(_icones[s['categoria']] ?? Icons.work,
                  color: AppColors.primary),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                    '${s['servico']} · ${casaEuro((s['total_cents'] as num? ?? 0).toInt())}'
                    '${s['payment_method'] == 'cash' ? ' em dinheiro' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
            Text('${servicoEstadoTexto(s['estado'])}${desde == null ? '' : ' $desde'}'
                '${marcado == null ? '' : ' · marcado para ${marcado.day.toString().padLeft(2, '0')}/${marcado.month.toString().padLeft(2, '0')} às ${marcado.hour.toString().padLeft(2, '0')}:${marcado.minute.toString().padLeft(2, '0')}'}'),
            if (s['pro_nome'] != null) ...[
              Text('Profissional: ${s['pro_nome']}', style: fino),
              Text(servicoOndeEsta(s, agora), style: fino),
            ],
            Text('Cliente: ${s['cliente_nome'] ?? '—'} · ${s['morada'] ?? ''}',
                style: fino),
            Wrap(spacing: Spacing.sm, children: [
              if (onVerNoMapa != null &&
                  (s['pro_lat'] != null || s['lat'] != null))
                TextButton.icon(
                    onPressed: () => onVerNoMapa!(s),
                    icon: const Icon(Icons.map, size: 18),
                    label: const Text('Ver no mapa')),
              if (telPro.isNotEmpty)
                TextButton.icon(
                    onPressed: () => _ligar(telPro),
                    icon: const Icon(Icons.call, size: 18),
                    label: const Text('Profissional')),
              if (telCli.isNotEmpty)
                TextButton.icon(
                    onPressed: () => _ligar(telCli),
                    icon: const Icon(Icons.call, size: 18),
                    label: const Text('Cliente')),
              if (s['categoria'] == 'casa')
                TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) =>
                                AdminCasaScreen(pedidoId: '${s['id']}'))),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Abrir pedido')),
            ]),
          ],
        );
      },
    );
  }
}
