#!/usr/bin/env python3
"""B33 · contas feitas à mão, SEM a base de dados (outra implementação, para conferir o SQL).

Corre:  python3 docs/propostas/nota-90-2026-12-05/b33/contas_a_mao.py
Escreve 01_dados_prova.sql (os mesmos produtos de teste) e imprime, linha a linha, o preço que a
app mostra, o total de cada loja, os pares a menos de 2 km, a recomendação e a poupança.
Estes números estão copiados para DINHEIRO.md e são afirmados em prova_b33.sql.
"""
import math
import os

AQUI = os.path.dirname(os.path.abspath(__file__))
TAXA = 150      # cêntimos por loja a mais na mesma volta
MAX_KM = 2.0

# Coordenadas REAIS das lojas em produção (restaurants.lat/lng lidos a 06/12/2026).
LOJAS = [
    ("continente-guarda", "Continente", 40.546172, -7.265104),
    ("pingodoce-guarda", "Pingo Doce", 40.550762, -7.247019),
    ("auchan-guarda", "Auchan", 40.540592, -7.266362),
    ("mercadona-guarda", "Mercadona", 40.5521191, -7.2466606),
]
C, P, A, M = (l[0] for l in LOJAS)

# A lista de 15 produtos de teste (como o cliente a escreve) e as unidades.
LISTA = [
    ("leite meio gordo 1l", 6), ("ovos 12 un", 1), ("arroz agulha 1kg", 2), ("esparguete 500g", 2),
    ("azeite virgem extra 750ml", 1), ("açúcar 1kg", 1), ("pão de forma", 1), ("manteiga 250g", 1),
    ("iogurte natural 4x120g", 1), ("bananas", 1), ("café moído 250g", 1),
    ("papel higiénico 12 rolos", 1), ("detergente roupa", 1), ("atum", 3), ("água 1,5l", 6),
]

