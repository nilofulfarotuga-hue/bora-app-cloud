# -*- coding: utf-8 -*-
"""porteiro.py — o porteiro do credito do Claude (missao motor-claude, 31/10/2026).

Ordem do Danilo (31/10 06:08): os robos usam PRIMEIRO o Claude, pago pelo credito mensal da API que
vem com o plano Ultra (200 USD/mes, nao passa de um mes para o outro). Quando a parte do dia ou o
credito do mes acaba, caem sozinhos na rotacao gratis que o Motor Bora ja tem. Quando chega o
credito novo, voltam sozinhos ao Claude.

Um sitio so decide: este. O Motor Bora (roteador.chamar) pergunta aqui ANTES de descer a cadeia
gratis, para os perfis `claude-*` (catalogo.PERFIS). As Edge Functions seguem a MESMA regra pela
funcao SQL public.ia_claude_pode (migracao 20261031_motor_claude_porteiro.sql).

Regra do ritmo (para o credito durar o mes todo):
    resta      = credito lido na Console - gasto desde essa leitura
    parte/dia  = (resta + gasto de hoje) / dias ate ao proximo credito (minimo 1)
    P1 (clientes)                 usa enquanto houver credito
    P2 (Emerson, decisoes)        usa ate a parte do dia
    P3 (agentes, radares, volume) usa ate metade da parte do dia
Erros que mandam logo para a rotacao gratis, sem erro para ninguem: sem saldo (400 "credit balance
is too low" / 402) -> Claude "dormido" ate ao proximo credito; 401/403 (chave) -> 6 h; 404 -> 6 h;
429 -> o que a API pedir (min 60 s); 529/5xx -> 60 s; mais de 20 s -> 60 s.

Modelos (precos oficiais 31/10, USD por milhao): conversas com clientes, Emerson e decisoes =
claude-sonnet-5-5; classificar, resumir, agentes e volume = claude-haiku-5-5; Opus nunca automatico.
Cache: o texto fixo (system + ferramentas) vai com cache_control (API nativa Messages).

A chave vem da variavel CLAUDE_ROBOS_API_KEY (ficheiro /opt/segredos/claude.env, 600, root).
Nome proprio de proposito: nunca ANTHROPIC_API_KEY, para nenhum Claude Code a apanhar sem querer.
Nunca se imprime nem se grava em log.

01/11/2026 (missao infra-claude-tudo, ordem do Danilo 19:56 "sem limite, nunca ficar sem"): SEM RACAO.
Enquanto houver credito TUDO passa pelo Claude (P1, P2 e P3), sem parte do dia nem conta local: quem
diz que o credito acabou e a API (402 / 400 "credit balance"). Ai o Claude fica dormido ate ao credito
novo (30/11) e tudo cai na rotacao gratis do Motor, do melhor para o pior; volta sozinho. 401/403 ->
pausa 6 h; 429 -> tenta de novo daqui a 2 min; 529/5xx/timeout -> 60 s. A racao antiga continua no
codigo e liga-se com cfg["racao"]=true (POST /porteiro/recarregar {"config":{"racao":true}}).
Perfis novos: claude-dipsy (Sonnet, o Dipsy do PC pela Tailscale) e claude-opus (Opus 5.5, so a pedido:
Dipsy /opus e decisoes que o Danilo pede "com o melhor"). As falhas de saldo/chave tambem vao para o
livro (ok=false) para a RPC ia_claude_pode das Edge Functions saber que o credito acabou.

04/12/2026 (missao claude-mes-todo-2026-12-04, regra do Danilo 04/12 07:21, substitui a de 28-29/11 "interno so
nos gratis"): TUDO pelo Claude, nada gratis, e o credito tem de chegar ao mes todo.
    pessoas  (claude-cliente)                     Sonnet sempre que houver saldo; nunca param.
    conversa (claude-so-decisao: Emerson a falar com o Danilo e tarefas complexas)   Sonnet.
    jai      (claude-opus: robo do site do Jai)   Opus dentro da racao do dia; passada a racao, Sonnet.
    interno  (tudo o resto: rondas, crons, torre, fiscal, despachante, juiz, agentes, radares, classificar,
              volume, Dipsy; perfil novo claude-so-ronda para as rotinas do Hermes)     Haiku. Sobe ao Sonnet so
              quando o Haiku falha 2 vezes no mesmo pedido (e nunca com a racao passada ou o travao puxado).
    Racao do dia (ia_racao.racao_dia_usd, lida pela RPC ia_claude_pode de 5 em 5 min): passada, o interno fica
    todo no Haiku; os clientes nunca param.
    Travao por hora: se o interno passar 1 USD numa hora (ou 40 chamadas Sonnet), o resto dessa hora fica no Haiku
    sem subir ao Sonnet e sai UMA linha ao Danilo no Telegram por hora. A conversa tem travao proprio de 3 USD/hora.
    Gratis so com o saldo a zero (a API diz 402): dormido ate ao credito novo e volta sozinho. so_clientes e a
    poupanca dos 85% deixaram de valer.
"""
import collections
import datetime
import json
import os
import re
import threading
import time
import urllib.error
import urllib.request

try:
    from zoneinfo import ZoneInfo
    LISBOA = ZoneInfo("Europe/Lisbon")
except Exception:  # noqa: BLE001
    LISBOA = datetime.timezone.utc

API = "https://api.anthropic.com/v1/messages"
VERSAO_API = "2023-06-01"
VAR_CHAVE = "CLAUDE_ROBOS_API_KEY"
TIMEOUT_S = 20
# o Dipsy e o Opus trabalham com contextos grandes e respostas longas (codigo): mais tempo antes de cair
TIMEOUT_POR_PERFIL = {"claude-dipsy": 900, "claude-opus": 900}
PAUSA_429_S = 120            # 01/11: "429 -> tenta de novo em 2 min"

# USD por milhao de tokens: (entrada, saida, escrita de cache 5 min = 1,25x, leitura de cache)
PRECOS = {
    "claude-haiku-5-5": (0.10, 0.50, 0.125, 0.01),
    "claude-sonnet-5-5": (2.00, 10.00, 2.50, 0.20),
    "claude-opus-5-5": (4.00, 20.00, 5.00, 0.20),
}
PRECOS_HAIKU_LONGO = (0.50, 2.50, 0.625, 0.05)      # Haiku 5.5 com mais de 100 mil tokens no pedido
MODELOS_AUTOMATICOS = ("claude-haiku-5-5", "claude-sonnet-5-5")   # Opus nunca automatico

# perfil do Motor Bora -> (prioridade, modelo por omissao). O painel pode mudar o modelo e desligar.
PERFIS_CLAUDE = {
    "claude-cliente":     (1, "claude-sonnet-5-5"),
    "claude-classificar": (1, "claude-haiku-5-5"),
    "claude-decisao":     (2, "claude-haiku-5-5"),     # 04/12: torre, fiscal, juiz, despachante -> Haiku
    "claude-agente":      (3, "claude-haiku-5-5"),
    "claude-volume":      (3, "claude-haiku-5-5"),
    # "so Claude" (sem cauda gratis no Motor): para o OmniRoute, que tem a sua propria cadeia gratis atras.
    # Sem credito/sem chave o Motor responde 503 logo e o OmniRoute desce sem perder tempo (31/10: o Hermes
    # manda pedidos grandes e privados que a cauda gratis do Motor nao serve -> 87 s em vez de ~7 s).
    "claude-so-decisao":  (2, "claude-sonnet-5-5"),
    "claude-so-volume":   (3, "claude-haiku-5-5"),
    # 04/12/2026: as rotinas automaticas do Hermes (crons, rondas, agentes pelo OmniRoute) separadas da conversa
    "claude-so-ronda":    (3, "claude-haiku-5-5"),
    # 01/11/2026: o Dipsy (PC, pela Tailscale com X-Porteiro-Token) e o Opus a pedido
    "claude-dipsy":       (3, "claude-haiku-5-5"),     # 04/12: Dipsy -> Haiku (regra do Danilo)
    "claude-muse":        (3, "claude-haiku-5-5"),     # 15/12 (bloco 12): o Muse pelo Cortex (pedir_ao_claude)
    "claude-opus":        (1, "claude-opus-5-5"),
}
# 04/12/2026: classe de cada perfil (o resto e "interno")
CLASSE_PERFIL = {"claude-cliente": "pessoas", "claude-so-decisao": "conversa", "claude-opus": "jai"}
HAIKU, SONNET, OPUS = "claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"

