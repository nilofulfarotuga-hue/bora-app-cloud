# -*- coding: utf-8 -*-
"""Gera lib/l10n/strings_zh.dart (portugues -> chines) do PAINEL DO PARCEIRO.

Fonte: tool/l10n/traducoes_zh/*.json. Uso: python tool/l10n/gerar_dicionario_zh.py
So cobre a entrada e o painel do parceiro; o que faltar aparece em portugues.
"""
import glob, json, os
R = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
d = {}
for f in sorted(glob.glob(os.path.join(R, "tool/l10n/traducoes_zh/*.json"))):
    d.update(json.load(open(f, encoding="utf-8")))
def q(s):
    s = s.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\n", "\\n")
    return "'" + s + "'"
with open(os.path.join(R, "lib/l10n/strings_zh.dart"), "w", encoding="utf-8", newline="\n") as o:
    o.write("// GERADO por tool/l10n/gerar_dicionario_zh.py - nao editar a mao.\n"
            "// Portugues -> chines simplificado, so o painel do parceiro.\n"
            "library;\n\nconst Map<String, String> kStringsZh = <String, String>{\n")
    for k in sorted(d):
        o.write("  %s:\n      %s,\n" % (q(k), q(d[k])))
    o.write("};\n")
print(len(d))
