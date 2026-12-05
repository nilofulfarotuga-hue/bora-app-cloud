#!/usr/bin/env python3
"""Gera C<n>-<slug>.sql e C<n>-<slug>.LISTA.md de um nicho da Loja Online a partir de um JSON escolhido.

Faz só as contas e o formato (modelo das caixas 132/135). A escolha dos produtos e os textos em PT-PT
vêm no JSON de entrada; este script não inventa nada nem lê a CJ.

Regras (caixa 90, missão loja-online-todos-nichos-2026-12-03):
  envio estimado (USD) = 4,27 + 0,01335 x peso_g + 0,70   (tabela CJPacket Ordinary I de 15/11, como nos nichos 1 a 4;
                                                          no armazém UE a mesma tabela como teto)
  custo (EUR) = (preço CJ USD + envio USD) x câmbio fixo + 3,00 EUR de direitos se sair de fora da UE
  preço = 2 x custo
  armazém UE: 3 a 8 dias úteis, sem direitos, ordem_manual 1, 2, ... (pelo listed) -> fica à frente
  China: 7 a 17 dias úteis
  destaque: o de maior listed entre os ligados de cada subcategoria

Uso: python3 -I gerar_nicho.py entrada.json pasta_saida
"""
import json
import re

REGRA_FOTOS = ("FOTOS (regra da Claude.ai de 04/12 10:10): foto com marca, logótipo de carro ou embalagens de marca ao fundo fica "
               "fora ou desligada com o motivo 'marca na foto'; também cadeados com o losango TSA/Travel Sentry e qualquer marca de "
               "certificação desenhada na foto (CE, TÜV, GS, FDA…), que não se pode provar (Claude.ai, 04/12 11:00). Daqui não se veem as fotos (a CJ dá 403): a Claude.ai vê as fotos "
               "dos ligados antes de aplicar e desliga os que tiverem marca.")
import sys
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path

PAISES_UE = {
    "AT": "Áustria", "BE": "Bélgica", "BG": "Bulgária", "HR": "Croácia", "CY": "Chipre", "CZ": "Chéquia",
    "DK": "Dinamarca", "EE": "Estónia", "FI": "Finlândia", "FR": "França", "DE": "Alemanha", "GR": "Grécia",
    "HU": "Hungria", "IE": "Irlanda", "IT": "Itália", "LV": "Letónia", "LT": "Lituânia", "LU": "Luxemburgo",
    "MT": "Malta", "NL": "Países Baixos", "PL": "Polónia", "PT": "Portugal", "RO": "Roménia", "SK": "Eslováquia",
    "SI": "Eslovénia", "ES": "Espanha", "SE": "Suécia",
}
ENVIO_BASE = Decimal("4.27")
ENVIO_G = Decimal("0.01335")
ENVIO_FOLGA = Decimal("0.70")
DIREITOS = Decimal("3.00")


