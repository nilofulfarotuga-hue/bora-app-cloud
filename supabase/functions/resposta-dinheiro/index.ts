// Canal "Resposta de dinheiro" no Telegram (pedido do Danilo, 06-07/12/2026).
// Só dinheiro vai ao Danilo. Botões Autorizo / Não. Bot: TELEGRAM_BOT_TOKEN (BoraAdminAlertBot), separado do Hermes.
import { createClient } from "npm:@supabase/supabase-js@2";

const TOKEN = Deno.env.get("TELEGRAM_BOT_TOKEN") ?? "";
const DANILO = 6731890157;
function chaveServidor(): string {
  try {
    const d = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    const v = d["backend-2026-10"] ?? d["default"] ?? Object.values(d)[0];
    if (typeof v === "string" && v) return v;
  } catch (_) { /* segue */ }
  return Deno.env.get("SUPABASE_SECRET_KEY") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
}
const sb = createClient(Deno.env.get("SUPABASE_URL")!, chaveServidor(), { auth: { persistSession: false, autoRefreshToken: false } });
const URL_SELF = "https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/resposta-dinheiro";

async function sha(s: string) {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
}
async function tg(m: string, body: unknown = {}) {
  const r = await fetch(`https://api.telegram.org/bot${TOKEN}/${m}`, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body),
  });
  return await r.json();
}
const J = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { "Content-Type": "application/json" } });
const eur = (v: unknown) => v == null ? "(sem valor)" : `${Number(v).toFixed(2).replace(".", ",")} €`;
const esc = (s: unknown) => String(s ?? "").replace(/[<>&]/g, (c) => ({ "<": "&lt;", ">": "&gt;", "&": "&amp;" }[c]!));

async function chaveOk(req: Request) {
  const { data } = await sb.rpc("resposta_dinheiro_chave_ok", { p: req.headers.get("x-chave") ?? "" });
  return data === true;
}

async function enviar(tipo: string, id: number) {
  let texto = "", cb = "";
  if (tipo === "autorizacao") {
    const { data: a, error } = await sb.from("hermes_autorizacoes").select("*").eq("id", id).single();
    if (!a || a.estado !== "pendente") return { ok: false, motivo: "nao pendente", erro: error?.message };
    const op = a.operacao ?? {};
    const desf = op.da_para_desfazer === true ? "sim" : op.da_para_desfazer === false ? "não" : "não se sabe";
    texto = `<b>RESPOSTA DE DINHEIRO</b>${a.teste ? " (TESTE)" : ""}\n\n<b>Isto é para pagar:</b> ${esc(a.acao)}\n<b>Quanto:</b> ${eur(a.valor_eur)}\n<b>Porquê:</b> ${esc(a.porque)}\n<b>Quem pede:</b> ${esc(a.pedida_por)}\n<b>Dá para desfazer:</b> ${desf}\n\nCarrega Autorizo ou Não. Vale 30 minutos depois de autorizar.`;
    cb = `a:${id}`;
  } else if (tipo === "pergunta") {
    const { data: p, error } = await sb.from("hermes_perguntas").select("*").eq("id", id).single();
    if (!p || p.estado !== "no-danilo") return { ok: false, motivo: "nao esta no danilo", erro: error?.message };
    const desf = p.da_para_desfazer === true ? "sim" : p.da_para_desfazer === false ? "não" : "não se sabe";
    texto = `<b>RESPOSTA DE DINHEIRO</b>\n\n<b>Isto é para pagar:</b> ${esc(p.danilo_pedido || p.pergunta)}\n<b>Quanto:</b> ${eur(p.custo_eur)}\n<b>Porquê:</b> ${esc(p.o_que_faria || p.contexto)}\n<b>Quem pede:</b> ${esc(p.pedida_por)}\n<b>Dá para desfazer:</b> ${desf}`;
    cb = `p:${id}`;
  } else return { ok: false, motivo: "tipo" };
  const r = await tg("sendMessage", {
    chat_id: DANILO, text: texto, parse_mode: "HTML",
    reply_markup: { inline_keyboard: [[{ text: "Autorizo", callback_data: `${cb}:s` }, { text: "Não", callback_data: `${cb}:n` }]] },
  });
  if (r.ok && tipo === "autorizacao") await sb.from("hermes_autorizacoes").update({ telegram_message_id: r.result.message_id }).eq("id", id);
  return { ok: r.ok, message_id: r.result?.message_id, erro: r.ok ? undefined : r.description };
}

