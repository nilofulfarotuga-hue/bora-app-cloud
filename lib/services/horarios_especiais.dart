/// HORÁRIOS ESPECIAIS E FERIADOS (nota-90 B21, 06/12/2026) — a lógica PURA.
///
/// O parceiro marca um dia FECHADO ou com HORÁRIO DIFERENTE (Natal, passagem
/// de ano, 27/11 Dia da Cidade da Guarda…). Os dias vivem em
/// `restaurants.business_hours -> special_dates`, o mesmo sítio que o
/// `is_partner_open`, as janelas do agendamento e o `RestaurantModel.isOpenNow`
/// já leem: aqui só se lê para MOSTRAR (aviso ao cliente, lista do parceiro,
/// sugestões de feriados). Nada disto muda os outros dias.
///
/// Tudo em datas de Lisboa (`paredeLisboa`), como o servidor.
library;

import '../l10n/tr.dart';
import '../models/restaurant_model.dart';
import '../utils/dias_uteis.dart' show domingoDePascoa;
import '../utils/hora_lisboa.dart';
import 'agendar_pedido.dart' show diaComData, diaComDataPt;

/// Um dia especial da loja.
class DiaEspecial {
  const DiaEspecial({required this.data, required this.horas, this.nome});

  /// O dia de calendário (UTC à meia-noite; só se lê ano/mês/dia).
  final DateTime data;
  final DayHours horas;

  /// "Natal", "Passagem de ano"… (opcional).
  final String? nome;

  bool get fechado => horas.closed;

  /// 'AAAA-MM-DD', a chave de `special_dates`.
  String get chave => chaveDia(data);

  @override
  bool operator ==(Object other) =>
      other is DiaEspecial &&
      other.data == data &&
      other.horas == horas &&
      other.nome == nome;

  @override
  int get hashCode => Object.hash(data, horas, nome);
}

String _dois(int n) => n.toString().padLeft(2, '0');

/// 'AAAA-MM-DD' de um dia de calendário.
String chaveDia(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_dois(d.month)}-${_dois(d.day)}';

