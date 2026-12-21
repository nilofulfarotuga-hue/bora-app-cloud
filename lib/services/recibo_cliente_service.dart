import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// MODELO INTERMEDIÁRIO (Danilo, 20/12/2026; AT, processo 30780): em Casa e manutenção, Limpeza e
/// Lavagem do carro, quem passa o recibo verde ao CLIENTE é o prestador, pelo valor total do
/// serviço. A Bora fica só com a comissão. Entregas (estafeta) ficam como estão.
///
/// A app não calcula nada: o servidor diz que serviços faltam, o valor e o cliente
/// (`prestador_recibos_cliente_pendentes`). Servidor sem as funções (migração por aplicar) → nada
/// aparece. Contrato: supabase/migrations/PROPOSTA_20261220_recibo_verde_ao_cliente.sql.
class ReciboClientePendente {
  const ReciboClientePendente({
    required this.categoria,
    required this.bookingId,
    required this.valorTotalCents,
    required this.descricao,
    required this.clienteNome,
    this.clienteNif,
    this.concluidoEm,
    this.prazo,
    this.valorPorConfirmar = false,
  });

  /// 'limpeza' | 'lavagem' | 'casa'
  final String categoria;
  final String bookingId;
  final int valorTotalCents;
  final String descricao;
  final String clienteNome;

  /// null = consumidor final.
  final String? clienteNif;

  /// Dia do serviço (data a pôr no recibo).
  final DateTime? concluidoEm;

  /// Último dia para passar o recibo: 5.º dia útil a seguir ao serviço (art. 36.º CIVA), dado pelo
  /// servidor (`_recibo_dia_util`). null = servidor antigo.
  final DateTime? prazo;

  /// Serviços com desconto, tokens, check-in ou plano, em que o prestador ganha mais do que o cliente
  /// pagou: o valor do recibo ainda não está decidido (missão recibo-ao-cliente-2026-12-21). A app
  /// não mostra valor nem deixa anexar: a equipa confirma.
  final bool valorPorConfirmar;

  static DateTime? _data(Object? v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  factory ReciboClientePendente.fromJson(Map<String, dynamic> j) =>
      ReciboClientePendente(
        categoria: (j['categoria'] ?? '').toString(),
        bookingId: (j['booking_id'] ?? '').toString(),
        valorTotalCents: (j['valor_total_cents'] as num?)?.toInt() ?? 0,
        descricao: (j['descricao'] ?? '').toString(),
        clienteNome: ((j['cliente_nome'] ?? '').toString().trim().isEmpty)
            ? 'Cliente'
            : j['cliente_nome'].toString().trim(),
        clienteNif: ((j['cliente_nif'] ?? '').toString().trim().isEmpty)
            ? null
            : j['cliente_nif'].toString().trim(),
        concluidoEm: _data(j['concluido_em']),
        prazo: _data(j['prazo']),
        valorPorConfirmar: j['valor_por_confirmar'] == true,
      );

  /// "NIF 123456789" ou "Consumidor final" (o cliente não deu NIF).
  String get textoNif =>
      clienteNif == null ? 'Consumidor final' : 'NIF $clienteNif';

  /// "25,00" (para copiar para o Portal).
  String get valorSemMoeda =>
      (valorTotalCents / 100).toStringAsFixed(2).replaceAll('.', ',');

  String get textoValor => valorPorConfirmar ? 'Valor por confirmar' : '$valorSemMoeda €';

  static String dataCurta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// "12/01/2027" ou null.
  String? get textoPrazo => prazo == null ? null : dataCurta(prazo!);

  String? get textoDataServico => concluidoEm == null ? null : dataCurta(concluidoEm!);

  /// O prazo já passou (dia de hoje depois do prazo).
  bool atrasado(DateTime hoje) =>
      prazo != null && DateTime(hoje.year, hoje.month, hoje.day).isAfter(prazo!);
}

/// Recibo já anexado a um serviço, como o cliente o vê no detalhe (`servico_recibo_cliente`).
class ReciboDoServico {
  const ReciboDoServico({required this.pdfPath, this.anexadoEm, this.valorTotalCents});

  final String pdfPath;
  final DateTime? anexadoEm;
  final int? valorTotalCents;

  /// null quando o servidor diz que ainda não há recibo ({tem:false}) ou a resposta é estranha.
  static ReciboDoServico? fromJson(Object? res) {
    if (res is! Map || res['tem'] != true) return null;
    final p = (res['pdf_path'] ?? '').toString();
    if (p.isEmpty) return null;
    return ReciboDoServico(
      pdfPath: p,
      anexadoEm: ReciboClientePendente._data(res['anexado_em']),
      valorTotalCents: (res['valor_total_cents'] as num?)?.toInt(),
    );
  }
}

class ReciboClienteService {
  ReciboClienteService._();

  static const bucket = 'recibos-prestador-cliente';
  static const tamanhoMaximo = 10 * 1024 * 1024;
  static const extensoes = ['pdf', 'jpg', 'jpeg', 'png'];

  /// `{user_id}/{categoria}-{booking_id}.{ext}` — o único caminho que o servidor aceita.
  static String caminho(
          String userId, String categoria, String bookingId, String ext) =>
      '$userId/$categoria-$bookingId.$ext';

  static String? extensaoOuNull(String nomeFicheiro) {
    final i = nomeFicheiro.lastIndexOf('.');
    if (i < 0) return null;
    final e = nomeFicheiro.substring(i + 1).toLowerCase();
    return extensoes.contains(e) ? e : null;
  }

  static String tipoMime(String ext) => switch (ext) {
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        _ => 'application/pdf',
      };

