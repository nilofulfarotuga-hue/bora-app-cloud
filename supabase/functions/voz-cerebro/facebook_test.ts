// Testes do canal "facebook" do voz-cerebro (missão robo-facebook-2026-12-14).
// deno test supabase/functions/voz-cerebro/facebook_test.ts
import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { FACEBOOK, FERRAMENTAS_FACEBOOK, cartaoFacebook, complexoFacebook, contextoFacebook, publico } from "./facebook.ts";

const msg = (t: string) => ({ role: "user", content: t });

Deno.test("comentario simples vai pelo motor simples (Haiku)", () => {
  assertEquals(complexoFacebook({}, [msg("Como posso encomendar")]), false);
  assertEquals(complexoFacebook({}, [msg("É de onde")]), false);
});

Deno.test("dinheiro, queixa, parceiro e trabalho vao pelo motor complexo (Sonnet)", () => {
  assert(complexoFacebook({}, [msg("Paguei e ainda não recebi o reembolso")]));
  assert(complexoFacebook({}, [msg("Tenho um restaurante, quero ser parceiro")]));
  assert(complexoFacebook({}, [msg("Há vaga para estafeta?")]));
  assert(complexoFacebook({ complexo: true }, [msg("olá")]));
  assert(complexoFacebook({}, [msg("a"), { role: "assistant", content: "b" }, msg("c"), { role: "assistant", content: "d" }, msg("e")]));
});

Deno.test("comentarios sao publicos, mensagens privadas nao", () => {
  assert(publico("facebook_comentario"));
  assert(publico("facebook_comentario_grupo"));
  assert(publico("instagram_comentario"));
  assert(!publico("facebook_messenger"));
  assert(!publico("instagram_dm"));
});

Deno.test("regras do Danilo estao no bloco FACEBOOK", () => {
  assertStringIncludes(FACEBOOK, "TU");
  assertStringIncludes(FACEBOOK, "Nunca \"senhor\"");
  assertStringIncludes(FACEBOOK, "nunca pedes a morada");
  assertStringIncludes(FACEBOOK, "condições à medida do teu negócio");
  assertStringIncludes(FACEBOOK, "IGNORAR");
  assertStringIncludes(FACEBOOK, "passar_a_equipa");
  // Nunca uma comissão nem percentagem de parceiro (regra de 08/12).
  assert(!/\d+\s?%/.test(FACEBOOK));
});

Deno.test("contexto leva os factos, o grupo e diz que o comentario e publico", () => {
  const c = contextoFacebook({ canal_rede: "facebook_comentario_grupo", autor: "Luis", grupo: "Negocios na guarda", publicacao: "Ovos frescos" },
    "segunda-feira, 14 de dezembro de 2026 às 16:30", "OVOS: link https://app.boraguarda.com/#/loja/ovos-frescos-guarda");
  assertStringIncludes(c, "toda a gente lê");
  assertStringIncludes(c, "Negocios na guarda");
  assertStringIncludes(c, "ovos-frescos-guarda");
});

Deno.test("cartao do Telegram leva a resposta pronta e o sitio", () => {
  const t = cartaoFacebook({ o_que_quer: "reembolso", resumo: "pagou duas vezes", resposta_sugerida: "Olá! Já vimos e...", etiqueta: "reembolso" },
    { canal_rede: "facebook_messenger", autor: "Ana", link: "https://business.facebook.com/x" }, false);
  assertStringIncludes(t, "FACEBOOK DA BORA");
  assertStringIncludes(t, "Resposta pronta");
  assertStringIncludes(t, "Olá! Já vimos e...");
  assertStringIncludes(t, "https://business.facebook.com/x");
  assert(!t.includes("Danilo"));
});

Deno.test("ferramentas do Facebook sao estritas e completas", () => {
  for (const f of FERRAMENTAS_FACEBOOK) {
    const props = Object.keys(f.input_schema.properties);
    assertEquals([...f.input_schema.required].sort(), props.sort());
  }
});