async function webhook(u: any) {
  const q = u.callback_query;
  if (!q) return;
  if (q.from?.id !== DANILO) { await tg("answerCallbackQuery", { callback_query_id: q.id, text: "Sem permissão" }); return; }
  const [t, idS, d] = String(q.data ?? "").split(":");
  const id = Number(idS), sim = d === "s";
  let fim = "";
  if (t === "a") {
    const { error } = await sb.rpc("hermes_autorizacao_decidir", {
      p_id: id, p_decisao: sim ? "autorizada" : "recusada", p_via: "telegram", p_quem: "danilo-telegram",
      p_texto: sim ? "autorizo (botão Resposta de dinheiro)" : "não (botão Resposta de dinheiro)", p_telegram_message_id: q.message?.message_id ?? null,
    });
    fim = error ? `Erro: ${error.message}` : sim ? "AUTORIZADO pelo Danilo" : "RECUSADO pelo Danilo";
  } else if (t === "p") {
    const { error } = await sb.from("hermes_perguntas").update({
      danilo_resposta: sim ? "autorizo (botão Resposta de dinheiro)" : "não (botão Resposta de dinheiro)", danilo_em: new Date().toISOString(), estado: "aberta",
    }).eq("id", id).eq("estado", "no-danilo");
    fim = error ? `Erro: ${error.message}` : sim ? "AUTORIZADO pelo Danilo" : "RECUSADO pelo Danilo";
  } else return;
  await tg("answerCallbackQuery", { callback_query_id: q.id, text: fim.slice(0, 190) });
  if (q.message) await tg("editMessageText", { chat_id: DANILO, message_id: q.message.message_id, text: `${q.message.text}\n\n${fim}` });
}

Deno.serve(async (req) => {
  if (!TOKEN) return J({ ok: false, erro: "sem token" }, 500);
  const segredo = await sha(TOKEN + "webhook");
  if (req.headers.get("x-telegram-bot-api-secret-token")) {
    if (req.headers.get("x-telegram-bot-api-secret-token") !== segredo) return J({ ok: false }, 401);
    try { await webhook(await req.json()); } catch (_) { /* nunca devolver erro ao Telegram */ }
    return J({ ok: true });
  }
  if (!(await chaveOk(req))) return J({ ok: false }, 401);
  const b = await req.json().catch(() => ({}));
  if (b.acao === "info") {
    const me = await tg("getMe"); const wh = await tg("getWebhookInfo");
    return J({ bot: me.result?.username, nome: me.result?.first_name, webhook_url: wh.result?.url ?? "", pendentes: wh.result?.pending_update_count, ultimo_erro: wh.result?.last_error_message });
  }
  if (b.acao === "setup") {
    const wh = await tg("getWebhookInfo");
    if (wh.result?.url && wh.result.url !== URL_SELF && !b.forcar) return J({ ok: false, motivo: "bot ja tem outro webhook", url: wh.result.url });
    const n = await tg("setMyName", { name: "Resposta de dinheiro" });
    const ds = await tg("setMyDescription", { description: "Só pedidos de dinheiro do Bora. Carrega Autorizo ou Não." });
    const s = await tg("setWebhook", { url: URL_SELF, secret_token: segredo, allowed_updates: ["callback_query"], drop_pending_updates: true });
    return J({ nome: n.ok, descricao: ds.ok, webhook: s.ok, erro: s.description });
  }
  if (b.acao === "enviar") return J(await enviar(String(b.tipo), Number(b.id)));
  return J({ ok: false, motivo: "acao" }, 400);
});