  /// Só as 3 categorias do modelo intermediário.
  static bool categoriaDoModelo(String c) =>
      c == 'limpeza' || c == 'lavagem' || c == 'casa';

  /// Lê a lista do servidor; filtra o que não é do modelo. Sem rede/servidor antigo → [].
  static List<ReciboClientePendente> lerLista(Object? res) {
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map((m) => ReciboClientePendente.fromJson(m.cast<String, dynamic>()))
        .where((p) => categoriaDoModelo(p.categoria) && p.bookingId.isNotEmpty)
        .toList();
  }

  static Future<List<ReciboClientePendente>> pendentes() async {
    try {
      final sb = Supabase.instance.client;
      if (sb.auth.currentUser == null) return const [];
      try {
        // v2 (21/12): prazo, nome do cliente da conta e valor por confirmar.
        final res = await sb
            .rpc('prestador_recibos_cliente_pendentes_v2')
            .timeout(const Duration(seconds: 10));
        return lerLista(res);
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') rethrow;
      }
      final res = await sb
          .rpc('prestador_recibos_cliente_pendentes')
          .timeout(const Duration(seconds: 10));
      return lerLista(res);
    } catch (e) {
      debugPrint('ReciboClienteService.pendentes => $e');
      return const [];
    }
  }

  // ── Lado do cliente (missão recibo-ao-cliente-2026-12-21, blocos 4 e 5) ──

  /// Grava "fatura com NIF" (ou consumidor final: [nif] null) NAQUELE serviço, logo depois de ele
  /// ser criado. Assim, mudar o perfil mais tarde não muda serviços antigos. Nunca lança: o serviço
  /// já está marcado; sem a função no servidor (migração por aplicar) fica como antes.
  static Future<bool> gravarNifDoServico({
    required String categoria,
    required String bookingId,
    String? nif,
    String? nome,
    Future<dynamic> Function(Map<String, dynamic> params)? gravar,
  }) async {
    try {
      await (gravar ??
          (p) => Supabase.instance.client
              .rpc('cliente_servico_fatura_gravar', params: p)
              .timeout(const Duration(seconds: 10)))({
        'p_categoria': categoria,
        'p_booking_id': bookingId,
        'p_nif': nif,
        'p_nome': nome,
      });
      return true;
    } catch (e) {
      debugPrint('ReciboClienteService.gravarNifDoServico => $e');
      return false;
    }
  }

  /// O recibo que o profissional passou neste serviço (null = ainda não há, ou sem acesso).
  /// Só o cliente do serviço, o profissional e o admin o leem (o servidor confere).
  static Future<ReciboDoServico?> reciboDoServico(String categoria, String bookingId) async {
    try {
      final sb = Supabase.instance.client;
      if (sb.auth.currentUser == null) return null;
      final res = await sb.rpc('servico_recibo_cliente', params: {
        'p_categoria': categoria,
        'p_booking_id': bookingId,
      }).timeout(const Duration(seconds: 10));
      return ReciboDoServico.fromJson(res);
    } catch (e) {
      debugPrint('ReciboClienteService.reciboDoServico => $e');
      return null;
    }
  }

  /// Ligação de 10 minutos ao ficheiro (o armazenamento só a dá a quem pode ler).
  static Future<String> ligacaoDoFicheiro(String pdfPath) => Supabase.instance.client.storage
      .from(bucket)
      .createSignedUrl(pdfPath, 600)
      .timeout(const Duration(seconds: 15));

  static String mensagemDoErro(Object e) {
    final t = e.toString();
    if (t.contains('ficheiro_tipo')) return 'Só se aceita PDF ou foto (JPG ou PNG).';
    if (t.contains('ficheiro_grande') || t.contains('413')) {
      return 'O ficheiro tem mais de 10 MB. Escolhe um PDF ou uma foto mais pequena.';
    }
    if (t.contains('sem_sessao')) return 'A tua sessão terminou. Entra outra vez na app.';
    if (t.contains('pdf_nao_encontrado') || t.contains('pdf_caminho_invalido')) {
      return 'O ficheiro do recibo não chegou. Escolhe-o outra vez e volta a enviar.';
    }
    return 'Não foi possível enviar. Verifica a internet e tenta outra vez.';
  }

  /// Envia o ficheiro e SÓ DEPOIS anexa (repetir as duas é seguro). Funções injetáveis para os testes.
  static Future<void> anexar({
    required ReciboClientePendente servico,
    required Uint8List bytes,
    required String nomeFicheiro,
    String? userId,
    Future<void> Function(String caminho, Uint8List bytes, String mime)? enviar,
    Future<dynamic> Function(Map<String, dynamic> params)? marcar,
  }) async {
    final ext = extensaoOuNull(nomeFicheiro);
    if (ext == null) throw StateError('ficheiro_tipo');
    if (bytes.length > tamanhoMaximo) throw StateError('ficheiro_grande');
    final uid = userId ?? Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) throw StateError('sem_sessao');
    final path = caminho(uid, servico.categoria, servico.bookingId, ext);
    await (enviar ??
        (p, b, m) => Supabase.instance.client.storage
            .from(bucket)
            .uploadBinary(p, b,
                fileOptions: FileOptions(contentType: m, upsert: true))
            .timeout(const Duration(seconds: 60)))(path, bytes, tipoMime(ext));
    await (marcar ??
        (p) => Supabase.instance.client
            .rpc('prestador_recibo_cliente_anexar', params: p))({
      'p_categoria': servico.categoria,
      'p_booking_id': servico.bookingId,
      'p_pdf_path': path,
    });
  }
}
