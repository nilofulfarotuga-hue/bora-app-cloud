#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""grupos_rotacao.py -- quem publica a seguir, e o que aconteceu a cada grupo.

Escrito 2026-12-04, missao grupos-e-video-04-12 (Claude Code no PC).

PORQUE EXISTE
  A 03/12 e 04/12 a maquina dos grupos deixou 0 de 5 publicacoes no ar: escolhia
  grupos onde a publicacao fica presa a espera do administrador, e voltava a
  grupos que ja tinham uma nossa pendente. E o plano diario rebentava desde 02/12
  com KeyError 'id': 39 dos 93 grupos tinham sido acrescentados sem 'id'.

  Daqui em diante a escolha vive em codigo, nao em prosa da ordem:
    - cada grupo tem um ESTADO MEDIDO de publicacao (vai_direto, precisa_aprovacao,
      pagina_nao_entra, por_medir), escrito a partir de resultados reais;
    - a rotacao escolhe primeiro os vai_direto, salta grupos com publicacao nossa
      pendente, nunca repete o mesmo grupo no mesmo dia, respeita o tecto do dia
      e os 20 minutos;
    - um aviso do Facebook baixa o tecto sozinho.

USO (sempre dentro do contentor, em /opt/data/social)
  grupos_rotacao.py normalizar            da 'id' a quem nao tem (idempotente)
  grupos_rotacao.py proximo --feitas-hoje N [--ultima HH:MM] [--excluir id,id]
                                          diz em JSON o proximo grupo (ou porque nao ha)
  grupos_rotacao.py resultado --grupo ID --como no_ar|pendente|aprovada|recusada|pagina_nao_entra
                                          [--url URL] [--nota TEXTO]
  grupos_rotacao.py aviso "texto do Facebook"   trava o dia e baixa o tecto
  grupos_rotacao.py estado                 lista os grupos da lista bora por estado
  grupos_rotacao.py resumo [--data AAAA-MM-DD]   no ar / pendentes de um dia, por nome
  grupos_rotacao.py video [--seco]         le a chave video_comerciantes_aprovado e
                                          diz em que grupos o video sai
