#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
emerson.py — o diretor-geral. Le a fila `despacho`, parte em subtarefas, distribui
pelos agentes e devolve o resultado a quem pediu.

Duas portas com a mesma forca:
  - o Danilo, pelo Telegram          (origem = danilo-telegram)
  - a Claude.ai, por INSERT na tabela (origem = claude-ai)

Uma linha vinda da Claude.ai ja vem DECIDIDA: nao se volta a perguntar ao Danilo,
excepto nas regras duras (dinheiro, palavra-passe, envio para fora, publicar).

  python3 emerson.py --uma-volta      pega no maximo 1 tarefa e trata dela
  python3 emerson.py --ver            mostra a fila sem tocar em nada

Correr com flock proprio — a fila do carteiro e' outra e nao se misturam.
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, "/opt/data/rotinas")
import despachante as D  # noqa: E402

# --- decisor em sombra (noite-fecho-2026-09-24) ---------------------------
# A ferramenta vive em /opt/data/ferramentas/decidir.py. Se faltar, ou se a chave nao
# estiver no .env, `_sombra` fica None e tudo segue exactamente como seguia.
try:
    sys.path.insert(0, "/opt/data/ferramentas")
    from decidir import perguntar_em_sombra as _sombra
except Exception:  # noqa: BLE001
    _sombra = None


def _em_sombra(*a, **k):
    """Nunca rebenta quem chama: uma sombra que estraga trabalho nao e sombra."""
    if _sombra is None:
        return
    try:
        _sombra(*a, **k)
    except Exception:  # noqa: BLE001
        pass
# -----------------------------------------------------------------------------

LOG = "/opt/data/rotinas/emerson.log.jsonl"
GRITAR = "/opt/data/scripts/gritar.sh"
MAX_SUBTAREFAS = 6

# 22/11/2026 (missao hermes-diretor-2026-11-20, ordem do Danilo de 20/11): so DUAS coisas esperam por
# ele — DINHEIRO e APAGAR. Publicar, enviar, mandar, submeter e cancelar deixaram de esperar. E quem diz
# que precisa do autorizo e o AGENTE, na resposta (linha "PRECISA DO AUTORIZO: ..."), nao uma palavra solta
# no texto da tarefa: texto nao e comando (a 22/11 havia 24 tarefas "a espera do Danilo" e so 1 era dele).
PEDE_AUTORIZO = re.compile(r"^[^A-Za-z\n]{0,6}PRECISA DO AUTORIZO\b[:\s-]*(.{0,300})", re.I | re.M)
SO_LEITURA = re.compile(r"\bs[o\u00f3]\s+leitura\b", re.I)


def precisa_do_danilo(resultado):
    """Devolve o pedido (texto) quando o agente parou a pedir o autorizo do Danilo; senao None."""
    m = PEDE_AUTORIZO.search(resultado or "")
    return (m.group(1).strip() or "sem descricao") if m else None


# 04/12/2026 (missao claude-mes-todo, B3): a cascata de 26-27/11 (~750 chamadas Sonnet, ~25 USD). Uma tarefa
# criada por um aviso automatico do Fiscal ("Fiscal: a tarefa X falhou a conferencia ...") e profundidade 1:
# nunca cria outra tarefa automatica; a 2.a falha fica "falhou" e sai UMA mensagem ao Danilo.
TITULO_FISCAL = re.compile(r"^\s*Fiscal:\s*a tarefa \d+", re.I)

# 04/12/2026: o Emerson a trabalhar a fila vai no combo "ronda" (Claude Haiku). So as tarefas complexas pedidas pelo
# Danilo ou pela Claude.ai (dinheiro, codigo ou servidor, texto para clientes ou parceiros, publicar) vao no Sonnet.
COMPLEXA = re.compile(r"dinheiro|pagament|stripe|carteira|reembols|pre[cç]o|comiss|c[oó]digo|servidor|\bvps\b|"
                      r"migra[cç]|\bsql\b|publica|deploy|cliente|parceir", re.I)


def e_derivada_do_fiscal(linha):
    return linha.get("origem") == "evento" and bool(TITULO_FISCAL.search(linha.get("titulo") or ""))


def modelo_do_emerson(linha):
    # 15/12/2026 (organograma-agentes, bloco 3): o Emerson so reparte -> Haiku (combo ronda) sempre. Eram 31 tarefas
    # "complexas" em 7 dias no Sonnet (claude-so-decisao, ~25 USD). Sonnet so quando a Claude.ai o pede na tarefa,
    # com motivo escrito: "[MOTOR: sonnet - <motivo>]". A conversa com o Danilo no Telegram nao passa por aqui.
    if linha.get("origem") == "claude-ai" and re.search(r"\[MOTOR:\s*sonnet\b[^\]]*\w", linha.get("tarefa") or "", re.I):
        return "agentes"
    return "ronda"


# 15/12/2026 (organograma-agentes, bloco 4): causa-raiz das 32 falhas de 7 dias. 23 eram reconferencias do Fiscal
# ("Fiscal: a tarefa X falhou a conferencia 3 vezes") que voltavam ao Emerson e iam parar a um agente qualquer
# (cobrador, torre, gestor-em-dia...) sem a tarefa original, sem a base e fora da area; 4 eram ideias do radar
# (trabalho de PC/codigo) entregues a torre. Agora: o Fiscal responde a Claude.ai (e2e_log precisa-claude-ai), as
# ideias do radar vao a Claude.ai (quem-decide-o-que: "ideias do radar decide a Claude.ai"), e o "para" vazio ou
# "emerson" reparte por tabela (listas da alma), sem modelo.
RADAR_AUTO = re.compile(r"^\s*radar auto\b", re.I)
MODO_SUBSTITUTO = "/opt/data/rotinas/.modo-substituto"