# Produtos de teste: (id, loja, nome, categoria, preço, extra). extra pode ter
# promo=(desconto, ativa?), indisponivel, opcoes (tem grupo de opções).
# Os que só existem para enganar a pesquisa estão marcados com "# isca".
PRODUTOS = [
    ("c-leite-1l", C, "Leite UHT Meio Gordo Continente (emb. 1 lt)", "laticinios", "0.86", {}),
    ("c-leite-200", C, "Leite UHT Meio Gordo Continente (emb. 200 ml)", "laticinios", "0.30", {}),  # isca: tamanho errado
    ("c-leite-opc", C, "Leite Meio Gordo Especial (emb. 1 lt)", "laticinios", "0.50", {"opcoes": True}),  # isca: tem opções
    ("p-leite-1l", P, "Leite UHT Meio Gordo Pingo Doce 1L", "laticinios", "0.90", {"promo": ("0.70", True)}),
    ("a-leite-1l", A, "LEITE AUCHAN UHT MEIO GORDO 1L", "laticinios", "0.89", {}),
    ("m-leite-1l", M, "Leite Meio Gordo Hacendado 1 l", "laticinios", "0.79", {}),
    ("c-ovos", C, "Ovos Classe M (emb. 12 un)", "ovos", "2.49", {}),
    ("p-ovos", P, "Ovos Classe M Pingo Doce 12 un", "ovos", "2.39", {}),
    ("a-ovos", A, "OVOS CLASSE M AUCHAN 12 UN", "ovos", "2.59", {}),
    ("m-ovos", M, "Ovos Frescos M 12 unidades", "ovos", "2.29", {}),
    ("c-arroz", C, "Arroz Agulha Continente (emb. 1 kg)", "mercearia", "1.29", {}),
    ("p-arroz", P, "Arroz Agulha Pingo Doce 1kg", "mercearia", "1.35", {}),
    ("a-arroz", A, "ARROZ AGULHA AUCHAN 1KG", "mercearia", "1.19", {"promo": ("0.50", False)}),  # promoção acabada
    ("m-arroz", M, "Arroz Agulha Hacendado 1 kg", "mercearia", "1.25", {}),
    ("c-espar", C, "Massa Esparguete Continente (emb. 500 g)", "mercearia", "0.69", {}),
    ("p-espar", P, "Esparguete Pingo Doce 500g", "mercearia", "0.75", {}),
    ("a-espar", A, "MASSA ESPARGUETE AUCHAN 500G", "mercearia", "0.59", {}),
    ("a-espar-1kg", A, "MASSA ESPARGUETE AUCHAN 1KG", "mercearia", "0.99", {}),  # isca: tamanho errado
    ("m-espar", M, "Esparguete Hacendado 500 g", "mercearia", "0.65", {}),
    ("c-azeite", C, "Azeite Virgem Extra Gallo (emb. 750 ml)", "mercearia", "6.99", {}),
    ("p-azeite", P, "Azeite Virgem Extra Pingo Doce 750ml", "mercearia", "7.49", {}),
    ("a-azeite", A, "AZEITE VIRGEM EXTRA AUCHAN 750ML", "mercearia", "6.79", {}),
    ("a-azeite-esg", A, "AZEITE VIRGEM EXTRA OLIVEIRA 750ML", "mercearia", "5.99", {"indisponivel": True}),  # isca
    ("c-acucar", C, "Açúcar Branco Continente (emb. 1 kg)", "mercearia", "1.09", {}),
    ("p-acucar", P, "Açúcar Branco Pingo Doce 1kg", "mercearia", "0.99", {}),
    ("a-acucar", A, "AÇÚCAR BRANCO AUCHAN 1KG", "mercearia", "1.15", {}),
    ("m-acucar", M, "Azúcar Blanco Hacendado 1 kg", "mercearia", "0.95", {}),  # outra língua: não aparece
    ("c-pao", C, "Pão de Forma Continente (emb. 500 g)", "padaria", "1.39", {}),
    ("p-pao", P, "Pão de Forma Pingo Doce 500g", "padaria", "1.29", {}),
    ("a-pao", A, "PÃO DE FORMA AUCHAN 500G", "padaria", "1.45", {}),
    ("a-pao-750", A, "PÃO DE FORMA FAMILIAR AUCHAN 750G", "padaria", "1.79", {}),  # outra embalagem
    ("m-pao", M, "Pão de Forma Hacendado 450 g", "padaria", "1.10", {}),  # embalagem que só 1 loja tem
    ("c-mant", C, "Manteiga com Sal Continente (emb. 250 g)", "laticinios", "2.19", {}),
    ("p-mant", P, "Manteiga com Sal Pingo Doce 250g", "laticinios", "2.29", {}),
    ("a-mant", A, "MANTEIGA COM SAL AUCHAN 250G", "laticinios", "1.99", {}),
    ("m-mant", M, "Manteiga com Sal Hacendado 250 g", "laticinios", "2.09", {}),
    ("c-iog", C, "Iogurte Natural Continente (emb. 4 x 120 g)", "laticinios", "1.19", {}),
    ("p-iog", P, "Iogurte Natural Pingo Doce 4x120g", "laticinios", "1.09", {}),
    ("a-iog", A, "IOGURTE NATURAL AUCHAN 4X120G", "laticinios", "1.25", {}),
    ("m-iog", M, "Iogurte Natural Hacendado 4 x 120 g", "laticinios", "0.99", {}),
    ("c-banana", C, "Banana da Madeira (emb. 1 kg)", "fruta", "1.29", {}),
    ("p-banana", P, "Banana Pingo Doce 1kg", "fruta", "1.19", {}),
    ("a-banana", A, "BANANA AUCHAN 1KG", "fruta", "1.35", {}),
    ("m-banana", M, "Plátano Banana 1 kg", "fruta", "1.15", {}),
    ("c-cafe", C, "Café Moído Delta (emb. 250 g)", "cafe", "3.49", {}),
    ("p-cafe", P, "Café Moído Pingo Doce 250g", "cafe", "3.29", {}),
    ("a-cafe", A, "CAFÉ MOÍDO AUCHAN 250G", "cafe", "3.59", {}),
    ("c-papel", C, "Papel Higiénico Continente (emb. 12 rolos)", "casa", "4.99", {}),
    ("p-papel", P, "Papel Higiénico Pingo Doce 12 rolos", "casa", "5.29", {}),
    ("a-papel", A, "PAPEL HIGIÉNICO AUCHAN 12 ROLOS", "casa", "4.49", {}),
    ("c-deter-2l", C, "Detergente Roupa Líquido Skip (emb. 2 lt)", "casa", "7.99", {}),
    ("c-deter-3l", C, "Detergente Roupa Líquido Skip (emb. 3 lt)", "casa", "10.99", {}),
    ("p-deter", P, "Detergente Roupa Líquido Pingo Doce 2L", "casa", "8.49", {}),
    ("a-deter", A, "DETERGENTE ROUPA LÍQUIDO AUCHAN 2L", "casa", "6.99", {}),
    ("m-deter", M, "Detergente Roupa Bosque Verde 3 l", "casa", "9.50", {}),
    ("c-atum", C, "Atum em Óleo Continente (emb. 120 g)", "conservas", "1.19", {}),
    ("p-atum", P, "Atum em Óleo Pingo Doce 120g", "conservas", "1.25", {}),
    ("p-atum-pack", P, "Atum em Óleo Pingo Doce Pack 3 x 120g", "conservas", "2.99", {}),  # outra embalagem
    ("a-atum", A, "ATUM EM ÓLEO AUCHAN 120G", "conservas", "1.09", {}),
    ("m-atum", M, "Atún en Aceite Atum Hacendado 120 g", "conservas", "0.99", {}),
    ("c-agua", C, "Água Mineral Luso (emb. 1,5 lt)", "bebidas", "0.39", {}),
    ("p-agua", P, "Água Mineral Pingo Doce 1,5L", "bebidas", "0.35", {}),
    ("a-agua", A, "ÁGUA MINERAL AUCHAN 1.5L", "bebidas", "0.42", {}),
    ("m-agua", M, "Água Mineral Hacendado 1,5 l", "bebidas", "0.29", {}),
    # Loja que NÃO entra (Lidl desligado em produção) com o leite mais barato de todos.
    ("l-leite-1l", "lidl-guarda", "Leite Meio Gordo Milbona 1L", "laticinios", "0.10", {}),
]

