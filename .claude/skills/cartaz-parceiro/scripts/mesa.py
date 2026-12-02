from compor import *
import os
S = 1181  # 10 cm a 300 dpi
URL = 'https://boraguarda.com/baixar?de=jyosmi-mesa'

def cartao(bg, kicker, l1, l2, linhas, nome, top_dark=200):
    im = bg.convert('RGBA')
    im.alpha_composite(gradient(S, 520, top_dark, 0), (0, 0))
    im.alpha_composite(gradient(S, 620, 0, 250), (0, S - 620))
    M = 56
    pn = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(pn).rounded_rectangle((M + 330 + 14, S - 330 - 70, S - 30, S - 30), radius=30, fill=(8, 6, 5, 190))
    im.alpha_composite(pn.filter(ImageFilter.GaussianBlur(16)))
    d = ImageDraw.Draw(im)
    lg = logo_disc(190)
    im.alpha_composite(lg, (M - 12, 44))
    x = M + 210
    draw_text(d, (x, 78), kicker, font('Montserrat.ttf', 27, b'SemiBold'), GOLD, sp=6)
    f1 = fit(d, l1, 'Cinzel.ttf', b'Bold', 66, S - x - M)
    f1 = fit(d, l2, 'Cinzel.ttf', b'Bold', f1.size, S - x - M)
    draw_text(d, (x, 118), l1, f1, WHITE)
    draw_text(d, (x, 118 + int(f1.size * 1.1)), l2, f1, GOLD)
    qs = 330
    qy = S - qs - 52
    im.alpha_composite(qr_card(URL, qs, radius=24), (M, qy))
    tx = M + qs + 44
    draw_text(d, (tx, qy + 6), 'APONTE A CÂMARA', font('Montserrat.ttf', 26, b'SemiBold'), GOLD, sp=6)
    yy = qy + 52
    for t, f in linhas:
        ff = fit(d, t, 'Montserrat.ttf', f[0], f[1], S - tx - M)
        draw_text(d, (tx, yy), t, ff, f[2])
        yy += int(ff.size * 1.3)
    bl = bora_logo(250)
    im.alpha_composite(bl, (tx - 6, qy + qs - bl.height + 4))
    im = im.convert('RGB')
    im.save(B + 'out/' + nome + '.jpg', quality=94, dpi=(300, 300))
    im.resize((S // 2, S // 2), Image.LANCZOS).save(B + 'out/prev_' + nome + '.jpg', quality=88)

src = B + 'arte/chatgpt_travessa_v1_x3.png'
if not os.path.exists(src):
    src = B + 'arte/chatgpt_travessa_v1.png'
a = Image.open(src).convert('RGB')
f = a.width / 1000
frente = a.crop((0, int(250 * f), a.width, int(1250 * f))).resize((S, S), Image.LANCZOS)
cartao(frente, 'GOSTOU DA REFEIÇÃO?', 'LEVE O JYOSMI', 'PARA CASA',
       [('Peça em casa pela app Bora', (b'Bold', 40, WHITE)), ('e reserve a próxima mesa.', (b'Medium', 34, (235, 228, 218)))],
       'mesa_frente', top_dark=235)

fa = Image.open(B + 'ref/fachada.jpg').convert('RGB')
w, h = fa.size
verso = fa.crop(((w - h) // 2, 0, (w - h) // 2 + h, h)).resize((S, S), Image.LANCZOS)
cartao(verso, 'NA PRÓXIMA VISITA', 'RESERVE A MESA', 'SEM TELEFONAR',
       [('Escolha o dia, a hora e a mesa', (b'Bold', 40, WHITE)), ('na app Bora. Sem custos.', (b'Medium', 34, (235, 228, 218)))],
       'mesa_verso', top_dark=150)
print('ok', src)
