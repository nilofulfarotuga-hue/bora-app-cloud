# -*- coding: utf-8 -*-
"""patch_economia_20261129.py — missao economia-api-2026-11-29, blocos B1 e B2 no porteiro da VPS.

Regra do Danilo (29/11/2026 18:49): o credito da API do Claude e so para o que fala com pessoas. O
so_clientes deixa de ser interruptor de emergencia e passa a regra fixa, escrita no codigo:
  - claude-cliente (WhatsApp da Bora e das lojas): Claude enquanto houver saldo;
  - claude-opus (robo do site do Jai): Claude so dentro da racao do dia (parte do dia menos a fatia dos
    clientes, 50 %); acabou, espera pelo dia seguinte;
  - todos os outros perfis claude-* (decisao, so-decisao, agente, volume, so-volume, dipsy, classificar):
    NUNCA o Claude. Unica excecao: o Emerson (claude-decisao / claude-so-decisao) quando a cadeia gratis
    INTEIRA falhou -> Haiku, com teto de 0,50 USD por dia. Credito novo nao religa nada sozinho.

Mexe em dois ficheiros, so por insercao (nada se apaga), com ancoras que tem de existir uma vez:
  1. motor_bora/porteiro.py: bloco no inicio de Porteiro.decidir() + metodo tentar_resgate + constantes;
  2. servidor_motor.py: depois de "R.porteiro = Porteiro(", liga o resgate ao R.chamar.
Idempotente (marca "economia-api-2026-11-29"). Nao compila -> repoe os originais e sai com erro.

Uso (root no host): python3 patch_economia_20261129.py /opt/motor-bora
"""
import py_compile
import shutil
import sys

BASE = sys.argv[1] if len(sys.argv) > 1 else "/opt/motor-bora"
PORTEIRO = BASE + "/motor_bora/porteiro.py"
SERVIDOR = BASE + "/servidor_motor.py"
SUF = ".bak-economia-20261129"
MARCA = "economia-api-2026-11-29"

CONSTANTES = '''

# 29/11/2026 (economia-api-2026-11-29): regra fixa do Danilo. So quem fala com pessoas usa o Claude.
PERFIS_COM_CLAUDE_2911 = ("claude-cliente", "claude-opus")
PERFIS_RESGATE_2911 = ("claude-decisao", "claude-so-decisao")   # o Emerson: Haiku so se a cadeia gratis toda falhar
TETO_RESGATE_USD_DIA_2911 = 0.50
RESERVA_CLIENTES_2911 = 0.50                                   # fatia da parte do dia guardada para os clientes
_LOCAL_2911 = threading.local()


def instalar_resgate_2911(rot):
    """Embrulha rot.chamar: quando a cadeia gratis inteira falha para o Emerson, tenta o Haiku (teto por dia)."""
    if getattr(rot, "_resgate_2911_ligado", False):
        return
    original = rot.chamar

    def chamar(modelo_pedido, mensagens, tools=None, max_tokens=None, *a, **k):
        d = original(modelo_pedido, mensagens, tools, max_tokens, *a, **k)
        mp = (modelo_pedido or "").strip()
        perfil = mp[7:] if mp.startswith("perfil:") else None
        porteiro = getattr(rot, "porteiro", None)
        if isinstance(d, dict) and d.get("error") and perfil in PERFIS_RESGATE_2911 and porteiro is not None:
            try:
                r, info = porteiro.tentar_resgate(perfil, mensagens, tools, max_tokens, k.get("origem", ""))
            except Exception as e:  # noqa: BLE001  (o resgate nunca derruba a resposta de erro original)
                r, info = None, {"porque": "resgate rebentou: %s" % str(e)[:120]}
            if r:
                return r
            if isinstance(d.get("error"), dict):
                d["error"]["resgate"] = info.get("porque")
        return d

    rot.chamar = chamar
    rot._resgate_2911_ligado = True
'''

