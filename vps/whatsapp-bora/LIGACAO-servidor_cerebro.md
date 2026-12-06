# Cérebro do WhatsApp da loja (VPS) — vigia de atrasos

Onde corre: VPS srv1786862, serviço systemd `whatsapp-cerebro` (`/usr/bin/python3 /opt/whatsapp-bora/servidor_cerebro.py`).
O código do cérebro não está em git na VPS; esta pasta guarda as peças mudadas pela missão `vps-disco-cheio-04-12` (04/12/2026).

## O que mudou

- `cerebro/vigia_atrasos.py` (novo) — o vigia inteiro. Regras no cabeçalho do ficheiro.
- `public.whatsapp_avisos_atraso` (migração `supabase/migrations/20261204072903_whatsapp_avisos_atraso.sql`) — a marca "já avisado".
- `servidor_cerebro.py`, função `_cron()` — o bloco antigo dos atrasos foi trocado por este:

```python
            # VIGIA DE ATRASOS (04/12/2026, missao vps-disco-cheio-04-12): cerebro/vigia_atrasos.py
            if agora - ultimo_atrasos > 120:
                ultimo_atrasos = agora
                if not envio_desligado() and sou_a_porta_principal():
                    from cerebro import ferramentas_bot as FB, vigia_atrasos
                    media, n = FB._media_entrega_min()
                    viva = vigia_atrasos.vps_viva() if PORTA == "vps-baileys" else (time.time() - _ultimo_pendentes < 90)
                    vigia_atrasos.correr(media if n >= 3 else 45, PORTA, viva, emitir_e_registar, avisar, registar, numero_real)
```

- `cerebro/tarefas.py` `pedidos_atrasados()` e o ficheiro `_atrasos_avisados.json` deixaram de ser usados.
  Ficam no disco só para a história (cópia `servidor_cerebro.py.bak-vps-disco-cheio-20261204`).

## Provas

`python3 -m cerebro.vigia_atrasos` (na pasta `/opt/whatsapp-bora`) corre as provas sem rede: rejeitado,
entregue, cancelado, estado desconhecido, mais de 24 h e agendado ainda por chegar ficam de fora.
