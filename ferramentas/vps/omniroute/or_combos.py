#!/usr/bin/env python3
"""Combos do OmniRoute, do melhor para o pior, estrategia "priority" (desce so quando o nivel falha).

So entram niveis provados um a um (logs/prova-nivel-*.jsonl). 23/10/2026 (2.a ronda): o Danilo decidiu
NAO renovar o OpenCode Go (chave expirada) — o fornecedor saiu de todos os combos. Ordem pedida por ele:
Gemini, NVIDIA, OpenRouter, Groq, Cloudflare e o Motor Bora antigo como ultimo nivel (reserva).
Os modelos gratis do OpenCode Zen NAO entram aqui: a OpenCode so os deixa usar dentro do programa dela.
"""
import json
import subprocess

MOTOR = "motor/"

COMBOS = {
    "agentes": {
        "description": "Agentes com ferramentas (Hermes/Emerson, 5 bots, juiz, OpenCode do PC). Gemini, NVIDIA, OpenRouter, Groq, Cloudflare, Motor Bora.",
        # NUNCA 3 niveis seguidos do mesmo fornecedor: com uma chave Gemini invalida o Google responde 400
        # (nao 401) e o OmniRoute, ao ver 3 erros 400 iguais seguidos, desiste do combo inteiro em vez de
        # descer (provado 23/10 06:59 com gemini x3 no topo). Por isso so 2 Gemini no topo.
        "models": [
            # 31/10/2026 (missao motor-claude): porteiro do Claude a frente (Claude enquanto houver credito, senao gratis)
            MOTOR + "perfil:claude-so-decisao",
            "gemini/gemini-3.6-flash",
            "gemini/gemini-3.7-flash",
            "nvidia/nvidia/nemotron-3-ultra-550b-a55b",
            "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free",
            # O Groq gratis (8 mil tokens/min) recusa os pedidos grandes do Hermes (~11 mil) com 413 em
            # ~0,3 s; serve os pedidos pequenos (despachante, Emerson a planear).
            "groq/openai/gpt-oss-120b",
            "groq/qwen/qwen3.8-27b",
            "cloudflare-ai/@cf/zai-org/glm-4.7-flash",
            "gemini/gemini-3.1-flash-lite",
            MOTOR + "perfil:raciocinio",
        ],
    },
    "privado": {
        "description": "Para quem pode ver dados de clientes (torre). So fornecedores que por escrito nao treinam nem guardam: Cloudflare Workers AI e Groq.",
        "models": [
            # 31/10/2026 (missao motor-claude): porteiro do Claude a frente (Claude enquanto houver credito, senao gratis)
            MOTOR + "perfil:claude-so-decisao",
            # Os pedidos do Hermes tem ~11 mil tokens: o Groq gratis recusa-os com 413, por isso o
            # Cloudflare glm-4.7-flash (provado com pedido grande + ferramenta) vem primeiro.
            "cloudflare-ai/@cf/zai-org/glm-4.7-flash",
            "cloudflare-ai/@cf/google/gemma-4-26b-a4b-it",
            "groq/openai/gpt-oss-120b",
            "groq/qwen/qwen3.8-27b",
            "cloudflare-ai/@cf/meta/llama-3.3-70b-instruct-fp8-fast",
        ],
    },
    # 04/12/2026 (missao claude-mes-todo): as rotinas automaticas do Hermes (crons do jobs.json, emerson-fila,
    # despachante, torre, critico, vendedor) saem da conversa com o Danilo: Claude Haiku pelo perfil
    # claude-so-ronda do porteiro; a cauda gratis so serve com o saldo a zero ou o Claude em baixo.
    "ronda": {
        "description": "Rotinas automaticas do Hermes (crons, rondas, despachante, agentes). Claude Haiku (claude-so-ronda); gratis so com saldo a zero.",
        "models": [
            MOTOR + "perfil:claude-so-ronda",
            "gemini/gemini-3.6-flash",
            "gemini/gemini-3.7-flash",
            "nvidia/nvidia/nemotron-3-ultra-550b-a55b",
            "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free",
            "groq/openai/gpt-oss-120b",
            "groq/qwen/qwen3.8-27b",
            "cloudflare-ai/@cf/zai-org/glm-4.7-flash",
            "gemini/gemini-3.1-flash-lite",
            MOTOR + "perfil:raciocinio",
        ],
    },
    "ronda-privado": {
        "description": "Rotinas automaticas com dados de clientes (torre). Claude Haiku (claude-so-ronda); depois so quem nao treina com os dados.",
        "models": [
            MOTOR + "perfil:claude-so-ronda",
            "cloudflare-ai/@cf/zai-org/glm-4.7-flash",
            "cloudflare-ai/@cf/google/gemma-4-26b-a4b-it",
            "groq/openai/gpt-oss-120b",
            "groq/qwen/qwen3.8-27b",
            "cloudflare-ai/@cf/meta/llama-3.3-70b-instruct-fp8-fast",
        ],
    },
    "rapido": {
        "description": "Espelho do perfil chat-rapido do Motor Bora: groq primeiro (resposta < 3 s).",
        "models": [
            # 31/10/2026 (missao motor-claude): porteiro do Claude a frente (Claude enquanto houver credito, senao gratis)
            MOTOR + "perfil:claude-so-volume",
            "groq/qwen/qwen3.8-27b",
            "cloudflare-ai/@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            "gemini/gemini-3.1-flash-lite",
            "groq/openai/gpt-oss-120b",
            "gemini/gemini-3-flash-preview",
            MOTOR + "perfil:chat-rapido",
        ],
    },
    "volume": {
        "description": "Espelho do perfil volume do Motor Bora (lotes; latencia nao manda).",
        "models": [
            # 31/10/2026 (missao motor-claude): porteiro do Claude a frente (Claude enquanto houver credito, senao gratis)
            MOTOR + "perfil:claude-so-volume",
            "cloudflare-ai/@cf/meta/llama-3.3-70b-instruct-fp8-fast",
            "groq/openai/gpt-oss-120b",
            "gemini/gemini-3.1-flash-lite",
            "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free",
            MOTOR + "perfil:volume",
        ],
    },
    "visao": {
        "description": "Espelho do perfil visao do Motor Bora (imagens).",
        "models": [
            "gemini/gemini-3.1-flash-lite",
            "gemini/gemini-3-flash-preview",
            "nvidia/nvidia/nemotron-3-nano-omni-30b-a3b-reasoning",
            MOTOR + "perfil:visao",
        ],
    },
    # O Conselho (a segunda opiniao do juiz) pede 3 vozes pelos nomes antigos do plano Go. Cada voz
    # comeca num modelo DIFERENTE, para as 3 opinioes nao virem todas do mesmo.
    "voz-glm": {"description": "Conselho: voz glm-5.2 (nemotron da NVIDIA primeiro).",
                "models": ["nvidia/nvidia/nemotron-3-ultra-550b-a55b",
                           "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free",
                           "cloudflare-ai/@cf/zai-org/glm-4.7-flash", MOTOR + "perfil:raciocinio"]},
    "voz-qwen": {"description": "Conselho: voz qwen (gemini 3.6 primeiro).",
                 "models": ["gemini/gemini-3.6-flash", "groq/openai/gpt-oss-120b",
                            "gemini/gemini-3.1-flash-lite", MOTOR + "perfil:raciocinio"]},
    "voz-minimax": {"description": "Conselho: voz minimax (cloudflare glm-4.7 primeiro).",
                    "models": ["cloudflare-ai/@cf/zai-org/glm-4.7-flash", "gemini/gemini-3.7-flash",
                               "groq/qwen/qwen3.8-27b", MOTOR + "perfil:raciocinio"]},
}

