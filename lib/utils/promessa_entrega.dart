import '../l10n/tr.dart';

/// TEMPOS JUSTOS (nota-90 · B15, 05/12/2026) — a regra da promessa de entrega,
/// pura (sem rede, sem relógio escondido).
///
/// A promessa que o cliente vê vem SEMPRE do servidor (`promessas_entrega` e
/// `promessa_do_pedido`): é a função SQL `_promessa_entrega_calcular` que manda.
/// Este ficheiro é o espelho dessa regra em Dart, com os MESMOS casos de teste
/// da prova SQL (`docs/propostas/nota-90-2026-12-05/b15/prova_b15.sql`), e serve
/// para o painel admin mostrar "com esta referência a loja passaria a prometer
/// X–Y" antes de gravar, e para escrever o texto do intervalo de uma só maneira.
class PromessaEntrega {
  const PromessaEntrega(this.deMin, this.ateMin, {this.fonte = ''});

  /// Início do intervalo, em minutos (mediana arredondada a 5).
  final int deMin;

  /// Fim do intervalo, em minutos (percentil 80 arredondado a 5).
  final int ateMin;

  /// De onde veio: `dia_faixa`, `faixa`, `loja`, `referencia_loja`,
  /// `referencia_tipo` ou `omissao`.
  final String fonte;

  @override
  bool operator ==(Object other) =>
      other is PromessaEntrega && other.deMin == deMin && other.ateMin == ateMin && other.fonte == fonte;

  @override
  int get hashCode => Object.hash(deMin, ateMin, fonte);

  @override
  String toString() => '$deMin-$ateMin $fonte';
}

/// As cinco faixas do dia, pela hora de Lisboa (0–23).
/// manhã 06–12 · almoço 12–15 · tarde 15–19 · jantar 19–22 · noite 22–06.
String faixaDoDia(int hora) {
  if (hora >= 6 && hora <= 11) return 'manha';
  if (hora >= 12 && hora <= 14) return 'almoco';
  if (hora >= 15 && hora <= 18) return 'tarde';
  if (hora >= 19 && hora <= 21) return 'jantar';
  return 'noite';
}

/// Arredonda ao múltiplo de 5 mais próximo (32,4 → 30; 32,5 → 35).
int arredondaA5(num minutos) => ((minutos / 5) + 0.5).floor() * 5;

/// A promessa "de–até" de uma loja.
///
/// - Com dados da loja ([semEstradaMediana] e [semEstradaP80], já escolhidos
///   pela ordem dia+faixa → faixa → loja inteira e só com o mínimo de
///   entregas): de = arredonda5(mediana + estrada + carga), até =
///   arredonda5(P80 + estrada + carga).
/// - Sem dados: a referência pública ([referenciaDe]–[referenciaAte]) mais a
///   carga.
/// - Sem nada: a conta de sempre da app (estrada + 8 min, janela de 10).
/// - Mínimos: nunca abaixo da referência; cadeia ([cadeia]) ao sábado e
///   domingo ([diaSemana] 6 ou 7), almoço e jantar, nunca abaixo de
///   [cadeiaFdsDe]–[cadeiaFdsAte]; o fim fica sempre 10 min depois do início.
PromessaEntrega calcularPromessa({
  double? semEstradaMediana,
  double? semEstradaP80,
  String fonteDados = 'loja',
  double? estradaMin,
  double cargaMin = 0,
  int? referenciaDe,
  int? referenciaAte,
  bool referenciaDaLoja = false,
  bool cadeia = false,
  required int diaSemana,
  required String faixa,
  int cadeiaFdsDe = 40,
  int cadeiaFdsAte = 50,
}) {
  int de;
  int ate;
  String fonte;
  final temReferencia = referenciaDe != null && referenciaAte != null;
  if (semEstradaMediana != null && semEstradaP80 != null) {
    fonte = fonteDados;
    de = arredondaA5(semEstradaMediana + (estradaMin ?? 0) + cargaMin);
    ate = arredondaA5(semEstradaP80 + (estradaMin ?? 0) + cargaMin);
  } else if (temReferencia) {
    fonte = referenciaDaLoja ? 'referencia_loja' : 'referencia_tipo';
    de = arredondaA5(referenciaDe + cargaMin);
    ate = arredondaA5(referenciaAte + cargaMin);
  } else {
    fonte = 'omissao';
    final base = (((estradaMin ?? 10) + 8 + cargaMin) / 5).floor() * 5;
    de = base < 10 ? 10 : base;
    ate = de + 10;
  }

  var minDe = temReferencia ? referenciaDe : 0;
  var minAte = temReferencia ? referenciaAte : 0;
  final fimDeSemana = diaSemana == 6 || diaSemana == 7;
  if (cadeia && fimDeSemana && (faixa == 'almoco' || faixa == 'jantar')) {
    if (cadeiaFdsDe > minDe) minDe = cadeiaFdsDe;
    if (cadeiaFdsAte > minAte) minAte = cadeiaFdsAte;
  }
  if (de < minDe) de = minDe;
  if (de < 10) de = 10;
  if (ate < minAte) ate = minAte;
  if (ate < de + 10) ate = de + 10;
  return PromessaEntrega(de, ate, fonte: fonte);
}

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// O texto do intervalo que o cliente lê antes de pedir (página da loja,
/// carrinho, checkout): "35–45 min · até às 13:10". A hora é o fim do
/// intervalo contado a partir de [agora].
String textoPromessa(int deMin, int ateMin, DateTime agora) => '{0}–{1} min · até às {2}'
    .trArgs([deMin, ateMin, _hhmm(agora.add(Duration(minutes: ateMin)))]);

/// O texto da promessa JÁ GRAVADA num pedido (acompanhamento):
/// "Chega entre as 13:00 e as 13:10".
String textoPromessaDoPedido(DateTime de, DateTime ate) =>
    'Chega entre as {0} e as {1}'.trArgs([_hhmm(de.toLocal()), _hhmm(ate.toLocal())]);

/// "1,00 €" a partir de tokens (1 token = 0,005 €).
String eurosDosTokens(int tokens) => '${(tokens * 0.005).toStringAsFixed(2).replaceAll('.', ',')} €';