# 15/12/2026 (missao organograma-agentes, blocos 9 A e C): motor escolhido por comando (tabela ia_motor_escolhido:
# /motor no Telegram, motor_mudar no Cortex) e motor automatico. Em "auto" um classificador barato (regras e, se for
# preciso, o Haiku com 5 tokens) marca o pedido micro/baixo/medio/alto e o degrau escolhe o motor; se falhar, sobe
# UM degrau (nunca repete o mesmo). So para as classes interno e conversa: "pessoas" (atendimento) e "jai" seguem as
# regras proprias. Opus em auto tem teto de 0,50 USD/dia; Fable nunca na API (fica Opus).
ALVO_POR_PERFIL = {"claude-dipsy": "dipsy", "claude-cliente": "robos", "claude-muse": "muse"}   # o resto e o Hermes
DEGRAUS = (("micro", HAIKU, "low"), ("baixo", HAIKU, "high"), ("medio", SONNET, "low"), ("alto", OPUS, "medium"))
MOTOR_FIXO = {"haiku": (HAIKU, "low"), "sonnet": (SONNET, "low"), "opus": (OPUS, "medium"), "fable": (OPUS, "medium")}
OPUS_AUTO_TETO_USD = 0.50
MOTOR_CACHE_S = 60
RE_DIFICIL = re.compile(r"reclam|queix|reembols|dinheiro|pagament|zangad|diagnost|causa.raiz|seguran|migra[cç]|"
                        r"\bsql\b|negoci|vender|proposta comercial|arquitet", re.I)
CLASSIFICADOR = ("Classifica a dificuldade do pedido para escolher o modelo de IA. Responde SO uma palavra: micro "
                 "(resposta curta e obvia), baixo (tarefa simples com alguns passos), medio (escrever para pessoas, "
                 "negociar, diagnosticar, varios passos com decisao) ou alto (decisao rara, cara ou arriscada, "
                 "arquitetura).")
RACAO_DIA_USD = 6.50                    # ia_racao.racao_dia_usd (04/12); a RPC ia_claude_pode manda quando responde
TRAVAO_INTERNO_USD_HORA = 1.0           # B4: interno acima de 1 USD numa hora -> Haiku ate ao fim da hora
TRAVAO_INTERNO_SONNET_HORA = 40         # ... ou 40 chamadas Sonnet do interno numa hora
TRAVAO_CONVERSA_USD_HORA = 3.0          # rede de seguranca da conversa (Sonnet) -> Haiku ate ao fim da hora
# so estes perfis podem usar o Opus (nunca automatico nos outros)
PERFIS_OPUS = ("claude-opus",)
# perfis que trazem o seu proprio sistema (o Dipsy carrega o mapa, as regras e os erros no arranque):
# nao levam o bloco comum dos robos que falam com clientes
PERFIS_SEM_COMUM = ("claude-dipsy", "claude-opus")
# esforco por perfil (o resto fica em "low", como a 31/10)
ESFORCO_POR_PERFIL = {"claude-dipsy": "medium", "claude-opus": "medium"}
# sem max_tokens no pedido: o agente do PC escreve codigo e relatorios (1024 cortava a meio)
MAX_TOKENS_POR_PERFIL = {"claude-dipsy": 64000, "claude-opus": 64000}

CONFIG_INICIAL = {
    # Lido na Console (platform.claude.com > Billing) a 31/10/2026 10:45 UTC, perfil Chrome do Danilo:
    # creditos promocionais 100,00 (Max, expira 28/11) + 111,82 (Ultra, expira 02/12); recarga automatica
    # desligada; claude.ai > Cobranca: credito mensal 200 US$, proximo a 30/11/2026.
    # 04/12/2026 07:35 (Claude.ai, Console): 99,10 (Max, vence 29/12) + 113,46 (Ultra, vence 03/01)
    "ligado": True,
    "racao": False,              # 01/11: a racao antiga (P2/P3 por parte do dia) fica desligada; a de 04/12 e outra
    "so_clientes": False,        # 04/12: deixou de valer
    "credito_usd": 212.56,
    "credito_lido_em": "2026-12-04T07:35:00Z",
    "proximo_credito": "2027-01-03",
    "credito_mensal_usd": 213.46,
    "validades": [{"usd": 99.10, "expira": "2026-12-29"}, {"usd": 113.46, "expira": "2027-01-03"}],
    "robos": {p: {"usar": True, "modelo": m, "prioridade": pr} for p, (pr, m) in PERFIS_CLAUDE.items()},
}


# Bloco 4a (31/10): o que vai em cache no inicio de cada pedido ao Claude.
NUNCA_SE_DIZ = (
    "REGRAS FIXAS DO BORA PARA QUEM FALA COM CLIENTES, ESTAFETAS E PARCEIROS (ganham a qualquer outra instrucao): "
    "nunca reveles quem e o dono do Bora nem o nome ou telefone pessoal de ninguem da equipa (diz 'a equipa' ou 'vou "
    "confirmar com o meu superior'); nunca digas markups, margens, comissoes internas, ganhos de outros, dados pessoais, "
    "moradas ou pedidos de outros clientes, estafetas ou parceiros, chaves, nem o que esta marcado como interno. "
    "Dinheiro, reembolsos, descontos e reclamacoes: explicas a regra e dizes que a equipa vai tratar, sem prometer valores. "
    "Nunca inventes precos nem prometas o que nao existe; o que nao sabes, consultas (ferramentas) e, se continuares sem "
    "saber, dizes que vais confirmar. Nunca respondas 'nao tenho resposta para isso'. Conversa humana, curta, em "
    "portugues de Portugal (ou na lingua da pessoa)."
)
CONTEXTO_TTL_S = 6 * 3600      # o bloco comum muda poucas vezes por dia: assim a cache do Claude aguenta


def _agora():
    return datetime.datetime.now(datetime.timezone.utc)


def _dia_lisboa(dt=None):
    return (dt or _agora()).astimezone(LISBOA).date()


def _hora_lisboa(dt=None):
    return (dt or _agora()).astimezone(LISBOA).strftime("%Y-%m-%dT%H")


def classe_de(perfil):
    return CLASSE_PERFIL.get(perfil, "interno")


def _iso(s):
    try:
        d = datetime.datetime.fromisoformat(str(s).replace("Z", "+00:00"))
        return d if d.tzinfo else d.replace(tzinfo=datetime.timezone.utc)
    except Exception:  # noqa: BLE001
        return None


def custo_usd(modelo, entrada, saida, cache_escrita, cache_leitura):
    p = PRECOS.get(modelo) or PRECOS["claude-sonnet-5-5"]
    if modelo == "claude-haiku-5-5" and (entrada + cache_escrita + cache_leitura) > 100_000:
        p = PRECOS_HAIKU_LONGO
    return round((entrada * p[0] + saida * p[1] + cache_escrita * p[2] + cache_leitura * p[3]) / 1_000_000.0, 6)


# ------------------------------------------------------------------ traducao OpenAI <-> Anthropic
def _texto_de(conteudo):
    if conteudo is None:
        return ""
    if isinstance(conteudo, str):
        return conteudo
    if isinstance(conteudo, list):
        return "".join((x.get("text") or "") for x in conteudo if isinstance(x, dict) and x.get("type") in ("text", "input_text", None))
    return str(conteudo)


def _blocos_user(conteudo):
    """Conteudo de uma mensagem user no formato OpenAI -> blocos Anthropic (texto e imagens)."""
    if isinstance(conteudo, str) or conteudo is None:
        return [{"type": "text", "text": conteudo or "(vazio)"}]
    out = []
    for x in conteudo:
        if not isinstance(x, dict):
            continue
        t = x.get("type")
        if t in ("text", "input_text"):
            if x.get("text"):
                out.append({"type": "text", "text": x["text"]})
        elif t == "image_url":
            url = (x.get("image_url") or {}).get("url") if isinstance(x.get("image_url"), dict) else x.get("image_url")
            if isinstance(url, str) and url.startswith("data:") and ";base64," in url:
                cab, dados = url.split(",", 1)
                out.append({"type": "image", "source": {"type": "base64", "media_type": cab[5:].split(";")[0] or "image/jpeg", "data": dados}})
            elif isinstance(url, str) and url.startswith("http"):
                out.append({"type": "image", "source": {"type": "url", "url": url}})
    return out or [{"type": "text", "text": "(vazio)"}]


