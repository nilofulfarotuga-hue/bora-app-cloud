import 'package:flutter/painting.dart';

/// Limite da memória das fotos (03/12/2026, missão app-leve-sem-fechar,
/// Bloco 4).
///
/// PORQUÊ: por defeito o Flutter guarda até 1000 fotos descodificadas e
/// 100 MB. Num Android com 3 GB (Galaxy A20e da Isabel) o sistema mata a app
/// bem antes disso quando ela rola uma loja grande. Abaixo de 4 GB de RAM (ou
/// telemóvel marcado "pouca RAM" pelo Android) o limite desce para 60 MB e
/// 150 fotos; acima fica 100 MB e 300 fotos. Uma foto que saia da memória
/// volta do disco (CachedNetworkImage), sem nova descarga.
class MemoriaFotos {
  MemoriaFotos._();

  static const int mbFraco = 60;
  static const int fotosFraco = 150;
  static const int mbNormal = 100;
  static const int fotosNormal = 300;

  /// ([bytes], [fotos]) para um telemóvel com [ramTotalMb] (null = não se
  /// sabe, ex. iPhone e web) e o sinal "pouca RAM" do Android.
  static ({int bytes, int fotos}) limites(int? ramTotalMb,
      {bool poucaRam = false}) {
    final fraco = poucaRam || (ramTotalMb != null && ramTotalMb < 4096);
    return fraco
        ? (bytes: mbFraco << 20, fotos: fotosFraco)
        : (bytes: mbNormal << 20, fotos: fotosNormal);
  }

  /// Aplica a partir do diagnóstico do aparelho (`ram_total_mb`,
  /// `low_ram_device`, vindos da ponte nativa no Android).
  static void aplicar(Map<String, String> diagnostico) {
    final l = limites(
      int.tryParse(diagnostico['ram_total_mb'] ?? ''),
      poucaRam: diagnostico['low_ram_device'] == 'true',
    );
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = l.bytes;
    cache.maximumSize = l.fotos;
  }
}
