import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { conversaDificil, motorDaConversa } from "./motor.ts";

const msg = (t: string) => ({ role: "user", content: t });
const bora = (t: string) => ({ role: "assistant", content: t });

Deno.test("conversa simples fica no Haiku", () => {
  assertEquals(conversaDificil({}, [msg("Olá, quais restaurantes estão abertos?")]), false);
  assertEquals(conversaDificil({}, [msg("Quero um kebab"), bora("Certo."), msg("Para a Rua do Comércio")]), false);
  assertEquals(motorDaConversa(false, false).principal, "claude-haiku-5-5");
});

Deno.test("reclamação, dinheiro e zanga sobem a Sonnet", () => {
  assert(conversaDificil({}, [msg("Paguei por MB Way e o pedido não chegou")]));
  assert(conversaDificil({}, [msg("Quero o reembolso")]));
  assert(conversaDificil({}, [msg("Isto é uma vergonha!!!")]));
  assert(conversaDificil({}, [msg("QUERO FALAR COM ALGUEM AGORA MESMO")]));
  assert(conversaDificil({ complexo: true }, [msg("olá")]));
  assertEquals(motorDaConversa(true, false).principal, "claude-sonnet-5-5");
  assertEquals(motorDaConversa(true, false).reserva, "claude-haiku-5-5");
});

Deno.test("só as falas da pessoa contam e no teto do dia fica o Haiku", () => {
  assertEquals(conversaDificil({}, [msg("Olá"), bora("O reembolso vai para a carteira.")]), false);
  assertEquals(motorDaConversa(true, true).principal, "claude-haiku-5-5");
});

Deno.test("nunca Opus", () => {
  for (const a of [true, false]) for (const b of [true, false]) {
    const m = motorDaConversa(a, b);
    assert(!m.principal.includes("opus") && !m.reserva.includes("opus"));
  }
});