def cents(x: Decimal) -> int:
    return int((x * 100).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def eur(c: int) -> str:
    s = f"{c / 100:,.2f}"
    return s.replace(",", " ").replace(".", ",").replace(" ", ".") + " €"


def usd(x: Decimal) -> str:
    return f"{x:.2f}".replace(".", ",") + " USD"


def q(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def calcular(p: dict, cambio: Decimal) -> dict:
    pais = p["pais"].upper()
    ue = pais in PAISES_UE
    if not ue and pais != "CN":
        raise SystemExit(f"{p['id']}: armazém {pais} não é UE nem China; tira-o ou escolhe outra variante")
    preco_usd = Decimal(str(p["preco_usd"]))
    peso = Decimal(str(p["peso_g"]))
    portes = p.get("portes")  # {"usd": 5.12, "metodo": "CJPacket Ordinary", "dias": "7-12"} da api_portes (PT), se houver
    if portes and portes.get("usd") is not None:
        envio = Decimal(str(portes["usd"]))
        envio_real = True
    else:
        envio = ENVIO_BASE + ENVIO_G * peso + ENVIO_FOLGA
        envio_real = False
    custo = (preco_usd + envio) * cambio + (Decimal(0) if ue else DIREITOS)
    c = cents(custo)
    pmin, pmax = (3, 8) if ue else (7, 17)
    if envio_real and portes.get("dias"):
        # prazo do método da CJ (dias de transporte) + até 2 dias de preparação; nunca abaixo da regra fixa
        partes = [int(x) for x in str(portes["dias"]).replace("–", "-").split("-") if x.strip().isdigit()]
        if partes:
            pmax = max(pmax, max(partes) + 2)
    r = dict(p)
    r.update(
        ue=ue, pais_nome=PAISES_UE.get(pais, "China"), envio_usd=envio.quantize(Decimal("0.01")),
        envio_real=envio_real, custo=c, preco=2 * c, pmin=pmin, pmax=pmax,
    )
    sufixo = (f" Envio do armazém do fornecedor na União Europeia ({r['pais_nome']}): {pmin} a {pmax} dias úteis." if ue
              else f" Envio do armazém do fornecedor (China): {pmin} a {pmax} dias úteis.")
    r["descricao_final"] = p["descricao"].rstrip() + sufixo
    return r


def main() -> None:
    entrada, saida = Path(sys.argv[1]), Path(sys.argv[2])
    d = json.loads(entrada.read_text(encoding="utf-8"))
    n, nicho = d["numero"], d["nicho"]
    cambio = Decimal(str(d["cambio"]))
    subs = sorted(d["subcategorias"], key=lambda s: s["ordem"])
    sub_slugs = [s["slug"] for s in subs]
    ids = [p["id"] for p in d["produtos"]]
    if len(ids) != len(set(ids)):
        raise SystemExit("ids repetidos")
    prods = [calcular(p, cambio) for p in d["produtos"]]
    # Juiz 04/12: marcas registadas que parecem nomes comuns e palavras que pedem prova ficam proibidas no texto.
    proibidas = re.compile(r"\b(velcro|lycra|tritan|neopreno?|neoprene|teflon|kevlar|gore-?tex|cordura|thermos|couro|prata|ouro|x-?ac?to)\b", re.I)
    for p in d["produtos"]:
        m = proibidas.search(p["titulo"] + " " + p["descricao"])
        if m:
            raise SystemExit(f"{p['id']}: palavra proibida no texto: {m.group(0)!r} (marca registada ou pede prova)")
    for p in prods:
        if p["sub"] not in sub_slugs:
            raise SystemExit(f"{p['id']}: subcategoria {p['sub']} não existe")
        if not p["imagens"]:
            raise SystemExit(f"{p['id']}: sem fotos")
        # Claude.ai 04/12 10:10: foto com marca, logótipo de carro ou embalagens de marca ao fundo -> fora ou desligado.
        if "marca na foto" in ((p.get("motivo_desligado") or "") + " " + (p.get("extra_lista") or "")).lower() and p["ativo"]:
            raise SystemExit(f"{p['id']}: marcado 'marca na foto' mas está ligado")

    # ordem: por subcategoria; UE à frente (ordem_manual 1..), depois listed desc
    por_sub = {s: [] for s in sub_slugs}
    for p in prods:
        por_sub[p["sub"]].append(p)
    for s, lst in por_sub.items():
        lst.sort(key=lambda p: (not p["ue"], -p["listed"]))
        k = 0
        for p in lst:
            p["ordem_manual"] = None
            if p["ue"]:
                k += 1
                p["ordem_manual"] = k
        ligados = [p for p in lst if p["ativo"]]
        top = max(ligados, key=lambda p: p["listed"]) if ligados else None
        for p in lst:
            p["destaque"] = p is top

    slug = nicho["slug"]
    nome_ficheiro = f"C{n}-{slug}"
    todos = [p for s in sub_slugs for p in por_sub[s]]
    precos = [p["preco"] for p in todos]
    n_ue = sum(p["ue"] for p in todos)
    n_real = sum(p["envio_real"] for p in todos)
    desligados = [p for p in todos if not p["ativo"]]
    # Ordem do Danilo (04/12 09:17, pela Claude.ai): cada nicho nasce PÚBLICO; só o C14 fica escondido sem nenhum ligado.
    publico = bool(d.get("publico", True))
    pub_sql = "true" if publico else "false"
    pub_txt = ("PÚBLICO (publico=true), por ordem do Danilo de 04/12 às 09:17: aparece na app; só os ligados se veem"
               if publico else "ESCONDIDO (publico=false): só o admin e a lista de permissão o veem")
    cert = [p for p in desligados if re.search(r"certific|declara|\bCE\b|1935|EN ?71|RoHS|CLP|1007/2011|composi|airbag", p["motivo_desligado"] or "", re.I)]
    resumo_lig = (f"{len(todos) - len(desligados)} ligados, {len(cert)} à espera de certificado ou documento"
                  + (f", {len(desligados) - len(cert)} desligados por outro motivo" if len(desligados) > len(cert) else ""))
    contagem = ", ".join(f"{s} {len(por_sub[s])}" for s in sub_slugs)

    linhas = []
    for p in todos:
        imgs = "array[" + ", ".join(q(u) for u in p["imagens"]) + "]::text[]"
        om = str(p["ordem_manual"]) if p["ordem_manual"] is not None else "null::integer"
        linhas.append(
            f"  ({q('cj:' + p['id'])}, {q(p['sku'])}, {q(p['sub'])}, {q(p['titulo'])}, {q(p['descricao_final'])}, "
            f"{imgs}, {p['custo']}, {p['preco']}, {p['pmin']}, {p['pmax']}, {'true' if p['destaque'] else 'false'}, "
            f"{p['listed']}, {om}, {'true' if p['ativo'] else 'false'})"
        )

    cab = "\n".join("-- " + l for l in d["cabecalho"])
    sql = f"""-- PROPOSTA (loja-online-todos-nichos-2026-12-03, C{n}): nicho \"{nicho['nome']}\" (slug {slug}, ordem {nicho['ordem']}).
-- Quem aplica: Claude.ai, só depois do Juiz e do Refinador. O nicho nasce {pub_txt}.
-- CÂMBIO FIXO PRUDENTE: 1 USD = {str(cambio).replace('.', ',')} EUR (ordem da Claude.ai de 03/12; não é o BCE).
-- PREÇO (regra aprovada, caixa 90): custo = (preço CJ da variante + portes para Portugal) x {str(cambio).replace('.', ',')} + 3,00 EUR de
-- direitos se sair da China; preço = 2 x custo. PORTES: {n_real} com os portes reais da API da CJ para PT (api_portes, a opção
-- mais barata do armazém escolhido); {len(todos) - n_real} ESTIMADOS como nos nichos 1 a 4 (CJPacket Ordinary I de 15/11:
-- 4,27 USD + 0,01335 USD/g + 0,70 USD de folga, pelo peso do produto).
-- {len(todos)} produtos da CJ ({contagem}); {resumo_lig}; {n_ue} de armazém na UE.
-- Preços de {eur(min(precos))} a {eur(max(precos))}. Ordem: UE à frente (ordem_manual), depois cj_listas (listed da CJ).
-- Não mexe em nenhum outro nicho, preço ou comissão. Dados lidos de public.cj_recolha (recolha da Claude.ai de 04/12).
{cab}
-- {REGRA_FOTOS}

-- 1) O nicho, {pub_txt}.
insert into public.loja_online_nichos (slug, nome, ordem, ativo, publico)
values ({q(slug)}, {q(nicho['nome'])}, {nicho['ordem']}, true, {pub_sql})
on conflict (slug) do nothing;

-- 2) As subcategorias.
insert into public.loja_online_subcategorias (nicho_id, slug, nome, ordem)
select n.id, v.slug, v.nome, v.ordem
from (values
{(',' + chr(10)).join(f"  ({q(s['slug'])}, {q(s['nome'])}, {s['ordem']})" for s in subs)}
) as v(slug, nome, ordem)
join public.loja_online_nichos n on n.slug = {q(slug)}
on conflict (nicho_id, slug) do nothing;

-- 3) Os produtos. cj_listas = listed da ficha da CJ (lojas que o vendem) = ordem por vendas enquanto não há vendas nossas.
insert into public.loja_online_produtos
  (shopify_product_id, shopify_variant_id, nicho_id, subcategoria_id, titulo, descricao, imagens,
   custo_fornecedor_cents, preco_bora_cents, prazo_min_dias, prazo_max_dias, destaque, cj_listas, ordem_manual, ativo)
select v.spid, v.sku, n.id, s.id, v.titulo, v.descricao, v.imagens, v.custo, v.preco, v.pmin, v.pmax, v.destaque, v.listas, v.ordem, v.ativo
from (values
{(',' + chr(10)).join(linhas)}
) as v(spid, sku, sub, titulo, descricao, imagens, custo, preco, pmin, pmax, destaque, listas, ordem, ativo)
join public.loja_online_nichos n on n.slug = {q(slug)}
join public.loja_online_subcategorias s on s.nicho_id = n.id and s.slug = v.sub
on conflict (shopify_product_id) do nothing;

-- Prova (depois de aplicar):
-- select s.slug, count(*), count(*) filter (where p.ativo) ligados, bool_and(p.preco_bora_cents = 2*p.custo_fornecedor_cents) as preco_2x, min(p.cj_listas)
--   from public.loja_online_produtos p join public.loja_online_subcategorias s on s.id = p.subcategoria_id
--   join public.loja_online_nichos n on n.id = p.nicho_id where n.slug = {q(slug)} group by 1 order by 1;
-- select slug, publico from public.loja_online_nichos where slug = {q(slug)};  -- tem de dar publico = {pub_sql}
"""
    if desligados:
        sql += "\n-- DESLIGADOS (ativo=false). Ligar cada um só quando a condição estiver cumprida e guardada:\n"
        motivos = {}
        for p in desligados:
            motivos.setdefault(p["motivo_desligado"] or "sem motivo", []).append(p)
        for m, lst in motivos.items():
            sql += f"-- {m}:\n-- update public.loja_online_produtos set ativo = true, atualizado_em = now()\n--  where shopify_product_id in ("
            sql += ", ".join(q("cj:" + p["id"]) for p in lst) + ");\n"
    (saida / f"{nome_ficheiro}.sql").write_text(sql, encoding="utf-8")

    # LISTA
    md = [f"# Loja Online — nicho {n} \"{nicho['nome']}\" (proposta C{n}, 04/12/2026)", ""]
    md.append(
        f"{'Público (publico=true, ordem do Danilo de 04/12)' if publico else 'Escondido (publico=false)'}. {len(todos)} produtos da CJ ("
        + ", ".join(f"{s['nome']} {len(por_sub[s['slug']])}" for s in subs)
        + f"). Preço = 2 x custo; custo = (preço CJ + envio estimado) x {str(cambio).replace('.', ',')} (câmbio fixo prudente) "
        f"+ 3 € de direitos quando sai da China. Portes para Portugal: {n_real} reais da API da CJ (api_portes); "
        f"{len(todos) - n_real} ESTIMADOS pela tabela dos nichos anteriores (CJPacket Ordinary I: 4,27 USD + 0,01335 USD/g + 0,70 USD), "
        f"porque a CJ não devolveu os portes desses. "
        f"Preços de {eur(min(precos))} a {eur(max(precos))}. {resumo_lig}. "
        f"{n_ue} vêm de armazém na UE."
    )
    md += ["", "Legenda: [UE] armazém na União Europeia (fica à frente na subcategoria); [DESTAQUE] o mais vendido da "
           "subcategoria entre os ligados; [DESLIGADO: motivo] entra com ativo=false.", ""]
    for intro in d.get("lista_intro", []):
        md.append(intro)
    if d.get("lista_intro"):
        md.append("")
    for s in subs:
        lst = por_sub[s["slug"]]
        md += [f"## {s['nome']} ({len(lst)} produtos, {sum(p['ativo'] for p in lst)} ligados)", ""]
        for p in lst:
            marcas = []
            if p["ue"]:
                marcas.append("[UE]")
            if p["destaque"]:
                marcas.append("[DESTAQUE]")
            if not p["ativo"]:
                marcas.append(f"[DESLIGADO: {p['motivo_desligado']}]")
            arm = f"armazém {p['pais_nome']}" + ((", " + f"{p['stock']:,}".replace(",", ".") + " em stock") if p.get("stock") is not None else "")
            extra = f" {p['extra_lista']}" if p.get("extra_lista") else ""
            if p["envio_real"]:
                env = f"portes CJ para PT {usd(p['envio_usd'])} ({p['portes'].get('metodo') or 'método ?'}, {p['portes'].get('dias') or '?'} dias)"
            else:
                env = f"envio estimado ~{usd(p['envio_usd'])}"
            md.append(
                f"- {p['titulo']} — {eur(p['preco'])} (custo {eur(p['custo'])}; CJ {usd(Decimal(str(p['preco_usd'])))} + "
                f"{env}; {p['peso_g']} g; listed {p['listed']}; {arm}; SKU {p['sku']}; cj:{p['id']})"
                f"{(' ' + ' '.join(marcas)) if marcas else ''}{extra}"
            )
        md.append("")
    md += ["## Contagem por subcategoria", ""]
    for s in subs:
        lst = por_sub[s["slug"]]
        md.append(f"- {s['slug']}: {len(lst)} produtos, {sum(p['ativo'] for p in lst)} ligados, {sum(p['ue'] for p in lst)} na UE")
    md.append(f"- TOTAL: {len(todos)} produtos, {len(todos) - len(desligados)} ligados, {n_ue} na UE")
    md.append("")
    for bloco in d.get("lista_fim", []):
        md.append(bloco)
    md += ["", f"**Fotos:** {REGRA_FOTOS}"]
    (saida / f"{nome_ficheiro}.LISTA.md").write_text("\n".join(md).rstrip() + "\n", encoding="utf-8")
    print(f"{nome_ficheiro}: {len(todos)} produtos ({contagem}); {resumo_lig}; publico={pub_sql}; UE {n_ue}; "
          f"preços {eur(min(precos))}..{eur(max(precos))}")


if __name__ == "__main__":
    main()
