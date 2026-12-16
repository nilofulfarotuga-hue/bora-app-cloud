# -*- coding: utf-8 -*-
"""catalogo.py — os fornecedores gratis e os perfis. Chaves NUNCA aqui: so o NOME da variavel de ambiente.

`sensivel_ok`: pode ver conversas de clientes. Mistral "Experiment" treina com os dados -> False (so
tarefas nao sensiveis: perfis raciocinio/volume). `limites`: tectos do plano gratis (por minuto/dia/
tokens por minuto) contados LOCALMENTE para trocar ANTES do 429. `ua_browser`: o Cloudflare do
fornecedor devolve 403/1010 sem User-Agent de browser (Groq, OpenCode Zen).
Modelos: sao candidatos; a descoberta viva (/models) valida-os e um 404 castiga o modelo 24 h.
"""
import os

UA_BROWSER = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/153.0.0.0 Safari/537.36"

FORNECEDORES = {
    "groq":       {"url": "https://api.groq.com/openai/v1", "chave": "GROQ_API_KEY", "modelos": "/models", "ua_browser": True,
                   "limites": {"rpm": 30, "rpd": 1000, "tpm": 8000}, "sensivel_ok": True, "nota": "o mais rapido; 8 000 tokens/min por modelo no plano gratis"},
    "cerebras":   {"url": "https://api.cerebras.ai/v1", "chave": "CEREBRAS_API_KEY", "modelos": "/models",
                   "limites": {"rpm": 30, "rpd": 14400, "tpm": 60000}, "sensivel_ok": True, "nota": "~1 M tokens/dia, muito rapido"},
    "gemini":     {"url": "https://generativelanguage.googleapis.com/v1beta/openai", "chave": "GEMINI_API_KEY", "modelos": "/models",
                   "limites": {"rpm": 10, "rpd": 20}, "sensivel_ok": True, "nota": "quota gratis por PROJETO e por modelo; esgota cedo"},
    "openrouter": {"url": "https://openrouter.ai/api/v1", "chave": "OPENROUTER_API_KEY", "modelos": "/models", "so_free": True,
                   "limites": {"rpm": 20, "rpd": 200}, "sensivel_ok": True, "nota": "modelos :free (DeepSeek, Qwen, Llama); ~20/min"},
    "nvidia":     {"url": "https://integrate.api.nvidia.com/v1", "chave": "NVIDIA_API_KEY", "modelos": "/models",
                   "limites": {"rpm": 40}, "sensivel_ok": True, "nota": "NIM: DeepSeek, Llama, Qwen, Mistral gratis com chave"},
    "sambanova":  {"url": "https://api.sambanova.ai/v1", "chave": "SAMBANOVA_API_KEY", "modelos": "/models",
                   "limites": {"rpm": 30}, "sensivel_ok": True, "nota": "2.o nivel"},
    "cohere":     {"url": "https://api.cohere.ai/compatibility/v1", "chave": "COHERE_API_KEY", "modelos": None,
                   "limites": {"rpm": 20, "rpd": 1000}, "sensivel_ok": True, "nota": "2.o nivel (trial)"},
    "github":     {"url": "https://models.github.ai/inference", "chave": "GITHUB_TOKEN", "modelos": None,
                   "limites": {"rpm": 15, "rpd": 150}, "sensivel_ok": True, "nota": "GitHub Models: gpt-4o/4.1 com limite diario (conta GitHub do Danilo)"},
    "cloudflare": {"url": "https://api.cloudflare.com/client/v4/accounts/{CLOUDFLARE_ACCOUNT_ID}/ai/v1", "chave": "CLOUDFLARE_API_TOKEN", "modelos": None,
                   "limites": {"rpd": 300}, "sensivel_ok": True, "nota": "Workers AI: 10 000 neuronios/dia"},
    "mistral":    {"url": "https://api.mistral.ai/v1", "chave": "MISTRAL_API_KEY", "modelos": "/models",
                   "limites": {"rpm": 60}, "sensivel_ok": False, "nota": "Experiment: ~1 B tokens/mes MAS treina com os dados -> nunca conversas de clientes"},
    "zhipu":      {"url": "https://api.z.ai/api/paas/v4", "chave": "ZHIPU_API_KEY", "modelos": None,
                   "limites": {"rpm": 30}, "sensivel_ok": True, "nota": "GLM-4.x-flash gratis; reserva"},
    # 04/09: SEM CHAVE NENHUMA e sem conta -- o unico que nao depende de cliques do Danilo. Provado neste
    # dia: /models responde 200 sem Authorization e os modelos ":free" respondem. Os pagos devolvem
    # PAID_MODEL_AUTH_REQUIRED, por isso `so_free` filtra a descoberta. Tecto: ~200 pedidos/hora por IP.
    "kilo":       {"url": "https://api.kilo.ai/api/gateway", "chave": None, "modelos": "/models", "so_free": True,
                   "limites": {"rpm": 12, "rph": 180}, "sensivel_ok": True, "timeout_min": 20,
                   "nota": "Kilo Gateway: sem chave, sem conta; so modelos ':free'; ~200 pedidos/hora por IP"},
    "ollama-cloud": {"url": "https://ollama.com/v1", "chave": "OLLAMA_API_KEY", "modelos": "/models",
                     "limites": {"rpm": 20}, "sensivel_ok": True, "timeout_min": 40,
                     "nota": "Ollama Cloud (chave em OLLAMA_API_KEY): gpt-oss:120b e outros, sem instalar nada"},
    "ovh":        {"url": "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1", "chave": None, "modelos": "/models",
                   "limites": {"rpm": 2, "rpd": 40}, "sensivel_ok": True, "timeout_min": 6, "nota": "SEM CHAVE (anonimo): 429 quase sempre (medido 03-04/09); so reserva"},
    "llm7":       {"url": "https://api.llm7.io/v1", "chave": "LLM7_API_KEY", "opcional": True, "modelos": "/models",
                   "limites": {"rpm": 8}, "sensivel_ok": False, "timeout_min": 6, "nota": "chave opcional; pool publico -> nao para conversas de clientes"},
    # 18/09 (missao sistema-redondo): o plano Go do Danilo NAO e credito de API — o /zen/v1 com a chave Zen
    # devolve 401 CreditsError, e o /zen/go sem o cabecalho x-opencode-session devolve MissingSessionID.
    # Com OPENCODE_GO_KEY + esse cabecalho responde: glm-5.2 1,9 s, qwen3.8-max 2,6 s, minimax-m3 1,1 s
    # (medido 18/09 23:15 UTC). E PAGO (assinatura): fica DEPOIS dos gratis (o auto-teste respeita `pago`),
    # e antes do ollama local, para o perfil raciocinio nunca morrer no fim.
    "go":         {"url": "https://opencode.ai/zen/go/v1", "chave": "OPENCODE_GO_KEY", "modelos": None, "ua_browser": True,
                   "limites": {}, "sensivel_ok": True, "timeout_min": 60, "pago": True,
                   "cabecalhos": {"x-opencode-session": "ses_motor-bora"},
                   "nota": "OpenCode Go (plano pago): glm-5.2, qwen3.8-max, minimax-m3; exige x-opencode-session"},
    "zen":        {"url": "https://opencode.ai/zen/v1", "chave": "OPENCODE_ZEN_API_KEY", "modelos": None, "ua_browser": True,
                   "limites": {}, "sensivel_ok": True, "timeout_min": 90, "nota": "OpenCode Zen free: nemotron; lento (40-90 s); aceita contextos grandes"},
    "ollama":     {"url": (os.environ.get("OLLAMA_URL") or "http://127.0.0.1:11434").rstrip("/") + "/v1", "chave": None, "modelos": "/models",
                   "limites": {}, "sensivel_ok": True, "nota": "local; ultimo recurso e transcricao offline", "timeout_min": 60},
}

