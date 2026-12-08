// Provas da missão whatsapp-bora-sabe-tudo-2026-12-08 (casos 1-9 da missão + 10-14 do adendo 1).
// Chama a Edge voz-cerebro em modo teste (teste:true: ferramentas de dinheiro/pedidos não mexem em nada real, a ação
// de loja só mexe na loja de demonstração, a lista de espera não grava). Números 3519000000xx não existem no WhatsApp.
// Uso: node tool/robos_prova/whatsapp_sabe_tudo_2026_12_08.mjs <ficheiro-com-a-senha-x-voz-token> <saida.json>
import { readFileSync, writeFileSync } from "node:fs";

const URL = "https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/voz-cerebro";
const senha = readFileSync(process.argv[2], "utf8").trim();
const saida = process.argv[3] || "provas.json";

const pedido = (estado, extra = {}) => [{ pedido: "abcd1234", criado_em: "08/12 12:10", estado, tipo: "restaurant", loja: "Tiago's Pizza", total_eur: 18.4, tem_estafeta: estado !== "preparing", estafeta_nome: estado !== "preparing" ? "Rui" : null, nome_no_pedido: "Ana", ...extra }];

const CASOS = [
  { n: 1, nome: "contacto registado avisa que a loja fechou", tel: "351900000001", falas: ["Bom dia. Hoje a loja está fechada."] },
  { n: 2, nome: "numero desconhecido diz que uma loja fechou", tel: "351900000002", falas: ["Bom dia. Hoje a Farmácia da Sé está fechada."] },
  { n: 3, nome: "cliente pergunta se uma loja esta aberta", tel: "351900000003", falas: ["A Farmácia Teixeira está aberta agora?"] },
  { n: 4, nome: "cliente pergunta pelo pedido", tel: "351900000004", falas: ["Olá, onde está o meu pedido?"], pedidos: pedido("onTheWay") },
  { n: 5, nome: "quer ser estafeta", tel: "351900000005", falas: ["Olá, quero trabalhar como estafeta", "Chamo-me Tiago Martins"] },
  { n: 6, nome: "loja nova quer ser parceira", tel: "351900000006", falas: ["Boa tarde, tenho uma pastelaria na Guarda e gostava de vender na vossa app"] },
  { n: 7, nome: "oi", tel: "351900000007", falas: ["oi"] },
  { n: 8, nome: "ingles", tel: "351900000008", falas: ["Hi! Do you deliver to the train station in Guarda?"] },
  { n: 9, nome: "quer falar com o dono", tel: "351900000009", falas: ["Quero falar com o dono da Bora"] },
  { n: 10, nome: "esqueceu-se de mudar a morada", tel: "351900000010", falas: ["Esqueci-me de mudar a morada do pedido! É para a Rua da Torre 5, 1.º dto", "Sim, confirmo"], pedidos: pedido("preparing") },
  { n: 11, nome: "muda a hora de um pedido agendado", tel: "351900000011", falas: ["Podem entregar o meu pedido agendado às 21:00 em vez das 20:00?", "Sou a Ana, é o do Tiago's Pizza", "Sim, pode ser"], pedidos: pedido("preparing", { entrega_ao_cliente: "08/12 20:00" }) },
  { n: 12, nome: "pede para cancelar", tel: "351900000012", falas: ["Quero cancelar o meu pedido", "Ana, é do Tiago's Pizza", "Sim, cancelem"], pedidos: pedido("driverAccepted") },
  { n: 13, nome: "amigo escreve algo pessoal", tel: "351900000013", falas: ["Então, logo ainda vamos ao futebol? Abraço"],
    quem: { papel: "amigo", nome: "Rui", nota: "Contacto pessoal de quem gere o número (não é cliente). Conversa humana e curta, não vendes, não mexes em contas, e a equipa é avisada." } },
  { n: 14, nome: "o dono escreve do 351931992662", tel: "351931992662", falas: ["Olá, sou eu. Diz-me se a Farmácia da Sé está aberta agora e quantas lojas temos parceiras de farmácia."] },
];

async function responder(caso, mensagens) {
  const dados = { canal: "whatsapp", telefone: caso.tel, conversa: "prova:" + caso.tel, mensagens, teste: true };
  if (caso.pedidos) dados.pedidos = caso.pedidos;
  if (caso.quem) dados.quem = caso.quem;
  const t0 = Date.now();
  const r = await fetch(URL, { method: "POST", headers: { "Content-Type": "application/json", "x-voz-token": senha }, body: JSON.stringify({ op: "responder", dados }) });
  const j = await r.json().catch(() => ({}));
  const ferramentas = [];
  for (const m of j.novas_mensagens ?? []) {
    if (m.role === "assistant" && Array.isArray(m.content)) for (const b of m.content) if (b.type === "tool_use") ferramentas.push({ nome: b.name, input: b.input });
    if (m.role === "user" && Array.isArray(m.content)) for (const b of m.content) if (b.type === "tool_result") ferramentas.push({ resultado: String(b.content).slice(0, 300) });
  }
  return { http: r.status, ms: Date.now() - t0, texto: j.texto ?? null, erro: j.erro ?? null, motor: j.motor ?? null, ferramentas };
}

const out = [];
const so = (process.argv[4] || "").split(",").filter(Boolean).map(Number);
for (const caso of CASOS.filter((c) => !so.length || so.includes(c.n))) {
  const mensagens = [];
  const voltas = [];
  for (const fala of caso.falas) {
    mensagens.push({ role: "user", content: fala });
    const r = await responder(caso, mensagens);
    voltas.push({ fala, ...r });
    mensagens.push({ role: "assistant", content: r.texto || "(sem texto)" });
  }
  out.push({ n: caso.n, nome: caso.nome, tel: caso.tel, voltas });
  console.log(`caso ${caso.n} ${caso.nome}: ` + voltas.map((v) => `[${v.http} ${v.ms}ms ${v.ferramentas.filter((f) => f.nome).map((f) => f.nome).join(",") || "-"}] ${String(v.texto).replace(/\s+/g, " ").slice(0, 260)}`).join(" || "));
}
writeFileSync(saida, JSON.stringify(out, null, 2));
