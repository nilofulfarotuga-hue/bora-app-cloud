// nota-90 B19 (06/12/2026) — Impressão do talão de cozinha do parceiro.
//
// Três maneiras de o talão chegar ao papel, sem pacote Bluetooth novo (o
// Bluetooth direto ficou em POR-DECIDIR, ver docs/propostas/nota-90-2026-12-05/b19):
//   1. "Imprimir" → PDF do tamanho do rolo (58 ou 80 mm) pelo pacote `printing`
//      que a app já tem: na web abre a janela de impressão do navegador; no
//      Android abre a impressão do sistema (onde aparecem as impressoras
//      térmicas com serviço de impressão instalado).
//   2. "Ficheiro ESC/POS" → os bytes da impressora térmica; no Android
//      partilha-se com uma app de impressão (ex.: RawBT), na web descarrega-se.
//   3. "Imprimir sozinho ao aceitar" → ao aceitar um pedido o talão vai logo
//      pelo caminho 1 (o navegador pede sempre um clique: não deixa imprimir
//      sem a pessoa ver).
// Tudo atrás do interruptor `feature_talao_cozinha` (nasce DESLIGADO).
// As escolhas (sozinho ao aceitar, largura, cópias) ficam NESTE aparelho: a
// impressora é do aparelho, não da loja.
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../utils/descarregar_ficheiro.dart';
import '../utils/origem_partilha.dart';
import 'definicoes_publicas.dart';
import 'interruptores_app.dart';
import 'modo_ocupado_service.dart' show hhmmLisboa;
import 'talao_cozinha.dart';

/// Escolhas do talão neste aparelho.
@immutable
class PreferenciasTalao {
  const PreferenciasTalao({
    this.automatico = false,
    this.largura = LarguraPapel.mm58,
    this.copias = 1,
  });

  /// Imprimir sozinho ao aceitar um pedido.
  final bool automatico;
  final LarguraPapel largura;

  /// 1 a 3.
  final int copias;

  PreferenciasTalao copiar({bool? automatico, LarguraPapel? largura, int? copias}) =>
      PreferenciasTalao(
        automatico: automatico ?? this.automatico,
        largura: largura ?? this.largura,
        copias: (copias ?? this.copias).clamp(1, 3),
      );
}

/// Código curto do pedido (6 primeiros, maiúsculas), igual ao dos cartões.
String codigoCurtoPedido(String id) =>
    (id.length >= 6 ? id.substring(0, 6) : id).toUpperCase();

/// Monta o talão de cozinha de um pedido (sem preços).
/// [prontoEm] serve quando o pedido acabou de ser aceite e o objeto local
/// ainda não traz a hora de pronto (só chega depois pelo tempo real).
TalaoCozinha talaoDoPedido(OrderModel o,
    {required String loja, String? rodape, DateTime? prontoEm}) {
  final String tipo;
  if (o.scheduledFor != null) {
    tipo = 'AGENDADO ${hhmmLisboa(o.scheduledFor!)}';
  } else if (o.isTakeaway) {
    tipo = 'TAKE-AWAY';
  } else {
    tipo = 'ENTREGA';
  }
  final pronto = o.readyAtPromised ?? o.takeawayReadyAt ?? prontoEm;
  final nome = (o.customerName ?? '').trim();
  return TalaoCozinha(
    loja: loja,
    codigo: codigoCurtoPedido(o.id),
    criadoEm: o.createdAt,
    tipo: tipo,
    // Só o primeiro nome: chega para chamar e não expõe mais do que é preciso.
    cliente: nome.isEmpty ? null : nome.split(RegExp(r'\s+')).first,
    prontoAs: pronto == null ? null : hhmmLisboa(pronto),
    linhas: [
      for (final i in o.items)
        LinhaTalao(
          quantidade: i.quantity,
          nome: i.name,
          opcoes: [
            for (final op in i.selectedOptions)
              if (op.items.isNotEmpty)
                // Camisola (13/12/2026): o nome/número escrito vai no talão.
                (op.group.trim().isEmpty
                        ? op.items.join(', ')
                        : '${op.group}: ${op.items.join(', ')}') +
                    ((op.texto ?? '').trim().isEmpty ? '' : ' «${op.texto!.trim()}»'),
          ],
        ),
    ],
    nota: o.customerNotes,
    rodape: rodape,
  );
}

/// PDF do talão do tamanho do rolo, em letra de máquina (cada carácter a
/// mesma largura, para as colunas baterem certo). [copias] dá uma página por
/// cópia, para sair tudo de uma só janela de impressão.
Future<Uint8List> pdfDoTalao(TalaoCozinha t,
    {LarguraPapel largura = LarguraPapel.mm58, int copias = 1}) {
  // A Courier do PDF só tem Latin-1: o resto passa ao equivalente simples.
  final texto = textoLatin1(talaoEmTexto(t, largura: largura));
  final doc = pw.Document(title: 'Talão ${t.codigo}');
  final larguraPt = largura.milimetros * PdfPageFormat.mm;
  // Letra que faz caber as colunas na largura útil (rolo menos 4 mm de margem).
  final util = larguraPt - 4 * PdfPageFormat.mm;
  final tamanho = util / (largura.colunas * 0.6);
  final fonte = pw.Font.courier();
  for (var i = 0; i < copias.clamp(1, 3); i++) {
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(larguraPt, double.infinity, marginAll: 2 * PdfPageFormat.mm),
        build: (_) => pw.Text(
          texto,
          style: pw.TextStyle(font: fonte, fontSize: tamanho, lineSpacing: 1),
        ),
      ),
    );
  }
  return doc.save();
}

