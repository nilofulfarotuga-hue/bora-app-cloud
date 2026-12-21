import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// MULTI-PAPEL — resumo dos papéis do utilizador atual.
///
/// Nasceu para o convite cruzado estafeta⇄limpeza. Desde 2026-08-29 serve
/// também a lavagem e é o que enche a porta "Quero trabalhar no Bora": diz o
/// que a pessoa já é, o que tem em análise, e o que ainda pode ser — para
/// nunca lhe voltar a pedir os dados que já deu.
///
/// Uma leitura única (`my_roles_summary` RPC). Sem estado; chamar on demand.
class RolesSummary {
  RolesSummary({
    required this.hasDriver,
    required this.driverStatus,
    required this.hasCleaner,
    required this.cleanerStatus,
    required this.hasWasher,
    required this.washerStatus,
    required this.driverProfile,
    required this.cleanerProfile,
    required this.washerProfile,
    // CASA (31/10): opcionais com valor por omissão, para os resumos já
    // escritos (testes, ecrãs) continuarem a compilar sem a Casa.
    this.hasHandyman = false,
    this.handymanStatus,
    this.handymanProfile,
  });

  final bool hasDriver;
  final String? driverStatus; // 'pending' | 'approved' | 'rejected' | null
  final bool hasCleaner;
  final String? cleanerStatus;
  final bool hasWasher;
  final String? washerStatus;
  final bool hasHandyman; // Casa e manutenção (papel técnico 'handyman')
  final String? handymanStatus;
  final Map<String, dynamic>? driverProfile; // name/phone/email/nif/photo_url
  final Map<String, dynamic>? cleanerProfile;
  final Map<String, dynamic>? washerProfile;
  final Map<String, dynamic>? handymanProfile;

  bool get driverApproved => driverStatus == 'approved';
  bool get cleanerApproved => cleanerStatus == 'approved';
  bool get washerApproved => washerStatus == 'approved';
  bool get handymanApproved => handymanStatus == 'approved';
  bool get driverPending => driverStatus == 'pending';
  bool get cleanerPending => cleanerStatus == 'pending';
  bool get washerPending => washerStatus == 'pending';
  bool get handymanPending => handymanStatus == 'pending';

  /// A pessoa já é alguma coisa no Bora além de cliente?
  bool get temAlgumPapel => hasDriver || hasCleaner || hasWasher || hasHandyman;

  /// Os dados comuns (nome, telemóvel, email, NIF, foto) de QUALQUER papel que
  /// a pessoa já tenha — para pré-preencher a candidatura seguinte.
  ///
  /// A ordem não é arbitrária: primeiro o perfil de estafeta, que é o mais
  /// completo (passou por documentos e veículo), depois os outros. Devolve
  /// null se não houver nada — e aí a candidatura pede tudo, como a primeira.
  Map<String, dynamic>? get dadosJaConhecidos =>
      driverProfile ?? cleanerProfile ?? washerProfile ?? handymanProfile;

  /// 20/12/2026 (fecho-20-12, bloco 3): `my_roles_summary` nunca trouxe a Casa (só estafeta,
  /// limpeza e lavagem), por isso a Casa dizia "Candidatar-me" e não aparecia em "Ir trabalhar
  /// em" mesmo com `casa_profissionais` aprovado. A fonte da Casa é `casa_meu_perfil`
  /// (`{perfil:{approval_status, name, ...}}`); isto junta-a ao resumo. Sem perfil → igual.
  RolesSummary comCasa(Map<String, dynamic>? casaMeuPerfil) {
    final p = casaMeuPerfil?['perfil'];
    if (p is! Map) return this;
    final perfil = p.cast<String, dynamic>();
    final estado = perfil['approval_status']?.toString() ?? 'pending';
    return RolesSummary(
      hasDriver: hasDriver,
      driverStatus: driverStatus,
      hasCleaner: hasCleaner,
      cleanerStatus: cleanerStatus,
      hasWasher: hasWasher,
      washerStatus: washerStatus,
      driverProfile: driverProfile,
      cleanerProfile: cleanerProfile,
      washerProfile: washerProfile,
      hasHandyman: true,
      handymanStatus: estado,
      handymanProfile: {
        'name': perfil['name'],
        'phone': perfil['phone'],
        'email': perfil['email'],
        'nif': perfil['nif'],
        'photo_url': perfil['photo_url'],
      },
    );
  }