# Que produto de teste é o certo para cada linha da lista, em cada loja (escolhido à mão,
# lendo a regra: palavras todas, embalagem certa, o mais barato, sem iscas).
ESCOLHA = {
    1: {C: "c-leite-1l", P: "p-leite-1l", A: "a-leite-1l", M: "m-leite-1l"},
    2: {C: "c-ovos", P: "p-ovos", A: "a-ovos", M: "m-ovos"},
    3: {C: "c-arroz", P: "p-arroz", A: "a-arroz", M: "m-arroz"},
    4: {C: "c-espar", P: "p-espar", A: "a-espar", M: "m-espar"},
    5: {C: "c-azeite", P: "p-azeite", A: "a-azeite"},
    6: {C: "c-acucar", P: "p-acucar", A: "a-acucar"},  # o da Mercadona diz "azúcar"
    7: {C: "c-pao", P: "p-pao", A: "a-pao"},  # 500 g é a embalagem que mais lojas têm
    8: {C: "c-mant", P: "p-mant", A: "a-mant", M: "m-mant"},
    9: {C: "c-iog", P: "p-iog", A: "a-iog", M: "m-iog"},
    10: {C: "c-banana", P: "p-banana", A: "a-banana", M: "m-banana"},
    11: {C: "c-cafe", P: "p-cafe", A: "a-cafe"},
    12: {C: "c-papel", P: "p-papel", A: "a-papel"},
    13: {C: "c-deter-2l", P: "p-deter", A: "a-deter"},  # 2 l: 3 lojas; 3 l: 2 lojas
    14: {C: "c-atum", P: "p-atum", A: "a-atum", M: "m-atum"},
    15: {C: "c-agua", P: "p-agua", A: "a-agua", M: "m-agua"},
}


def preco_app(base_txt):
    """PricingService.applyMarkup (não parceira): ((base*(1+0.15))*100).roundToDouble()/100.
    Feito em double como no Dart; o empate arredonda para cima."""
    x = (float(base_txt) * (1 + 0.15)) * 100
    return math.floor(x + 0.5)


def km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[2], a[3], b[2], b[3]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371 * math.asin(math.sqrt(h))