DateTime _soDia(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Os dias especiais de [horas] de hoje (Lisboa, visto de [agora]) até
/// [dias] à frente, por ordem de data.
List<DiaEspecial> diasEspeciaisDesde(
  BusinessHours horas,
  DateTime agora, {
  int dias = 400,
}) {
  final hoje = _soDia(paredeLisboa(agora));
  final ate = hoje.add(Duration(days: dias));
  final out = <DiaEspecial>[];
  horas.specialDates.forEach((chave, h) {
    final d = DateTime.tryParse(chave);
    if (d == null) return;
    final dia = _soDia(d);
    if (dia.isBefore(hoje) || dia.isAfter(ate)) return;
    out.add(DiaEspecial(
        data: dia, horas: h, nome: horas.nomesDiasEspeciais[chave]));
  });
  out.sort((a, b) => a.data.compareTo(b.data));
  return out;
}

/// O primeiro dia especial de hoje até [dias] à frente (null se não há).
DiaEspecial? proximoDiaEspecial(
  BusinessHours horas,
  DateTime agora, {
  int dias = 7,
}) {
  final lista = diasEspeciaisDesde(horas, agora, dias: dias);
  return lista.isEmpty ? null : lista.first;
}

/// "10h00".
String _horaBonita(String hhmm) => hhmm.replaceFirst(':', 'h');

/// A frase do cliente (PT-PT, traduzível):
/// "Fechada hoje (Natal)", "Fechada amanhã", "Fechada qui 25/12 (Natal)",
/// "Horário especial qua 31/12: 10h00–16h00 (Passagem de ano)".
String textoDiaEspecialCliente(DiaEspecial d, DateTime agora) {
  final hoje = _soDia(paredeLisboa(agora));
  final diff = d.data.difference(hoje).inDays;
  final quando = diff == 0
      ? 'hoje'.tr
      : diff == 1
          ? 'amanhã'.tr
          : diaComData(d.data);
  final nome = (d.nome == null || d.nome!.isEmpty) ? '' : ' (${d.nome!.tr})';
  if (d.fechado) return 'Fechada {0}{1}'.trArgs([quando, nome]);
  return 'Horário especial {0}: {1}–{2}{3}'.trArgs(
      [quando, _horaBonita(d.horas.open), _horaBonita(d.horas.close), nome]);
}

/// A mesma informação para o painel admin (PT-BR, sem tradução):
/// "ter 25/12 · Fechado" ou "qua 31/12 · 10h00–16h00".
String textoDiaEspecialPainel(DiaEspecial d) {
  final horas = d.fechado
      ? 'Fechado'
      : '${_horaBonita(d.horas.open)}–${_horaBonita(d.horas.close)}';
  return '${diaComDataPt(d.data)} · $horas';
}

/// Um feriado ou dia de festa que se sugere ao parceiro.
class FeriadoSugerido {
  const FeriadoSugerido(this.data, this.nome);
  final DateTime data;
  final String nome;
}

/// As datas que se sugerem ao parceiro, de hoje até um ano à frente, por
/// ordem: feriados nacionais (Código do Trabalho, art. 234.º), véspera de
/// Natal, passagem de ano e o feriado municipal da Guarda (27 de novembro,
/// Dia da Cidade).
List<FeriadoSugerido> feriadosSugeridos(DateTime agora) {
  final hoje = _soDia(paredeLisboa(agora));
  final out = <FeriadoSugerido>[];
  for (final ano in [hoje.year, hoje.year + 1]) {
    final p = domingoDePascoa(ano);
    final pascoa = DateTime.utc(p.year, p.month, p.day);
    final lista = <FeriadoSugerido>[
      FeriadoSugerido(DateTime.utc(ano, 1, 1), 'Ano Novo'),
      FeriadoSugerido(pascoa.subtract(const Duration(days: 2)), 'Sexta-feira Santa'),
      FeriadoSugerido(pascoa, 'Páscoa'),
      FeriadoSugerido(DateTime.utc(ano, 4, 25), 'Dia da Liberdade'),
      FeriadoSugerido(DateTime.utc(ano, 5, 1), 'Dia do Trabalhador'),
      FeriadoSugerido(pascoa.add(const Duration(days: 60)), 'Corpo de Deus'),
      FeriadoSugerido(DateTime.utc(ano, 6, 10), 'Dia de Portugal'),
      FeriadoSugerido(DateTime.utc(ano, 8, 15), 'Assunção de Nossa Senhora'),
      FeriadoSugerido(DateTime.utc(ano, 10, 5), 'Implantação da República'),
      FeriadoSugerido(DateTime.utc(ano, 11, 1), 'Todos os Santos'),
      FeriadoSugerido(DateTime.utc(ano, 11, 27), 'Dia da Cidade da Guarda'),
      FeriadoSugerido(DateTime.utc(ano, 12, 1), 'Restauração da Independência'),
      FeriadoSugerido(DateTime.utc(ano, 12, 8), 'Imaculada Conceição'),
      FeriadoSugerido(DateTime.utc(ano, 12, 24), 'Véspera de Natal'),
      FeriadoSugerido(DateTime.utc(ano, 12, 25), 'Natal'),
      FeriadoSugerido(DateTime.utc(ano, 12, 31), 'Passagem de ano'),
    ];
    final limite = hoje.add(const Duration(days: 365));
    out.addAll(lista.where((f) => !f.data.isBefore(hoje) && f.data.isBefore(limite)));
  }
  out.sort((a, b) => a.data.compareTo(b.data));
  return out;
}

/// Erro (PT-PT) de um horário especial, ou null se está bem.
String? erroHorarioEspecial({
  required bool fechado,
  String? abre,
  String? fecha,
}) {
  if (fechado) return null;
  final re = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$');
  if (abre == null || fecha == null || !re.hasMatch(abre) || !re.hasMatch(fecha)) {
    return 'Escolhe a hora de abrir e a de fechar.'.tr;
  }
  if (abre == fecha) return 'A hora de fechar tem de ser diferente da de abrir.'.tr;
  return null;
}

/// O motivo de uma recusa do servidor (`partner_dia_especial`), em PT-PT.
String erroServidorDiaEspecial(String? codigo) {
  switch (codigo) {
    case 'desligado':
      return 'Os horários especiais ainda não estão disponíveis.'.tr;
    case 'forbidden':
      return 'Esta loja não é tua.'.tr;
    case 'data_invalida':
      return 'Escolhe um dia de hoje em diante.'.tr;
    case 'horario_invalido':
      return 'Escolhe a hora de abrir e a de fechar.'.tr;
    case 'demasiadas_datas':
      return 'Já tens 60 dias especiais marcados. Apaga algum antes.'.tr;
    default:
      return 'Não foi possível guardar. Tenta de novo.'.tr;
  }
}

/// Nome a gravar num dia especial. Se o parceiro deixou o nome do feriado
/// sugerido como veio (já traduzido para a língua do aparelho), grava-se a
/// chave PT ("Natal"), para cada cliente o ver na sua língua; texto escrito
/// à mão grava-se tal e qual. Vazio dá null.
String? nomeDiaParaGravar(String escrito,
    {String? sugerido, String? sugeridoTraduzido}) {
  final nome = escrito.trim();
  if (nome.isEmpty) return null;
  if (sugerido != null &&
      (nome == sugerido.trim() || nome == sugeridoTraduzido?.trim())) {
    return sugerido;
  }
  return nome;
}