  factory RolesSummary.fromJson(Map<String, dynamic> j) => RolesSummary(
        hasDriver: j['has_driver'] == true,
        driverStatus: j['driver_status'] as String?,
        hasCleaner: j['has_cleaner'] == true,
        cleanerStatus: j['cleaner_status'] as String?,
        hasWasher: j['has_washer'] == true,
        washerStatus: j['washer_status'] as String?,
        hasHandyman: j['has_handyman'] == true,
        handymanStatus: j['handyman_status'] as String?,
        driverProfile: (j['driver_profile'] as Map?)?.cast<String, dynamic>(),
        cleanerProfile: (j['cleaner_profile'] as Map?)?.cast<String, dynamic>(),
        washerProfile: (j['washer_profile'] as Map?)?.cast<String, dynamic>(),
        handymanProfile:
            (j['handyman_profile'] as Map?)?.cast<String, dynamic>(),
      );

  static RolesSummary empty() => RolesSummary(
        hasDriver: false,
        driverStatus: null,
        hasCleaner: false,
        cleanerStatus: null,
        hasWasher: false,
        washerStatus: null,
        hasHandyman: false,
        handymanStatus: null,
        driverProfile: null,
        cleanerProfile: null,
        washerProfile: null,
        handymanProfile: null,
      );
}

/// [09/10 · Mayra] Há trabalho à espera em cada papel aprovado? (RPC
/// `my_trabalho_pendente`): estafeta ligado ou com entrega em curso; limpeza,
/// lavagem ou Casa com oferta viva, trabalho em curso ou aceite para hoje
/// (Lisboa).
class TrabalhoPendente {
  const TrabalhoPendente({
    this.estafeta = false,
    this.limpeza = false,
    this.lavagem = false,
    this.casa = false,
  });

  final bool estafeta;
  final bool limpeza;
  final bool lavagem;
  final bool casa;

  static const TrabalhoPendente nenhum = TrabalhoPendente();

  factory TrabalhoPendente.fromJson(Map<String, dynamic> j) => TrabalhoPendente(
        estafeta: j['estafeta'] == true,
        limpeza: j['limpeza'] == true,
        lavagem: j['lavagem'] == true,
        casa: j['casa'] == true,
      );
}

class RolesService {
  /// Há sessão iniciada no Supabase?
  ///
  /// [15/11/2026] `my_roles_summary` e `my_trabalho_pendente` são fechadas a
  /// quem não entrou — de propósito, e assim ficam. Sem sessão o pedido saía
  /// com a chave pública e o servidor recusava ("permission denied", 401).
  ///
  /// Medido a 14/11 às 18:19:51: ao abrir a app, o `AuthStore` repõe o
  /// estafeta guardado no telemóvel ANTES de acabar de entrar no Supabase, o
  /// `PortaoDoPrestador` monta-se e pergunta logo — 4 s antes do login
  /// (18:19:55). As duas respostas eram 401 e liam-se como "nada"; a mesma
  /// leitura repetiu-se às 18:19:56, já com sessão, e deu 200.
  ///
  /// Agora o pedido sem sessão nem sai e a resposta é a mesma de antes
  /// ("nada"), sem a viagem ao servidor nem o erro nos registos.
  static bool get _temSessao {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return false; // Supabase por inicializar
    }
  }

  /// Nunca lança: sem rede/sessão devolve "nada pendente".
  static Future<TrabalhoPendente> myTrabalhoPendente() async {
    if (!_temSessao) return TrabalhoPendente.nenhum;
    try {
      final res =
          await Supabase.instance.client.rpc('my_trabalho_pendente');
      if (res is Map) {
        return TrabalhoPendente.fromJson(res.cast<String, dynamic>());
      }
    } catch (e) {
      debugPrint('RolesService.myTrabalhoPendente error => $e');
    }
    return TrabalhoPendente.nenhum;
  }

  /// `casa_meu_perfil` → null se não for profissional da Casa ou se falhar (nunca lança).
  static Future<Map<String, dynamic>?> _casaMeuPerfil() async {
    try {
      final res = await Supabase.instance.client
          .rpc('casa_meu_perfil')
          .timeout(const Duration(seconds: 8));
      return res is Map ? res.cast<String, dynamic>() : null;
    } catch (e) {
      debugPrint('RolesService.casaMeuPerfil error => $e');
      return null;
    }
  }

  /// Nunca lança: sem rede/sessão devolve o resumo vazio.
  static Future<RolesSummary> mySummary() async {
    if (!_temSessao) return RolesSummary.empty();
    try {
      final res = await Supabase.instance.client.rpc('my_roles_summary');
      if (res is Map) {
        final r = RolesSummary.fromJson(res.cast<String, dynamic>());
        if (r.handymanStatus != null) return r;
        return r.comCasa(await _casaMeuPerfil());
      }
      return RolesSummary.empty();
    } catch (e) {
      debugPrint('RolesService.mySummary error => $e');
      return RolesSummary.empty();
    }
  }
}