def modo_substituto_ligado():
    """O relogio da VPS liga isto quando a Claude.ai esta sem limite (bloco 5). So entao o Emerson fala ao Danilo."""
    return os.path.exists(MODO_SUBSTITUTO)


MUSE_SEM_LIMITE = "/opt/data/rotinas/.muse-sem-limite"   # a Claude.ai (ou o Muse) cria-a; apaga-se quando ele volta
TECNICOS = ("engenheiro", "lancamentos", "arquiteto-sites")
BRACOS_DO_MUSE = ("redes", "designer")


def nota_de_modo(agente):
    """Bloco 5: o que muda no pedido quando um chefe esta sem limite. '' quando tudo esta normal."""
    notas = []
    if modo_substituto_ligado():
        if agente in TECNICOS:
            notas.append("[MODO SUBSTITUTO: o Claude Code esta sem limite] So consertos pequenos (OpenCode GLM/Qwen do "
                         "plano Go quando existir); publicar ESPERA pela volta do Claude Code.")
        if agente == "emerson":
            notas.append("[MODO SUBSTITUTO: a Claude.ai esta sem limite] Respondes so com o que esta escrito no livro "
                         "quem-decide-o-que (no /opt/data/CADERNO-COMUM.md); o resto fica a espera dela.")
    if os.path.exists(MUSE_SEM_LIMITE) and agente in BRACOS_DO_MUSE:
        notas.append("[MUSE SEM LIMITE] Publicas so o calendario ja aprovado; nada de pecas nem campanhas novas.")
    return ("\n".join(notas) + "\n\n") if notas else ""


def para_claude_ai(passo, detalhe, despacho_id=None):
    """Encaminha a Claude.ai pelo e2e_log (porta unica, portaria-danilo). Devolve True se gravou."""
    r = rest("e2e_log", "POST", {"fluxo": "emerson-encaminha", "passo": passo[:120], "estado": "precisa-claude-ai",
                                 "detalhe": detalhe[:3800], "device": "vps-emerson",
                                 "run_id": ("despacho-%s" % despacho_id) if despacho_id else None})
    registar(evento="para-claude-ai", passo=passo, despacho=despacho_id, gravou=r is not None)
    return r is not None


def escolher_por_tabela(pedido):
    """So as listas CHAMA-ME/NAO ME CHAMES das almas, sem modelo. None se nao houver vencedor claro."""
    pp = D.palavras(pedido)
    pontos = {}
    for b, (chama, nao) in D.cartazes().items():
        pontos[b] = sum(len(pp & D.palavras(l)) for l in chama) - sum(len(pp & D.palavras(l)) for l in nao)
    if not pontos:
        return None
    ordem = sorted(pontos.items(), key=lambda kv: kv[1], reverse=True)
    if ordem[0][1] >= 2 and (len(ordem) < 2 or ordem[0][1] > ordem[1][1]):
        return ordem[0][0]
    return None


def substituto_se_preciso(agente, vivos):
    """Bloco 5: 3 falhas seguidas do agente -> faz o substituto (agentes_estado.substituto), com a pasta de substituto.
    Devolve (agente_que_faz, nota_para_o_pedido)."""
    r = rest("agentes_corridas?select=ok&agente=eq.%s&order=quando.desc&limit=3" % agente) or []
    if len(r) < 3 or any(x.get("ok") for x in r):
        return agente, ""
    e = rest("agentes_estado?select=substituto&agente=eq." + agente) or []
    sub = re.split(r"[\s(]", ((e[0].get("substituto") if e else "") or "").strip() + " ")[0]
    if not sub or sub not in vivos or sub == agente:
        return agente, ""
    registar(evento="substituto", agente=agente, substituto=sub, porque="3 falhas seguidas")
    nota = ("[SUBSTITUTO] Fazes isto no lugar do %s (3 falhas seguidas). Antes de agir le as skills dele em "
            "/opt/data/skills-agentes/%s/. So fazes o que esta autorizado no livro quem-decide-o-que; em dinheiro, "
            "pedidos ou dados pessoais nao improvisas: paras e escreves PRECISA DO AUTORIZO ou explicas o que falta.\n\n"
            % (agente, agente))
    return sub, nota


def precisa_de_fiscal(linha):
    """Tarefa que muda alguma coisa: tudo menos as rondas do relogio, o que se declara so de leitura e o
    trabalho do proprio fiscal."""
    if linha.get("origem") == "relogio" or linha.get("para") == "fiscal":
        return False
    if linha.get("precisa_auditoria") is True:
        return True
    return not SO_LEITURA.search(linha.get("tarefa") or "")