# 04/12/2026: perfil:raciocinio (despachante e plano do emerson) passa ao combo ronda (Haiku), ja nao ao agentes (Sonnet)
MAPAS = {"perfil:raciocinio": "ronda","perfil:chat-rapido": "rapido", "perfil:volume": "volume", "perfil:visao": "visao",
         "glm-5.2": "voz-glm", "glm-5.1": "voz-glm",
         "qwen3.8-max": "voz-qwen", "qwen3.7-max": "voz-qwen", "qwen3.7-plus": "voz-qwen", "qwen3.6-plus": "voz-qwen",
         "minimax-m3": "voz-minimax", "minimax-m2.7": "voz-minimax", "minimax-m2.5": "voz-minimax"}


def admin(metodo, caminho, corpo=None):
    args = ["python3", "/opt/omniroute/or_admin.py", metodo, caminho] + ([json.dumps(corpo)] if corpo is not None else [])
    r = subprocess.run(args, capture_output=True, text=True, env={"OR_RAW": "1", "PATH": "/usr/bin:/bin"})
    st, _, corpo_txt = r.stdout.partition("\n")
    try:
        return int(st), json.loads(corpo_txt or "{}")
    except Exception:
        return 0, {"_t": r.stdout[:300] + r.stderr[:300]}


def main():
    _, atuais = admin("GET", "/api/combos")
    por_nome = {c["name"]: c for c in atuais.get("combos", [])}
    ids = {}
    for nome, c in COMBOS.items():
        corpo = {"name": nome, "description": c["description"], "models": c["models"], "strategy": "priority"}
        if nome in por_nome:
            st, r = admin("PUT", f"/api/combos/{por_nome[nome]['id']}", corpo)
        else:
            st, r = admin("POST", "/api/combos", corpo)
        cid = (r.get("combo") or r).get("id")
        ids[nome] = cid
        print(f"combo {nome}: {st} id={cid} niveis={len(c['models'])}" + ("" if st in (200, 201) else f" erro={json.dumps(r)[:300]}"))
    _, mp = admin("GET", "/api/model-combo-mappings")
    lista = (mp.get("mappings") or mp.get("data") or []) if isinstance(mp, dict) else []
    ja = {m.get("pattern"): m for m in lista}
    for padrao, combo in MAPAS.items():
        if padrao in ja:
            m = ja[padrao]
            if ids.get(combo) and m.get("comboId") != ids[combo]:   # 04/12: o mapa mudou de combo -> atualiza
                st, r = admin("PUT", f"/api/model-combo-mappings/{m['id']}", {"pattern": padrao, "comboId": ids[combo],
                              "enabled": True, "priority": m.get("priority", 0), "description": f"nome antigo -> combo {combo}"})
                print(f"mapa {padrao} -> {combo}: PUT {st}" + ("" if st in (200, 201) else f" erro={json.dumps(r)[:300]}"))
            else:
                print(f"mapa {padrao}: ja existia")
            continue
        st, r = admin("POST", "/api/model-combo-mappings", {"pattern": padrao, "comboId": ids[combo], "enabled": True,
                                                             "description": f"nome antigo -> combo {combo}"})
        print(f"mapa {padrao} -> {combo}: {st}" + ("" if st in (200, 201) else f" erro={json.dumps(r)[:300]}"))
    print(json.dumps(ids))


if __name__ == "__main__":
    main()