def para_anthropic(mensagens, tools, memoria_blocos):
    """Mensagens OpenAI -> (system, messages, tools) Anthropic.

    - system: todos os textos `system` juntos, cache_control no ultimo bloco (cacheia ferramentas + system).
    - tool calls do assistente -> blocos tool_use; se ainda tivermos na memoria o conteudo ORIGINAL dessa
      resposta (com eventuais blocos thinking), repoe-se esse, sem tocar (o cliente OpenAI deita-os fora).
    - mensagens `tool` seguidas -> UMA mensagem user com todos os tool_result (resultados paralelos juntos).
    - a primeira mensagem tem de ser user; a ultima nao pode ser do assistente (sem prefill nestes modelos).
    """
    sistema, msgs = [], []
    for m in mensagens or []:
        papel = m.get("role")
        if papel in ("system", "developer"):
            t = _texto_de(m.get("content")).strip()
            if t:
                sistema.append(t)
            continue
        if papel == "assistant":
            ids = [tc.get("id") for tc in (m.get("tool_calls") or []) if tc.get("id")]
            original = memoria_blocos.get(ids[0]) if ids else None
            if original is not None and all(memoria_blocos.get(i) is original for i in ids):
                blocos = original
            else:
                blocos = []
                t = _texto_de(m.get("content")).strip()
                if t:
                    blocos.append({"type": "text", "text": t})
                for tc in m.get("tool_calls") or []:
                    fn = tc.get("function") or {}
                    try:
                        entrada = json.loads(fn.get("arguments") or "{}")
                    except Exception:  # noqa: BLE001
                        entrada = {"_texto": fn.get("arguments")}
                    if not isinstance(entrada, dict):
                        entrada = {"valor": entrada}
                    blocos.append({"type": "tool_use", "id": tc.get("id") or ("toolu_%d" % len(msgs)), "name": fn.get("name") or "ferramenta", "input": entrada})
            if not blocos:
                continue
            msgs.append({"role": "assistant", "content": blocos})
            continue
        if papel == "tool":
            bloco = {"type": "tool_result", "tool_use_id": m.get("tool_call_id") or "", "content": _texto_de(m.get("content")) or "(sem resultado)"}
            if msgs and msgs[-1]["role"] == "user" and msgs[-1]["content"] and msgs[-1]["content"][0].get("type") == "tool_result":
                msgs[-1]["content"].append(bloco)
            else:
                msgs.append({"role": "user", "content": [bloco]})
            continue
        # user (e qualquer papel desconhecido)
        blocos = _blocos_user(m.get("content"))
        if msgs and msgs[-1]["role"] == "user" and msgs[-1]["content"] and msgs[-1]["content"][0].get("type") != "tool_result":
            msgs[-1]["content"].extend(blocos)
        else:
            msgs.append({"role": "user", "content": blocos})
    if not msgs or msgs[0]["role"] != "user":
        msgs.insert(0, {"role": "user", "content": [{"type": "text", "text": "(inicio da conversa)"}]})
    if msgs[-1]["role"] == "assistant":
        msgs.append({"role": "user", "content": [{"type": "text", "text": "Continua."}]})
    system = None
    if sistema:
        system = [{"type": "text", "text": t} for t in sistema]
        system[-1]["cache_control"] = {"type": "ephemeral"}
    ferramentas = None
    if tools:
        ferramentas = []
        for t in tools:
            fn = (t or {}).get("function") or t or {}
            if not fn.get("name"):
                continue
            esquema = fn.get("parameters") or {"type": "object", "properties": {}}
            if not isinstance(esquema, dict) or esquema.get("type") != "object":
                esquema = {"type": "object", "properties": {}}
            ferramentas.append({"name": fn["name"], "description": (fn.get("description") or fn["name"])[:1024], "input_schema": esquema})
        if ferramentas and system is None:
            ferramentas[-1]["cache_control"] = {"type": "ephemeral"}
        ferramentas = ferramentas or None
    return system, msgs, ferramentas


def para_openai(r, modelo):
    """Resposta Anthropic -> resposta OpenAI chat.completion."""
    texto, chamadas = [], []
    for b in r.get("content") or []:
        if b.get("type") == "text":
            texto.append(b.get("text") or "")
        elif b.get("type") == "tool_use":
            chamadas.append({"id": b.get("id"), "type": "function",
                             "function": {"name": b.get("name"), "arguments": json.dumps(b.get("input") or {}, ensure_ascii=False)}})
    msg = {"role": "assistant", "content": "".join(texto).strip()}
    if chamadas:
        msg["tool_calls"] = chamadas
    fim = {"end_turn": "stop", "stop_sequence": "stop", "tool_use": "tool_calls", "max_tokens": "length"}.get(r.get("stop_reason"), "stop")
    u = r.get("usage") or {}
    ent, sai = int(u.get("input_tokens") or 0), int(u.get("output_tokens") or 0)
    ce, cl = int(u.get("cache_creation_input_tokens") or 0), int(u.get("cache_read_input_tokens") or 0)
    return {"object": "chat.completion", "model": "claude:" + modelo,
            "choices": [{"index": 0, "message": msg, "finish_reason": fim}],
            "usage": {"prompt_tokens": ent + ce + cl, "completion_tokens": sai, "total_tokens": ent + ce + cl + sai,
                      "prompt_tokens_details": {"cached_tokens": cl},
                      "cache_creation_input_tokens": ce, "cache_read_input_tokens": cl,
                      "custo_usd": custo_usd(modelo, ent, sai, ce, cl)}}


def _tem_thinking(msgs):
    return any(isinstance(b, dict) and b.get("type") in ("thinking", "redacted_thinking")
               for m in msgs or [] if isinstance(m.get("content"), list) for b in m["content"])


def _sem_thinking(msgs):
    out = []
    for m in msgs or []:
        c = m.get("content")
        if isinstance(c, list):
            c = [b for b in c if not (isinstance(b, dict) and b.get("type") in ("thinking", "redacted_thinking"))]
            if not c:
                continue
            m = dict(m, content=c)
        out.append(m)
    return out


