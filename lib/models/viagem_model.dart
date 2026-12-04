// Viagem do estafeta com várias paragens (missão viagem-varios-pedidos-2026-12-03).
//
// Espelho da resposta de public.viagem_do_estafeta() — a ORDEM vem sempre do
// servidor (public._viagem_plano); a app só a lê e desenha. Cada pedido tem
// uma LETRA e uma COR fixas durante a viagem (A — Bruna a azul, B — Luís a roxo).
//
// Chaves das paragens: 'R:<loja>' recolha/compra (vários pedidos da mesma loja
// numa só paragem), 'F:<pedido>' Favor, 'E:<pedido>' entrega.

import 'package:flutter/material.dart';

enum TipoParagem { recolha, compra, favor, entrega }

TipoParagem _tipo(String? t) => switch (t) {
      'compra' => TipoParagem.compra,
      'favor' => TipoParagem.favor,
      'entrega' => TipoParagem.entrega,
      _ => TipoParagem.recolha,
    };

double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _data(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// '#2563EB' → Color. Sem cor válida, cinzento escuro (texto branco legível).
Color corDaLetra(String? hex) {
  final h = (hex ?? '').replaceAll('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? const Color(0xFF4B5563) : Color(v);
}

class ViagemPedido {
  const ViagemPedido({
    required this.orderId,
    required this.letra,
    required this.cor,
    required this.cliente,
    required this.codigo,
    required this.status,
    this.loja,
    this.itensResumo,
    this.itensQtd = 0,
    this.recolhido = false,
    this.compra = false,
    this.compraFeita = false,
    this.precisaCodigo = true,
    this.prazo,
    this.atrasado = false,
    this.moradaEntrega,
  });

  final String orderId;
  final String letra;
  final Color cor;
  final String cliente;

  /// Código curto do pedido (#9FAF), o mesmo que a loja vê.
  final String codigo;
  final String status;
  final String? loja;
  final String? itensResumo;
  final int itensQtd;
  final bool recolhido;
  final bool compra;
  final bool compraFeita;

  /// Regra do servidor (order_precisa_codigo): só o 100 % a dinheiro não pede.
  final bool precisaCodigo;
  final DateTime? prazo;
  final bool atrasado;
  final String? moradaEntrega;

  /// "A — Bruna" (primeiro nome).
  String get rotulo => '$letra — ${primeiroNome(cliente)}';

  static String primeiroNome(String nome) {
    final n = nome.trim();
    if (n.isEmpty) return 'Cliente';
    return n.split(RegExp(r'\s+')).first;
  }

  factory ViagemPedido.fromJson(Map<String, dynamic> j) => ViagemPedido(
        orderId: '${j['order_id']}',
        letra: (j['letra'] as String?)?.trim().isNotEmpty == true ? j['letra'] as String : '?',
        cor: corDaLetra(j['cor'] as String?),
        cliente: (j['cliente'] as String?) ?? 'Cliente',
        codigo: (j['codigo'] as String?) ?? '',
        status: (j['status'] as String?) ?? '',
        loja: j['loja'] as String?,
        itensResumo: j['itens_resumo'] as String?,
        itensQtd: (j['itens_qtd'] as num?)?.toInt() ?? 0,
        recolhido: j['recolhido'] == true,
        compra: j['compra'] == true,
        compraFeita: j['compra_feita'] == true,
        precisaCodigo: j['precisa_codigo'] != false,
        prazo: _data(j['prazo']),
        atrasado: j['atrasado'] == true,
        moradaEntrega: j['e_morada'] as String?,
      );
}

class ViagemParagem {
  const ViagemParagem({
    required this.ordem,
    required this.chave,
    required this.tipo,
    required this.atual,
    required this.pedidos,
    this.loja,
    this.morada,
    this.lat,
    this.lng,
    this.eta,
    this.tempoEstimado = true,
  });

  final int ordem;
  final String chave;
  final TipoParagem tipo;
  final bool atual;
  final List<ViagemPedido> pedidos;
  final String? loja;
  final String? morada;
  final double? lat;
  final double? lng;
  final DateTime? eta;

  /// true = ainda sem tempo do Google (estimativa): a app mostra "~".
  final bool tempoEstimado;

  bool get eRecolha => tipo != TipoParagem.entrega;

  String get letras => pedidos.map((p) => p.letra).join(', ');

  /// "RECOLHER", "COMPRAR", "FAVOR", "ENTREGAR".
  String get verbo => switch (tipo) {
        TipoParagem.recolha => 'RECOLHER',
        TipoParagem.compra => 'COMPRAR',
        TipoParagem.favor => 'FAVOR',
        TipoParagem.entrega => 'ENTREGAR',
      };

  factory ViagemParagem.fromJson(Map<String, dynamic> j) => ViagemParagem(
        ordem: (j['ordem'] as num?)?.toInt() ?? 0,
        chave: '${j['chave']}',
        tipo: _tipo(j['tipo'] as String?),
        atual: j['atual'] == true,
        pedidos: ((j['pedidos'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => ViagemPedido.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        loja: j['loja'] as String?,
        morada: j['morada'] as String?,
        lat: _num(j['lat']),
        lng: _num(j['lng']),
        eta: _data(j['eta']),
        tempoEstimado: j['tempo_estimado'] != false,
      );
}

class Viagem {
  const Viagem({
    required this.paragens,
    required this.atual,
    this.decididoPor = 'sistema',
    this.regra = 'estrada',
    this.avisoLongeM = 150,
    this.maxPedidos = 3,
    this.acimaDoMaximo = false,
  });

  final List<ViagemParagem> paragens;
  final String? atual;
  final String decididoPor;

  /// 'estrada' | 'aceitacao' | 'guarda_recolhido' | 'admin'.
  final String regra;
  final int avisoLongeM;
  final int maxPedidos;
  final bool acimaDoMaximo;

  static const Viagem vazia = Viagem(paragens: [], atual: null);

  bool get semParagens => paragens.isEmpty;

  ViagemParagem? get paragemAtual =>
      paragens.where((p) => p.chave == atual).firstOrNull ?? paragens.firstOrNull;

  /// Todos os pedidos da viagem, sem repetir, pela letra.
  List<ViagemPedido> get pedidos {
    final vistos = <String, ViagemPedido>{};
    for (final p in paragens) {
      for (final x in p.pedidos) {
        vistos.putIfAbsent(x.orderId, () => x);
      }
    }
    return vistos.values.toList()..sort((a, b) => a.letra.compareTo(b.letra));
  }

  ViagemPedido? pedido(String orderId) =>
      pedidos.where((p) => p.orderId == orderId).firstOrNull;

  /// Recolhas por fazer (a regra do Danilo: as entregas só aparecem depois).
  int get recolhasPorFazer => paragens.where((p) => p.eRecolha).length;

  factory Viagem.fromJson(Map<String, dynamic> j) => Viagem(
        paragens: ((j['paragens'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => ViagemParagem.fromJson(Map<String, dynamic>.from(m)))
            .toList()
          ..sort((a, b) => a.ordem.compareTo(b.ordem)),
        atual: j['atual'] as String?,
        decididoPor: (j['decidido_por'] as String?) ?? 'sistema',
        regra: (j['regra'] as String?) ?? 'estrada',
        avisoLongeM: (j['aviso_longe_m'] as num?)?.toInt() ?? 150,
        maxPedidos: (j['max_pedidos'] as num?)?.toInt() ?? 3,
        acimaDoMaximo: j['acima_do_maximo'] == true,
      );
}
