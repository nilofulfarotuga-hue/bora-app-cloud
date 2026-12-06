#!/usr/bin/env python3
"""Fase B: SQL de leitura para tirar da api_ficha os dados mecânicos e provar que a entrada não os copiou mal.

Uso:
  python3 -I fase_b.py fichas <slug> [de] [quantos]  -> SQL (SELECT) com o resumo das fichas do nicho (por lotes), para escolher a variante
  python3 -I fase_b.py mecanico <slug> <pid>=<i> ... -> SQL (SELECT) com os campos mecânicos da variante i (0 = 1.ª) de cada pid
  python3 -I fase_b.py verificar <entrada.json>      -> SQL (SELECT) que devolve as linhas da entrada que NÃO batem com a api_ficha
  python3 -I fase_b.py portes_sql <slug>            -> SQL (SELECT): {pid: {vid, de, usd, metodo, dias}} com o método mais barato que
                                                      chega em 20 dias ou menos (ordem da Claude.ai, 04/12 09:33) + md5 + vids sem opção
  python3 -I fase_b.py portes_md5 <portes.json>      -> o mesmo md5, calculado do ficheiro (tem de ser igual ao do SQL)
  python3 -I fase_b.py portes <entrada.json> <portes.json>  -> põe pais/portes na entrada (portes.json = {pid: {vid, de, usd, metodo, dias}})

Campos mecânicos (nunca escritos à mão): id, vid, sku, preco_usd, peso_g, listed, imagens
(imagens = foto da variante + fotos da ficha, sem repetidas, no máximo 6). Tudo o que estes SQL fazem é SELECT.
"""
import json
import sys
from decimal import Decimal
from hashlib import md5
from pathlib import Path

FICHA = """(select distinct on (e->>'pid') e from public.cj_recolha r, jsonb_array_elements(r.dados) e
   where r.tipo = 'api_ficha' and r.slug = {slug} order by e->>'pid', r.criado_em desc)"""

IMAGENS = """(select jsonb_agg(u order by o) from (
     select u, min(o) o from (select va->>'img' u, 0::bigint o
                              union all select x, o from jsonb_array_elements_text(e->'imgs') with ordinality t(x, o)) a
     where coalesce(u, '') <> '' group by u order by min(o) limit 6) b)"""

MEC = """select escolha.pid id, va->>'vid' vid, va->>'sku' sku, trim_scale((va->>'preco_usd')::numeric) preco_usd,
       trim_scale((va->>'peso_g')::numeric) peso_g, (e->>'listados')::int listed, {imagens} imagens
from escolha join {ficha} f on f.e->>'pid' = escolha.pid, lateral (select f.e->'variantes'->escolha.i va) v"""


def q(s: str) -> str:
    return "'" + str(s).replace("'", "''") + "'"


def num(x) -> str:
    return format(Decimal(str(x)).normalize(), "f")


def assinatura(p: dict) -> str:
    partes = [p["id"], p["vid"], p["sku"], num(p["preco_usd"]), num(p["peso_g"]), str(int(p["listed"])), ",".join(p["imagens"])]
    return md5("|".join(partes).encode()).hexdigest()


def cmd_fichas(slug: str, de: int = 0, quantos: int = 20) -> None:
    print(f"""select jsonb_build_object('pid', e->>'pid', 'nome', e->>'nome', 'listed', (e->>'listados')::int,
  'material', e->>'material', 'categoria', e->>'categoria',
  'texto', left(regexp_replace(regexp_replace(e->>'descricao', '<[^>]*>', ' ', 'g'), '(&nbsp;|\\s)+', ' ', 'g'), 700),
  'variantes', (select jsonb_agg(jsonb_build_array(o - 1, va->>'chave', trim_scale((va->>'preco_usd')::numeric),
                 trim_scale((va->>'peso_g')::numeric)) order by o) from jsonb_array_elements(e->'variantes') with ordinality t(va, o))) j
from {FICHA.format(slug=q(slug))} f order by e->>'pid' offset {int(de)} limit {int(quantos)};""")


def cmd_mecanico(slug: str, pares: list[str]) -> None:
    vals = ", ".join(f"({q(pid)}, {int(i)})" for pid, i in (x.split("=") for x in pares))
    sel = MEC.format(imagens=IMAGENS, ficha=FICHA.format(slug=q(slug)))
    print(f"with escolha(pid, i) as (values {vals})\nselect jsonb_agg(to_jsonb(m) order by m.id) from ({sel}) m;")


