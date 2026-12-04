import 'dart:async';

/// Missão app-leve-sem-fechar (03/12/2026), Bloco 2.
///
/// PORQUÊ: cada foto que não carregava ia sozinha ao servidor
/// (`log_client_crash`). Com as fotos do Continente bloqueadas (403), uma só
/// cliente gerou 665 linhas em 3 dias, até 44 por minuto — centenas de pedidos
/// de rede por sessão, a gastar bateria e dados dela e a encher a tabela.
///
/// Agora os erros de carregar imagem juntam-se por domínio e sai no máximo UM
/// resumo por domínio a cada [intervalo] (quantas falharam, códigos, exemplo).
/// O primeiro erro de um domínio sai logo (para o painel o ver cedo); os
/// seguintes acumulam e saem juntos quando a janela fecha.
class FotosFalhadas {
  FotosFalhadas({
    required this.enviar,
    DateTime Function()? agora,
    this.intervalo = const Duration(minutes: 10),
  }) : _agora = agora ?? DateTime.now;

  /// Recebe o domínio e o resumo, e manda-o ao servidor.
  final void Function(String dominio, Map<String, dynamic> resumo) enviar;
  final DateTime Function() _agora;
  final Duration intervalo;

  final Map<String, _Balde> _baldes = {};
  final Map<String, DateTime> _ultimoEnvio = {};
  final Map<String, Timer> _relogios = {};

  static final RegExp _codigo =
      RegExp(r'[Ss]tatus[Cc]ode:?\s*(\d{3})');
  static final RegExp _url = RegExp(r'https?://[^\s,)\]]+');

  /// Se [erro] é uma foto que não carregou, devolve o domínio, o código HTTP
  /// (ou `null`) e o endereço. Senão `null`.
  ///
  /// Cobre o `NetworkImage` do Flutter ("HTTP request failed, statusCode:
  /// 403, https://…") e o `CachedNetworkImage` ("HttpException: Invalid
  /// statusCode: 403, uri = https://…").
  static ({String dominio, String? codigo, String url})? fotoFalhada(
      Object erro) {
    final texto = erro.toString();
    final ehFoto = texto.contains('HTTP request failed') ||
        texto.contains('Invalid statusCode') ||
        texto.contains('NetworkImageLoadException') ||
        texto.contains('Invalid image data');
    if (!ehFoto) return null;
    final url = _url.firstMatch(texto)?.group(0) ?? '';
    final dominio = Uri.tryParse(url)?.host ?? '';
    return (
      dominio: dominio.isEmpty ? 'desconhecido' : dominio,
      codigo: _codigo.firstMatch(texto)?.group(1),
      url: url,
    );
  }

  /// Regista [erro]. Devolve `true` se era uma foto (e por isso já foi
  /// tratada aqui); `false` para o chamador seguir o caminho normal.
  bool registar(Object erro) {
    final foto = fotoFalhada(erro);
    if (foto == null) return false;
    final balde = _baldes.putIfAbsent(foto.dominio, () => _Balde());
    balde.total++;
    final codigo = foto.codigo ?? 'sem codigo';
    balde.codigos[codigo] = (balde.codigos[codigo] ?? 0) + 1;
    balde.exemplo ??= foto.url;
    balde.desde ??= _agora();

    final ultimo = _ultimoEnvio[foto.dominio];
    if (ultimo == null || _agora().difference(ultimo) >= intervalo) {
      _despejar(foto.dominio);
    } else {
      _relogios[foto.dominio] ??=
          Timer(intervalo - _agora().difference(ultimo), () {
        _relogios.remove(foto.dominio);
        _despejar(foto.dominio);
      });
    }
    return true;
  }

  void _despejar(String dominio) {
    final balde = _baldes.remove(dominio);
    if (balde == null || balde.total == 0) return;
    _ultimoEnvio[dominio] = _agora();
    enviar(dominio, {
      'dominio': dominio,
      'falhadas': balde.total,
      'codigos': balde.codigos,
      'exemplo': balde.exemplo,
      'desde': balde.desde?.toUtc().toIso8601String(),
      'ate': _agora().toUtc().toIso8601String(),
    });
  }

  /// Só para testes: quantos erros esperam pela janela seguinte.
  int pendentes(String dominio) => _baldes[dominio]?.total ?? 0;

  void dispose() {
    for (final t in _relogios.values) {
      t.cancel();
    }
    _relogios.clear();
  }
}

class _Balde {
  int total = 0;
  final Map<String, int> codigos = {};
  String? exemplo;
  DateTime? desde;
}
