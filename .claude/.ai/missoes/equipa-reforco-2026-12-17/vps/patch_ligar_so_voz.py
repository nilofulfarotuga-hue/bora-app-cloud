# -*- coding: utf-8 -*-
"""ligar.js (Baileys, /root/whatsapp-bora) — modo SO_VOZ (17/12/2026, equipa-reforco 4b).
O WhatsApp Web do PC nao aceita ficheiros por programa (4 vias provadas: v11g arrasto escondido, v11i arrasto
visivel, v11h input de anexo, v11j clique verdadeiro no Anexar). A Baileys manda notas de voz verdadeiras (ptt).
Com o ficheiro /root/whatsapp-bora/SO_VOZ:
  - nao trata mensagens recebidas (o PC continua a ser quem atende; nada de respostas a dobrar);
  - nao avisa o cerebro de "emparelhada" (o PC e o vigia_porta continuam como estao);
  - envia SO a fila /root/whatsapp-bora/voz_fila/<id>.json (+ <id>.ogg), escrita pelo voz_fila.py, e deixa o
    resultado em <id>.resultado.json. Esta fila nao obedece ao ENVIO_DESLIGADO (e so voz pedida pelo PC).
Uso: python3 patch_ligar_so_voz.py /root/whatsapp-bora/ligar.js"""
import io, sys

p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
if "SO_VOZ" in s:
    print("ja feito"); sys.exit(0)

a1 = "const ENVIO_DESLIGADO = () => fs.existsSync(DIR + '/ENVIO_DESLIGADO')"
assert a1 in s
s = s.replace(a1, a1 + "\n// 17/12/2026 (equipa-reforco 4b): SO_VOZ = esta porta so manda as notas de voz pedidas pelo PC (fila voz_fila)\n"
              "const SO_VOZ = () => fs.existsSync(DIR + '/SO_VOZ')\nconst VOZ_FILA = DIR + '/voz_fila'", 1)

a2 = "setInterval(despacharAssistente, 3000)"
assert a2 in s
fila = r"""setInterval(despacharAssistente, 3000)
// 17/12/2026: fila de notas de voz do PC (voz_fila.py escreve <id>.ogg + <id>.json; aqui sai como PTT verdadeiro)
let aEnviarVoz = false
async function despacharVoz() {
  if (aEnviarVoz || !sock || estado.indexOf('LIGADO') !== 0) return
  let nomes = []
  try { nomes = fs.readdirSync(VOZ_FILA).filter(n => /^[\w-]+\.json$/.test(n) && !n.endsWith('.resultado.json')) } catch { return }
  if (!nomes.length) return
  aEnviarVoz = true
  try {
    for (const n of nomes) {
      const id = n.replace(/\.json$/, '')
      const fim = (r) => { try { fs.writeFileSync(VOZ_FILA + '/' + id + '.resultado.json', JSON.stringify(Object.assign({ id, ts: new Date().toISOString() }, r))) } catch {} ; try { fs.unlinkSync(VOZ_FILA + '/' + n) } catch {} }
      try {
        const item = JSON.parse(fs.readFileSync(VOZ_FILA + '/' + n, 'utf8'))
        const numero = String(item.numero || '').replace(/\D/g, '')
        if (!numero) { fim({ ok: false, erro: 'sem numero' }); continue }
        const jid = jidsPorNumero[numero] || (numero + '@s.whatsapp.net')
        const voz = fs.readFileSync(VOZ_FILA + '/' + id + '.ogg')
        await sock.sendPresenceUpdate('recording', jid)
        await new Promise(res => setTimeout(res, 1500))
        const res = await sock.sendMessage(jid, { audio: voz, mimetype: 'audio/ogg; codecs=opus', ptt: true })
        await sock.sendPresenceUpdate('paused', jid)
        const idWa = res && res.key && res.key.id
        if (!idWa) throw new Error('o WhatsApp nao devolveu id da mensagem')
        guardarEnviada(idWa, res.message || { conversation: '[nota de voz]' }, numero, id)
        fim({ ok: true, msg_id: idWa, numero, bytes: voz.length })
        log('VOZ_ENVIADA', numero, idWa, voz.length + ' bytes')
      } catch (e) { fim({ ok: false, erro: String(e.message || e).slice(0, 200) }); log('VOZ_FALHOU', id, e.message) }
    }
  } finally { aEnviarVoz = false }
}
setInterval(despacharVoz, 2000)"""
s = s.replace(a2, fila, 1)

a3 = "      postJson('/emparelhada', { ligada: true, porta: 'vps-baileys' }, 8000).catch((e) => log('emparelhada falhou:', e.message))"
assert a3 in s
s = s.replace(a3, "      if (SO_VOZ()) log('SO_VOZ: emparelhada sem avisar o cerebro (o PC continua a atender)')\n      else " + a3.lstrip(), 1)

a4 = "    if (type !== 'notify') return\n    for (const m of messages) { try { await tratar(m) } catch (e) { log('tratar falhou', e.message) } }"
assert a4 in s
s = s.replace(a4, "    if (type !== 'notify') return\n    if (SO_VOZ()) return   // 17/12: quem atende e o PC; esta porta so manda voz\n"
              "    for (const m of messages) { try { await tratar(m) } catch (e) { log('tratar falhou', e.message) } }", 1)
a5 = "  sock.ev.on('messages.upsert', async ({ messages, type }) => {\n"
assert a5 in s
s = s.replace(a5, a5 + "    if (SO_VOZ()) { if (type === 'notify') return }\n", 1)
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("SO_VOZ aplicado")
