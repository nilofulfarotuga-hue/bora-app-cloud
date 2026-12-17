# -*- coding: utf-8 -*-
"""emerson.py v5 (17/12/2026, equipa-reforco bloco 6): video das tarefas de navegador.
- O prefixo fixo diz aos agentes que o navegador e SO pela ferramenta `navegar` (grava video) e passa o numero da tarefa.
- Ao fechar a tarefa, os videos /opt/data/videos/<id>-*.webm feitos durante ela vao para o Storage (balde hermes-videos,
  privado) e a ligacao entra na prova ("video: storage:hermes-videos/<ficheiro>"); sem balde fica "video: vps:<caminho>".
Uso: python3 patch_emerson_v5.py <emerson.py>"""
import io, sys

p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
if "def videos_da_tarefa" in s:
    print("ja feito"); sys.exit(0)

a1 = '"SEM-ACAO: seguida da prova numa frase.]\\n\\n")'
assert a1 in s, "prefixo"
s = s.replace(a1, '"SEM-ACAO: seguida da prova numa frase. Tarefa que precise de navegador: SO com a ferramenta `/opt/data/bin/navegar --despacho '
                  '<numero da tarefa> --url <endereco> [--passos JSON]` (grava video da sessao; nunca outro navegador).]\\n\\n")', 1)

a2 = 'ok, saida, rc = D.invocar(s["agente"], PREFIXO_PEDIDO + pedido)'
assert a2 in s, "invocar"
s = s.replace(a2, 'ok, saida, rc = D.invocar(s["agente"], PREFIXO_PEDIDO + ("[Tarefa %d do despacho]\\n" % id_) + pedido)', 1)

a3 = "def tocar(id_, campos):"
assert a3 in s
func = '''VIDEOS = "/opt/data/videos"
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


'''
s = s.replace(a3, func + a3, 1)

a4 = '    tocar(id_, {"estado": estado, "resultado": resultado,\n                "prova": " | ".join(provas)[:2000], "terminada_em": "now()"})'
assert a4 in s, "fecho"
s = s.replace(a4, '    provas.extend(videos_da_tarefa(id_, t0))   # 17/12 (b6): video do navegador na prova\n' + a4, 1)
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("v5 aplicada")