"""
import argparse
import fcntl
import json
import os
import re
import shutil
import sys
import unicodedata
import urllib.request
from contextlib import contextmanager
from datetime import date, datetime, timedelta

RAIZ = "/opt/data/social"
PASTA = os.path.join(RAIZ, "grupos")
ESTADO = os.path.join(RAIZ, "grupos-estado.json")
REGISTO = os.path.join(PASTA, "registo.json")
TRINCO = os.path.join(PASTA, ".rotacao.lock")

VAI_DIRETO = "vai_direto"
PRECISA_APROVACAO = "precisa_aprovacao"
PAGINA_NAO_ENTRA = "pagina_nao_entra"
POR_MEDIR = "por_medir"
ORDEM_ESTADO = {VAI_DIRETO: 0, POR_MEDIR: 1, PRECISA_APROVACAO: 2, PAGINA_NAO_ENTRA: 9}

TECTO_DIA = 10                 # ordem do Danilo 04/12: "forcar mais os grupos"
TECTO_DEPOIS_DE_AVISO = 5      # aviso/limite do Facebook: volta a baixar
MIN_MINUTOS = 20
# Uma pendente com mais de 14 dias sem desfecho ja nao trava o grupo: passa a
# "por conferir" (a ordem da manha abre as pendentes e grava aprovada/recusada).
# Sem isto, pendentes de outubro que o Facebook deixou cair bloqueavam para sempre.
PENDENTE_BLOQUEIA_DIAS = 14

VIDEO_CHAVE = "video_comerciantes_aprovado"
VIDEO_FICHEIRO = os.path.join(RAIZ, "videos", "Bora-video-comerciantes-v1-grupos.mp4")
VIDEO_TEXTO = ("Tem um restaurante ou loja na Guarda? O Bora monta a sua loja na app, "
               "sem custos para começar. Nós entregamos em casa do cliente. "
               "Fale connosco no WhatsApp 937 501 673 · boraguarda.com")
# Ordem do Claude.ai 04/12 18:3x, por esta ordem: primeiro os que vao direto, depois os
# de comercio/negocios. Outros vai_direto de comercio que aparecam entram no fim.
VIDEO_GRUPOS = ["726513459379004", "5191320087614849", "224703320965646", "511781988466174",
                "354081722488155", "2885937064791882", "748150195348160", "1047861645822025", "negociosguarda",
                "955217437404988", "1181832526368766", "1459131454310692"]
COMERCIO = re.compile(r"vend|negoc|comerc|olx|troca|publicidade|divulga|classificad", re.I)


# ------------------------------------------------------------------ utilidades
def sem_acentos(s):
    return "".join(c for c in unicodedata.normalize("NFKD", s or "")
                   if not unicodedata.combining(c))


def slugificar(nome):
    s = re.sub(r"[^a-z0-9]+", "-", sem_acentos(nome).lower()).strip("-")
    return s[:60] or "grupo"


def chave_fb(link):
    """O identificador do grupo no Facebook: numero ou nome curto do link."""
    m = re.search(r"/groups/([^/?#]+)", link or "")
    return m.group(1).lower() if m else ""


def gid(g):
    """O id do grupo. Nunca rebenta: 'id', senao 'slug', senao o nome."""
    return g.get("id") or g.get("slug") or slugificar(g.get("nome", ""))


def carregar(caminho, por_defeito):
    if not os.path.exists(caminho):
        return por_defeito
    with open(caminho, encoding="utf-8") as f:
        return json.load(f)


def gravar(caminho, dados):
    """Grava com copia de seguranca do dia e troca atomica (nunca meio ficheiro)."""
    copia = "%s.bak-%s" % (caminho, date.today().isoformat())
    if os.path.exists(caminho) and not os.path.exists(copia):
        shutil.copy2(caminho, copia)
    tmp = caminho + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(dados, f, ensure_ascii=False, indent=2)
    os.replace(tmp, caminho)


@contextmanager
def trinco():
    os.makedirs(PASTA, exist_ok=True)
    with open(TRINCO, "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(f, fcntl.LOCK_UN)


def hoje_lisboa():
    os.environ.setdefault("TZ", "Europe/Lisbon")
    return date.today()


def dias_desde(iso, hoje):
    if not iso:
        return 9999
    try:
        return (hoje - date.fromisoformat(str(iso)[:10])).days
    except ValueError:
        return 9999


def estado_de(g):
    return (g.get("publicacao") or {}).get("estado") or POR_MEDIR


def fora_so_guarda(g):
    try:
        from grupos_filtro_guarda import motivo_fora
        return motivo_fora(g.get("nome", ""), g.get("descricao", ""))
    except Exception as e:  # o filtro tem de existir; sem ele nao se publica
        return "filtro so-Guarda indisponivel: %s" % e


def da_lista_bora(g):
    """Grupos que o robo do Bora pode usar (regra so-Guarda de 15/11)."""
    if g.get("lista") not in (None, "bora"):
        return False
    if g.get("proibido") or g.get("excluido_so_guarda") or g.get("recusado"):
        return False
    if g.get("area_ok") is False:
        return False
    return True


def achar(estado, alvo):
    alvo = (alvo or "").lower()
    for g in estado.get("grupos", []):
        if alvo in (gid(g).lower(), chave_fb(g.get("link"))):
            return g
    return None


# ------------------------------------------------------------------ normalizar
def normalizar(estado, registo):
    """Da 'id' estavel a quem nao tem. Reaproveita o id ja usado no registo para
    o mesmo grupo (pelo nome), senao o slug, senao o nome. Nunca muda um id que
    ja existe (o registo e o e2e_log dependem dele)."""
    usados_reg = {}
    for p in registo.get("publicacoes", []):
        if p.get("grupo_nome") and p.get("grupo"):
            usados_reg.setdefault(sem_acentos(p["grupo_nome"]).lower(), p["grupo"])
    ocupados = {g["id"] for g in estado.get("grupos", []) if g.get("id")}
    novos = []
    for g in estado.get("grupos", []):
        if g.get("id"):
            continue
        cand = (usados_reg.get(sem_acentos(g.get("nome", "")).lower())
                or g.get("slug") or slugificar(g.get("nome", "")))
        base, n = cand, 2
        while cand in ocupados:
            cand = "%s-%d" % (base, n)
            n += 1
        g["id"] = cand
        ocupados.add(cand)
        novos.append((cand, g.get("nome")))
    return novos


# ------------------------------------------------------------------ rotacao
def publicados_hoje(registo, estado, hoje):
    ids = set()
    for p in registo.get("publicacoes", []):
        if p.get("data") == hoje.isoformat() and p.get("estado") in ("feito", "no_ar", "pendente"):
            ids.add(p.get("grupo"))
    for g in estado.get("grupos", []):
        if str(g.get("last_published") or "")[:10] == hoje.isoformat():
            ids.add(gid(g))
    return ids


def tecto_de_hoje(estado, hoje):
    t = estado.get("tectos", {})
    tecto = int(t.get("max_publicacoes_dia", TECTO_DIA))
    if os.path.exists(os.path.join(PASTA, "PARAGEM-%s" % hoje.isoformat())):
        return 0, "PARAGEM de hoje: o Facebook deu sinal, nao se publica mais hoje"
    return tecto, None


def candidatos(estado, registo, hoje, excluir=(), so=None, min_dias=None):
    if min_dias is None:
        min_dias = int(estado.get("tectos", {}).get("max_publicacoes_por_grupo_por_dias", 7))
    ja_hoje = publicados_hoje(registo, estado, hoje)
    bons, fora = [], []
    for g in estado.get("grupos", []):
        i = gid(g)
        if so is not None and not so(g):
            continue
        if not da_lista_bora(g):
            continue
        e = estado_de(g)
        motivo = None
        if i in excluir:
            motivo = "excluido nesta corrida"
        elif e == PAGINA_NAO_ENTRA:
            motivo = "a pagina nao entra/escreve"
        elif g.get("pendente_desde") and dias_desde(g["pendente_desde"], hoje) <= PENDENTE_BLOQUEIA_DIAS:
            motivo = "ja tem publicacao nossa pendente desde %s" % g["pendente_desde"]
        elif i in ja_hoje:
            motivo = "ja recebeu publicacao hoje"
        elif e != VAI_DIRETO and not (g.get("joined") and g.get("allows_posting")):
            motivo = "sem entrada/caixa de publicar confirmada"
        elif dias_desde(g.get("last_published"), hoje) < min_dias:
            motivo = "publicado ha %d dias (regra: %d)" % (
                dias_desde(g.get("last_published"), hoje), min_dias)
        else:
            f = fora_so_guarda(g)
            if f:
                motivo = f
        if motivo:
            fora.append((g.get("nome"), e, motivo))
        else:
            bons.append(g)
    bons.sort(key=lambda g: (ORDEM_ESTADO.get(estado_de(g), 5),
                             -dias_desde(g.get("last_published"), hoje),
                             -(g.get("membros") or 0)))
    return bons, fora


def _carregar_env_supabase():
    """O endereco e a chave publica do Supabase (a mesma que vai na app). Quem
    corre pelo cron ja os tem no ambiente; quem corre a mao nao -- le-se so estas
    duas linhas do .env, sem imprimir nada."""
    if os.environ.get("SUPABASE_URL") and os.environ.get("SUPABASE_ANON_KEY"):
        return
    try:
        with open("/opt/data/.env", encoding="utf-8") as f:
            for linha in f:
                k, _, v = linha.strip().partition("=")
                if k in ("SUPABASE_URL", "SUPABASE_ANON_KEY") and not os.environ.get(k):
                    os.environ[k] = v.strip().strip('"').strip("'")
    except OSError:
        pass


def ler_chave_video():
    """'sim' / 'nao' / None (chave ausente ou sem resposta = nao publica)."""
    try:
        _carregar_env_supabase()
        import lojas_permitidas as lp
        url, chave = lp._env()
        req = urllib.request.Request(
            "%s/rest/v1/rpc/get_setting" % url, method="POST",
            data=json.dumps({"p_key": VIDEO_CHAVE}).encode(),
            headers={"apikey": chave, "Authorization": "Bearer " + chave,
                     "Content-Type": "application/json"})
        v = json.load(urllib.request.urlopen(req, timeout=20))
    except Exception as e:
        return None, "sem resposta: %s" % str(e)[:120]
    if v is None:
        return None, "chave ausente"
    return str(v).strip().lower(), "lida"


def e_grupo_do_video(g):
    if not da_lista_bora(g) or fora_so_guarda(g):
        return False
    return (estado_de(g) == VAI_DIRETO and COMERCIO.search(sem_acentos(g.get("nome", ""))) is not None) \
        or chave_fb(g.get("link")) in VIDEO_GRUPOS


def ordem_video(g):
    k = chave_fb(g.get("link"))
    if k in VIDEO_GRUPOS:
        return (0 if estado_de(g) == VAI_DIRETO else 1, VIDEO_GRUPOS.index(k))
    return (0 if estado_de(g) == VAI_DIRETO else 1, 99)


def cmd_proximo(a, estado, registo, hoje):
    tecto, travado = tecto_de_hoje(estado, hoje)
    feitas = max(a.feitas_hoje, sum(1 for p in registo.get("publicacoes", [])
                                    if p.get("data") == hoje.isoformat()
                                    and p.get("estado") in ("feito", "no_ar", "pendente")))
    r = {"data": hoje.isoformat(), "tecto": tecto, "feitas_hoje": feitas}
    if travado:
        r.update(publicar=False, motivo=travado)
        return r
    if feitas >= tecto:
        r.update(publicar=False, motivo="tecto de %d atingido" % tecto)
        return r
    if a.ultima:
        try:
            h, m = map(int, a.ultima.split(":"))
            agora = datetime.now()
            passou = (agora - agora.replace(hour=h, minute=m, second=0, microsecond=0)).total_seconds() / 60
            if 0 <= passou < MIN_MINUTOS:
                r.update(publicar=False, esperar_minutos=int(MIN_MINUTOS - passou) + 1,
                         motivo="faltam minutos para os 20 entre publicacoes")
                return r
        except ValueError:
            pass
    excluir = set(x for x in (a.excluir or "").split(",") if x)

    video, como_lida = ler_chave_video()
    r["video_comerciantes"] = {"chave": video, "leitura": como_lida}
    g = None
    if video == "sim":
        ja_video = {gid(x) for x in estado.get("grupos", []) if x.get("video_comerciantes_em")}
        # Ordem do Claude.ai 04/12 18:3x: o video vai a estes grupos ja, sem a regra
        # semanal (fica: nunca no mesmo dia, nunca com pendente nossa, so onde a pagina entra).
        vs, _ = candidatos(estado, registo, hoje, excluir | ja_video, so=e_grupo_do_video, min_dias=1)
        vs.sort(key=ordem_video)
        if vs:
            g = vs[0]
            r["peca"] = {"tipo": "video", "ficheiro": VIDEO_FICHEIRO, "texto": VIDEO_TEXTO}
    if g is None:
        bons, fora = candidatos(estado, registo, hoje, excluir)
        if not bons:
            r.update(publicar=False, motivo="nenhum grupo elegivel agora",
                     fora=[{"nome": n, "estado": e, "motivo": m} for n, e, m in fora])
            return r
        g = bons[0]
        r["peca"] = {"tipo": "foto", "nota": "foto real + texto no tom de VOZ-HUMANA.md "
                     "(ou a peca que a ordem mandar)"}
    r.update(publicar=True, grupo={
        "id": gid(g), "nome": g.get("nome"), "link": g.get("link"),
        "estado": estado_de(g), "membros": g.get("membros"),
        "origem": g.get("origem") or "qr-grupo-" + gid(g),
        "last_published": g.get("last_published")})
    return r


# ------------------------------------------------------------------ resultado
def cmd_resultado(a, estado, registo, hoje):
    g = achar(estado, a.grupo)
    if g is None:
        raise SystemExit("ERRO: grupo %s nao existe no grupos-estado.json" % a.grupo)
    i, agora = gid(g), datetime.now().strftime("%Y-%m-%dT%H:%M")
    pub = g.setdefault("publicacao", {})
    hist = g.setdefault("historico_publicacao", [])
    hist.append({"em": agora, "como": a.como, "url": a.url, "nota": a.nota})
    del hist[:-20]

    if a.como == "no_ar":
        pub.update(estado=VAI_DIRETO, medido_em=hoje.isoformat(), origem="medido",
                   prova=a.url or a.nota)
        g.update(last_published=hoje.isoformat(), last_published_status="no_ar",
                 allows_posting=True, joined=True, pendente_desde=None)
        if a.url:
            g["last_published_url"] = a.url
    elif a.como == "pendente":
        pub.update(estado=PRECISA_APROVACAO, medido_em=hoje.isoformat(), origem="medido",
                   prova=a.url or a.nota)
        g.update(last_published=hoje.isoformat(), last_published_status="pendente",
                 exige_aprovacao_admin=True, pendente_desde=hoje.isoformat(),
                 pendente_url=a.url)
    elif a.como == "aprovada":   # a pendente passou a visivel: grupo continua a exigir aprovacao
        g.update(pendente_desde=None, last_published_status="aprovada_admin")
        if a.url:
            g["last_published_url"] = a.url
    elif a.como == "recusada":
        g.update(pendente_desde=None, last_published_status="recusada_admin")
        n = sum(1 for h in hist if h["como"] == "recusada")
        if n >= 2:   # duas recusas: deixa de valer a pena
            g["allows_posting"] = False
    elif a.como == "pagina_nao_entra":
        pub.update(estado=PAGINA_NAO_ENTRA, medido_em=hoje.isoformat(), origem="medido",
                   prova=a.nota or a.url)
    if a.video and a.como in ("no_ar", "pendente"):
        g["video_comerciantes_em"] = hoje.isoformat()

    if a.como in ("no_ar", "pendente"):
        registo.setdefault("publicacoes", []).append({
            "data": hoje.isoformat(), "hora": datetime.now().strftime("%H:%M"), "grupo": i,
            "grupo_nome": g.get("nome"), "estado": "feito" if a.como == "no_ar" else "pendente",
            "url": a.url, "peca": "video-comerciantes" if a.video else a.nota,
            "origem": g.get("origem") or "qr-grupo-" + i, "via": "grupos_rotacao"})
    return {"grupo": i, "nome": g.get("nome"), "como": a.como, "estado_agora": estado_de(g),
            "pendente_desde": g.get("pendente_desde")}


def cmd_aviso(a, estado, hoje):
    with open(os.path.join(PASTA, "PARAGEM-%s" % hoje.isoformat()), "w", encoding="utf-8") as f:
        f.write(a.texto.strip() + "\n")
    t = estado.setdefault("tectos", {})
    antes = t.get("max_publicacoes_dia", TECTO_DIA)
    t["max_publicacoes_dia"] = min(int(antes), TECTO_DEPOIS_DE_AVISO)
    estado.setdefault("avisos_facebook", []).append(
        {"em": datetime.now().strftime("%Y-%m-%dT%H:%M"), "texto": a.texto.strip(),
         "tecto_antes": antes, "tecto_depois": t["max_publicacoes_dia"]})
    return {"paragem": hoje.isoformat(), "tecto_antes": antes, "tecto_depois": t["max_publicacoes_dia"]}


def cmd_resumo(estado, registo, dia):
    no_ar, pend = [], []
    for p in registo.get("publicacoes", []):
        if p.get("data") != dia:
            continue
        if p.get("estado") in ("feito", "no_ar"):
            no_ar.append(p.get("grupo_nome") or p.get("grupo"))
        elif p.get("estado") == "pendente":
            pend.append(p.get("grupo_nome") or p.get("grupo"))
    ainda = [g.get("nome") for g in estado.get("grupos", [])
             if g.get("pendente_desde") and g["pendente_desde"] < dia]
    return {"data": dia, "no_ar": no_ar, "pendentes": pend, "pendentes_de_dias_antes": ainda}


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("normalizar")
    p = sub.add_parser("proximo")
    p.add_argument("--feitas-hoje", type=int, default=0)
    p.add_argument("--ultima", default=None)
    p.add_argument("--excluir", default="")
    p.add_argument("--data", default=None)
    p = sub.add_parser("resultado")
    p.add_argument("--grupo", required=True)
    p.add_argument("--como", required=True,
                   choices=["no_ar", "pendente", "aprovada", "recusada", "pagina_nao_entra"])
    p.add_argument("--url", default=None)
    p.add_argument("--nota", default=None)
    p.add_argument("--video", action="store_true")
    p.add_argument("--data", default=None)
    p = sub.add_parser("aviso")
    p.add_argument("texto")
    sub.add_parser("estado")
    p = sub.add_parser("resumo")
    p.add_argument("--data", default=None)
    p = sub.add_parser("video")
    p.add_argument("--seco", action="store_true")
    p.add_argument("--data", default=None)
    a = ap.parse_args()

    hoje = hoje_lisboa()
    if getattr(a, "data", None):
        hoje = date.fromisoformat(a.data)

    with trinco():
        estado = carregar(ESTADO, {})
        registo = carregar(REGISTO, {"publicacoes": []})
        if not estado:
            raise SystemExit("ERRO: falta %s" % ESTADO)
        mudou_estado = mudou_registo = False
        if a.cmd == "normalizar":
            novos = normalizar(estado, registo)
            mudou_estado = bool(novos)
            out = {"ids_novos": len(novos), "grupos": novos}
        elif a.cmd == "proximo":
            out = cmd_proximo(a, estado, registo, hoje)
        elif a.cmd == "resultado":
            out = cmd_resultado(a, estado, registo, hoje)
            mudou_estado = mudou_registo = True
        elif a.cmd == "aviso":
            out = cmd_aviso(a, estado, hoje)
            mudou_estado = True
        elif a.cmd == "estado":
            out = {}
            for g in estado.get("grupos", []):
                if da_lista_bora(g):
                    out.setdefault(estado_de(g), []).append(
                        "%s [%s]%s" % (g.get("nome"), gid(g),
                                       " PENDENTE desde %s" % g["pendente_desde"] if g.get("pendente_desde") else ""))
        elif a.cmd == "resumo":
            out = cmd_resumo(estado, registo, a.data or hoje.isoformat())
        elif a.cmd == "video":
            v, como = ler_chave_video()
            ja_video = {gid(x) for x in estado.get("grupos", []) if x.get("video_comerciantes_em")}
            vs, fora = candidatos(estado, registo, hoje, ja_video, so=e_grupo_do_video, min_dias=1)
            vs.sort(key=ordem_video)
            todos = sorted([g for g in estado.get("grupos", []) if e_grupo_do_video(g)], key=ordem_video)
            out = {"chave": v, "leitura": como, "publica_video": v == "sim",
                   "ficheiro": VIDEO_FICHEIRO, "existe_ficheiro": os.path.exists(VIDEO_FICHEIRO),
                   "texto": VIDEO_TEXTO,
                   "ordem_dos_grupos": ["%s [%s]" % (g.get("nome"), estado_de(g)) for g in todos],
                   "elegiveis_hoje": ["%s [%s]" % (g.get("nome"), estado_de(g)) for g in vs],
                   "fora_hoje": [{"nome": n, "motivo": m} for n, e, m in fora]}
        if mudou_estado:
            estado["_ultima_actualizacao"] = datetime.now().strftime("%Y-%m-%dT%H:%M") + " grupos_rotacao"
            gravar(ESTADO, estado)
        if mudou_registo:
            gravar(REGISTO, registo)
    print(json.dumps(out, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
