# -*- coding: utf-8 -*-
"""ligar.js — SO_VOZ v2 (17/12/2026 14:35). Provado 13:24-13:27: QR + codigo, o QR expira (FECHADO 428), o RETOMAR
liga com credenciais a meio e leva 401 (= loggedOut) -> o servico fica parado para sempre sem QR.
Em modo SO_VOZ:
  - 401 sem creds.registered -> as credenciais a meio vao para auth-falhada-<hora>/ e tenta outra vez daqui a 1 h
    (regra do Danilo: maximo 1 tentativa por hora);
  - o codigo de emparelhamento so se pede com o ficheiro pedir-codigo (nada de codigos ao Telegram de hora a hora).
Uso: python3 patch_ligar_so_voz_2.py /root/whatsapp-bora/ligar.js"""
import io, sys

p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
if "auth-falhada-" in s:
    print("ja feito"); sys.exit(0)

a1 = "if (!state.creds.registered && (aPedido || Date.now() - ultimoCodigo > 3600000)) {"
assert a1 in s, "codigo"
s = s.replace(a1, "if (!state.creds.registered && (aPedido || (!SO_VOZ() && Date.now() - ultimoCodigo > 3600000))) {", 1)

a2 = "      if (code === DisconnectReason.loggedOut) { estado = 'sessao terminada no telemovel; apaga ./auth para emparelhar de novo'; return }"
assert a2 in s, "loggedOut"
novo = """      if (code === DisconnectReason.loggedOut && SO_VOZ() && !state.creds.registered) {
        // 17/12: credenciais a meio (QR expirou antes de ler) -> guardam-se e tenta-se de novo daqui a 1 h
        const destino = DIR + '/auth-falhada-' + new Date().toISOString().replace(/[:.]/g, '-')
        try { fs.renameSync(DIR + '/auth', destino); fs.mkdirSync(DIR + '/auth') } catch (e) { log('mover auth falhou', e.message) }
        estado = 'a espera de emparelhar (SO_VOZ): novo QR daqui a 1 h, ou ja com pedir-codigo + reinicio'
        log('AUTH_A_MEIO_GUARDADA', destino)
        setTimeout(() => process.exit(1), 3600000)   // o systemd volta a arrancar: auth limpa -> QR novo
        return
      }
""" + a2
s = s.replace(a2, novo, 1)
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("SO_VOZ v2 aplicado")