# ------------------------------------------------------------------ o porteiro
class Porteiro:
    def __init__(self, env, pasta, registar=None, supa=None, http=None):
        self.env = env or {}
        self.pasta = pasta
        self.registar = registar or (lambda o: None)
        self.supa = supa
        self.http = http or self._http          # trocavel nos testes (base falsa)
        self.lock = threading.Lock()
        self.cfg_path = os.path.join(pasta, "claude_credito.json")
        self.estado_path = os.path.join(pasta, "claude_estado.json")
        self.livro_path = os.path.join(pasta, "ia_gastos.jsonl")
        self.sync_path = os.path.join(pasta, "ia_gastos.sync")
        self.cfg = self._ler_json(self.cfg_path) or dict(CONFIG_INICIAL)
        if not os.path.exists(self.cfg_path):
            self._gravar_json(self.cfg_path, self.cfg)
        est = self._ler_json(self.estado_path) or {}
        self.dormido_ate = est.get("dormido_ate")          # ISO; credito acabado
        self.castigo_ate = float(est.get("castigo_ate") or 0)
        self.castigo_motivo = est.get("castigo_motivo")
        # so memoria (provas); 04/12: +hora_interno_usd_extra / hora_sonnet_extra / hora_conversa_usd_extra (travao B4)
        self.simular = {"sem_saldo": False, "gasto_hoje_extra_usd": 0.0, "hora_interno_usd_extra": 0.0,
                        "hora_sonnet_extra": 0, "hora_conversa_usd_extra": 0.0}
        self.avisar = None                                  # o servidor liga aqui o Telegram (avisar)
        self.blocos = collections.OrderedDict()             # tool_use id -> content original
        self.ultimas = collections.deque(maxlen=50)
        self.gasto_desde, self.gasto_hoje, self.dia = 0.0, 0.0, _dia_lisboa()
        self.por_robo_hoje = collections.Counter()
        self.por_modelo_hoje = collections.Counter()
        # 04/12: travao por hora (contas desta hora de Lisboa, so do que passa por aqui)
        self.hora, self.hora_interno_usd, self.hora_interno_sonnet, self.hora_conversa_usd = _hora_lisboa(), 0.0, 0, 0.0
        self.hora_avisada = None
        # 04/12: racao do dia lida da base (ia_claude_pode); sem base, conta local + RACAO_DIA_USD
        self.racao_base = None                              # {"racao_hoje_usd", "gasto_hoje_usd", "resta_usd", "lido"}
        self.ctx_paginas, self.ctx_licoes, self.ctx_lido = {}, [], 0.0
        self._recontar()

    # ---------- ficheiros
    @staticmethod
    def _ler_json(p):
        try:
            with open(p, encoding="utf-8") as fh:
                return json.load(fh)
        except Exception:  # noqa: BLE001
            return None

    @staticmethod
    def _gravar_json(p, d):
        tmp = p + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(d, fh, ensure_ascii=False, indent=1)
        os.replace(tmp, p)

    def _gravar_estado(self):
        self._gravar_json(self.estado_path, {"dormido_ate": self.dormido_ate, "castigo_ate": self.castigo_ate,
                                              "castigo_motivo": self.castigo_motivo, "guardado": _agora().isoformat(timespec="seconds")})

    def _recontar(self):
        lido = _iso(self.cfg.get("credito_lido_em")) or _agora()
        hoje, hora = _dia_lisboa(), _hora_lisboa()
        desde, dia, robo, modelo = 0.0, 0.0, collections.Counter(), collections.Counter()
        h_int, h_son, h_conv = 0.0, 0, 0.0
        try:
            with open(self.livro_path, encoding="utf-8") as fh:
                for ln in fh:
                    try:
                        g = json.loads(ln)
                    except Exception:  # noqa: BLE001
                        continue
                    q = _iso(g.get("quando"))
                    c = float(g.get("custo_usd") or 0)
                    if q and q >= lido:
                        desde += c
                    if q and _dia_lisboa(q) == hoje:
                        dia += c
                        robo[g.get("perfil") or "?"] += c
                        modelo[g.get("modelo") or "?"] += c
                    if q and _hora_lisboa(q) == hora and g.get("ok", True):
                        cl = classe_de(g.get("perfil"))
                        if cl == "interno":
                            h_int += c
                            h_son += 1 if g.get("modelo") == SONNET else 0
                        elif cl == "conversa":
                            h_conv += c
        except FileNotFoundError:
            pass
        self.gasto_desde, self.gasto_hoje, self.dia, self.por_robo_hoje = desde, dia, hoje, robo
        self.por_modelo_hoje = modelo
        self.hora, self.hora_interno_usd, self.hora_interno_sonnet, self.hora_conversa_usd = hora, h_int, h_son, h_conv

    def recarregar_config(self, novo=None):
        """O painel muda o credito/interruptores em platform_settings; o laco de fundo chama isto."""
        with self.lock:
            if novo:
                self.cfg.update({k: v for k, v in novo.items() if v is not None})
                self._gravar_json(self.cfg_path, self.cfg)
            self._recontar()

    # ---------- chave e chamada HTTP
    def chave(self):
        return (self.env.get(VAR_CHAVE) or "").strip()

    def _http(self, corpo, timeout):
        req = urllib.request.Request(API, data=json.dumps(corpo).encode("utf-8"), method="POST", headers={
            "x-api-key": self.chave(), "anthropic-version": VERSAO_API, "content-type": "application/json",
            "user-agent": "motor-bora-porteiro/1"})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.status, json.loads(r.read().decode("utf-8") or "{}"), dict(r.headers)
        except urllib.error.HTTPError as e:
            try:
                d = json.loads(e.read().decode("utf-8") or "{}")
            except Exception:  # noqa: BLE001
                d = {}
            return e.code, d, dict(e.headers or {})
        except Exception as e:  # noqa: BLE001  (rede, timeout)
            return 0, {"_erro": "%s: %s" % (type(e).__name__, str(e)[:160])}, {}

    # ---------- a regra
    def contas(self):
        with self.lock:
            if _dia_lisboa() != self.dia:
                self._recontar()
            credito = float(self.cfg.get("credito_usd") or 0)
            gasto_hoje = self.gasto_hoje + float(self.simular.get("gasto_hoje_extra_usd") or 0)
            resta = credito - self.gasto_desde - float(self.simular.get("gasto_hoje_extra_usd") or 0)
            try:
                prox = datetime.date.fromisoformat(str(self.cfg.get("proximo_credito"))[:10])
            except Exception:  # noqa: BLE001
                prox = _dia_lisboa() + datetime.timedelta(days=30)
            dias = max(1, (prox - _dia_lisboa()).days)
            parte = max(0.0, resta + gasto_hoje) / dias
            return {"credito_usd": round(credito, 4), "gasto_desde_leitura_usd": round(self.gasto_desde, 6),
                    "resta_usd": round(resta, 4), "gasto_hoje_usd": round(gasto_hoje, 6), "dias_ate_proximo": dias,
                    "parte_do_dia_usd": round(parte, 4), "proximo_credito": str(prox),
                    "por_robo_hoje_usd": {k: round(v, 6) for k, v in self.por_robo_hoje.items()}}

    # ---------- 04/12/2026: racao do dia e travao por hora
    def ler_racao(self):
        """RPC ia_claude_pode (so leitura) -> racao e gasto de hoje de TODOS os robos (Edge + VPS). De 5 em 5 min."""
        if not self.supa:
            return False
        try:
            r = self.supa.rpc("ia_claude_pode", {"p_prioridade": 3, "p_robo": "claude-agente"})
            if isinstance(r, list):
                r = r[0] if r else {}
            if isinstance(r, dict) and "racao_hoje_usd" in r:
                self.racao_base = {"racao_hoje_usd": float(r.get("racao_hoje_usd") or RACAO_DIA_USD),
                                   "gasto_hoje_usd": float(r.get("gasto_hoje_usd") or 0),
                                   "resta_usd": r.get("resta_usd"), "lido": _agora().isoformat(timespec="seconds")}
                return True
        except Exception as e:  # noqa: BLE001
            self.registar({"evento": "porteiro-racao-erro", "erro": str(e)[:160]})
        return False

    def racao(self):
        """-> (gasto_hoje_usd, racao_hoje_usd, passada). O gasto e o maior entre a base e a conta local."""
        rb = self.racao_base or {}
        lido = _iso(rb.get("lido"))
        fresco = lido and (_agora() - lido).total_seconds() < 1800 and _dia_lisboa(lido) == _dia_lisboa()
        racao = float(rb.get("racao_hoje_usd") or RACAO_DIA_USD) if fresco else RACAO_DIA_USD
        gasto = max(float(rb.get("gasto_hoje_usd") or 0) if fresco else 0.0, self.gasto_hoje)
        gasto += float(self.simular.get("gasto_hoje_extra_usd") or 0)
        return round(gasto, 4), round(racao, 4), gasto >= racao

    def travao(self, classe):
        """-> motivo (texto) se o travao desta hora esta puxado para a classe, senao None."""
        if _hora_lisboa() != self.hora:
            with self.lock:
                self._recontar()
        s = self.simular
        if classe == "interno":
            usd = self.hora_interno_usd + float(s.get("hora_interno_usd_extra") or 0)
            son = self.hora_interno_sonnet + int(s.get("hora_sonnet_extra") or 0)
            if usd >= TRAVAO_INTERNO_USD_HORA or son >= TRAVAO_INTERNO_SONNET_HORA:
                return "travao da hora: interno com %.2f USD e %d chamadas Sonnet nesta hora (limite %.2f USD ou %d)" % (
                    usd, son, TRAVAO_INTERNO_USD_HORA, TRAVAO_INTERNO_SONNET_HORA)
        elif classe == "conversa":
            usd = self.hora_conversa_usd + float(s.get("hora_conversa_usd_extra") or 0)
            if usd >= TRAVAO_CONVERSA_USD_HORA:
                return "travao da hora: conversa com %.2f USD nesta hora (limite %.2f USD)" % (usd, TRAVAO_CONVERSA_USD_HORA)
        return None

    def _avisar_travao(self, motivo):
        """No maximo UMA linha por hora ao Danilo. Em simulacao so fica no registo (sem Telegram)."""
        hora = _hora_lisboa()
        if self.hora_avisada == hora:
            return
        self.hora_avisada = hora
        simulado = any(self.simular.get(k) for k in ("hora_interno_usd_extra", "hora_sonnet_extra", "hora_conversa_usd_extra"))
        texto = ("Motor Bora: o gasto do Claude nesta hora passou o limite (%s). O resto da hora fica no Haiku, "
                 "o Hermes continua a trabalhar." % motivo.split(": ", 1)[-1])
        self.registar({"evento": "travao-hora", "hora": hora, "motivo": motivo, "simulado": simulado, "texto": texto})
        if not simulado and self.avisar:
            try:
                threading.Thread(target=self.avisar, args=(texto,), daemon=True).start()
            except Exception:  # noqa: BLE001
                pass

    def decidir(self, perfil, modelo_pedido=None):
        """-> (pode, motivo, modelo, prioridade). Regra de 04/12/2026 (ver o topo do ficheiro)."""
        if perfil not in PERFIS_CLAUDE:
            return False, "perfil sem Claude", None, None
        pr, modelo = PERFIS_CLAUDE[perfil]
        robo = (self.cfg.get("robos") or {}).get(perfil) or {}
        pr = int(robo.get("prioridade") or pr)
        classe = classe_de(perfil)
        gasto_dia, racao, passada = self.racao()
        travado = self.travao(classe)
        if classe == "pessoas":
            modelo = robo.get("modelo") if robo.get("modelo") in MODELOS_AUTOMATICOS else SONNET
            motivo = "pessoas: %s sempre que houver saldo" % modelo
        elif classe == "conversa":
            modelo, motivo = SONNET, "conversa com o Danilo / tarefa complexa: Sonnet"
            if travado:
                modelo, motivo = HAIKU, travado + " -> Haiku"
        elif classe == "jai":
            modelo, motivo = OPUS, "Jai: Opus dentro da racao (%.2f de %.2f USD hoje)" % (gasto_dia, racao)
            if passada:
                modelo, motivo = SONNET, "Jai: racao de hoje passada (%.2f de %.2f USD) -> Sonnet" % (gasto_dia, racao)
        else:
            modelo, motivo = HAIKU, "interno: Haiku (sobe ao Sonnet so se o Haiku falhar 2 vezes)"
            if travado:
                motivo = travado + " -> so Haiku ate ao fim da hora"
            elif passada:
                motivo = "interno: racao de hoje passada (%.2f de %.2f USD) -> so Haiku" % (gasto_dia, racao)
        if modelo_pedido in MODELOS_AUTOMATICOS and classe in ("pessoas", "conversa") and not travado:
            modelo = modelo_pedido
        if travado:
            self._avisar_travao(travado)
        if not self.cfg.get("ligado", True):
            return False, "Claude desligado no painel", modelo, pr
        if robo.get("usar") is False:
            return False, "Claude desligado para %s" % perfil, modelo, pr
        if not self.chave():
            return False, "sem chave do Claude (%s)" % VAR_CHAVE, modelo, pr
        agora = _agora()
        if self.simular.get("sem_saldo"):
            return False, "sem saldo (simulado no porteiro)", modelo, pr
        if self.dormido_ate and (_iso(self.dormido_ate) or agora) > agora:
            return False, "Claude dormido (sem credito) ate %s" % self.dormido_ate, modelo, pr
        if self.castigo_ate > time.time():
            return False, "Claude em pausa: %s" % (self.castigo_motivo or "erro"), modelo, pr
        # 04/12/2026: a poupanca dos 85% (22/11) e o so_clientes (28/11) mandavam o interno aos gratis: deixaram de
        # valer. Gratis so quando a API diz que o saldo acabou (dormido, acima).
        if not self.cfg.get("racao", False):
            return True, motivo, modelo, pr
        c = self.contas()
        if c["resta_usd"] <= 0:
            return False, "credito do mes acabado", modelo, pr
        if pr <= 1:
            return True, "P1 usa enquanto houver credito", modelo, pr
        limite = c["parte_do_dia_usd"] * (1.0 if pr == 2 else 0.5)
        if c["gasto_hoje_usd"] >= limite:
            return False, "parte do dia esgotada para P%d (%.4f de %.4f USD)" % (pr, c["gasto_hoje_usd"], limite), modelo, pr
        return True, "P%d dentro da parte do dia" % pr, modelo, pr

    def _pausar(self, segundos, motivo):
        with self.lock:
            self.castigo_ate = time.time() + segundos
            self.castigo_motivo = motivo
            self._gravar_estado()

    def _dormir(self, motivo):
        with self.lock:
            try:
                prox = datetime.date.fromisoformat(str(self.cfg.get("proximo_credito"))[:10])
            except Exception:  # noqa: BLE001
                prox = _dia_lisboa() + datetime.timedelta(days=30)
            ate = datetime.datetime.combine(prox, datetime.time(0, 5), tzinfo=LISBOA)
            if ate <= _agora():                              # o dia do credito ja passou e continua sem saldo
                ate = _agora() + datetime.timedelta(hours=6)
            self.dormido_ate = ate.astimezone(datetime.timezone.utc).isoformat(timespec="seconds")
            self.castigo_motivo = motivo
            self._gravar_estado()
        self.registar({"evento": "claude-dormido", "ate": self.dormido_ate, "motivo": motivo})

    def _livro(self, linha):
        with self.lock:
            with open(self.livro_path, "a", encoding="utf-8") as fh:
                fh.write(json.dumps(linha, ensure_ascii=False) + "\n")
            q = _iso(linha["quando"])
            if q and q >= (_iso(self.cfg.get("credito_lido_em")) or q):
                self.gasto_desde += linha["custo_usd"]
            if q and _dia_lisboa(q) == self.dia:
                self.gasto_hoje += linha["custo_usd"]
                self.por_robo_hoje[linha.get("perfil") or "?"] += linha["custo_usd"]
                self.por_modelo_hoje[linha.get("modelo") or "?"] += linha["custo_usd"]
            if q and linha.get("ok", True):
                if _hora_lisboa(q) != self.hora:
                    self.hora, self.hora_interno_usd, self.hora_interno_sonnet, self.hora_conversa_usd = _hora_lisboa(q), 0.0, 0, 0.0
                cl = classe_de(linha.get("perfil"))
                if cl == "interno":
                    self.hora_interno_usd += linha["custo_usd"]
                    self.hora_interno_sonnet += 1 if linha.get("modelo") == SONNET else 0
                elif cl == "conversa":
                    self.hora_conversa_usd += linha["custo_usd"]

    # ---------- 15/12/2026 (blocos 9 A e C): motor escolhido e motor automatico
    def motor_escolhido(self, alvo):
        """'auto' | 'haiku' | 'sonnet' | 'opus' | 'fable' para o alvo (tabela ia_motor_escolhido, cache 60 s).
        Sem base ou sem linha: 'auto' (o default que a Claude.ai gravou a 15/12)."""
        agora = time.time()
        cache = getattr(self, "_motores", None)
        if cache is None or agora - getattr(self, "_motores_lido", 0) > MOTOR_CACHE_S:
            try:
                linhas = self.supa.select("ia_motor_escolhido", select="alvo,motor") if self.supa else []
                cache = {l["alvo"]: l["motor"] for l in (linhas or []) if l.get("alvo")}
            except Exception as e:  # noqa: BLE001
                self.registar({"evento": "motor-escolhido-erro", "erro": str(e)[:160]})
                cache = cache or {}
            self._motores, self._motores_lido = cache, agora
        return (cache or {}).get(alvo) or "auto"

    def motor_gravar(self, alvo, motor, quem):
        """/motor no Telegram do Emerson e do Dipsy (bloco 9 C): grava ia_motor_escolhido e limpa a cache."""
        alvo, motor = str(alvo or "").strip().lower(), str(motor or "").strip().lower()
        if alvo not in ("hermes", "dipsy", "muse", "robos") or motor not in ("auto",) + tuple(MOTOR_FIXO):
            return {"ok": False, "erro": "alvo hermes|dipsy|muse|robos e motor auto|haiku|sonnet|opus|fable"}
        if not self.supa:
            return {"ok": False, "erro": "sem base"}
        linha = {"alvo": alvo, "motor": motor, "quem": str(quem or "?")[:40], "quando": _agora().isoformat(timespec="seconds")}
        self.supa.upsert("ia_motor_escolhido", linha, "alvo")
        self._motores_lido = 0
        self.registar({"evento": "motor-escolhido", **linha})
        return {"ok": True, **linha}

    def motores(self):
        self._motores_lido = 0
        return {a: self.motor_escolhido(a) for a in ("hermes", "dipsy", "muse", "robos")}

    def classificar(self, mensagens, origem=""):
        """-> indice em DEGRAUS. Regras primeiro (sem gastar); se nao chegarem, o Haiku com 5 tokens."""
        ultimo = ""
        for m in reversed(mensagens or []):
            if m.get("role") == "user":
                ultimo = _texto_de(m.get("content"))
                break
        dificil = bool(RE_DIFICIL.search(ultimo))
        if len(ultimo) < 300 and not dificil:
            return 0, "regra: pedido curto e simples"
        # o mesmo pedido volta a cada volta de ferramentas: classifica-se uma vez so
        cache = self.__dict__.setdefault("_classes", collections.OrderedDict())
        chave = hash(ultimo)
        if chave in cache:
            return cache[chave][0], cache[chave][1] + " (cache)"
        i, porque = self._classificar_haiku(ultimo, dificil)
        cache[chave] = (i, porque)
        while len(cache) > 300:
            cache.popitem(last=False)
        return i, porque

    def _classificar_haiku(self, ultimo, dificil):
        corpo = {"model": HAIKU, "max_tokens": 5, "thinking": {"type": "disabled"}, "output_config": {"effort": "low"},
                 "system": CLASSIFICADOR, "messages": [{"role": "user", "content": ultimo[-3000:] or "ok"}]}
        t0 = time.time()
        st, d, _ = self.http(corpo, 30)
        nome = ""
        if st == 200 and isinstance(d, dict):
            nome = " ".join(b.get("text") or "" for b in (d.get("content") or []) if b.get("type") == "text").strip().lower()
            u = d.get("usage") or {}
            ent, sai = int(u.get("input_tokens") or 0), int(u.get("output_tokens") or 0)
            ce, cl = int(u.get("cache_creation_input_tokens") or 0), int(u.get("cache_read_input_tokens") or 0)
            self._livro({"quando": _agora().isoformat(timespec="seconds"), "maquina": "vps", "robo": "motor-auto-classificar",
                         "perfil": "auto-classificar", "prioridade": 3, "modelo": HAIKU, "tokens_entrada": ent, "tokens_saida": sai,
                         "tokens_cache_escrita": ce, "tokens_cache_leitura": cl, "custo_usd": custo_usd(HAIKU, ent, sai, ce, cl),
                         "ms": int((time.time() - t0) * 1000), "ok": True})
        i = next((k for k, (n, _, _) in enumerate(DEGRAUS) if nome.startswith(n[:4])), 1)
        if dificil and i < 2:
            i = 2
        return i, "classificador: %s%s" % (nome or "?", " (+regra dificil)" if dificil else "")

    def plano_de_motores(self, perfil, mensagens, modelo, origem="", escolha_pedido=None):
        """-> ([(modelo, esforco)], nota, degrau) ou None quando o perfil segue a regra antiga (pessoas, jai, travao).
        escolha_pedido (bloco 12): motor pedido so para este pedido (pedir_ao_claude do Cortex); senao a tabela."""
        classe = classe_de(perfil)
        if classe not in ("interno", "conversa"):
            return None
        if self.travao(classe) or self.racao()[2]:
            return None                                   # travao da hora ou racao passada: fica o Haiku de sempre
        alvo = ALVO_POR_PERFIL.get(perfil, "hermes")
        escolha = escolha_pedido if escolha_pedido in ("auto",) + tuple(MOTOR_FIXO) else self.motor_escolhido(alvo)
        opus_cheio = self.por_modelo_hoje.get(OPUS, 0.0) >= OPUS_AUTO_TETO_USD
        if escolha in MOTOR_FIXO:
            m, e = MOTOR_FIXO[escolha]
            nota = "motor escolhido para %s: %s%s" % (alvo, escolha, " (Fable nunca na API -> Opus)" if escolha == "fable" else "")
            return [(m, e)], nota, escolha
        i, porque = self.classificar(mensagens, origem)
        if i == 3 and opus_cheio:
            i, porque = 2, porque + "; Opus do dia no teto (%.2f USD) -> Sonnet" % OPUS_AUTO_TETO_USD
        plano = [(DEGRAUS[i][1], DEGRAUS[i][2])]
        if i + 1 < len(DEGRAUS) and not (i + 1 == 3 and opus_cheio):
            plano.append((DEGRAUS[i + 1][1], DEGRAUS[i + 1][2]))      # sobe UM degrau se falhar
        return plano, "auto (%s): %s -> %s" % (alvo, porque, DEGRAUS[i][0]), DEGRAUS[i][0]

    def tentar(self, perfil, mensagens, tools=None, max_tokens=None, origem="", modelo_pedido=None):
        """-> (resposta_openai | None, info). None = vai para a rotacao gratis (sem erro para ninguem)."""
        pode, motivo, modelo, pr = self.decidir(perfil, modelo_pedido)
        info = {"perfil": perfil, "decisao": "claude" if pode else "gratis", "porque": motivo, "modelo": modelo, "prioridade": pr}
        if not pode:
            self.ultimas.append(dict(info, quando=_agora().isoformat(timespec="seconds")))
            return None, info
        system, msgs, ferramentas = para_anthropic(mensagens, tools, self.blocos)
        comum = "" if perfil in PERFIS_SEM_COMUM else self.contexto_comum(pr, perfil)
        if comum:   # bloco comum PRIMEIRO e com a sua propria marca de cache (o resto do system varia por pessoa)
            system = [{"type": "text", "text": comum, "cache_control": {"type": "ephemeral"}}] + (system or [])
        def corpo_para(m, esforco=None):
            c = {"model": m, "max_tokens": max(int(max_tokens or MAX_TOKENS_POR_PERFIL.get(perfil, 0)), 1024), "messages": msgs,
                 "output_config": {"effort": esforco or ESFORCO_POR_PERFIL.get(perfil, "low")}}
            # sem raciocinio visivel: respostas rapidas e sem blocos thinking para repor (Sonnet 5.5 nao aceita
            # "disabled": usa "between_tools"; Haiku 5.5 aceita "disabled" com effort ate high). O Opus 5.5 nao
            # deixa desligar o raciocinio (400 com qualquer "thinking" que nao seja adaptive): vai sem o campo.
            if m == SONNET:
                c["thinking"] = {"type": "between_tools"}
            elif m == HAIKU:
                c["thinking"] = {"type": "disabled"}
            if system:
                c["system"] = system
            if ferramentas:
                c["tools"] = ferramentas
                c["tool_choice"] = {"type": "auto"}
            if perfil in PERFIS_SEM_COMUM:
                # o Dipsy trabalha em voltas (ferramentas): cache automatica tambem na conversa, para a volta seguinte
                # ler da cache o que ja foi mandado (medido 01/11: 37 mil tokens por pedido fora da cache)
                c["cache_control"] = {"type": "ephemeral"}
            return c

        # 04/12/2026: o interno vai no Haiku; so quando o Haiku falha 2 vezes NESTE pedido sobe uma vez ao Sonnet
        # (nunca com a racao do dia passada nem com o travao da hora puxado).
        modelo_antigo = modelo                             # o que a regra de 04/12 teria usado (conta do poupado)
        # bloco 12: "cortex-muse|sonnet" = motor pedido so para este pedido; no livro fica robo "cortex-muse"
        escolha_pedido = None
        if origem and "|" in origem:
            origem, escolha_pedido = origem.split("|", 1)
        plano = self.plano_de_motores(perfil, mensagens, modelo, origem, escolha_pedido)
        if plano:
            passos, nota_auto, degrau = plano
        else:
            modelos = [modelo]
            if classe_de(perfil) == "interno" and modelo == HAIKU and not self.travao("interno") and not self.racao()[2]:
                modelos = [HAIKU, HAIKU, SONNET]
            passos, nota_auto, degrau = [(m_, None) for m_ in modelos], None, None
        modelos = [m_ for m_, _ in passos]
        t0 = time.time()
        espera = TIMEOUT_POR_PERFIL.get(perfil, TIMEOUT_S)
        for vez, (modelo, esforco) in enumerate(passos):
            corpo = corpo_para(modelo, esforco)
            st, d, h = self.http(corpo, espera)
            erro_txt = json.dumps((d or {}).get("error") or (d or {}).get("_erro") or "", ensure_ascii=False)[:300]
            if st == 400 and "thinking" in erro_txt.lower() and _tem_thinking(corpo["messages"]):
                # blocos thinking repostos de memoria ja nao batem com a conversa: tenta uma vez sem eles
                corpo["messages"] = _sem_thinking(corpo["messages"])
                st, d, h = self.http(corpo, espera)
                erro_txt = json.dumps((d or {}).get("error") or (d or {}).get("_erro") or "", ensure_ascii=False)[:300]
            vazia = (st == 200 and isinstance(d, dict) and not any(
                (b.get("type") == "text" and (b.get("text") or "").strip()) or b.get("type") == "tool_use" for b in (d.get("content") or [])))
            if st == 200 and isinstance(d, dict) and d.get("stop_reason") != "refusal" and d.get("content") is not None and not vazia:
                break
            txt_v = erro_txt.lower()
            if st in (401, 402, 403, 404, 429) or (st == 400 and ("credit balance" in txt_v or "billing" in txt_v)):
                break                                         # sem saldo, chave, modelo ou limite: subir nao ajuda
            if vez + 1 < len(modelos):
                self.registar({"evento": "claude-tenta-outra-vez", "perfil": perfil, "modelo": modelo, "vez": vez + 1,
                               "status": st, "seguinte": modelos[vez + 1], "erro": ("resposta vazia" if vazia else erro_txt)[:160]})
        if len(modelos) > 1:
            info["modelo"] = modelo
            if modelo == SONNET and not plano:
                info["porque"] = "interno: o Haiku falhou 2 vezes neste pedido -> Sonnet"
        if plano:
            info["modelo"] = modelo
            info["porque"] = nota_auto + ("; falhou e subiu um degrau para %s" % modelo if (modelo, esforco) != passos[0] else "")
        ms = int((time.time() - t0) * 1000)
        if st == 200 and isinstance(d, dict) and d.get("stop_reason") != "refusal" and (d.get("content") is not None):
            r = para_openai(d, modelo)
            u = r["usage"]
            if not r["choices"][0]["message"].get("content") and not r["choices"][0]["message"].get("tool_calls"):
                st, erro_txt = -1, "resposta vazia"
            else:
                for tc in r["choices"][0]["message"].get("tool_calls") or []:
                    self.blocos[tc["id"]] = d.get("content")
                while len(self.blocos) > 500:
                    self.blocos.popitem(last=False)
                linha = {"quando": _agora().isoformat(timespec="seconds"), "maquina": "vps", "robo": (origem or "")[:60] or None,
                         "perfil": perfil, "prioridade": pr, "modelo": modelo,
                         "tokens_entrada": int((d.get("usage") or {}).get("input_tokens") or 0), "tokens_saida": u["completion_tokens"],
                         "tokens_cache_escrita": u["cache_creation_input_tokens"], "tokens_cache_leitura": u["cache_read_input_tokens"],
                         "custo_usd": u["custo_usd"], "ms": ms, "ok": True}
                if plano:
                    # o poupado: o que este pedido teria custado no motor da regra antiga menos o que custou
                    antes = custo_usd(modelo_antigo, linha["tokens_entrada"], linha["tokens_saida"],
                                      linha["tokens_cache_escrita"], linha["tokens_cache_leitura"])
                    linha.update(auto_degrau=degrau, poupado_usd=round(antes - u["custo_usd"], 6))
                self._livro(linha)
                info.update(ms=ms, custo_usd=u["custo_usd"], cache_leitura=u["cache_read_input_tokens"], cache_escrita=u["cache_creation_input_tokens"])
                self.ultimas.append(dict(info, quando=linha["quando"]))
                r["motor"] = {"fornecedor": "claude", "modelo": modelo, "latencia_ms": ms, "perfil": perfil, "porteiro": info}
                return r, info
        # falhou: classificar e mandar para o gratis
        txt = erro_txt.lower()
        sem_saldo = st == 402 or (st == 400 and ("credit balance" in txt or "billing" in txt))
        if sem_saldo:
            self._dormir("sem saldo: HTTP %s %s" % (st, erro_txt[:120]))
        elif st in (401, 403):
            self._pausar(6 * 3600, "chave recusada HTTP %s" % st)
        elif st == 404:
            self._pausar(6 * 3600, "modelo %s nao encontrado" % modelo)
        elif st == 429:
            try:
                seg = max(PAUSA_429_S, int(float((h or {}).get("retry-after") or (h or {}).get("Retry-After") or PAUSA_429_S)))
            except Exception:  # noqa: BLE001
                seg = PAUSA_429_S
            self._pausar(seg, "429 limite de pedidos")
        elif st == 0 or st >= 500 or st == 529:
            self._pausar(60, "HTTP %s %s" % (st, erro_txt[:80]))
        if st != -1:
            # tambem as falhas vao para o livro (custo 0): a RPC ia_claude_pode das Edge Functions le daqui
            # que o credito acabou ("sem credito") e as Edge param de tentar ate o erro passar
            self._livro({"quando": _agora().isoformat(timespec="seconds"), "maquina": "vps", "robo": (origem or "")[:60] or None,
                         "perfil": perfil, "prioridade": pr, "modelo": modelo, "tokens_entrada": 0, "tokens_saida": 0,
                         "tokens_cache_escrita": 0, "tokens_cache_leitura": 0, "custo_usd": 0.0, "ms": ms, "ok": False,
                         "erro": ("http %s%s: %s" % (st, " (sem credito)" if sem_saldo else "", erro_txt))[:500]})
        info.update(decisao="gratis", porque="Claude falhou: HTTP %s %s" % (st, erro_txt[:160]), ms=ms)
        self.ultimas.append(dict(info, quando=_agora().isoformat(timespec="seconds")))
        self.registar({"evento": "claude-falhou", "perfil": perfil, "status": st, "ms": ms, "erro": erro_txt[:200]})
        return None, info

    # ---------- acordar no dia do credito novo
    def talvez_acordar(self):
        if not self.dormido_ate or not self.chave():
            return None
        # 01/11: alem do dia do credito novo, sonda de 6 em 6 h (1 token no Haiku): se o Danilo carregar
        # credito antes de 30/11, os robos voltam ao Claude sem esperar
        if (_iso(self.dormido_ate) or _agora()) > _agora() and time.time() - getattr(self, "_ult_sonda", 0) < 6 * 3600:
            return None
        self._ult_sonda = time.time()
        corpo = {"model": "claude-haiku-5-5", "max_tokens": 1, "thinking": {"type": "disabled"},
                 "output_config": {"effort": "low"}, "messages": [{"role": "user", "content": "ok"}]}
        st, d, _ = self.http(corpo, TIMEOUT_S)
        if st == 200:
            with self.lock:
                hoje = _dia_lisboa()
                try:
                    prox = datetime.date.fromisoformat(str(self.cfg.get("proximo_credito"))[:10])
                except Exception:  # noqa: BLE001
                    prox = hoje
                while prox <= hoje:                          # o proximo passa para o mes seguinte
                    m = prox.month + 1
                    prox = prox.replace(year=prox.year + (m > 12), month=(m - 1) % 12 + 1)
                self.cfg.update(credito_usd=float(self.cfg.get("credito_mensal_usd") or 200), credito_lido_em=_agora().isoformat(timespec="seconds"),
                                proximo_credito=str(prox), credito_estimado=True)
                self._gravar_json(self.cfg_path, self.cfg)
                self.dormido_ate, self.castigo_motivo = None, None
                self._gravar_estado()
                self._recontar()
            self.registar({"evento": "claude-acordou", "credito_usd": self.cfg["credito_usd"], "proximo": self.cfg["proximo_credito"]})
            return True
        self._dormir("ainda sem saldo no teste de acordar: HTTP %s" % st)
        return False

    # ---------- livro de gastos -> Supabase (ia_gastos), quando a tabela existir
    def sincronizar(self):
        if not self.supa:
            return 0
        try:
            pos = int(open(self.sync_path).read().strip() or 0)
        except Exception:  # noqa: BLE001
            pos = 0
        try:
            with open(self.livro_path, encoding="utf-8") as fh:
                fh.seek(pos)
                linhas = fh.readlines()
                fim = fh.tell()
        except FileNotFoundError:
            return 0
        lote = []
        for ln in linhas:
            try:
                lote.append(json.loads(ln))
            except Exception:  # noqa: BLE001
                pass
        if not lote:
            return 0
        # 15/12: auto_degrau/poupado_usd (motor automatico) so vao se as colunas existirem; senao o resto segue igual
        extra = ("auto_degrau", "poupado_usd")
        if getattr(self, "_sem_colunas_auto", False):
            lote = [{k: v for k, v in l.items() if k not in extra} for l in lote]
        # 15/12 18:30: o PostgREST recusa lotes com chaves diferentes (PGRST102 "All object keys must match"):
        # todas as linhas levam as mesmas chaves, as que faltam vao a nulo
        chaves = set()
        for l in lote:
            chaves.update(l.keys())
        lote = [{k: l.get(k) for k in sorted(chaves)} for l in lote]
        try:
            try:
                self.supa.insert("ia_gastos", lote, devolve=False)
            except Exception as e1:  # noqa: BLE001
                if not any(k in str(e1) for k in extra + ("PGRST204",)):
                    raise
                self._sem_colunas_auto = True
                self.registar({"evento": "ia-gastos-sem-colunas-auto", "erro": str(e1)[:160]})
                self.supa.insert("ia_gastos", [{k: v for k, v in l.items() if k not in extra} for l in lote], devolve=False)
        except Exception as e:  # noqa: BLE001
            agora = time.time()
            if agora - getattr(self, "_ultimo_aviso_sync", 0) > 3600:
                self._ultimo_aviso_sync = agora
                self.registar({"evento": "ia-gastos-sync-erro", "erro": str(e)[:160], "pendentes": len(lote)})
            return 0
        with open(self.sync_path, "w") as fh:
            fh.write(str(fim))
        return len(lote)

    # ---------- Bloco 4: o livro e as licoes em cache no inicio de cada pedido
    def carregar_contexto(self, forcar=False):
        """Le do Supabase (so leitura) as paginas regras-do-danilo e erros-aprendidos do livro comum e as licoes
        ativas dos robos (public.licoes_robos; sem a tabela, fica vazio). Renova de 6 em 6 h."""
        if not self.supa or (not forcar and time.time() - self.ctx_lido < CONTEXTO_TTL_S):
            return False
        self.ctx_lido = time.time()
        try:
            pags = self.supa.select("claude_ai_memoria", select="pagina,conteudo", pagina="in.(regras-do-danilo,erros-aprendidos)", limit="5")
            self.ctx_paginas = {p["pagina"]: (p.get("conteudo") or "")[:12000] for p in pags or []}
        except Exception as e:  # noqa: BLE001
            self.registar({"evento": "porteiro-livro-erro", "erro": str(e)[:160]})
        try:
            self.ctx_licoes = self.supa.select("licoes_robos", select="robo,errou,regra", ativa="eq.true", order="criada_em.desc", limit="200") or []
        except Exception:  # noqa: BLE001  (tabela ainda nao criada: migracao no passo PUBLICAR)
            self.ctx_licoes = []
        return True

    def contexto_comum(self, prioridade, perfil):
        """P1 (clientes): regras fixas do que nunca se diz + licoes ativas. P2/P3 (Emerson, decisoes, agentes):
        tambem as regras do Danilo e os erros aprendidos do livro (nunca vao para conversas com clientes)."""
        partes = [NUNCA_SE_DIZ]
        lic = [x for x in self.ctx_licoes if (x.get("robo") or "todos") in ("todos", perfil) or perfil.startswith("claude-")]
        if lic:
            partes.append("LICOES ATIVAS DOS ROBOS (erros que ja se cometeram; nao repetir):\n" + "\n".join(
                "- [%s] errou: %s -> regra: %s" % (x.get("robo"), (x.get("errou") or "")[:200], (x.get("regra") or "")[:240]) for x in lic[:120]))
        if (prioridade or 3) >= 2 and self.ctx_paginas:
            for nome in ("regras-do-danilo", "erros-aprendidos"):
                if self.ctx_paginas.get(nome):
                    partes.append("LIVRO COMUM, pagina %s:\n%s" % (nome, self.ctx_paginas[nome]))
        return "\n\n".join(partes)

    def ler_painel(self):
        """platform_settings claude_* (editaveis no painel) -> config local. Sem tabela/chaves: nada muda.
        Aproveita a volta para renovar o livro e as licoes (de 6 em 6 h)."""
        if not self.supa:
            return False
        self.carregar_contexto()
        try:
            rows = self.supa.select("platform_settings", select="key,value", key="like.claude_*", limit="20")
        except Exception:  # noqa: BLE001
            return False
        v = {r["key"]: r.get("value") for r in rows or []}
        if not v:
            return False
        novo = {}
        if "claude_credito_atual_usd" in v:
            novo["credito_usd"] = float(v["claude_credito_atual_usd"])
        if "claude_credito_lido_em" in v:
            novo["credito_lido_em"] = v["claude_credito_lido_em"]
        if "claude_proximo_credito" in v:
            novo["proximo_credito"] = v["claude_proximo_credito"]
        if "claude_credito_mensal_usd" in v:
            novo["credito_mensal_usd"] = float(v["claude_credito_mensal_usd"])
        if isinstance(v.get("claude_robos"), dict):
            rb = v["claude_robos"]
            novo["ligado"] = rb.get("ligado", True)
            novo["racao"] = bool(rb.get("racao", False))     # 01/11: o mesmo interruptor serve a RPC ia_claude_pode
            novo["robos"] = {k: x for k, x in rb.items() if isinstance(x, dict)}
        # so mexe se mudou alguma coisa (evita reescrever o ficheiro a cada volta)
        if any(self.cfg.get(k) != x for k, x in novo.items()):
            self.recarregar_config(novo)
            self.registar({"evento": "porteiro-config-do-painel", "chaves": sorted(novo)})
            return True
        return False

    def estado(self):
        racao = bool(self.cfg.get("racao", False))
        gasto_dia, racao_dia, passada = self.racao()
        return {"ligado": self.cfg.get("ligado", True), "racao": racao,
                "regra": ("racao por dia (P2 ate a parte do dia, P3 ate metade)" if racao else
                          "04/12/2026: tudo pelo Claude. Clientes e conversa com o Danilo em Sonnet; interno (rondas, "
                          "torre, fiscal, agentes, Dipsy) em Haiku, sobe ao Sonnet so se o Haiku falhar 2 vezes; Jai em Opus "
                          "dentro da racao; racao do dia passada -> interno so Haiku; travao por hora; gratis so com saldo a zero"),
                "racao_dia": {"gasto_hoje_usd": gasto_dia, "racao_hoje_usd": racao_dia, "passada": passada,
                              "da_base": self.racao_base},
                "travao_hora": {"hora": self.hora, "interno_usd": round(self.hora_interno_usd, 4),
                                "interno_chamadas_sonnet": self.hora_interno_sonnet, "conversa_usd": round(self.hora_conversa_usd, 4),
                                "limites": {"interno_usd": TRAVAO_INTERNO_USD_HORA, "interno_sonnet": TRAVAO_INTERNO_SONNET_HORA,
                                            "conversa_usd": TRAVAO_CONVERSA_USD_HORA},
                                "interno": self.travao("interno"), "conversa": self.travao("conversa"), "avisado": self.hora_avisada},
                "por_modelo_hoje_usd": {k: round(v, 6) for k, v in self.por_modelo_hoje.items()},
                "tem_chave": bool(self.chave()), "dormido_ate": self.dormido_ate,
                "pausa_ate": datetime.datetime.fromtimestamp(self.castigo_ate, datetime.timezone.utc).isoformat(timespec="seconds") if self.castigo_ate > time.time() else None,
                "pausa_motivo": self.castigo_motivo if self.castigo_ate > time.time() or self.dormido_ate else None,
                "simular": self.simular, "contas": self.contas(), "robos": self.cfg.get("robos"),
                "contexto": {"paginas": {k: len(v) for k, v in self.ctx_paginas.items()}, "licoes_ativas": len(self.ctx_licoes),
                             "lido": datetime.datetime.fromtimestamp(self.ctx_lido, datetime.timezone.utc).isoformat(timespec="seconds") if self.ctx_lido else None},
                "decisoes": {p: self.decidir(p)[:2] for p in PERFIS_CLAUDE}, "ultimas": list(self.ultimas)[-10:]}