def fiscalizar(id_, titulo, tarefa, resultado, prova):
    """O fiscal REFAZ a prova com contexto limpo: so recebe a tarefa, o resultado e a prova.
    Devolve (True|False|None, nota). None = o fiscal nao deu veredicto (nao trava a casa)."""
    pedido = ("AUDITORIA da tarefa %d do despacho. Recebes SO a tarefa, o resultado e a prova; nao tens o "
              "raciocinio de quem fez.\nREFAZ a prova tu proprio (le o ficheiro, corre o comando de leitura, "
              "abre o endereco) e so depois decide. Sem prova refeita por ti, e FALHOU.\n"
              "Responde com a PRIMEIRA linha exatamente 'AUDITORIA: OK' ou 'AUDITORIA: FALHOU' e a seguir 1 a 3 "
              "linhas: o que conferiste, como, e o que falta.\n\nTITULO: %s\n\nTAREFA:\n%s\n\n"
              "RESULTADO DE QUEM FEZ:\n%s\n\nPROVA DE QUEM FEZ:\n%s"
              % (id_, titulo, (tarefa or "")[:3000], (resultado or "")[:2500], (prova or "")[:800]))
    t1 = time.time()
    ok, saida, rc = D.invocar("fiscal", pedido, 240)
    D.guardar_corrida("fiscal", "emerson", pedido[:600], ok, int((time.time() - t1) * 1000),
                      saida if ok else "", None if ok else saida[:1000], despacho_id=id_)
    if not ok:
        return None, "o fiscal nao respondeu: %s" % (saida or "")[:200]
    m = re.search(r"AUDITORIA:\s*(OK|FALHOU)", saida, re.I)
    if not m:
        return None, "o fiscal respondeu sem veredicto: %s" % saida[:200]
    return m.group(1).upper() == "OK", saida.strip()[:700]


_COLUNAS_AUDITORIA = [True]   # despacho.auditada/auditoria_nota/... ; False se ainda nao existem


def gravar_auditoria(id_, campos):
    """Grava nas colunas novas do despacho, se ja existirem. Nunca rebenta."""
    if not _COLUNAS_AUDITORIA[0]:
        return
    if rest("despacho?id=eq.%d" % id_, "PATCH", campos) is None:
        _COLUNAS_AUDITORIA[0] = False



def registar(**o):
    o["ts"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    try:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(o, ensure_ascii=False, default=str) + "\n")
    except Exception:
        pass


def rest(caminho, metodo="GET", corpo=None, prefer="return=representation"):
    url, chave = D._supa()
    if not url or not chave:
        return None
    h = {"apikey": chave, "Authorization": "Bearer " + chave,
         "Content-Type": "application/json", "Prefer": prefer}
    dados = json.dumps(corpo).encode() if corpo is not None else None
    req = urllib.request.Request(url + "/rest/v1/" + caminho, data=dados, headers=h, method=metodo)
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            txt = (r.read().decode() or "").strip()
            if not txt:
                return []
            # Uma funcao que devolve boolean responde "true" — nao comeca por [ nem {.
            # A versao antiga devolvia [] nesses casos e o PC ficava sempre "desligado".
            try:
                return json.loads(txt)
            except ValueError:
                return []
    except Exception as e:
        registar(evento="supabase-falhou", caminho=caminho, metodo=metodo, erro=str(e)[:300])
        return None


def avisar(texto):
    """Telegram. Le-se o log de volta noutro sitio — aqui so se tenta."""
    try:
        subprocess.run([GRITAR, texto], timeout=60, capture_output=True)
        return True
    except Exception as e:
        registar(evento="telegram-falhou", erro=str(e)[:200])
        return False


ALERTAS_ENVIADOS = "/opt/data/rotinas/.alertas-enviados.json"


def _alerta_da_ronda(resultado):
    """A frase depois de 'ALERTA:' na resposta da ronda, ou '' se terminou em SEM NOVIDADE."""
    for linha in reversed((resultado or "").strip().splitlines()):
        t = linha.strip().lstrip("-*# ").strip()
        if not t:
            continue
        if t.upper().startswith("ALERTA:"):
            return t[7:].strip()
        if t.upper().startswith("SEM NOVIDADE"):
            return ""
        # a ultima linha nao e nenhuma das duas: o agente nao seguiu o molde -> calado
        return ""
    return ""


def _alerta_repetido(alerta, janela_s=86400):
    """True se este mesmo texto (normalizado) ja saiu para o Telegram nas ultimas 24 h.
    Regista o envio quando e' novo."""
    chave = re.sub(r"\s+", " ", alerta.strip().lower())[:300]
    agora = time.time()
    try:
        d = json.load(open(ALERTAS_ENVIADOS, encoding="utf-8"))
    except Exception:  # noqa: BLE001
        d = {}
    d = {k: v for k, v in d.items() if agora - float(v) < janela_s}
    if chave in d:
        return True
    d[chave] = agora
    try:
        json.dump(d, open(ALERTAS_ENVIADOS, "w", encoding="utf-8"), ensure_ascii=False, indent=0)
    except Exception as e:  # noqa: BLE001
        registar(evento="alertas-enviados-falhou", erro=str(e)[:120])
    return False


def onde_corre(agente):
    """'vps' ou 'pc'. Na duvida, vps — e' onde quase tudo vive."""
    r = rest("agentes_estado?select=computador&agente=eq." + agente) or []
    return (r[0].get("computador") if r else None) or "vps"


def pc_ligado():
    """O PC deu sinal nos ultimos 20 minutos? Sem sinal nao se manda trabalho de PC."""
    r = rest("rpc/maquina_ligada", "POST", {"p_nome": "pc"})
    if isinstance(r, bool):
        return r
    if isinstance(r, list) and r and isinstance(r[0], bool):
        return r[0]
    return False


# O canal com o Danilo e uma conversa PRIVADA (chat_id 6731890157), nao um grupo.
# Um bot do Telegram nao pode criar grupos -- a API nao tem metodo para isso -- por
# isso os topicos por departamento sao um acto humano de dois minutos, se ele quiser.
# Ate la, o departamento vai como prefixo fixo na mensagem: da para varrer o
# historico e para ele saber de onde vem a nota sem a ler toda.
NOME_DEPARTAMENTO = {
    "operacao": "OPERACAO",
    "crescimento": "CRESCIMENTO",
    "negocios": "NEGOCIOS",
    "administracao": "ADMINISTRACAO",
}