class TalaoCozinhaService {
  TalaoCozinhaService._();
  static final TalaoCozinhaService instance = TalaoCozinhaService._();

  static const chaveAutomatico = 'talao_cozinha_automatico';
  static const chaveLargura = 'talao_cozinha_largura_mm';
  static const chaveCopias = 'talao_cozinha_copias';

  /// Frase do fundo do talão, escolhida no painel admin.
  static const chaveRodape = 'talao_cozinha_rodape';

  /// O interruptor do painel está ligado? Nunca lança.
  Future<bool> ligado() =>
      InterruptoresApp.instance.ligado(InterruptoresApp.talaoCozinha);

  Future<PreferenciasTalao> preferencias() async {
    try {
      final p = await SharedPreferences.getInstance();
      return PreferenciasTalao(
        automatico: p.getBool(chaveAutomatico) ?? false,
        largura: LarguraPapel.deMilimetros(p.getInt(chaveLargura)),
        copias: (p.getInt(chaveCopias) ?? 1).clamp(1, 3),
      );
    } catch (_) {
      return const PreferenciasTalao();
    }
  }

  Future<void> guardar(PreferenciasTalao pref) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(chaveAutomatico, pref.automatico);
    await p.setInt(chaveLargura, pref.largura.milimetros);
    await p.setInt(chaveCopias, pref.copias);
  }

  /// Frase do fundo do talão (platform_settings). Sem resposta: nenhuma.
  Future<String?> rodape() async {
    try {
      final v = (await lerDefinicoesPublicas([chaveRodape]))[chaveRodape];
      final s = v?.toString().replaceAll('"', '').trim() ?? '';
      return s.isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }

  /// Manda o talão para a impressão (navegador na web, sistema no Android).
  /// Todas as cópias saem numa só janela. Devolve falso se a pessoa fechou a
  /// janela ou falhou; só se regista no servidor o que foi mesmo impresso.
  Future<bool> imprimir(
    TalaoCozinha t, {
    required String restaurantId,
    String? orderId,
    bool automatico = false,
    PreferenciasTalao? pref,
  }) async {
    final p = pref ?? await preferencias();
    try {
      final ok = await Printing.layoutPdf(
        name: 'talao_${t.codigo}',
        onLayout: (_) => pdfDoTalao(t, largura: p.largura, copias: p.copias),
      );
      if (ok) {
        await _registar(restaurantId, orderId,
            kIsWeb ? 'navegador' : 'sistema', automatico, t.teste);
      }
      return ok;
    } catch (e) {
      debugPrint('[TalaoCozinha] imprimir falhou: $e');
      return false;
    }
  }

  /// Bytes ESC/POS: partilha (Android, para uma app de impressão como a
  /// RawBT) ou descarrega (web).
  Future<bool> ficheiroEscPos(
    TalaoCozinha t, {
    required String restaurantId,
    String? orderId,
  }) async {
    final p = await preferencias();
    final bytes = talaoEscPos(t, largura: p.largura, copias: p.copias);
    final nome = 'talao_${t.codigo}.bin';
    try {
      var ok = await descarregarBytes(bytes, nome, 'application/octet-stream');
      if (!ok) {
        final r = await Share.shareXFiles(
          [XFile.fromData(bytes, name: nome, mimeType: 'application/octet-stream')],
          fileNameOverrides: [nome],
          sharePositionOrigin: origemDaPartilha(),
        );
        // Fechou a partilha sem escolher app: não conta como impresso.
        ok = r.status != ShareResultStatus.dismissed;
      }
      if (ok) await _registar(restaurantId, orderId, 'ficheiro', false, t.teste);
      return ok;
    } catch (e) {
      debugPrint('[TalaoCozinha] ficheiro falhou: $e');
      return false;
    }
  }

  /// Chamado logo depois de um pedido ser aceite. Só imprime com o
  /// interruptor ligado E o "imprimir sozinho ao aceitar" ligado neste
  /// aparelho. [prontoEm]: a hora de pronto escolhida ao aceitar (o pedido
  /// local ainda não a traz). Nunca lança.
  Future<bool> aoAceitar(OrderModel order,
      {required String loja, required String restaurantId, DateTime? prontoEm}) async {
    try {
      if (!await ligado()) return false;
      final p = await preferencias();
      if (!p.automatico) return false;
      final t = talaoDoPedido(order,
          loja: loja, rodape: await rodape(), prontoEm: prontoEm);
      return imprimir(t, restaurantId: restaurantId, orderId: order.id, automatico: true, pref: p);
    } catch (e) {
      debugPrint('[TalaoCozinha] aoAceitar falhou: $e');
      return false;
    }
  }

  /// Regista a impressão no servidor (só para o painel contar). Sem a
  /// migração do bloco a chamada falha calada.
  Future<void> _registar(
      String restaurantId, String? orderId, String via, bool automatico, bool teste) async {
    try {
      await Supabase.instance.client.rpc('talao_registar_impressao', params: {
        'p_restaurant_id': restaurantId,
        'p_order_id': teste ? null : orderId,
        'p_via': teste ? 'teste' : via,
        'p_automatico': automatico,
      });
    } catch (e) {
      debugPrint('[TalaoCozinha] registo falhou: $e');
    }
  }
}