BLOCO_DECIDIR = '''        # 29/11/2026 (economia-api-2026-11-29, B1/B2): regra fixa, antes de tudo (o so_clientes ja nao decide).
        if perfil in PERFIS_CLAUDE and perfil not in PERFIS_COM_CLAUDE_2911:
            _pr, _mod = PERFIS_CLAUDE[perfil]
            if not getattr(_LOCAL_2911, "resgate", False):
                return False, "interno: so motores gratis (regra do Danilo 29/11/2026)", _mod, _pr
            if not self.chave():
                return False, "resgate: sem chave do Claude (%s)" % VAR_CHAVE, "claude-haiku-5-5", _pr
            return True, "resgate do Emerson: a cadeia gratis inteira falhou (Haiku, teto %.2f USD/dia)" % TETO_RESGATE_USD_DIA_2911, "claude-haiku-5-5", _pr
        if perfil == "claude-opus":
            _c = self.contas()
            _parte = float(_c.get("parte_do_dia_usd") or 0)
            _jai = float((_c.get("por_robo_hoje_usd") or {}).get("claude-opus") or 0)
            if _jai >= _parte * (1 - RESERVA_CLIENTES_2911) or float(_c.get("gasto_hoje_usd") or 0) >= _parte:
                return False, "racao do Jai acabada hoje (%.4f de %.4f USD): espera pelo dia seguinte" % (_jai, _parte * (1 - RESERVA_CLIENTES_2911)), "claude-opus-5-5", 1
'''

METODO_RESGATE = '''    def tentar_resgate(self, perfil, mensagens, tools=None, max_tokens=None, origem=""):
        """29/11/2026: o Emerson quando a cadeia gratis inteira falhou. Haiku, ate TETO_RESGATE_USD_DIA_2911 por dia."""
        if perfil not in PERFIS_RESGATE_2911:
            return None, {"perfil": perfil, "porque": "sem resgate para este perfil"}
        c = self.contas()
        gasto = sum(float(v or 0) for k, v in (c.get("por_robo_hoje_usd") or {}).items() if k in PERFIS_RESGATE_2911)
        if gasto >= TETO_RESGATE_USD_DIA_2911:
            return None, {"perfil": perfil, "porque": "teto do resgate atingido hoje (%.4f USD)" % gasto}
        _LOCAL_2911.resgate = True
        try:
            return self.tentar(perfil, mensagens, tools=tools, max_tokens=max_tokens,
                               origem=(origem or "") + " resgate-2911", modelo_pedido="claude-haiku-5-5")
        finally:
            _LOCAL_2911.resgate = False

'''


def inserir(src, ancora, texto, depois=True):
    if src.count(ancora) != 1:
        raise SystemExit("ANCORA_NAO_ENCONTRADA: %r (aparece %d vezes; nada mudou)" % (ancora[:70], src.count(ancora)))
    return src.replace(ancora, ancora + texto if depois else texto + ancora, 1)


def main():
    p = open(PORTEIRO, encoding="utf-8").read()
    s = open(SERVIDOR, encoding="utf-8").read()
    if MARCA in p and MARCA in s:
        print("JA_APLICADO")
        return
    if "import threading" not in p:
        raise SystemExit("porteiro.py sem 'import threading' (nada mudou)")
    # 1) constantes no fim do bloco de constantes: logo antes de "def _agora():"
    p = inserir(p, "\ndef _agora():", CONSTANTES + "\n", depois=False)
    # 2) bloco no inicio de decidir(), depois da docstring
    p = inserir(p, '        """-> (pode, motivo, modelo, prioridade)."""\n', BLOCO_DECIDIR)
    # 3) metodo tentar_resgate antes de tentar()
    p = inserir(p, "    def tentar(self, perfil, mensagens,", METODO_RESGATE, depois=False)
    # 4) servidor: ligar o resgate depois de criar o porteiro
    linha = next((ln for ln in s.splitlines(True) if ln.startswith("R.porteiro = Porteiro(")), None)
    if not linha:
        raise SystemExit("ANCORA_NAO_ENCONTRADA: R.porteiro = Porteiro( (nada mudou)")
    s = inserir(s, linha, "from motor_bora.porteiro import instalar_resgate_2911  # noqa: E402  (" + MARCA + ")\n"
                          "instalar_resgate_2911(R)\n")
    shutil.copy2(PORTEIRO, PORTEIRO + SUF)
    shutil.copy2(SERVIDOR, SERVIDOR + SUF)
    open(PORTEIRO, "w", encoding="utf-8").write(p)
    open(SERVIDOR, "w", encoding="utf-8").write(s)
    try:
        py_compile.compile(PORTEIRO, doraise=True)
        py_compile.compile(SERVIDOR, doraise=True)
    except py_compile.PyCompileError as e:
        shutil.copy2(PORTEIRO + SUF, PORTEIRO)
        shutil.copy2(SERVIDOR + SUF, SERVIDOR)
        raise SystemExit("NAO_COMPILA: originais repostos. %s" % str(e)[:300])
    print("APLICADO (copias em *%s)" % SUF)


if __name__ == "__main__":
    main()