def prefixo_departamento(agentes):
    """O departamento de quem trabalhou. Varios -> DIRECAO, que e quem junta."""
    nomes = [a for a in agentes if a]
    if not nomes:
        return "DIRECAO"
    filtro = ",".join(nomes)
    r = rest("agentes_estado?select=departamento&agente=in.(%s)" % filtro) or []
    deps = {x.get("departamento") for x in r if x.get("departamento")}
    if len(deps) == 1:
        return NOME_DEPARTAMENTO.get(deps.pop(), "DIRECAO")
    return "DIRECAO"


def motores_disponiveis():
    """Ha pelo menos um motor capaz de responder agora?

    O roteador ja mede tudo em motor_estado: limites, gasto do dia e castigo.
    O Emerson so precisa de saber se vale a pena comecar. Arrancar uma tarefa
    com a cadeia toda em baixo gasta o lugar na fila e devolve um 503 que
    parece avaria e e so' quota -- foi o que aconteceu a 2026-09-07 as 22:16.

    Devolve (quantos_livres, [nomes]). Na duvida diz que ha: nunca travar
    trabalho por nao se conseguir ler a tabela.
    """
    ls = rest("motor_estado?select=fornecedor,pausado,dados")
    if not ls:
        return 1, ["nao consegui ler o estado dos motores; sigo na mesma"]
    agora = time.strftime("%Y-%m-%dT%H:%M:%S")
    livres = []
    for m in ls:
        if m.get("pausado"):
            continue
        d = m.get("dados") or {}
        if not d.get("chave"):
            continue
        castigo = d.get("castigado_ate")
        if castigo and str(castigo) > agora:
            continue
        lim = (d.get("limites") or {}).get("rpd")
        gasto = (d.get("hoje") or {}).get("pedidos")
        try:
            if lim and gasto is not None and int(gasto) >= int(lim):
                continue
        except (TypeError, ValueError):
            pass
        livres.append(m["fornecedor"])
    return len(livres), livres


def agentes_vivos():
    """Quem existe MESMO: perfil em disco e ligado no painel. Nada de lista fixa."""
    try:
        emdisco = {d for d in os.listdir(D.PERFIS)
                   if os.path.isfile(os.path.join(D.PERFIS, d, "SOUL.md"))}
    except Exception:
        emdisco = set()
    # 22/11 (hermes-diretor): "desligado" ja nao tira ninguem da lista — o despachante acorda-o para a
    # tarefa. So ficam de fora os ARQUIVADOS (faz o substituto) e os BLOQUEADOS (so o Danilo liga).
    r = rest("agentes_estado?select=agente,nota,arquivado")
    if r is None:
        r = rest("agentes_estado?select=agente,nota") or []
    fora = {x["agente"] for x in r
            if x.get("arquivado") or (x.get("nota") or "").strip().upper().startswith(("ARQUIVADO", "BLOQUEADO"))}
    vivos = sorted(emdisco - fora)
    return vivos or sorted(emdisco)


def planear(tarefa, titulo, vivos):
    """Parte uma campanha em subtarefas. Devolve [{agente, tarefa}] por ordem."""
    cart = D.cartazes()
    resumo = "\n".join("%s: %s" % (b, "; ".join(c[:3])) for b, (c, n) in cart.items() if b in vivos)
    msg = ("Es o diretor-geral de uma empresa de agentes. Parte esta tarefa em 2 a %d passos,\n"
           "cada um entregue a UM agente da lista. Responde SO com JSON, uma lista de objectos\n"
           '{"agente": "...", "tarefa": "..."} por ordem de execucao. Sem texto a mais.\n\n'
           "Agentes disponiveis:\n%s\n\nTitulo: %s\nTarefa: %s"
           % (MAX_SUBTAREFAS, resumo, titulo, tarefa[:2000]))
    corpo = json.dumps({"model": "perfil:raciocinio",
                        "messages": [{"role": "user", "content": msg}],
                        "max_tokens": 900, "temperature": 0}).encode()
    try:
        d = D.pedir_modelo(corpo, "emerson", 180)  # 23/10: OmniRoute, com o Motor Bora de reserva
        bruto = d["choices"][0]["message"]["content"]
        m = re.search(r"\[.*\]", bruto, re.S)
        plano = json.loads(m.group(0)) if m else []
        limpo = [{"agente": p["agente"], "tarefa": p["tarefa"], "estado": "aberta", "prova": None}
                 for p in plano if p.get("agente") in vivos and p.get("tarefa")]
        return limpo[:MAX_SUBTAREFAS]
    except Exception as e:
        registar(evento="plano-falhou", erro=str(e)[:300])
        return []


PREFIXO_PEDIDO = ("[Regras fixas 17/12/2026: responde SEMPRE em portugues de Portugal (nunca em ingles, mesmo que a tarefa ou o erro "
                  "venham em ingles). Se o evento for falso alarme ou ja estiver tratado, a PRIMEIRA linha da resposta e exatamente "
                  "SEM-ACAO: seguida da prova numa frase. Tarefa que precise de navegador: SO com a ferramenta `/opt/data/bin/navegar --despacho <numero da tarefa> --url <endereco> [--passos JSON]` (grava video da sessao; nunca outro navegador).]\n\n")


VIDEOS = "/opt/data/videos"
BALDE_VIDEOS = "hermes-videos"


