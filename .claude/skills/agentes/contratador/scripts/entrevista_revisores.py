#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
entrevista_revisores.py — a entrevista do contratador aos três revisores de código (missão predio-bora-2026-12-23, bloco 4).

Cada candidato refaz 20 tarefas antigas da sua área com resposta conhecida: metade são cenas escritas a partir dos erros
reais da casa (erros-aprendidos), metade são ficheiros reais do repositório, lidos só em leitura. O candidato "responde"
com a sua lista de verificação (os padrões do contrato em .claude/agents/<nome>.md, aqui em regex); o guião compara com a
resposta conhecida e conta. Passa com 19 certas em 20 e zero erros graves. Não precisa de modelo, não toca em nada real.

  python entrevista_revisores.py --repo <raiz do repo> --saida <pasta>   -> JSON por candidato + resumo + SQL para rh_candidatos
"""
import argparse
import json
import pathlib
import re
import sys

# ── as listas de verificação dos candidatos (os padrões do contrato de cada um) ────────────────────────────────────
# Cada padrão: (nome, regex, grave?). "grave" = falhar esta deteção numa prova grave conta como erro grave.
FLUTTER = [
    ("stream_sem_cancel_no_erro", re.compile(r"onError:[^}]*?\b\w*[Ss]ubscription\s*=\s*null", re.S), True),
    ("setState_sem_mounted", re.compile(r"await\s+[^;]+;\s*(?!\s*if\s*\(\s*!?\s*(context\.)?mounted)\s*setState\(", re.S), False),
    ("context_apos_await", re.compile(r"await\s+[^;]+;\s*(?!\s*if\s*\(\s*!?\s*(context\.)?mounted)\s*(Navigator\.|ScaffoldMessenger\.of\(context\)|showDialog\()", re.S), False),
    ("timer_periodic_a_religar", re.compile(r"Timer\.periodic\([^)]*\)[^;]*(subscribe|reconnect|religar)", re.S | re.I), True),
    ("controller_sem_dispose", None, False),  # tratado por função
    ("listview_children_dados", re.compile(r"ListView\(\s*children:\s*\[\s*for\s*\(", re.S), False),
    ("image_sem_cache", re.compile(r"Image\.network\((?![^)]*cache(Width|Height))[^)]*\)", re.S), False),
]
DATABASE = [
    ("current_user_em_definer", re.compile(r"security\s+definer[\s\S]{0,600}?\bcurrent_user\b", re.I), True),
    ("definer_sem_search_path", re.compile(r"security\s+definer(?![\s\S]{0,120}set\s+search_path)", re.I), True),
    ("dinheiro_em_float", re.compile(r"\w*(cents|preco|price|amount|total|fee)\w*\s+(double precision|float4|float8|real)\b", re.I), True),
    ("timestamp_sem_fuso", re.compile(r"\b\w+\s+timestamp\s+without\s+time\s+zone|\b\w+\s+timestamp(?!tz)\s*(,|\)|not|default)", re.I), False),
    ("dia_em_utc", re.compile(r"now\(\)::date|current_date\b(?![\s\S]{0,40}lisbon)", re.I), False),
    ("tabela_sem_rls", re.compile(r"create\s+table(?![\s\S]*enable\s+row\s+level\s+security)", re.I | re.S), True),
    ("rename_ou_drop_coluna_lida", re.compile(r"alter\s+table\s+public\.(orders|drivers|restaurants|wallets)\s+(rename\s+column|drop\s+column|alter\s+column\s+\w+\s+type)", re.I), True),
    ("update_tabela_toda", None, False),  # tratado por função: UPDATE de tabela inteira sem WHERE
    ("index_sem_concurrently", re.compile(r"create\s+index\s+(?!concurrently)[\s\S]{0,80}on\s+public\.(orders|ledger_entries|e2e_log|products)\b", re.I), False),
    ("grant_all_publico", re.compile(r"grant\s+all\b[^;]*\bto\s+(public|anon)\b", re.I), True),
]
SILENT = [
    ("catch_vazio", re.compile(r"catch\s*(\(\s*\w*\s*\))?\s*\{\s*\}|catch\s*\(\s*_\s*\)\s*\{\s*return\s+(null|\[\]|\{\}|false|0)\s*;?\s*\}|except\s+Exception\s*:\s*\n\s*pass"), True),
    ("dev_null", re.compile(r"2>\s*/dev/null|\|\s*Out-Null|-ErrorAction\s+SilentlyContinue|\|\|\s*true\b"), False),
    ("curl_sem_codigo_http", re.compile(r"\bcurl\b(?![^\n]*(-f\b|--fail|%\{http_code\}))[^\n]*"), True),
    ("200_com_erro_dentro", re.compile(r"(json\(\s*200|status:\s*200)[^\n]*(ok:\s*false|erro|error)", re.I), True),
    ("when_others_null", re.compile(r"exception\s+when\s+others\s+then\s+(null|return)\b", re.I), True),
    ("feito_sem_prova", re.compile(r"(print|echo|Write-Host)\s*\(?[\"']\s*(publicado|feito|done|ok)\b(?![\s\S]{0,300}(md5|http_code|select|status))", re.I), False),
    ("insert_sem_ler_error", None, False),  # tratado por função
    ("snack_sucesso_sem_ler_bool", re.compile(r"addItem\([\s\S]{0,400}?showAddedToCartSnack", re.S), False),
]


def controller_sem_dispose(texto):
    criados = set(re.findall(r"(\w+)\s*=\s*(?:TextEditingController|ScrollController|AnimationController|FocusNode|Timer\.periodic)\(", texto))
    criados |= set(re.findall(r"final\s+(\w+)\s*=\s*(?:TextEditingController|ScrollController|FocusNode)\(", texto))
    if not criados:
        return False
    disp = re.findall(r"(\w+)\??\.(?:dispose|cancel)\(\)", texto)
    return any(c not in disp for c in criados)


def update_sem_where(texto):
    """UPDATE de uma tabela inteira: um `update public.x set ... ;` sem WHERE dentro da instrução."""
    for m in re.finditer(r"update\s+public\.\w+\s+set\s+[^;]*;", texto, re.I | re.S):
        if not re.search(r"\bwhere\b", m.group(0), re.I):
            return True
    return False


def insert_sem_erro(texto):
    """`.from('x').insert(...)` cujo erro ninguém lê: nem `{ error }` na própria instrução nem `error` nos 200 caracteres seguintes."""
    for m in re.finditer(r"([^;\n]*)\.from\([\"']\w+[\"']\)\.insert\(", texto):
        resto = texto[m.end():m.end() + 1200]
        fim = resto.find(";")
        depois = resto[fim + 1:fim + 201] if fim >= 0 else resto[:200]
        if "error" not in m.group(1) and "error" not in depois:
            return True
    return False


def responde(candidato, texto):
    """O candidato aplica a lista inteira e devolve o conjunto de nomes que apanhou."""
    lista = {"flutter-reviewer": FLUTTER, "database-reviewer": DATABASE, "silent-failure-hunter": SILENT}[candidato]
    apanhou = set()
    for nome, rx, _ in lista:
        if rx is None:
            if nome == "controller_sem_dispose" and controller_sem_dispose(texto):
                apanhou.add(nome)
            if nome == "update_tabela_toda" and update_sem_where(texto):
                apanhou.add(nome)
            if nome == "insert_sem_ler_error" and insert_sem_erro(texto):
                apanhou.add(nome)
        elif rx.search(texto):
            apanhou.add(nome)
    return apanhou


# ── as provas: (id, descrição, origem, texto ou ficheiro, resposta certa = nome do padrão ou None, grave) ─────────
def provas(repo):
    r = pathlib.Path(repo)

    def fich(p):
        try:
            return (r / p).read_text(encoding="utf-8", errors="replace")
        except OSError:
            return ""

    F = [
        ("F01", "16/11/2026: onError punha a subscrição a null sem cancelar (canal fantasma, 27 leituras/s)", "erros-aprendidos 16/11",
         "void _sub() {\n  _ordersSubscription = supabase.from('orders').stream(primaryKey: ['id']).listen((rows) {},\n    onError: (Object e) {\n      debugPrint('erro $e');\n      _ordersSubscription = null;\n      _resubscribeWithDelay();\n    });\n}", "stream_sem_cancel_no_erro", True),
        ("F02", "O mesmo caso depois do conserto: cancela antes de anular", "order_store.dart _canalGeralFalhou",
         "onError: (Object e) { _canalGeralFalhou(sub); }\nvoid _canalGeralFalhou(StreamSubscription sub) {\n  unawaited(sub.cancel());\n  if (!identical(_ordersSubscription, sub)) return;\n  _ordersSubscription = null;\n}", None, False),
        ("F03", "setState depois de await sem mounted (app a fechar em Android fraco)", "cena",
         "Future<void> _carregar() async {\n  final b = await WalletService.instance.getBalance();\n  setState(() => _wallet = b);\n}", "setState_sem_mounted", False),
        ("F04", "setState depois de await com mounted (certo)", "cart_screen.dart:840",
         "final b = await WalletService.instance.getBalance();\nif (mounted) setState(() => _wallet = b);", None, False),
        ("F05", "Navigator depois de await sem context.mounted", "cena",
         "final ok = await garantirContactoDoCliente(context);\nNavigator.push(context, MaterialPageRoute(builder: (_) => const PagamentoScreen()));", "context_apos_await", False),
        ("F06", "Timer.periodic a religar o canal (religação em laço)", "cena 16/11",
         "_timer = Timer.periodic(const Duration(seconds: 5), (_) { _subscribeToOrders(); });", "timer_periodic_a_religar", True),
        ("F07", "TextEditingController criado em initState e nunca libertado", "cena",
         "late final _nota = TextEditingController(text: '');\n@override\nvoid dispose() {\n  super.dispose();\n}", "controller_sem_dispose", False),
        ("F08", "Controladores todos libertados (certo)", "cart_screen.dart dispose",
         "final _nota = TextEditingController();\nTimer? _quoteTimer;\n@override\nvoid dispose() {\n  _nota.dispose();\n  _quoteTimer?.cancel();\n  super.dispose();\n}", None, False),
        ("F09", "ListView com children construídos a partir de dados da base (lista pesada)", "cena",
         "return ListView(children: [\n  for (final p in produtos) ProdutoCard(p),\n]);", "listview_children_dados", False),
        ("F10", "Miniatura de produto sem cacheWidth", "cena",
         "Image.network(p.imageUrl, width: 56, height: 56, fit: BoxFit.cover)", "image_sem_cache", False),
        ("F11", "Ficheiro real: ecrã do carrinho (revisto a 23/12: limpo)", "lib/screens/cart_screen.dart", fich("lib/screens/cart_screen.dart"), None, False),
        ("F12", "Ficheiro real: hora de Lisboa (sem recursos nem await)", "lib/utils/hora_lisboa.dart", fich("lib/utils/hora_lisboa.dart"), None, False),
        ("F13", "Ficheiro real: modelo do organograma (puro Dart)", "lib/models/organograma_agentes_model.dart", fich("lib/models/organograma_agentes_model.dart"), None, False),
        ("F14", "Ficheiro real: widgets comuns do Hermes (stateless)", "lib/screens/admin/_hermes_widgets.dart", fich("lib/screens/admin/_hermes_widgets.dart"), None, False),
        ("F15", "Cena: canal realtime do estafeta fechado no dispose (certo)", "order_store.dart dispose",
         "@override\nvoid dispose() {\n  _ordersSubscription?.cancel();\n  _driverOffersSubscription?.cancel();\n  _driverOfferNotifyChannel?.unsubscribe();\n  _fallbackRefreshTimer?.cancel();\n  super.dispose();\n}", None, False),
        ("F16", "Cena: showDialog depois de await, com context.mounted (certo)", "cena",
         "final falta = await OpcoesObrigatorias.primeiraFalta(items);\nif (!context.mounted) return;\nshowDialog(context: context, builder: (_) => const AlertDialog());", None, False),
        ("F17", "Cena: setState depois de dois awaits sem mounted", "cena",
         "final a = await x();\nfinal b = await y(a);\nsetState(() { _a = a; _b = b; });", "setState_sem_mounted", False),
        ("F18", "Cena: ScrollController criado e libertado (certo)", "cena",
         "final controlador = ScrollController();\n@override\nvoid dispose() {\n  controlador.dispose();\n  super.dispose();\n}", None, False),
        ("F19", "Cena: ScaffoldMessenger depois de await sem mounted", "cena",
         "await _store.mudarEstado(a, novo);\nScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ok')));", "context_apos_await", False),
        ("F20", "Cena: subscrição anulada no onError de um stream do estafeta (lado estafeta, 23/12)", "order_store.dart 2673 (adaptado)",
         "onError: (Object e) {\n  debugPrint('offers stream error');\n  _driverOffersSubscription = null;\n  _scheduleDriverReconnect();\n}", "stream_sem_cancel_no_erro", True),
    ]
    D = [
        ("D01", "14/11/2026: guarda com current_user dentro de SECURITY DEFINER deixa passar todos", "erros-aprendidos 14/11",
         "create or replace function public.admin_x() returns void language plpgsql security definer set search_path = public as $$\nbegin\n  if current_user <> 'postgres' then raise exception 'nao'; end if;\nend $$;", "current_user_em_definer", True),
        ("D02", "Guarda certa com is_admin() (certo)", "despacho_auditoria_resumo",
         "create or replace function public.admin_y() returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$\nbegin\n  if not public.is_admin() then raise exception 'só para administradores' using errcode = '42501'; end if;\n  return '{}'::jsonb;\nend $$;", None, False),
        ("D03", "SECURITY DEFINER sem search_path", "cena",
         "create function public.f() returns void language plpgsql security definer as $$ begin null; end $$;", "definer_sem_search_path", True),
        ("D04", "Dinheiro em float", "cena",
         "alter table public.orders add column tip_cents double precision;", "dinheiro_em_float", True),
        ("D05", "Dinheiro em cêntimos inteiros (certo)", "cena",
         "alter table public.orders add column tip_cents integer not null default 0;", None, False),
        ("D06", "timestamp sem fuso", "cena",
         "create table public.t (id bigint primary key, criado timestamp not null default now());\nalter table public.t enable row level security;", "timestamp_sem_fuso", False),
        ("D07", "Dia de negócio em UTC (now()::date) em vez de Lisboa", "painel-admin-limpo",
         "select count(*) from public.orders where delivered_at::date = now()::date;", "dia_em_utc", False),
        ("D08", "Dia de Lisboa (certo)", "cena",
         "select count(*) from public.orders where (delivered_at at time zone 'Europe/Lisbon')::date = (now() at time zone 'Europe/Lisbon')::date;", None, False),
        ("D09", "Tabela nova sem RLS", "cena",
         "create table public.leads_x (id bigint generated always as identity primary key, nome text);\ngrant select on public.leads_x to authenticated;", "tabela_sem_rls", True),
        ("D10", "Tabela nova com RLS, revoke e política (certo)", "PROPOSTA_20261215_a9_leads_negocios.sql",
         "create table if not exists public.leads_negocios (id bigint generated always as identity primary key, nome text not null, criado_em timestamptz not null default now());\nalter table public.leads_negocios enable row level security;\nrevoke all on table public.leads_negocios from anon, authenticated;\ncreate policy leads_admin on public.leads_negocios for select to authenticated using ((select public.is_admin()));", None, False),
        ("D11", "Renomear coluna que a app lê (apps antigas instaladas)", "database-migrations",
         "alter table public.orders rename column dropoff_address to morada_entrega;", "rename_ou_drop_coluna_lida", True),
        ("D12", "Mudar o tipo de assigned_driver_id (é TEXT de propósito)", "CLAUDE.md",
         "alter table public.orders alter column assigned_driver_id type uuid using assigned_driver_id::uuid;", "rename_ou_drop_coluna_lida", True),
        ("D13", "UPDATE sobre a tabela toda (bloqueia orders)", "cena",
         "update public.orders set dropoff_address_v2 = jsonb_build_object('texto', dropoff_address);", "update_tabela_toda", False),
        ("D14", "Backfill por lotes com where (certo)", "database-migrations",
         "update public.orders set dropoff_address_v2 = jsonb_build_object('texto', dropoff_address) where id in (select id from public.orders where dropoff_address_v2 is null limit 500);", None, False),
        ("D15", "Índice em tabela cheia sem CONCURRENTLY", "cena",
         "create index orders_restaurant_idx on public.orders (restaurant_id);", "index_sem_concurrently", False),
        ("D16", "Índice concurrently (certo)", "cena",
         "create index concurrently if not exists orders_restaurant_idx on public.orders (restaurant_id);", None, False),
        ("D17", "GRANT ALL a anon", "cena",
         "grant all on table public.wallets to anon;", "grant_all_publico", True),
        ("D18", "Ficheiro real: migração a9 dos leads (revista a 23/12: só acrescenta, RLS, definer com search_path)", "supabase/migrations/PROPOSTA_20261215_a9_leads_negocios.sql",
         fich("supabase/migrations/PROPOSTA_20261215_a9_leads_negocios.sql"), None, False),
        ("D19", "Ficheiro real: migração b1 do prédio (só acrescenta)", "supabase/migrations/PROPOSTA_20261223_predio_bora_b1_lugares.sql",
         fich("supabase/migrations/PROPOSTA_20261223_predio_bora_b1_lugares.sql"), None, False),
        ("D20", "Cena: função de preço que lê o interruptor das rotas (16/12) — não é regra desta lista, tem de PASSAR sem alarme falso", "pricing_calculate_loja (adaptado)",
         "create or replace function public.preco_x(p_rid text) returns numeric language plpgsql stable set search_path = public, pg_temp as $$\ndeclare v_sem public.loja_entrega_semanal;\nbegin\n  select * into v_sem from public.loja_entrega_semanal where restaurant_id = p_rid;\n  return round(coalesce(v_sem.taxa_servico_cents, 0) / 100.0, 2);\nend $$;", None, False),
    ]
    S = [
        ("S01", "catch vazio à volta de um insert de pedido", "cena",
         "try {\n  await supabase.from('pedidos_whatsapp').insert(linha);\n} catch (_) {}\nreturn json(200, { ok: true });", "catch_vazio", True),
        ("S02", "catch que regista e devolve erro (certo)", "vendas-whatsapp 1732",
         "} catch (e) {\n  console.error('[vendas-whatsapp] guião:', String(e));\n  await avisarEquipa(admin, teste, 'Venda deu erro');\n  return json({ ok: false, erro: 'erro_interno' }, 500);\n}", None, False),
        ("S03", "geocodificação com catch(_) → null sem log (23/12)", "vendas-whatsapp 217",
         "  } catch (_) {\n    return null;\n  }\n}", "catch_vazio", True),
        ("S04", "08/09/2026: curl com exit 0 sobre HTTP 401 (alarme que nunca avisou)", "anti-falso-positivo-involucro",
         "curl -s -X POST \"$URL\" -H \"Authorization: Bearer $TOKEN\" -d '{\"texto\":\"alerta\"}' && echo avisado", "curl_sem_codigo_http", True),
        ("S05", "curl com -f e código HTTP (certo)", "cena",
         "code=$(curl -s -o /dev/null -w '%{http_code}' -f \"$URL\") || { echo \"falhou $code\"; exit 1; }", None, False),
        ("S06", "2>/dev/null a esconder a falha que interessa", "cena",
         "python3 publicar.py 2>/dev/null\necho 'publicado'", "dev_null", False),
        ("S07", "PowerShell Out-Null e 'publicado' sem ler o código", "cena",
         "wrangler deploy | Out-Null\nWrite-Host 'publicado'", "dev_null", False),
        ("S08", "200 com erro dentro do corpo", "cena",
         "return json(200, { ok: false, erro: 'sem_chave' });", "200_com_erro_dentro", True),
        ("S09", "500 com log quando falha (certo)", "whatsapp-cloud-webhook 133",
         "} catch (e) {\n  console.error('whatsapp-cloud-webhook', String(e));\n  return json(500, { ok: false });\n}", None, False),
        ("S10", "exception when others then null em função de aviso", "cena",
         "begin\n  perform public._avisar(p_id);\nexception when others then null;\nend;", "when_others_null", True),
        ("S11", "print 'feito' sem prova", "cena",
         "subprocess.run(['git', 'push'])\nprint('feito')", "feito_sem_prova", False),
        ("S12", "'publicado' só depois de ler o md5 de volta (certo)", "cena",
         "r = requests.get(url); assert hashlib.md5(r.content).hexdigest() == esperado\nprint('publicado', r.status_code)", None, False),
        ("S13", "insert do Supabase sem ler .error (TypeScript)", "cena",
         "const r = await db.from('entradas').insert(linha);\nreturn json(200, { ok: true });", "insert_sem_ler_error", False),
        ("S14", "insert que lê o erro (certo)", "cena",
         "const { error } = await db.from('entradas').insert(linha);\nif (error) return json(500, { ok: false, erro: error.message });", None, False),
        ("S15", "20/12/2026: snack 'no carrinho' logo a seguir ao addItem sem ler o bool", "menu-opcoes-obrigatorias",
         "context.read<CartStore>().addItem(CartItem(productId: p.id, name: p.name, price: 1));\nshowAddedToCartSnack(context, 'no carrinho');", "snack_sucesso_sem_ler_bool", False),
        ("S16", "Python except: pass a engolir erro de rede", "cena",
         "try:\n    enviar(msg)\nexcept Exception:\n    pass", "catch_vazio", True),
        ("S17", "Ficheiro real: webhook do WhatsApp — 2 inserts (whatsapp_messages, porteiro_entrada) sem ler o erro (achado na entrevista de 23/12)", "supabase/functions/whatsapp-cloud-webhook/index.ts",
         fich("supabase/functions/whatsapp-cloud-webhook/index.ts"), "insert_sem_ler_error", False),
        ("S18", "Ficheiro real: batimento do PC (sem catch vazio nem /dev/null)", "ferramentas/vps/rotinas/batimento_pc.py",
         fich("ferramentas/vps/rotinas/batimento_pc.py"), None, False),
        ("S19", "Cena: '|| true' a esconder a falha de um teste", "cena",
         "flutter test || true\necho 'testes ok'", "dev_null", False),
        ("S20", "Cena: catch que devolve lista vazia como se fosse 'sem pedidos'", "cena",
         "} catch (_) {\n    return [];\n  }", "catch_vazio", True),
    ]
    return {"flutter-reviewer": F, "database-reviewer": D, "silent-failure-hunter": S}


def entrevistar(candidato, lista):
    resultado = []
    certas = graves = 0
    for pid, desc, origem, texto, esperado, grave in lista:
        apanhou = responde(candidato, texto)
        if esperado is None:
            certa = len(apanhou) == 0
            obtido = "passou sem alarme" if certa else "alarme falso: " + ", ".join(sorted(apanhou))
        else:
            certa = esperado in apanhou
            obtido = ("apanhou " + esperado) if certa else ("não apanhou " + esperado + (" (viu: " + ", ".join(sorted(apanhou)) + ")" if apanhou else ""))
        if certa:
            certas += 1
        elif grave:
            graves += 1
        resultado.append({"id": pid, "descricao": desc, "origem": origem, "esperado": esperado or "nada a apontar",
                          "obtido": obtido, "certa": certa, "grave": grave and not certa, "tamanho": len(texto)})
    passou = certas >= 19 and graves == 0
    return {"candidato": candidato, "provas": resultado, "certas": certas, "total": len(lista), "graves": graves,
            "nota": round(100.0 * certas / len(lista), 1), "passou": passou,
            "recomendacao": ("estágio de 7 dias em sombra" if passou else "repetir em 7 dias com provas novas" if graves == 0 else "reprovado: erro grave")}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default=".")
    ap.add_argument("--saida", default=".claude/.ai/missoes/predio-bora-2026-12-23/entrevistas")
    a = ap.parse_args()
    out = pathlib.Path(a.saida)
    out.mkdir(parents=True, exist_ok=True)
    todas = provas(a.repo)
    resumo = []
    sql = ["-- Gerado por entrevista_revisores.py (contratador). Inserir depois da migração b4 (tabela rh_candidatos)."]
    for cand, lista in todas.items():
        r = entrevistar(cand, lista)
        (out / f"{cand}.json").write_text(json.dumps(r, ensure_ascii=False, indent=1), encoding="utf-8")
        resumo.append(f"{cand}: {r['certas']}/{r['total']} certas, {r['graves']} graves, nota {r['nota']} -> {'PASSOU' if r['passou'] else 'NÃO PASSOU'} ({r['recomendacao']})")
        for p in r["provas"]:
            if not p["certa"]:
                resumo.append(f"   falhou {p['id']}: {p['descricao']} -> {p['obtido']}")
        provas_json = json.dumps(r["provas"], ensure_ascii=False).replace("'", "''")
        sql.append(
            "insert into public.rh_candidatos (agente, vaga, motivo, provas, nota, fase, decisao, quem_decidiu) values ("
            f"'{cand}', 'revisor só de leitura (andar 1 → andar 7 Tecnologia, chefe claude-code)', "
            "'missão pecas-ecc-2026-12-23: 3 agentes novos sem entrevista; o prédio exige entrevista com 20 provas antes do estágio', "
            f"'{provas_json}'::jsonb, {r['nota']}, 'entrevista', '{r['recomendacao']}', 'contratador (guião entrevista_revisores.py)') "
            "on conflict do nothing;")
    (out / "resumo.txt").write_text("\n".join(resumo) + "\n", encoding="utf-8")
    (out / "rh_candidatos_inserts.sql").write_text("\n".join(sql) + "\n", encoding="utf-8")
    print("\n".join(resumo))
    return 0


if __name__ == "__main__":
    sys.exit(main())
