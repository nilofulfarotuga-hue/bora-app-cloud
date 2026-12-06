/// nota-90 B20 (06/12/2026): equipa de uma loja e as lojas que um parceiro
/// pode abrir. Espelha a tabela `restaurant_members` e as funções `equipa_*`
/// da PROPOSTA `PROPOSTA_20261206_nota90_b20_equipa_lojas.sql`.
library;

/// As três permissões de um membro da equipa.
class PermissoesEquipa {
  const PermissoesEquipa({
    this.pedidos = true,
    this.menu = false,
    this.dinheiro = false,
  });

  /// Dono: pode tudo.
  static const tudo = PermissoesEquipa(pedidos: true, menu: true, dinheiro: true);

  final bool pedidos;
  final bool menu;
  final bool dinheiro;

  PermissoesEquipa copyWith({bool? pedidos, bool? menu, bool? dinheiro}) =>
      PermissoesEquipa(
        pedidos: pedidos ?? this.pedidos,
        menu: menu ?? this.menu,
        dinheiro: dinheiro ?? this.dinheiro,
      );

  factory PermissoesEquipa.fromMap(Map<String, dynamic> m) => PermissoesEquipa(
        pedidos: m['pode_pedidos'] == true,
        menu: m['pode_menu'] == true,
        dinheiro: m['pode_dinheiro'] == true,
      );

  @override
  bool operator ==(Object other) =>
      other is PermissoesEquipa &&
      other.pedidos == pedidos &&
      other.menu == menu &&
      other.dinheiro == dinheiro;

  @override
  int get hashCode => Object.hash(pedidos, menu, dinheiro);
}

enum EstadoMembroEquipa { convidado, ativo, retirado }

EstadoMembroEquipa estadoMembroDe(Object? v) {
  switch (v?.toString()) {
    case 'ativo':
      return EstadoMembroEquipa.ativo;
    case 'retirado':
      return EstadoMembroEquipa.retirado;
    default:
      return EstadoMembroEquipa.convidado;
  }
}

/// Uma linha de `restaurant_members`.
class MembroEquipa {
  const MembroEquipa({
    required this.id,
    required this.restaurantId,
    required this.email,
    required this.permissoes,
    required this.estado,
    this.userId,
    this.nome,
    this.criadoEm,
  });

  final String id;
  final String restaurantId;
  final String email;
  final String? userId;
  final String? nome;
  final PermissoesEquipa permissoes;
  final EstadoMembroEquipa estado;
  final DateTime? criadoEm;

  factory MembroEquipa.fromMap(Map<String, dynamic> m) => MembroEquipa(
        id: (m['id'] ?? '').toString(),
        restaurantId: (m['restaurant_id'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        userId: m['user_id']?.toString(),
        nome: m['nome']?.toString(),
        permissoes: PermissoesEquipa.fromMap(m),
        estado: estadoMembroDe(m['estado']),
        criadoEm: DateTime.tryParse((m['criado_em'] ?? '').toString()),
      );
}

/// Uma loja que o parceiro pode abrir (dono ou membro ativo da equipa).
class LojaAcessivel {
  const LojaAcessivel({
    required this.restaurantId,
    required this.nome,
    required this.dono,
    required this.permissoes,
  });

  final String restaurantId;
  final String nome;
  final bool dono;
  final PermissoesEquipa permissoes;

  factory LojaAcessivel.fromMap(Map<String, dynamic> m) => LojaAcessivel(
        restaurantId: (m['restaurant_id'] ?? '').toString(),
        nome: (m['loja_nome'] ?? '').toString(),
        dono: m['papel']?.toString() == 'dono',
        permissoes: m['papel']?.toString() == 'dono'
            ? PermissoesEquipa.tudo
            : PermissoesEquipa.fromMap(m),
      );
}

/// Um convite pendente para o email de quem tem a sessão aberta.
class ConviteEquipa {
  const ConviteEquipa({
    required this.id,
    required this.restaurantId,
    required this.lojaNome,
    required this.permissoes,
  });

  final String id;
  final String restaurantId;
  final String lojaNome;
  final PermissoesEquipa permissoes;

  factory ConviteEquipa.fromMap(Map<String, dynamic> m) => ConviteEquipa(
        id: (m['id'] ?? '').toString(),
        restaurantId: (m['restaurant_id'] ?? '').toString(),
        lojaNome: (m['loja_nome'] ?? '').toString(),
        permissoes: PermissoesEquipa.fromMap(m),
      );
}

/// Quem pode convidar e gerir a equipa no ecrã "Equipa": só quem está gravado
/// como dono da loja. Loja sem dono gravado (`ownerId` nulo, comum em lojas
/// antigas) não dá o papel de dono a ninguém: o servidor (`equipa_e_dono`)
/// também recusaria, e o botão "Convidar" só levaria a um erro.
bool ehDonoDaLoja(String? ownerId, String? userId) =>
    ownerId != null && userId != null && ownerId == userId;

/// Email válido para convite (o servidor confirma outra vez).
bool emailConviteValido(String email) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim().toLowerCase());

/// CSV (planilha) da equipa, para o painel admin exportar.
String csvEquipa(List<MembroEquipa> membros) {
  String c(Object? v) {
    final s = (v ?? '').toString();
    return (s.contains(',') || s.contains('"') || s.contains('\n'))
        ? '"${s.replaceAll('"', '""')}"'
        : s;
  }

  final linhas = <String>[
    'loja,email,estado,pedidos,menu,dinheiro,criado_em',
    for (final m in membros)
      [
        c(m.restaurantId),
        c(m.email),
        m.estado.name,
        m.permissoes.pedidos ? 'sim' : 'nao',
        m.permissoes.menu ? 'sim' : 'nao',
        m.permissoes.dinheiro ? 'sim' : 'nao',
        m.criadoEm?.toUtc().toIso8601String() ?? '',
      ].join(','),
  ];
  return linhas.join('\n');
}