def videos_da_tarefa(id_, desde):
    """17/12 (equipa-reforco b6): videos do navegador gravados durante a tarefa -> Storage e prova."""
    out = []
    try:
        nomes = sorted(n for n in os.listdir(VIDEOS) if n.startswith("%d-" % id_) and n.endswith(".webm"))
    except OSError:
        return out
    url, chave = D._supa()
    for n in nomes:
        caminho = os.path.join(VIDEOS, n)
        try:
            if os.path.getmtime(caminho) < desde - 5:
                continue
        except OSError:
            continue
        ligacao = "vps:" + caminho
        if url and chave:
            try:
                with open(caminho, "rb") as f:
                    dados = f.read()
                req = urllib.request.Request("%s/storage/v1/object/%s/%s" % (url, BALDE_VIDEOS, n), data=dados, method="POST",
                                             headers={"Authorization": "Bearer " + chave, "apikey": chave,
                                                      "Content-Type": "video/webm", "x-upsert": "true"})
                urllib.request.urlopen(req, timeout=90).read()
                ligacao = "storage:%s/%s" % (BALDE_VIDEOS, n)
            except Exception as e:  # noqa: BLE001
                registar(evento="video-upload-falhou", id=id_, ficheiro=n, erro=str(e)[:200])
        registar(evento="video-na-prova", id=id_, ficheiro=n, ligacao=ligacao)
        out.append("video: " + ligacao)
    return out


def tocar(id_, campos):
    return rest("despacho?id=eq.%d" % id_, "PATCH", campos)


