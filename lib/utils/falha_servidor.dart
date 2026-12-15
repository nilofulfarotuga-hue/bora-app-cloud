import 'dart:async';

/// Porque é que uma chamada ao servidor falhou, para o ecrã dizer a verdade
/// (missão erros-visitante-2026-12-15).
///
/// Cicatriz: ao visitante sem conta o servidor recusava o preço da limpeza por
/// PERMISSÃO (401) e o ecrã dizia "verifica a ligação" — a pessoa tinha rede e
/// ficava a olhar para um erro que não era dela. Nunca culpar a ligação quando
/// o erro é de permissão.
enum FalhaServidor {
  /// O servidor respondeu "não podes" (sem sessão ou sem permissão).
  semPermissao,

  /// Não chegou resposta (sem rede ou demorou demais).
  semRede,

  /// Outra coisa qualquer (dados inválidos, erro do servidor).
  outra,
}

/// Classifica o erro de uma chamada ao Supabase. Nunca lança.
///
/// Sem permissão: o PostgREST devolve o código `42501` ("permission denied for
/// function …", HTTP 401 ao visitante e 403 a quem entrou) e os códigos
/// `PGRST301`/`PGRST302` quando o token falta ou não presta.
FalhaServidor classificarFalha(Object erro) {
  if (erro is TimeoutException) return FalhaServidor.semRede;
  final s = erro.toString().toLowerCase();
  if (s.contains('42501') ||
      s.contains('permission denied') ||
      s.contains('pgrst301') ||
      s.contains('pgrst302') ||
      s.contains('jwt') ||
      s.contains('not_authenticated') ||
      s.contains('nao_autenticado') ||
      s.contains('sem_sessao') ||
      s.contains('statuscode: 401') ||
      s.contains('statuscode: 403') ||
      s.contains('code: 401') ||
      s.contains('code: 403')) {
    return FalhaServidor.semPermissao;
  }
  if (s.contains('socketexception') ||
      s.contains('failed host lookup') ||
      s.contains('clientexception') ||
      s.contains('xmlhttprequest error') ||
      s.contains('failed to fetch') ||
      s.contains('network is unreachable') ||
      s.contains('connection refused') ||
      s.contains('connection closed') ||
      s.contains('timed out') ||
      s.contains('timeout')) {
    return FalhaServidor.semRede;
  }
  return FalhaServidor.outra;
}