/// Estado que um card de convite/troca de papel deve mostrar, derivado do
/// estado do OUTRO papel. Função pura → testável sem Supabase.
enum CrossRoleCardState {
  invite, // não tem o outro papel (ou foi rejeitado) → convidar a candidatar-se
  pending, // candidatura ao outro papel em análise
  active, // já tem o outro papel aprovado → abrir / trocar
}

CrossRoleCardState crossRoleStateFor(String? otherStatus) {
  switch (otherStatus) {
    case 'approved':
      return CrossRoleCardState.active;
    case 'pending':
      return CrossRoleCardState.pending;
    default: // null (não existe) ou 'rejected' → convidar (recandidatar)
      return CrossRoleCardState.invite;
  }
}

// ════════════════════════════════════════════════════════════════════════════
// O PORTÃO DE ENTRADA DE QUEM TRABALHA — POR PAPEL
// ════════════════════════════════════════════════════════════════════════════

/// Em que ecrã de trabalho a pessoa entra pela porta "Sou Estafeta".
enum EntradaDoPrestador { estafeta, limpeza, lavagem, casa, nenhuma }

/// Entra quem tiver QUALQUER papel aprovado; um papel pendente nunca bloqueia
/// outro já aprovado. Função pura → testável sem Supabase.
///
/// Cicatriz (02/10/2026): a primeira profissional de limpeza real ficou com
/// `cleaners` aprovado e presa em "em análise", porque o portão só olhava
/// para `drivers` — onde ela tinha uma linha pendente criada por arrasto.
///
/// O estafeta aprovado vem primeiro porque o ecrã dele já tem o botão para
/// saltar para a limpeza e a lavagem; o contrário não é verdade.
///
/// [09/10 · Mayra] Quem tem vários papéis entra pela ordem:
///  1. o papel com TRABALHO À ESPERA ([pendente]) — o estafeta ligado ou com
///     entrega em curso nunca é tirado do ecrã dele;
///  2. o ÚLTIMO MODO usado ([ultimoModo]: 'estafeta' | 'limpeza' | 'lavagem'
///     | 'casa'), se esse papel continuar aprovado;
///  3. a ordem de sempre (estafeta, limpeza, lavagem, casa).
EntradaDoPrestador entradaDoPrestador(
  RolesSummary r, {
  String? ultimoModo,
  TrabalhoPendente pendente = TrabalhoPendente.nenhum,
}) {
  if (pendente.estafeta && r.driverApproved) return EntradaDoPrestador.estafeta;
  if (pendente.limpeza && r.cleanerApproved) return EntradaDoPrestador.limpeza;
  if (pendente.lavagem && r.washerApproved) return EntradaDoPrestador.lavagem;
  if (pendente.casa && r.handymanApproved) return EntradaDoPrestador.casa;
  switch (ultimoModo) {
    case 'estafeta' when r.driverApproved:
      return EntradaDoPrestador.estafeta;
    case 'limpeza' when r.cleanerApproved:
      return EntradaDoPrestador.limpeza;
    case 'lavagem' when r.washerApproved:
      return EntradaDoPrestador.lavagem;
    case 'casa' when r.handymanApproved:
      return EntradaDoPrestador.casa;
  }
  if (r.driverApproved) return EntradaDoPrestador.estafeta;
  if (r.cleanerApproved) return EntradaDoPrestador.limpeza;
  if (r.washerApproved) return EntradaDoPrestador.lavagem;
  if (r.handymanApproved) return EntradaDoPrestador.casa;
  return EntradaDoPrestador.nenhuma;
}