def tratar(linha):
    id_, tipo, titulo = linha["id"], linha["tipo"], linha["titulo"]
    tarefa, origem = linha["tarefa"], linha["origem"]
    conversa = linha.get("conversa_id") or "despacho-%d" % id_
    t0 = time.time()
    tocar(id_, {"estado": "executando", "iniciada_em": "now()", "conversa_id": conversa})
    os.environ["EMERSON_MODELO"] = modelo_do_emerson(linha)       # 04/12: lido pelo despachante.invocar
    # 23/12 (predio-bora, bloco 2): o despachante abre a corrida com o id do despacho (registo do inicio)
    os.environ["EMERSON_DESPACHO_ID"] = str(id_)
    os.environ["EMERSON_CONVERSA_ID"] = conversa
    os.environ["EMERSON_ORIGEM"] = "emerson"
    derivada = e_derivada_do_fiscal(linha)
    registar(evento="pegou", id=id_, origem=origem, tipo=tipo, titulo=titulo,
             modelo_emerson=os.environ["EMERSON_MODELO"], derivada_do_fiscal=derivada)
    ja_avisado = False

    vivos = agentes_vivos()
    if RADAR_AUTO.search(titulo or "") and not derivada:
        ok_ca = para_claude_ai("radar-%d" % id_, "Ideia do radar que chegou ao Emerson (despacho %d): %s\n\n%s"
                               % (id_, titulo, (tarefa or "")[:3000]), id_)
        tocar(id_, {"estado": "cancelada" if ok_ca else "falhou", "terminada_em": "now()",
                    "resultado": ("Ideia do radar: decide a Claude.ai (livro quem-decide-o-que). Nao e trabalho dos "
                                  "agentes da VPS. Encaminhada pelo e2e_log, fluxo emerson-encaminha, passo radar-%d."
                                  % id_) if ok_ca else "Nao consegui gravar no e2e_log para a Claude.ai.",
                    "prova": "e2e_log emerson-encaminha radar-%d" % id_})
        return "cancelada" if ok_ca else "falhou"
    if tipo == "campanha":
        subs = planear(tarefa, titulo, vivos)
        if not subs:
            subs = [{"agente": None, "tarefa": tarefa, "estado": "aberta", "prova": None}]
    else:
        para = linha.get("para")
        if para and para not in vivos:
            est_p, subst_p = D.estado_agente(para)
            para = subst_p if (est_p == "arquivado" and subst_p in vivos) else None
        if not para:
            # 15/12: reparte por tabela, sem modelo; sem vencedor claro faz o proprio Emerson (Haiku)
            para = escolher_por_tabela("%s %s" % (titulo or "", tarefa or "")) or "emerson"
            registar(evento="tabela", id=id_, para=para)
        subs = [{"agente": para, "tarefa": tarefa, "estado": "aberta", "prova": None}]
    tocar(id_, {"subtarefas": subs})

    provas, resumos, falhou, espera_pc = [], [], False, False
    pc_ok = None  # so se pergunta uma vez
    for i, s in enumerate(subs):
        pedido = s["tarefa"]
        if s.get("agente") and onde_corre(s["agente"]) == "pc":
            if pc_ok is None:
                pc_ok = pc_ligado()
            if not pc_ok:
                s["estado"] = "a-espera-do-pc"
                s["prova"] = "PC sem sinal ha mais de 20 minutos; fica para quando ligar"
                espera_pc = True
                resumos.append("%s: fica a espera, o PC esta desligado" % s["agente"])
                tocar(id_, {"subtarefas": subs})
                continue
        if s.get("agente"):
            # agente ja escolhido pelo plano: forca-se, sem voltar a escolher
            est_a, subst_a = D.estado_agente(s["agente"])
            if est_a == "arquivado" and subst_a in vivos:
                s["agente"] = subst_a      # arquivado: faz o substituto
            elif est_a != "ativo":
                s["estado"], s["prova"] = "saltada", "agente %s: %s" % (s["agente"], est_a)
                continue
            if s["agente"] != "emerson":
                quem_faz, nota_sub = substituto_se_preciso(s["agente"], vivos)
                if quem_faz != s["agente"]:
                    s["substituiu"] = s["agente"]
                    s["agente"], pedido = quem_faz, nota_sub + pedido
            nota_m = nota_de_modo(s["agente"])
            if nota_m:
                pedido = nota_m + pedido
                registar(evento="nota-de-modo", id=id_, agente=s["agente"], nota=nota_m[:120])
            t1 = time.time()
            # 17/12 (equipa-reforco 1c/1d): a lingua e o estado "sem-acao" vao no proprio pedido, para todos os agentes
            ok, saida, rc = D.invocar(s["agente"], PREFIXO_PEDIDO + ("[Tarefa %d do despacho]\n" % id_) + pedido)
            ms = int((time.time() - t1) * 1000)
            D.guardar_corrida(s["agente"], "emerson", pedido, ok, ms,
                              saida if ok else "", None if ok else saida[:1000],
                              conversa_id=conversa, despacho_id=id_)
            bot = s["agente"]
        else:
            r = D.despachar(pedido, 1, origem="emerson")
            ok = bool(r.get("resposta")) and not r.get("desligado")
            saida, bot, ms = r.get("resposta", ""), r.get("bot"), r.get("ms", 0)
        # 17/12/2026 (equipa-reforco, bloco 1d): evento que era falso alarme ou ja estava tratado -> o agente
        # comeca a resposta por "SEM-ACAO:" e a subtarefa fica "sem-acao" (nao e falha, nao e feita).
        # 09:30: SEM-ACAO so conta a abrir uma linha (primeiros 400 caracteres) e nunca depois de NAO (despacho 2786)
        sem_acao = bool(ok) and bool(re.search(r"(?m)^[^\wÀ-ÿ]{0,6}SEM[- _]A[CÇ][AÃ]O\b", (saida or "")[:400], re.I)) \
            and not re.search(r"(?mi)^[^\wÀ-ÿ]{0,6}N[AÃ]O\s+SEM[- _]A[CÇ][AÃ]O", (saida or "")[:400])
        s["estado"] = "sem-acao" if sem_acao else ("feita" if ok else "falhou")
        registar(evento="sem-acao-check", id=id_, agente=bot, ok=bool(ok), sem_acao=sem_acao, inicio=repr((saida or "")[:40]))
        s["agente"] = bot
        s["prova"] = "agentes_corridas: %s, %d ms" % (bot, ms) if bot else "sem agente"
        s["resposta"] = (saida or "")[:1200]
        if not ok:
            falhou = True
        provas.append(s["prova"])
        resumos.append("%s: %s" % (bot or "emerson", (saida or "").strip()[:400]))
        tocar(id_, {"subtarefas": subs})

    resultado = "\n".join(resumos)[:4000]
    # 18/09: uma ronda do relogio e so leitura por construcao (o molde proibe mexer em
    # dinheiro e enviar para fora). O classificador de texto via palavras como "cobrar"
    # ou "saldo" no PAPEL do cobrador e marcava a ronda como "a-espera-do-danilo" —
    # um aviso completo por dia sobre nada. Texto nao e comando.
    pedido_autorizo = precisa_do_danilo(resultado) if origem != "relogio" else None
    if pedido_autorizo:
        estado = "a-espera-do-danilo"
    elif espera_pc:
        estado = "a-espera-do-pc"      # nao falhou; esta a espera. Sao coisas diferentes.
    elif falhou:
        estado = "falhou"
    elif subs and all(s.get("estado") in ("sem-acao", "saltada") for s in subs)             and any(s.get("estado") == "sem-acao" for s in subs):
        estado = "sem-acao"           # 17/12: falso alarme / ja tratado. Sem fiscal, sem aviso, sem contar como falha.
    else:
        estado = "feita"

    # O FISCAL (hermes-diretor-2026-11-20, B5): o que muda alguma coisa so fica "feita" depois de ele
    # refazer a prova. Nao bate -> volta ao MESMO agente com a nota (2 vezes); a 3.a vai ao emerson.
    if estado == "feita" and precisa_de_fiscal(linha) and (time.time() - t0) < 550:
        veredicto, nota_fiscal = fiscalizar(id_, titulo, tarefa, resultado, " | ".join(provas))
        vezes = len(re.findall(r"\[FISCAL \d/\d\]", tarefa or ""))
        max_devolver = 1 if derivada else 2          # 04/12: derivada do Fiscal -> a 2.a falha ja e a ultima
        registar(evento="fiscal", id=id_, veredicto=veredicto, vez=vezes + 1, nota=(nota_fiscal or "")[:200])
        if veredicto is True:
            provas.append("fiscal: OK")
            gravar_auditoria(id_, {"auditada": True, "auditada_em": "now()", "auditoria_nota": nota_fiscal[:1000]})
        elif veredicto is False and vezes < max_devolver:
            tocar(id_, {"estado": "aberta", "iniciada_em": None, "resultado": resultado,
                        "tarefa": (tarefa or "") + "\n[FISCAL %d/%d] %s" % (vezes + 1, max_devolver, nota_fiscal[:500]),
                        "prova": (" | ".join(provas) + " | fiscal: FALHOU")[:2000]})
            gravar_auditoria(id_, {"auditada": False, "auditoria_nota": nota_fiscal[:1000],
                                   "auditoria_tentativas": vezes + 1})
            registar(evento="fiscal-devolveu", id=id_, vez=vezes + 1)
            return "aberta"
        elif veredicto is False and derivada:
            # 04/12/2026 (B3): profundidade maxima 1 -> sem tarefa nova; falhou e uma mensagem so ao Danilo
            estado = "falhou"
            resultado = (resultado + "\n[FISCAL] 2.a conferencia falhada (tarefa nascida de um aviso do Fiscal): "
                         + nota_fiscal)[:4000]
            provas.append("fiscal: FALHOU 2 vezes (derivada do Fiscal, sem tarefa nova)")
            gravar_auditoria(id_, {"auditada": False, "auditoria_nota": nota_fiscal[:1000],
                                   "auditoria_tentativas": vezes + 1})
            avisar("Fiscal: a tarefa %d (%s) falhou a conferencia 2 vezes e ficou como falhada. Nao criei outra "
                   "tarefa. O que falta: %s" % (id_, titulo[:120], (nota_fiscal or "")[:300]))
            ja_avisado = True
            registar(evento="fiscal-fim-sem-cascata", id=id_)
        elif veredicto is False:
            estado = "falhou"
            resultado = (resultado + "\n[FISCAL] 3.a conferencia falhada: " + nota_fiscal)[:4000]
            provas.append("fiscal: FALHOU 3 vezes")
            # 15/12 (organograma-agentes, bloco 4): o Fiscal responde a Claude.ai, nunca ao Emerson. Sem tarefa nova
            # (era a origem de 23 das 32 falhas: ia a um agente qualquer sem a base nem a tarefa original).
            para_claude_ai("fiscal-%d" % id_, "A tarefa %d (%s, para %s) nao passou no fiscal 3 vezes. Ultima nota do "
                           "fiscal: %s\n\nResultado de quem fez: %s" % (id_, titulo[:120], linha.get("para") or "?",
                                                                     nota_fiscal[:800], resultado[:1500]), id_)
            ja_avisado = True
            gravar_auditoria(id_, {"auditada": False, "auditoria_nota": nota_fiscal[:1000],
                                   "auditoria_tentativas": vezes + 1})
        else:
            provas.append(("fiscal: sem veredicto (%s)" % (nota_fiscal or ""))[:160])   # fiscal em baixo nao trava a casa
    provas.extend(videos_da_tarefa(id_, t0))   # 17/12 (b6): video do navegador na prova
    tocar(id_, {"estado": estado, "resultado": resultado,
                "prova": " | ".join(provas)[:2000], "terminada_em": "now()"})   # 17/12: a base aceita "sem-acao" (migracao aplicada pela Claude.ai 08:2x)
    registar(evento="fechou", id=id_, estado=estado, seg=int(time.time() - t0),
             subtarefas=len(subs))

    # QUEM PEDIU, a serio. Ate 2026-09-08 isto rotulava como "o Danilo" tudo o
    # que nao viesse da Claude.ai, incluindo o relogio -- e ele recebia avisos a
    # dizer que TINHA PEDIDO rondas que nunca pediu.
    NOMES = dict()
    NOMES["claude-ai"] = "a Claude.ai"
    NOMES["danilo-telegram"] = "o Danilo"
    NOMES["relogio"] = "o relogio"
    NOMES["evento"] = "um aviso automatico"
    NOMES["agente"] = "outro agente"
    quem = NOMES.get(origem, origem)

    # QUANDO SE FALA COM ELE, e quando NAO. A regra da casa: ao privado dele so
    # chega a nota da manha, perguntas de sim ou nao, cliente ou dinheiro urgente,
    # e sistema em baixo. Uma ronda de relogio que correu bem e nao achou nada NAO
    # e nada disso. Avisar de hora a hora sobre nada treina-o a ignorar os avisos,
    # que e como se perde o aviso que interessa.
    if ja_avisado:
        registar(evento="aviso-calado", id=id_, porque="ja saiu a mensagem do fiscal (uma so)")
    elif derivada and estado == "falhou":
        # 04/12 (B3): falhou por outro motivo (agente em baixo): uma mensagem so, sem tarefa nova
        avisar("Fiscal: a tarefa %d (%s) falhou e ficou como falhada. Nao criei outra tarefa." % (id_, titulo[:120]))
        registar(evento="fiscal-fim-sem-cascata", id=id_, porque="agente falhou")
    elif origem == "relogio" and estado == "feita":
        # 18/09 (missao sistema-redondo): uma ronda que correu bem so fala quando
        # o agente termina com "ALERTA: ..." (o molde pedido-ronda.txt exige
        # ALERTA ou SEM NOVIDADE na ultima linha). E o mesmo alerta nunca sai
        # duas vezes em 24 h: quem le uma frase repetida de hora a hora deixa
        # de ler todas (foi a queixa do Instagram, 18/09).
        alerta = _alerta_da_ronda(resultado)
        if not alerta:
            registar(evento="aviso-calado", id=id_,
                     porque="ronda de relogio sem novidade")
        elif _alerta_repetido(alerta):
            registar(evento="aviso-calado", id=id_,
                     porque="alerta igual ao das ultimas 24h", alerta=alerta[:120])
        else:
            dep = prefixo_departamento([s.get("agente") for s in subs])
            quem_agente = ", ".join(sorted({s.get("agente") or "?" for s in subs})) or "?"
            if modo_substituto_ligado():
                avisar("[%s] %s: %s" % (dep, quem_agente, alerta[:500]))
            else:
                # 15/12 (portaria-danilo): o Danilo so fala com a Claude.ai; o alerta vai-lhe pelo e2e_log
                para_claude_ai("alerta-%d" % id_, "[%s] %s: %s" % (dep, quem_agente, alerta[:1500]), id_)
            registar(evento="avisou-alerta", id=id_, alerta=alerta[:120])
    elif pedido_autorizo:
        # o unico "preciso de ti" que sobra: dinheiro ou apagar (hermes-diretor-2026-11-20)
        quem_agente = ", ".join(sorted({s.get("agente") or "emerson" for s in subs}))
        avisar("Precisas de ti: o %s pede o teu autorizo (tarefa %d). %s" % (quem_agente, id_, pedido_autorizo[:300]))
        registar(evento="avisou-autorizo", id=id_, pedido=pedido_autorizo[:200])
    elif origem in ("danilo-telegram", "evento") or (estado == "falhou" and origem == "claude-ai"):
        dep = prefixo_departamento([s.get("agente") for s in subs])
        cabeca = "[%s] Tarefa %d (%s), pedida por %s: %s." % (dep, id_, tipo, quem, titulo)
        corpo_aviso = "Estado: %s. %d passo(s)." % (estado, len(subs))
        if origem == "danilo-telegram" or modo_substituto_ligado():
            avisar(cabeca + chr(10) + corpo_aviso + chr(10) + resultado[:600])
        else:
            # 15/12 (portaria-danilo): avisos automaticos e falhas de tarefas da Claude.ai voltam a ela, nao ao Danilo
            para_claude_ai("tarefa-%d" % id_, cabeca + chr(10) + corpo_aviso + chr(10) + resultado[:2000], id_)
    else:
        # pedido por outro agente ou pela Claude.ai e correu bem: quem pediu le no despacho; o Danilo nao e incomodado
        registar(evento="aviso-calado", id=id_, porque="pedida por %s, estado %s" % (quem, estado))

    # SOMBRA: o que o decisor do Bora teria dito sobre interromper o Danilo. So grava.
    _em_sombra(
        "hermes-porteiro",
        "Should this finished task interrupt the owner on his private Telegram right now?",
        {"origem": origem, "tipo": tipo, "estado": estado, "titulo": titulo[:200],
         "passos": len(subs), "resultado": (resultado or "")[:600]},
        {"true": "Interrupt him now: client or money is waiting, or the system is down",
         "false": "It can wait for the morning note"},
        str(id_))
    return estado


