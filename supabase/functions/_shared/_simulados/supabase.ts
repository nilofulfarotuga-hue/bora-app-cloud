// Supabase SIMULADO para testes: cada chamada fica anotada em `chamadasBanco` e tudo responde
// { data: null, error: null } (ou o que `respostasRpc` disser para uma RPC).
// deno-lint-ignore no-explicit-any
export const chamadasBanco: Array<{ tabela?: string; rpc?: string; ops: Array<[string, any[]]> }> = [];
export const respostasRpc: Record<string, unknown> = {};
// deno-lint-ignore no-explicit-any
function cadeia(registo: { ops: Array<[string, any[]]> }, resposta: () => unknown): any {
  const alvo = {};
  return new Proxy(alvo, {
    get(_t, nome) {
      if (nome === 'then') {
        // deno-lint-ignore no-explicit-any
        return (ok: any, falhou: any) => Promise.resolve({ data: resposta(), error: null }).then(ok, falhou);
      }
      // deno-lint-ignore no-explicit-any
      return (...args: any[]) => { registo.ops.push([String(nome), args]); return cadeia(registo, resposta); };
    },
  });
}
export function createClient(_url: string, _chave: string) {
  return {
    from(tabela: string) {
      const r = { tabela, ops: [] };
      chamadasBanco.push(r);
      return cadeia(r, () => null);
    },
    rpc(nome: string, args: unknown) {
      const r = { rpc: nome, ops: [['args', [args]]] as Array<[string, unknown[]]> };
      chamadasBanco.push(r);
      return cadeia(r, () => respostasRpc[nome] ?? null);
    },
  };
}