def sql_dados():
    linhas = ["-- B33 · dados de teste (gerado por contas_a_mao.py; NÃO editar à mão).",
              "insert into public.restaurants (id, name, is_partner, category, lat, lng, is_online, "
              "is_active_admin, approval_status, coming_soon, so_lista_permissao) values"]
    vals = [f"  ('{i}', '{n}', false, 'supermarket', {la}, {lo}, true, true, 'approved', false, false)"
            for i, n, la, lo in LOJAS]
    vals.append("  ('lidl-guarda', 'Lidl', false, 'supermarket', 40.54423, -7.25876, false, false, 'approved', false, false)")
    linhas.append(",\n".join(vals) + ";")
    linhas.append("insert into public.products (id, restaurant_id, name, category, price, price_low, is_available, "
                  "discount_price, discount_enabled, discount_starts_at, discount_ends_at) values")
    vals = []
    for pid, loja, nome, cat, preco, ex in PRODUTOS:
        nome_sql = nome.replace("'", "''")
        disp = "false" if ex.get("indisponivel") else "true"
        if "promo" in ex:
            d, ativa = ex["promo"]
            ini, fim = (("now() - interval '1 day'", "now() + interval '3 days'") if ativa
                        else ("now() - interval '10 days'", "now() - interval '1 day'"))
            vals.append(f"  ('{pid}', '{loja}', '{nome_sql}', '{cat}', {preco}, {preco}, {disp}, {d}, true, {ini}, {fim})")
        else:
            vals.append(f"  ('{pid}', '{loja}', '{nome_sql}', '{cat}', {preco}, {preco}, {disp}, null, null, null, null)")
    linhas.append(",\n".join(vals) + ";")
    linhas.append("-- search_normalized como em produção: sem acentos, minúsculas, só letras e números.")
    linhas.append("update public.products set search_normalized = btrim(regexp_replace("
                  "public.f_unaccent(name || ' ' || coalesce(category, '')), '[^a-z0-9]+', ' ', 'g'));")
    for pid, _loja, _nome, _cat, _preco, ex in PRODUTOS:
        if ex.get("opcoes"):
            linhas.append(f"insert into public.product_option_groups (product_id, name) values ('{pid}', 'Tamanho');")
    return "\n".join(linhas) + "\n"


def main():
    with open(os.path.join(AQUI, "01_dados_prova.sql"), "w", encoding="utf-8") as f:
        f.write(sql_dados())
    prod = {p[0]: p for p in PRODUTOS}

    def base(pid):
        ex = prod[pid][5]
        if "promo" in ex and ex["promo"][1]:
            return ex["promo"][0]
        return prod[pid][4]

    linha = {}  # (i, loja) -> (pid, unit_cents, linha_cents)
    print("== Linha a linha (preço que a app mostra = base x 1,15 ao cêntimo)")
    for i, (nome, unid) in enumerate(LISTA, start=1):
        partes = []
        for loja, pid in ESCOLHA[i].items():
            u = preco_app(base(pid))
            linha[(i, loja)] = (pid, u, u * unid)
            partes.append(f"{loja.split('-')[0]} {base(pid)}->{u / 100:.2f} x{unid}={u * unid / 100:.2f}")
        print(f"{i:2d} {nome:28s} " + " | ".join(partes))

    esperado = ["-- B33 · o que as contas à mão (contas_a_mao.py) dizem que tem de sair. NÃO editar à mão.",
                "create table public.esperado_linhas (i int, loja text, id text, preco_cents int, linha_cents int);",
                "create table public.esperado_cenarios (cenario text primary key, recomendacao text, total int,"
                " cobertura int, poupanca int, vs_uma int, uma_loja text, uma_total int, mais_cara text,"
                " mais_cara_total int, par_a text, par_b text, par_sub int, partes_a int[], partes_b int[]);"]
    for (i, loja), (pid, u, ln) in sorted(linha.items()):
        esperado.append(f"insert into public.esperado_linhas values ({i}, '{loja}', '{pid}', {u}, {ln});")
    for titulo, lojas, max_km, taxa in CENARIOS:
        r = comparar(titulo, linha, lojas, max_km, taxa)
        esperado.append(
            "insert into public.esperado_cenarios values ('%s', '%s', %d, %d, %d, %s, '%s', %d, '%s', %d, '%s', '%s', %d, '{%s}', '{%s}');" % (
                titulo[0], r["rec"], r["total"], r["cob"], r["poupanca"],
                "null" if r["vs_uma"] is None else r["vs_uma"], r["uma"], r["uma_total"], r["mais_cara"],
                r["mais_cara_total"], r["par_a"], r["par_b"], r["par_sub"],
                ",".join(map(str, r["partes_a"])), ",".join(map(str, r["partes_b"]))))
    with open(os.path.join(AQUI, "02_esperado.sql"), "w", encoding="utf-8") as f:
        f.write("\n".join(esperado) + "\n")


