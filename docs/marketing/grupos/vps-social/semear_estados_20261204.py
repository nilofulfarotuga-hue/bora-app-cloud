# Semente unica dos estados de publicacao (missao grupos-e-video-04-12).
# Medido hoje pelo Claude.ai (Jyosmi, 17:40-18:05, como pagina) + historico do proprio ficheiro.
import json, sys
sys.path.insert(0, "/opt/data/social")
import grupos_rotacao as r

HOJE = "2026-12-04"
NOTA = "Jyosmi como PAGINA, a mao pelo Claude.ai 04/12 17:40-18:05"
NO_AR = ["726513459379004", "5191320087614849", "224703320965646", "511781988466174", "354081722488155"]
PEND = ["juntospelaguarda", "2885937064791882", "1047861645822025", "571136993594904", "647114971982476"]
NAO_ENTRA = {"2251173101598649": "a pagina nao consegue entrar/escrever (04/12)",
             "206520377249946": "adesao da pagina pendente desde 10/11 (04/12)",
             "358514557969349": "adesao da pagina pendente desde 01/12 (04/12)",
             "empreg.guarda": "a pagina nao consegue entrar/escrever (04/12)",
             "167679536611497": "a pagina nao consegue entrar/escrever (04/12)"}

with r.trinco():
    e = r.carregar(r.ESTADO, {})
    reg = r.carregar(r.REGISTO, {"publicacoes": []})
    por_chave = {r.chave_fb(g.get("link")): g for g in e["grupos"]}
    if "empreg.guarda" not in por_chave:
        g = {"id": "emprego-guarda-empreg", "nome": "Emprego - Guarda", "link": "https://www.facebook.com/groups/empreg.guarda",
             "lista": "bora", "joined": False, "allows_posting": False, "last_published": None,
             "nota": "04/12: acrescentado pela missao grupos-e-video-04-12; a pagina nao consegue entrar/escrever."}
        e["grupos"].append(g); por_chave["empreg.guarda"] = g

    # 1) historico: o que o proprio ficheiro ja dizia
    for g in e["grupos"]:
        if g.get("publicacao"):
            continue
        if g.get("pagina_nao_publica"):
            est = r.PAGINA_NAO_ENTRA
        elif g.get("exige_aprovacao_admin") is True:
            est = r.PRECISA_APROVACAO
        elif g.get("exige_aprovacao_admin") is False and g.get("last_published"):
            est = r.VAI_DIRETO
        else:
            est = r.POR_MEDIR
        g["publicacao"] = {"estado": est, "origem": "historico", "medido_em": None,
                           "prova": "inferido de exige_aprovacao_admin/pagina_nao_publica antes de 04/12"}
        if str(g.get("last_published_status") or "").startswith("pendente") and g.get("last_published"):
            g["pendente_desde"] = str(g["last_published"])[:10]

    # 2) pendentes do registo de 03/12 (e de dias antes ainda sem desfecho)
    for p in reg.get("publicacoes", []):
        if p.get("estado") == "pendente" and p.get("data", "") >= "2026-11-27":
            for g in e["grupos"]:
                if r.gid(g) == p.get("grupo") or r.sem_acentos(g.get("nome","")).lower() == r.sem_acentos(p.get("grupo_nome") or "").lower():
                    if not g.get("pendente_desde") or g["pendente_desde"] < p["data"]:
                        g["pendente_desde"] = p["data"]; g["pendente_url"] = p.get("url")

    # 3) medido hoje
    def marca(k, est, prova, **extra):
        g = por_chave.get(k)
        if g is None:
            print("NAO ACHEI", k); return
        g["publicacao"] = {"estado": est, "origem": "medido", "medido_em": HOJE, "prova": prova}
        g.setdefault("historico_publicacao", []).append({"em": HOJE + "T18:05", "como": est, "nota": prova})
        g.update(extra)
    for k in NO_AR:
        marca(k, r.VAI_DIRETO, NOTA + ": ficou no ar na hora", last_published=HOJE,
              last_published_status="no_ar", allows_posting=True, joined=True, pagina_membro=True, pendente_desde=None)
    for k in PEND:
        marca(k, r.PRECISA_APROVACAO, NOTA + ": aprovacao de administrador pendente", last_published=HOJE,
              last_published_status="pendente", exige_aprovacao_admin=True, pendente_desde=HOJE)
    for k, m in NAO_ENTRA.items():
        marca(k, r.PAGINA_NAO_ENTRA, m)

    # 4) as 10 publicacoes de hoje entram no registo (contam para o dia)
    ja = {(p.get("data"), p.get("grupo")) for p in reg["publicacoes"]}
    for k, st in [(k, "feito") for k in NO_AR] + [(k, "pendente") for k in PEND]:
        g = por_chave[k]
        if (HOJE, r.gid(g)) not in ja:
            reg["publicacoes"].append({"data": HOJE, "hora": "17:50", "grupo": r.gid(g), "grupo_nome": g["nome"],
                                       "estado": st, "url": None, "peca": "jyosmi (arte aprovada)",
                                       "origem": g.get("origem") or "qr-grupo-" + r.gid(g), "via": "claude-ai-mao"})
    e.setdefault("tectos", {})["max_publicacoes_dia"] = 10
    e["tectos"]["_nota_2026_12_04"] = ("Tecto do dia passou de 5 para 10 (ordem do Danilo 04/12, 'forcar mais os grupos'). "
                                       "Um aviso do Facebook baixa-o para 5 (grupos_rotacao.py aviso).")
    r.gravar(r.ESTADO, e); r.gravar(r.REGISTO, reg)

from collections import Counter
print(Counter(r.estado_de(g) for g in e["grupos"] if r.da_lista_bora(g)))
print("pendentes:", [(g["nome"], g["pendente_desde"]) for g in e["grupos"] if g.get("pendente_desde")])
