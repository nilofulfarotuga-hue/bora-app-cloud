// Teste da regra "nunca o nome do dono nem que há um dono" (missão voz-sem-dono-2026-12-15).
// Caso real (15/12/2026 08:43, WhatsApp): a pessoa escreveu "Bom dia <nome do dono>" e a assistente
// respondeu "Já deixei a sua mensagem ao <nome>". Falha no texto de antes e passa no de agora.
// deno test supabase/functions/voz-cerebro/sem_dono_test.ts --allow-read
import { assert, assertStringIncludes } from "jsr:@std/assert@1";
import { PROMPT_FIXO } from "./prompt.ts";
import { FACEBOOK } from "./facebook.ts";

const INDEX = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
// O texto do canal WhatsApp vive em index.ts (const WHATSAPP = `...`;): lê-se como texto para não arrancar o servidor.
const WHATSAPP = (() => {
  const ini = INDEX.indexOf("const WHATSAPP = `");
  assert(ini >= 0, "não encontrei o texto do WhatsApp em index.ts");
  const fim = INDEX.indexOf("`;", ini);
  return INDEX.slice(ini, fim);
})();

const TEXTOS: Record<string, string> = { PROMPT_FIXO, WHATSAPP, FACEBOOK };

Deno.test("nenhum texto que a assistente lê diz o nome de quem gere a Bora", () => {
  for (const [nome, texto] of Object.entries(TEXTOS)) {
    assert(!/\bdanilo\b/i.test(texto), `${nome} tem o nome do dono`);
  }
});

Deno.test("a regra cobre o caso em que a pessoa escreve o nome", () => {
  assertStringIncludes(PROMPT_FIXO, "NEM QUANDO A PESSOA O ESCREVE");
  assertStringIncludes(PROMPT_FIXO, "Já deixei a sua mensagem à equipa da Bora.");
  assertStringIncludes(PROMPT_FIXO, "não confirmas que há um dono, um chefe ou um responsável");
});

Deno.test("a regra está na lista fechada do que nunca se diz (vale para telefone, WhatsApp e Facebook)", () => {
  const lista = PROMPT_FIXO.slice(PROMPT_FIXO.indexOf("O QUE NUNCA DIZES"));
  assert(lista.length > 0 && PROMPT_FIXO.includes("O QUE NUNCA DIZES"));
  assertStringIncludes(lista.slice(0, 1500), "NEM QUANDO A PESSOA O ESCREVE");
});

Deno.test("no WhatsApp, o amigo ou contacto pessoal não ouve 'para ele ver'", () => {
  assert(!WHATSAPP.includes("para ele ver"), "o texto do amigo ainda aponta para uma pessoa");
  assertStringIncludes(WHATSAPP, "a mensagem fica com a equipa da Bora, sem nomes");
});