def ver():
    r = rest("despacho?select=id,origem,tipo,estado,titulo&order=id.desc&limit=15") or []
    for x in r:
        print("%-4s %-16s %-10s %-20s %s" % (x["id"], x["origem"], x["tipo"], x["estado"], x["titulo"][:50]))
    return 0


# O emerson-fila.sh corre com "timeout 900": uma corrida nunca passa dos 15 min.
# Se o processo morrer a meio -- tecto de tempo, contentor reiniciado, falta de
# memoria -- a tarefa fica em "executando" PARA SEMPRE, e o alimentador salta
# sempre esse agente porque ve trabalho por acabar. O agente ficava mudo e ninguem
# percebia porque. 20 minutos da folga aos 15 do tecto.
TECTO_PRESA_MIN = 20


def recuperar_presas():
    """Fecha tarefas que ficaram em executando porque o processo morreu."""
    import datetime
    limite = (datetime.datetime.utcnow()
              - datetime.timedelta(minutes=TECTO_PRESA_MIN)).strftime("%Y-%m-%dT%H:%M:%S")
    presas = rest("despacho?estado=eq.executando&para=neq.agente-segunda&iniciada_em=lt." + limite
                  + "&select=id,para,titulo") or []
    for t in presas:
        tocar(t["id"], dict(
            estado="falhou",
            resultado=("A corrida morreu a meio: passou dos %d minutos em execucao e o "
                       "processo ja nao existe. Nao se sabe o que chegou a fazer. "
                       "Fica marcada como falhada para o %s nao ficar bloqueado."
                       % (TECTO_PRESA_MIN, t.get("para") or "agente")),
            prova="recuperada pelo emerson.py; sem prova de trabalho feito",
            terminada_em="now()"))
        registar(evento="presa-recuperada", id=t["id"], para=t.get("para"),
                 titulo=t.get("titulo"))
    return len(presas)