# Cenários afirmados em prova_b33.sql: (título, lojas do painel, km máximo, taxa por loja a mais).
CENARIOS = [
    ("A · as 4 lojas, 2 km, 1,50 €", [C, P, A, M], 2.0, 150),
    ("B · sem o Pingo Doce, 2 km (Auchan+Mercadona a 2,10 km fica de fora)", [C, A, M], 2.0, 150),
    ("C · sem o Pingo Doce, 2,2 km (Auchan+Mercadona já entra)", [C, A, M], 2.2, 150),
    ("D · as 4 lojas, taxa de 4,00 € (dividir deixa de compensar)", [C, P, A, M], 2.0, 400),
]


def comparar(titulo, linha, ordem, max_km, taxa):
    print("\n== Cenário", titulo)
    tot = {}
    for loja in ordem:
        cs = [linha[(i, loja)][2] for i in range(1, 16) if (i, loja) in linha]
        tot[loja] = (len(cs), sum(cs))
        print(f"total {loja:18s} cobertura={len(cs):2d} total={sum(cs)} c")
    uma = sorted(ordem, key=lambda l: (-tot[l][0], tot[l][1], ordem.index(l)))[0]
    print("uma loja:", uma, tot[uma])
    pares = []
    sel = [l for l in LOJAS if l[0] in ordem]
    sel.sort(key=lambda l: ordem.index(l[0]))
    for x in range(len(sel)):
        for y in range(x + 1, len(sel)):
            a, b = sel[x], sel[y]
            d = km(a, b)
            print(f"km {a[0]} - {b[0]} = {d:.3f}{'' if d <= max_km else '  (fora)'}")
            if d > max_km:
                continue
            esc, sub = {}, 0
            for i in range(1, 16):
                op = [(linha[(i, l)][2], 0 if l == uma else 1, 0 if l == a[0] else 1, l)
                      for l in (a[0], b[0]) if (i, l) in linha]
                if not op:
                    continue
                op.sort()
                esc[i] = op[0][3]
                sub += op[0][0]
            if len(set(esc.values())) == 2:
                pares.append((-len(esc), sub, x, y, a[0], b[0], d, esc))
    pares.sort()
    for p in pares:
        print(f"par {p[4]}+{p[5]} cobertura={-p[0]} subtotal={p[1]} +taxa={p[1] + taxa}")
    rec, total, cob = "uma_loja", tot[uma][1], tot[uma][0]
    par = pares[0] if pares else None
    if par:
        cob_par, sub_par = -par[0], par[1]
        if cob_par > tot[uma][0] or (cob_par == tot[uma][0] and sub_par + taxa < tot[uma][1]):
            rec, total, cob = "duas_lojas", sub_par + taxa, cob_par
        print("par escolhido:", par[4], par[5], "km=%.2f" % par[6], "subtotal=%d" % sub_par, "partes:",
              {l: [i for i, v in par[7].items() if v == l] for l in (par[4], par[5])})
    mais_cara = max((l for l in ordem if tot[l][0] == cob), key=lambda l: (tot[l][1], l))
    print("RESULTADO recomendacao=%s total=%d cobertura=%d mais_cara=%s:%d poupanca=%d" % (
        rec, total, cob, mais_cara, tot[mais_cara][1], tot[mais_cara][1] - total))
    vs_uma = None
    if rec == "duas_lojas" and -par[0] == tot[uma][0]:
        vs_uma = tot[uma][1] - total
        print("poupanca vs uma loja:", vs_uma)
    return {"rec": rec, "total": total, "cob": cob, "poupanca": tot[mais_cara][1] - total, "vs_uma": vs_uma,
            "uma": uma, "uma_total": tot[uma][1], "mais_cara": mais_cara, "mais_cara_total": tot[mais_cara][1],
            "par_a": par[4], "par_b": par[5], "par_sub": par[1],
            "partes_a": [i for i, v in sorted(par[7].items()) if v == par[4]],
            "partes_b": [i for i, v in sorted(par[7].items()) if v == par[5]]}

if __name__ == "__main__":
    main()
