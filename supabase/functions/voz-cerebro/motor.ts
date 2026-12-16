// 15/12/2026 (missão organograma-agentes-2026-12-15, bloco 3): telefone e WhatsApp começam em Haiku e só sobem a
// Sonnet quando a conversa é reclamação, dinheiro ou pessoa zangada. Opus nunca por defeito nos robôs.

export const MOTOR_SIMPLES = "claude-haiku-5-5";
export const MOTOR_DIFICIL = "claude-sonnet-5-5";

// Reclamação, dinheiro ou zanga, na fala da pessoa (não na da Bora).
const RE_DIFICIL = new RegExp([
  "reembols", "devolv", "dinheiro", "pag(uei|amento|ar|o)\\b", "cobr", "mb ?way", "cart[aã]o", "fatura", "recibo",
  "carteira", "saldo", "reclam", "queix", "livro de reclama", "n[aã]o chegou", "atras", "errad", "falt(a|ou)",
  "estragad", "fri[oa] ", "burla", "roub", "vergonha", "p[eé]ssim", "inaceit", "nunca mais", "absurd", "rid[ií]cul",
  "zangad", "chatead", "irritad", "farto", "fart[ao]", "merda", "caralh", "porra", "foda", "palha[cç]ad",
  "falar com (um )?(humano|pessoa|respons[aá]vel|gerente|superior)",
].join("|"), "i");

// deno-lint-ignore no-explicit-any
const textoDe = (c: any): string => typeof c === "string" ? c
  : Array.isArray(c) ? c.filter((x: any) => x?.type === "text").map((x: any) => x.text).join(" ") : "";

/** true quando a conversa pede o motor de casos difíceis (só as 3 últimas falas da pessoa contam). */
// deno-lint-ignore no-explicit-any
export function conversaDificil(d: Record<string, any>, mensagens: any[]): boolean {
  if (d?.complexo === true) return true;
  const daPessoa = (mensagens ?? []).filter((m) => m?.role === "user").slice(-3).map((m) => textoDe(m.content));
  return daPessoa.some((t) => RE_DIFICIL.test(t) || /!{3,}/.test(t) || (t.length > 25 && t === t.toUpperCase() && /[A-Z]{6,}/.test(t)));
}

/** Motor principal e reserva para telefone e WhatsApp. No teto do dia fica sempre o simples. */
export function motorDaConversa(dificil: boolean, passouDia: boolean): { principal: string; reserva: string } {
  const principal = dificil && !passouDia ? MOTOR_DIFICIL : MOTOR_SIMPLES;
  return { principal, reserva: principal === MOTOR_DIFICIL ? MOTOR_SIMPLES : MOTOR_DIFICIL };
}
