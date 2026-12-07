// nota-90 B34 (06/12/2026) — "Qualquer prato da Guarda".
//
// O Amigo Bora manda a ação `pedir_prato_cidade` quando o cliente quer um prato
// que nenhuma loja do Bora tem: o destino traz o prato, o restaurante da cidade
// que o faz, a morada, as coordenadas e o preço aproximado (cêntimos), no
// formato "prato|restaurante|morada|lat|lng|cêntimos" (igual ao servidor,
// supabase/functions/client-assistant/prato_cidade.ts). A app abre o Favor já
// preenchido; o estafeta vai buscar e paga ao balcão; se o preço real passar
// do combinado, pede aprovação ao cliente (aprovação do Favor que já existe).

/// Tipo da ação do Amigo.
const String kAcaoPedirPratoCidade = 'pedir_prato_cidade';

class PratoCidadeDestino {
  const PratoCidadeDestino({
    required this.prato,
    required this.restaurante,
    required this.morada,
    required this.lat,
    required this.lng,
    required this.cents,
  });

  final String prato;
  final String restaurante;
  final String morada;
  final double? lat;
  final double? lng;

  /// Preço aproximado em cêntimos (0 = sem estimativa).
  final int cents;

  /// O que vai no "Local do favor": nome e morada.
  String get local => morada.isEmpty ? restaurante : '$restaurante, $morada';
}

/// Lê o destino de `pedir_prato_cidade`. Nulo sem prato ou sem restaurante.
PratoCidadeDestino? lerDestinoPratoCidade(String? destino) {
  final p = (destino ?? '').split('|');
  if (p.length < 6) return null;
  final prato = p[0].trim();
  final restaurante = p[1].trim();
  if (prato.isEmpty || restaurante.isEmpty) return null;
  double? n(String s) => s.trim().isEmpty ? null : double.tryParse(s.trim());
  final cents = int.tryParse(p[5].trim()) ?? 0;
  final lat = n(p[3]);
  final lng = n(p[4]);
  return PratoCidadeDestino(
    prato: prato,
    restaurante: restaurante,
    morada: p[2].trim(),
    lat: lat != null && lng != null ? lat : null,
    lng: lat != null && lng != null ? lng : null,
    cents: cents > 0 ? cents : 0,
  );
}
