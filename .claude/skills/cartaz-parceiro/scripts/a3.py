from compor import *
import os
W, H = 3508, 4961
src = B + 'arte/chatgpt_travessa_v1_x3.png'
if not os.path.exists(src):
    src = B + 'arte/chatgpt_travessa_v1.png'
im, s, top = art(src, W, H, 1.0)
d0 = ImageDraw.Draw(im)
# legibilidade: topo e banda de baixo
im.alpha_composite(gradient(W, 1500, 150, 0), (0, 0))
im.alpha_composite(gradient(W, 1350, 0, 248), (0, H - 1350))
d = ImageDraw.Draw(im)
M = 230
# logo
lg = logo_disc(560)
im.alpha_composite(lg, (M - 34, 150))
# título
y = 780
draw_text(d, (M, y), 'NOVIDADE NA GUARDA', font('Montserrat.ttf', 54, b'SemiBold'), GOLD, sp=14)
f1 = fit(d, 'A ARTE DO SUSHI', 'Cinzel.ttf', b'Bold', 168, 1580)
draw_text(d, (M, y + 90), 'A ARTE DO SUSHI', f1, WHITE)
f2 = fit(d, 'AGORA EM CASA', 'Cinzel.ttf', b'Bold', 168, 1580)
draw_text(d, (M, y + 90 + int(f1.size * 1.12)), 'AGORA EM CASA', f2, GOLD)
yy = y + 90 + int(f1.size * 1.12) * 2 + 20
fs = font('Montserrat.ttf', 52, b'Medium')
for line in ['Peça em casa ou reserve a mesa, pela app Bora.']:
    draw_text(d, (M, yy), line, fs, (245, 238, 228))
    yy += 72
# banda de baixo
pn = Image.new('RGBA', (W, H), (0, 0, 0, 0))
ImageDraw.Draw(pn).rounded_rectangle((M + 580 + 30, H - 580 - 170, W - 120, H - 70), radius=60, fill=(8, 6, 5, 175))
pn = pn.filter(ImageFilter.GaussianBlur(40))
im.alpha_composite(pn)
d = ImageDraw.Draw(im)
qs = 580
qy = H - qs - 120
im.alpha_composite(qr_card('https://boraguarda.com/baixar?de=jyosmi', qs), (M, qy))
x = M + qs + 90
draw_text(d, (x, qy + 20), 'APONTE A CÂMARA', font('Montserrat.ttf', 50, b'SemiBold'), GOLD, sp=12)
fb = fit(d, 'Descarregue a app Bora', 'Montserrat.ttf', b'Bold', 104, W - x - M)
draw_text(d, (x, qy + 95), 'Descarregue a app Bora', fb, WHITE)
draw_text(d, (x, qy + 95 + fb.size + 34), 'Pedidos para casa  ·  Reserva de mesa  ·  Grátis', font('Montserrat.ttf', 50, b'Medium'), (235, 228, 218))
bl = bora_logo(620)
im.alpha_composite(bl, (x - 10, qy + qs - bl.height + 10))
fp = font('Montserrat.ttf', 40, b'Medium')
draw_text(d, (W - M, qy + qs - 30), 'iPhone  ·  Android  ·  Web', fp, (220, 212, 200), anchor='rs')
im = im.convert('RGB')
im.save(B + 'out/A3_peca_pela_app.jpg', quality=93, dpi=(300, 300))
im.resize((W // 5, H // 5), Image.LANCZOS).save(B + 'out/prev_A3.jpg', quality=88)
print('ok', src)