def main():
    if "--ver" in sys.argv:
        return ver()
    n = recuperar_presas()
    if n:
        print("recuperei %d tarefa(s) presa(s)" % n)

    r = rest("despacho?estado=eq.aberta&para=neq.agente-segunda&select=*&order=prioridade.desc,created_at.asc&limit=1")  # 14/11 sistema-conteudo: as linhas para=agente-segunda sao do agente_segunda.py
    if not r:
        print("fila vazia")
        return 0

    # Ver as quotas ANTES de pegar. Se a cadeia estiver toda em baixo, a tarefa
    # fica onde esta e avisa-se UMA vez -- nao uma mensagem por agente.
    quantos, quais = motores_disponiveis()
    if quantos == 0:
        registar(evento="sem-motores", fila=r[0]["id"])
        marca = "/opt/data/rotinas/.sem-motores"
        ultimo = 0
        try:
            ultimo = os.path.getmtime(marca)
        except OSError:
            pass
        if time.time() - ultimo > 3600:      # no maximo um aviso por hora
            avisar("Todos os motores estao em baixo ou no tecto da quota. Deixei a tarefa "
                   "na fila e nao a comecei, para nao a gastar num erro. Volto a tentar "
                   "sozinho quando algum reabrir.")
            open(marca, "w").close()
        print("sem motores; deixei a tarefa na fila")
        return 0

    print(tratar(r[0]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