# CUSTO SIMULADO (EUR por 1 M de tokens, misto entrada+saida, preco de tabela do modelo equivalente pago).
# Nao se paga nada: serve para o Danilo ver quanto ISTO custaria se fosse a pagar. Fonte: preco publico
# do fornecedor a 04/09/2026; e uma ESTIMATIVA, nao uma fatura.
PRECO_POR_MILHAO = {
    "groq": 0.55, "cerebras": 0.60, "gemini": 0.30, "openrouter": 0.50, "nvidia": 0.45, "sambanova": 0.60,
    "cohere": 1.20, "github": 0.50, "cloudflare": 0.20, "mistral": 0.25, "zhipu": 0.10, "ovh": 0.40,
    "llm7": 0.40, "zen": 0.80, "go": 0.60, "kilo": 0.45, "ollama-cloud": 0.30, "ollama": 0.0,
}

# candidatos por perfil, POR ORDEM; o auto-teste nocturno reordena pela velocidade e qualidade do dia.
# `modo`: "cadeia" = tenta pela ordem (o melhor primeiro, desce quando falha) · "rodizio" = roda entre os
# `rodizio_topo` melhores a cada pedido, para uma rajada nao esgotar sempre o mesmo fornecedor (04/09:
# 5 mensagens em 30 s esgotaram os 8 000 tokens/min do Groq e a prova 4 ficou com 5 respostas acima de 5 s).
PERFIS = {
    "chat-rapido": {"timeout": 7, "orcamento": 12, "max_tokens": 300, "sensivel": True,
                    # 04/09 (2.a volta): o Kilo estava no fim da lista e o topo-4 nunca lá chegava — nunca serviu uma
                    # resposta real. Sobe para o topo e o rodizio passa a 6: o unico fornecedor que nao depende de
                    # cliques entra na rotacao a valer (~1 em cada 3 respostas), e nao so como ultimo recurso.
                    # 04/09, 3.a volta: o RODIZIO saiu do chat-rapido. Medido em 6 chamadas seguidas: groq 417,
                    # 566, 634, 469 ms; kilo 2 492-3 324 ms com cauda de 11 856; openrouter 3 152 e 11 097 ms.
                    # Um tecto pela mediana nao chega -- o kilo fica a roda dos 3 s e a cauda estoura. O rodizio
                    # servia para nao esgotar o tecto por minuto de um fornecedor, e isso o Bora nao tem: sao 77
                    # chamadas por dia contra 8 000 tokens/min do groq. Aqui manda a LATENCIA: cadeia, groq primeiro,
                    # e so desce quando ele falha (3% das vezes). O rodizio fica no perfil `volume`, onde faz sentido.
                    "modo": "cadeia", "rodizio_max_ms": 3000, "candidatos": [
        ("groq", "openai/gpt-oss-120b"), ("groq", "qwen/qwen3.8-27b"), ("cerebras", "gpt-oss-120b"), ("cerebras", "llama-3.3-70b"),
        ("gemini", "gemini-3.1-flash-lite"), ("gemini", "gemini-3-flash-preview"),
        ("kilo", "stepfun/step-3.7-flash:free"), ("kilo", "dots-studio/dots-3-note-preview:free"),
        ("sambanova", "Meta-Llama-3.3-70B-Instruct"),
        ("openrouter", "minimax/minimax-m3:free"), ("openrouter", "nvidia/nemotron-3-super-120b-a12b:free"),
        ("cloudflare", "@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
        ("zhipu", "glm-4.5-flash"), ("cohere", "command-r-08-2024"),
        ("kilo", "liquid/lfm-2.5-2.6b:free"), ("ollama-cloud", "gpt-oss:120b"),
        ("ovh", "gpt-oss-120b"), ("ovh", "Meta-Llama-3_3-70B-Instruct"),
        ]},
    "raciocinio": {"timeout": 45, "orcamento": 130, "max_tokens": 900, "sensivel": True, "modo": "cadeia", "candidatos": [
        ("gemini", "gemini-3.5-flash-lite"), ("gemini", "gemini-3.1-flash-lite"),
        
        ("openrouter", "nvidia/nemotron-3-ultra-550b-a55b:free"), ("openrouter", "nvidia/nemotron-3-super-120b-a12b:free"), ("nvidia", "deepseek-ai/deepseek-r1"),
        ("groq", "openai/gpt-oss-120b"), ("gemini", "gemini-3-flash-preview"), ("cerebras", "qwen-3-235b-a22b-instruct-2507"),
        ("github", "openai/gpt-4.1"), ("sambanova", "DeepSeek-V3.1"), ("ovh", "Qwen3.5-397B-A17B"), ("ovh", "gpt-oss-120b"),
        ("mistral", "ministral-8b-latest"),
        ("ollama-cloud", "gpt-oss:120b"), ("kilo", "stepfun/step-3.7-flash:free"),
        
        ]},
    "volume": {"timeout": 60, "orcamento": 180, "max_tokens": 1200, "sensivel": False, "modo": "rodizio", "rodizio_topo": 3, "candidatos": [
        ("cerebras", "gpt-oss-120b"), ("cerebras", "llama-3.3-70b"), ("mistral", "ministral-8b-latest"),
        ("openrouter", "minimax/minimax-m3:free"), ("github", "openai/gpt-4o-mini"), ("cloudflare", "@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
        ("ovh", "gpt-oss-120b"), ("groq", "openai/gpt-oss-120b"), ("gemini", "gemini-3.1-flash-lite"), 
        ("kilo", "stepfun/step-3.7-flash:free"), ("kilo", "dots-studio/dots-3-note-preview:free"),
        ("ollama-cloud", "gpt-oss:120b"), ]},
    # 08/09: a cadeia tinha 6 candidatos e CINCO estavam mortos, o que fazia a visao
    # depender so do gemini -- que bate no tecto de 20/dia. Medido um a um nesse dia:
    #   openrouter qwen2.5-vl-72b:free .... ja nao existe no OpenRouter (0 ocorrencias na lista)
    #   nvidia llama-3.2-90b-vision ...... HTTP 000 ao fim de 180 s; nao responde de todo
    #   groq llama-4-scout-17b .......... ja nao existe no Groq (que hoje nao tem visao nenhuma)
    #   ollama llava:7b ................. RemoteDisconnected; nao esta a ser servido
    # Substituidos por modelos medidos vivos: dots-3-note-preview respondeu em 1,0 s.
    # 08/09: a cadeia de visao tinha 6 candidatos e cinco estavam mortos, o que fazia
    # tudo depender do gemini -- que bate no tecto de 20 pedidos/dia e deixa o juiz da
    # arte cego. Duas sessoes mediram no mesmo dia e chegaram a mesma conclusao por
    # caminhos diferentes; esta lista junta o que AMBAS mediram a responder, por ordem
    # de latencia. O que saiu, e porque (medido, nao suposto):
    #   openrouter qwen2.5-vl-72b:free ... deixou de existir na lista de :free (404)
    #   nvidia llama-3.2-90b-vision ..... nao responde: HTTP 000 ao fim de 180 s (e 504
    #                                     quando responde) -- o 11b abaixo faz o mesmo
    #                                     trabalho sem sobrecarregar
    #   groq llama-4-scout-17b .......... retirado; o Groq hoje nao serve visao gratis
    # Latencias medidas a 08/09: gemini 392 ms, omni 0,6 s, dots-3 1,0 s, nvidia 11b 5,2 s.
    # NAO subir o max_tokens: o omni gasta tokens a "pensar" antes de responder.
    "visao": {"timeout": 40, "orcamento": 90, "max_tokens": 400, "sensivel": True, "candidatos": [
        ("gemini", "gemini-3.1-flash-lite"), ("gemini", "gemini-3-flash-preview"),
        ("openrouter", "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free"),
        ("openrouter", "dots-studio/dots-3-note-preview:free"),
        ("nvidia", "meta/llama-3.2-11b-vision-instruct"),
        ("openrouter", "google/gemma-4-31b-it:free"), ]},
    "audio": {"timeout": 60, "orcamento": 90, "candidatos": [("groq", "whisper-large-v3-turbo")]},
}

# 3 perguntas reais do WhatsApp para o auto-teste nocturno (com o prompt real do cerebro, se estiver a mao)
PERGUNTAS_TESTE = ["Como funciona o Bora?", "Quero ser estafeta, têm vagas?", "Vocês entregam em Gonçalo? Quanto custa?"]


# ---------------------------------------------------------------------------------------------------
# 31/10/2026 (missao motor-claude): perfis com o PORTEIRO do credito do Claude a frente (porteiro.py).
# O roteador pergunta ao porteiro primeiro; se ele disser "gratis" (sem chave, sem credito, parte do dia
# esgotada, erro ou mais de 20 s) desce esta cadeia gratis. Ordem gratis medida a 29/10 (pagina
# motores-rotacao-2026-10-29). Mortos retirados de todos os perfis: go (401), zen por API (429), ollama.
_GRATIS_VIVOS = [("groq", "openai/gpt-oss-120b"), ("gemini", "gemini-3.1-flash-lite"), ("groq", "qwen/qwen3.8-27b"),
                 ("gemini", "gemini-3.5-flash-lite"), ("groq", "openai/gpt-oss-20b"), ("gemini", "gemini-3-flash-preview")]


def _com_resto(base):
    return list(_GRATIS_VIVOS) + [x for x in (PERFIS.get(base) or {}).get("candidatos", []) if x not in _GRATIS_VIVOS]


PERFIS["claude-cliente"] = dict(PERFIS["chat-rapido"], modo="cadeia", orcamento=25, max_tokens=600, candidatos=_com_resto("chat-rapido"))
PERFIS["claude-classificar"] = dict(PERFIS["chat-rapido"], modo="cadeia", max_tokens=60, candidatos=[
    ("groq", "openai/gpt-oss-20b"), ("groq", "qwen/qwen3.8-27b"), ("groq", "openai/gpt-oss-120b"), ("gemini", "gemini-3.1-flash-lite")])
PERFIS["claude-decisao"] = dict(PERFIS["raciocinio"], modo="cadeia", candidatos=_com_resto("raciocinio"))
PERFIS["claude-agente"] = dict(PERFIS["raciocinio"], modo="cadeia", candidatos=_com_resto("raciocinio"))
PERFIS["claude-volume"] = dict(PERFIS["volume"], candidatos=_com_resto("volume"))
PRECO_POR_MILHAO["claude"] = 2.0   # so para o custo estimado do motor_chamadas; o custo real esta em ia_gastos
PERFIS["claude-so-decisao"] = dict(PERFIS["raciocinio"], modo="cadeia", candidatos=[])   # so o porteiro (OmniRoute)
PERFIS["claude-so-volume"] = dict(PERFIS["volume"], modo="cadeia", candidatos=[])         # so o porteiro (OmniRoute)
# 04/12/2026 (missao claude-mes-todo): as rotinas automaticas do Hermes (crons, rondas, agentes pelo OmniRoute) num
# perfil proprio em Haiku; a conversa com o Danilo fica no claude-so-decisao (Sonnet). So o porteiro (o OmniRoute
# tem a sua propria cadeia atras, que so se usa com o saldo a zero ou o Claude em baixo).
PERFIS["claude-so-ronda"] = dict(PERFIS["raciocinio"], modo="cadeia", candidatos=[])
# 08/11/2026 (M10 2.18): max_tokens 64000 igual ao porteiro (Gemini gratis aceita 64000, provado; Groq salta pelo tpm).
# 01/11/2026 (missao infra-claude-tudo): o Dipsy do PC (pela Tailscale) e o Opus a pedido. Claude primeiro;
# sem credito ou com erro desce a mesma rotacao gratis viva, do melhor para o pior. "Nunca ficar sem."
PERFIS["claude-dipsy"] = dict(PERFIS["raciocinio"], modo="cadeia", max_tokens=64000, candidatos=_com_resto("raciocinio"))
# 15/12/2026 (organograma-agentes, bloco 12): o Muse (Meta) pede ao Claude pela ferramenta pedir_ao_claude do Cortex
PERFIS["claude-muse"] = dict(PERFIS["raciocinio"], modo="cadeia", max_tokens=8000, candidatos=_com_resto("raciocinio"))
PERFIS["claude-opus"] = dict(PERFIS["raciocinio"], modo="cadeia", max_tokens=64000, candidatos=_com_resto("raciocinio"))


# ---------------------------------------------------------------------------------------------------
# 28/11/2026 (missao motor-sem-saldo-28-11): o saldo do Claude quase acabou e os agentes do Hermes
# (perfil claude-agente) falhavam com "conversation has grown too long": a cadeia gratis estava mal montada.
#  - mortos medidos no motor.log.jsonl: github (JSONDecodeError), mistral (402 sem subscricao), zen (401 chave
#    expirada) e 2 modelos do kilo (404 "does not exist"). Saem de TODAS as cadeias.
#  - claude-agente: primeiro os gratis de contexto grande (gemini 3.1/3.5 flash-lite, cloudflare llama 3.3 70b);
#    o Groq (8 000 tokens/min) fica no fim, e o roteador salta-o quando o pedido (mensagens + ferramentas) passa o tpm.
_MORTOS = {"github", "mistral", "zen"}
_MODELOS_MORTOS = {("kilo", "dots-studio/dots-3-note-preview:free"), ("kilo", "liquid/lfm-2.5-2.6b:free")}
for _p in PERFIS.values():
    _p["candidatos"] = [x for x in _p.get("candidatos", []) if x[0] not in _MORTOS and x not in _MODELOS_MORTOS]

_AGENTE_FRENTE = [("gemini", "gemini-3.1-flash-lite"), ("gemini", "gemini-3.5-flash-lite"),
                  ("cloudflare", "@cf/meta/llama-3.3-70b-instruct-fp8-fast")]
_AGENTE_RESTO = [x for x in PERFIS["claude-agente"]["candidatos"] if x not in _AGENTE_FRENTE]
_AGENTE_GROQ = [x for x in _AGENTE_RESTO if x[0] == "groq"]
PERFIS["claude-agente"]["candidatos"] = _AGENTE_FRENTE + [x for x in _AGENTE_RESTO if x[0] != "groq"] + _AGENTE_GROQ