def cmd_verificar(entrada: str) -> None:
    d = json.loads(Path(entrada).read_text(encoding="utf-8"))
    slug = d["nicho"]["slug"]
    vals = ", ".join(f"({q(p['id'])}, {q(p['vid'])}, {q(assinatura(p))})" for p in d["produtos"])
    sel = MEC.format(imagens=IMAGENS, ficha=FICHA.format(slug=q(slug)))
    sel = sel.replace("from escolha join", "from escolha_vid escolha join").replace(
        "lateral (select f.e->'variantes'->escolha.i va) v",
        "lateral (select x va from jsonb_array_elements(f.e->'variantes') x where x->>'vid' = escolha.vid) v")
    print(f"""with entrada(pid, vid, ass) as (values {vals}),
escolha_vid as (select pid, vid from entrada),
m as ({sel})
select count(*) total,
       count(*) filter (where md5(concat_ws('|', m.id, m.vid, m.sku, m.preco_usd::text, m.peso_g::text, m.listed::text,
         (select string_agg(u, ',' order by o) from jsonb_array_elements_text(m.imagens) with ordinality t(u, o)))) = entrada.ass) iguais,
       array_agg(entrada.pid) filter (where m.id is null or md5(concat_ws('|', m.id, m.vid, m.sku, m.preco_usd::text, m.peso_g::text,
         m.listed::text, (select string_agg(u, ',' order by o) from jsonb_array_elements_text(m.imagens) with ordinality t(u, o)))) <> entrada.ass) diferentes
from entrada left join m on m.id = entrada.pid and m.vid = entrada.vid;""")


def cmd_portes_sql(slug: str) -> None:
    print(f"""with pf as (select distinct on (x->>'vid') x->>'vid' vid, x->>'de' de, x->'opcoes' op
            from public.cj_recolha r, jsonb_array_elements(r.dados) x
            where r.tipo = 'api_portes' and r.slug = {q(slug)} order by x->>'vid', r.criado_em desc),
v as (select f.e->>'pid' pid, va->>'vid' vid from {FICHA.format(slug=q(slug))} f, jsonb_array_elements(f.e->'variantes') va),
op as (select pf.vid, pf.de, o->>0 metodo, trim_scale((o->>1)::numeric) usd, o->>2 dias,
              (select max(x::int) from regexp_split_to_table(o->>2, '[^0-9]+') x where x <> '') dmax
       from pf, jsonb_array_elements(pf.op) o),
best as (select distinct on (vid) * from op where dmax <= 20 order by vid, usd, metodo),
j as (select v.pid, b.* from best b join v on v.vid = b.vid)
select (select jsonb_object_agg(pid, jsonb_build_object('vid', vid, 'de', de, 'usd', usd, 'metodo', metodo, 'dias', dias)) from j) portes,
       (select md5(string_agg(concat_ws('|', pid, vid, de, usd::text, metodo, dias), chr(10) order by pid collate "C")) from j) md5,
       (select count(*) from pf) vids_com_portes, (select count(*) from j) com_opcao_20d,
       (select array_agg(vid) from pf where vid not in (select vid from best)) sem_opcao_20d;""")


def cmd_portes_md5(portes: str) -> None:
    pt = json.loads(Path(portes).read_text(encoding="utf-8"))
    linhas = ["|".join([pid, r["vid"], r["de"], num(r["usd"]), r["metodo"], r["dias"]]) for pid, r in sorted(pt.items())]
    print(md5("\n".join(linhas).encode()).hexdigest(), len(pt))


def cmd_portes(entrada: str, portes: str) -> None:
    d = json.loads(Path(entrada).read_text(encoding="utf-8"))
    pt = json.loads(Path(portes).read_text(encoding="utf-8"))
    reais = outra_var = sem = 0
    for p in d["produtos"]:
        r = pt.get(p["id"])
        if not r or r.get("usd") is None:
            p["portes"] = None
            sem += 1
            continue
        if r.get("vid") and r["vid"] != p["vid"]:
            p["portes"] = None  # portes de outra variante: fica a estimativa
            outra_var += 1
            continue
        p["pais"] = r.get("de") or p["pais"]
        p["portes"] = {"usd": r["usd"], "metodo": r.get("metodo"), "dias": r.get("dias")}
        reais += 1
    cab = [l for l in d.get("cabecalho", []) if not l.startswith(("PORTES:", "ARMAZÉM:"))]
    cab += [f"PORTES: {reais} com os portes reais da CJ para PT (api_portes: o método mais barato que chega em 20 dias ou menos, "
            f"ordem da Claude.ai de 04/12 09:33); {outra_var + sem} estimados (variante que não é a 1.ª ou sem portes)",
            "ARMAZÉM: a ficha da CJ não traz stock por país; a api_portes calcula sempre a sair da China, por isso todos contam "
            "como China (3 € de direitos, 7 a 17 dias; 7 a 18 quando o método da CJ leva até 16 dias)"]
    d["cabecalho"] = cab
    Path(entrada).write_text(json.dumps(d, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"portes reais {reais}; de outra variante (fica estimativa) {outra_var}; sem portes {sem}")


if __name__ == "__main__":
    a = sys.argv[1:]
    {"fichas": lambda: cmd_fichas(*a[1:4]), "mecanico": lambda: cmd_mecanico(a[1], a[2:]),
     "verificar": lambda: cmd_verificar(a[1]), "portes_sql": lambda: cmd_portes_sql(a[1]),
     "portes_md5": lambda: cmd_portes_md5(a[1]), "portes": lambda: cmd_portes(a[1], a[2])}[a[0]]()
