from compor import *
import os
W, H = 2480, 3508
k = W / 3508
src = B + 'arte/chatgpt_travessa_v1_x3.png'
if not os.path.exists(src):
    src = B + 'arte/chatgpt_travessa_v1.png'
im, s, top = art(src, W, H, 1.0)
im.alpha_composite(gradient(W, int(1500 * k), 150, 0), (0, 0))
im.alpha_composite(gradient(W, int(1350 * k), 0, 248), (0, H - int(1350 * k)))
d = ImageDraw.Draw(im)
M = int(230 * k)
lg = logo_disc(int(560 * k))
im.alpha_composite(lg, (M - int(34 * k), int(150 * k)))
y = int(780 * k)
draw_text(d, (M, y), 'TAKEAWAY E ENTREGA', font('Montserrat.ttf', int(54 * k), b'SemiBold'), GOLD, sp=int(14 * k))
f1 = fit(d, 'PEÇA O SEU SUSHI', 'Cinzel.ttf', b'Bold', int(168 * k), int(1580 * k))
draw_text(d, (M, y + int(90 * k)), 'PEÇA O SEU SUSHI', f1, WHITE)
f2 = fit(d, 'PELO WHATSAPP', 'Cinzel.ttf', b'Bold', f1.size, int(1580 * k))
draw_text(d, (M, y + int(90 * k) + int(f1.size * 1.12)), 'PELO WHATSAPP', f2, GOLD)
yy = y + int(90 * k) + int(f1.size * 1.12) * 2 + int(20 * k)
draw_text(d, (M, yy), 'Escreva-nos o que lhe apetece. Nós tratamos do resto.', font('Montserrat.ttf', int(52 * k), b'Medium'), (245, 238, 228))
qs = int(580 * k)
qy = H - qs - int(120 * k)
pn = Image.new('RGBA', (W, H), (0, 0, 0, 0))
ImageDraw.Draw(pn).rounded_rectangle((M + qs + int(30 * k), qy - int(50 * k), W - int(120 * k), H - int(70 * k)), radius=int(60 * k), fill=(8, 6, 5, 175))
im.alpha_composite(pn.filter(ImageFilter.GaussianBlur(40 * k)))
d = ImageDraw.Draw(im)
im.alpha_composite(qr_card('https://wa.me/351967420088?text=Ol%C3%A1%20Jyosmi!%20Quero%20fazer%20um%20pedido.', qs), (M, qy))
x = M + qs + int(90 * k)
draw_text(d, (x, qy + int(20 * k)), 'APONTE A CÂMARA OU ESCREVA PARA', font('Montserrat.ttf', int(46 * k), b'SemiBold'), GOLD, sp=int(10 * k))
# ícone de mensagem verde + número
ic = int(120 * k)
icy = qy + int(110 * k)
d.ellipse((x, icy, x + ic, icy + ic), fill=(37, 211, 102))
cx, cy, r = x + ic / 2, icy + ic / 2, ic * 0.26
d.rounded_rectangle((cx - r * 1.25, cy - r, cx + r * 1.25, cy + r * 0.85), radius=int(r * 0.6), outline=WHITE, width=max(3, int(ic * 0.07)))
d.polygon([(cx - r * 0.9, cy + r * 0.6), (cx - r * 1.3, cy + r * 1.35), (cx - r * 0.2, cy + r * 0.85)], fill=WHITE)
fn = fit(d, '967 420 088', 'Montserrat.ttf', b'ExtraBold', int(130 * k), W - x - ic - int(60 * k) - M)
draw_text(d, (x + ic + int(36 * k), icy + ic / 2), '967 420 088', fn, WHITE, anchor='lm')
draw_text(d, (x, icy + ic + int(40 * k)), 'WhatsApp do Jyosmi Sushi', font('Montserrat.ttf', int(50 * k), b'Medium'), (235, 228, 218))
bl = bora_logo(int(560 * k))
im.alpha_composite(bl, (x - int(10 * k), qy + qs - bl.height + int(10 * k)))
draw_text(d, (W - M, qy + qs - int(30 * k)), 'Parceiro Bora', font('Montserrat.ttf', int(40 * k), b'Medium'), (220, 212, 200), anchor='rs')
im = im.convert('RGB')
im.save(B + 'out/A4_whatsapp.jpg', quality=93, dpi=(300, 300))
im.resize((W // 4, H // 4), Image.LANCZOS).save(B + 'out/prev_A4.jpg', quality=88)
print('ok', src)