/// O modo de trabalho guardado ('estafeta' | 'limpeza' | 'lavagem' | 'casa')
/// para uma entrada; null para [EntradaDoPrestador.nenhuma].
String? modoDaEntrada(EntradaDoPrestador e) => switch (e) {
      EntradaDoPrestador.estafeta => 'estafeta',
      EntradaDoPrestador.limpeza => 'limpeza',
      EntradaDoPrestador.lavagem => 'lavagem',
      EntradaDoPrestador.casa => 'casa',
      EntradaDoPrestador.nenhuma => null,
    };

/// A entrada para um modo guardado; null se o modo não for conhecido.
EntradaDoPrestador? entradaDoModo(String? modo) => switch (modo) {
      'estafeta' => EntradaDoPrestador.estafeta,
      'limpeza' => EntradaDoPrestador.limpeza,
      'lavagem' => EntradaDoPrestador.lavagem,
      'casa' => EntradaDoPrestador.casa,
      _ => null,
    };

// ════════════════════════════════════════════════════════════════════════════
// A PORTA "QUERO TRABALHAR NO BORA"
// ════════════════════════════════════════════════════════════════════════════

/// Uma actividade que se pode escolher na porta de entrada.
///
/// Os identificadores são os mesmos papéis de `user_roles` — nunca uma lista
/// paralela inventada aqui. Foi assim que a caixa do prestador se desencontrou
/// da base em Agosto.
class AtividadeDeTrabalho {
  const AtividadeDeTrabalho({
    required this.papel,
    required this.titulo,
    required this.descricao,
    required this.estado,
  });

  final String papel; // 'driver' | 'delivery' | 'cleaner' | 'washer' | 'handyman'
  final String titulo;
  final String descricao;
  final CrossRoleCardState estado;

  bool get jaFaz => estado == CrossRoleCardState.active;
  bool get emAnalise => estado == CrossRoleCardState.pending;

  /// O que a linha diz à direita, em PT-PT.
  String get rotuloDeEstado => switch (estado) {
        CrossRoleCardState.active => 'Já fazes',
        CrossRoleCardState.pending => 'Em análise',
        CrossRoleCardState.invite => 'Candidatar-me',
      };
}

/// As cinco actividades, na ordem em que se lêem, com o estado real de cada
/// uma. Função pura → testável sem Supabase.
///
/// `driver` e `delivery` partilham a mesma candidatura (a tabela `drivers`) e
/// por isso partilham estado: quem já é estafeta não se candidata outra vez
/// para passar a fazer corridas — liga o interruptor na caixa dos papéis. O
/// que muda entre os dois é o veículo e, nas corridas, o certificado do IMT.
List<AtividadeDeTrabalho> atividadesDisponiveis(RolesSummary r) => [
      AtividadeDeTrabalho(
        papel: 'delivery',
        titulo: 'Entregas',
        descricao: 'Levar comida, compras e encomendas. De bicicleta, mota '
            'ou carro.',
        estado: crossRoleStateFor(r.driverStatus),
      ),
      AtividadeDeTrabalho(
        papel: 'driver',
        titulo: 'Corridas de passageiros',
        descricao: 'Levar pessoas de um lado ao outro. Precisas do '
            'certificado TVDE do IMT.',
        estado: crossRoleStateFor(r.driverStatus),
      ),
      AtividadeDeTrabalho(
        papel: 'cleaner',
        titulo: 'Limpeza',
        descricao: 'Limpezas de casas e escritórios. Recebes 85% de cada '
            'limpeza.',
        estado: crossRoleStateFor(r.cleanerStatus),
      ),
      AtividadeDeTrabalho(
        papel: 'washer',
        titulo: 'Lavagem de carros',
        descricao: 'Lavas o carro onde o cliente estiver e devolves.',
        estado: crossRoleStateFor(r.washerStatus),
      ),
      AtividadeDeTrabalho(
        papel: 'handyman',
        titulo: 'Casa e manutenção',
        descricao: 'Montar móveis, pendurar, pequenas reparações, jardim e '
            'pequenas mudanças.',
        estado: crossRoleStateFor(r.handymanStatus),
      ),
    ];
