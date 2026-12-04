import sys, qrcode
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import os
B = os.environ.get('CARTAZ_DIR', os.getcwd()).rstrip('/') + '/'
GOLD = (214, 178, 106)
WHITE = (255, 255, 255)

def font(name, size, var):
    f = ImageFont.truetype(B + 'fonts/' + name, size)
    f.set_variation_by_name(var)
    return f

def text_w(d, s, f, sp=0):
    return d.textlength(s, font=f) + sp * (len(s) - 1)

def draw_text(d, xy, s, f, fill, sp=0, anchor='la'):
    x, y = xy
    if sp == 0:
        d.text((x, y), s, font=f, fill=fill, anchor=anchor)
        return
    if anchor[0] == 'm':
        x -= text_w(d, s, f, sp) / 2
    for ch in s:
        d.text((x, y), ch, font=f, fill=fill, anchor='l' + anchor[1])
        x += d.textlength(ch, font=f) + sp

def fit(d, s, name, var, size, maxw, sp=0):
    while size > 10:
        f = font(name, size, var)
        if text_w(d, s, f, sp) <= maxw:
            return f
        size -= 2
    return f

def gradient(w, h, top_a, bot_a, color=(8, 6, 5)):
    g = Image.new('L', (1, h))
    for y in range(h):
        g.putpixel((0, y), int(top_a + (bot_a - top_a) * (y / max(h - 1, 1)) ** 1.4))
    g = g.resize((w, h))
    layer = Image.new('RGBA', (w, h), color + (0,))
    layer.putalpha(g)
    return layer

def logo_disc(size, ring=True):
    lg = Image.open(B + 'logo_preto.png').convert('RGBA').resize((size, size), Image.LANCZOS)
    pad = int(size * 0.06)
    out = Image.new('RGBA', (size + 2 * pad, size + 2 * pad), (0, 0, 0, 0))
    sh = Image.new('RGBA', out.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((pad, pad + pad // 3, pad + size, pad + size + pad // 3), fill=(0, 0, 0, 170))
    sh = sh.filter(ImageFilter.GaussianBlur(pad / 2))
    out.alpha_composite(sh)
    out.alpha_composite(lg, (pad, pad))
    if ring:
        dd = ImageDraw.Draw(out)
        r = max(3, size // 110)
        dd.ellipse((pad - r, pad - r, pad + size + r, pad + size + r), outline=GOLD + (255,), width=r)
    return out

def qr_card(url, size, radius=None):
    q = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_M, box_size=20, border=0)
    q.add_data(url); q.make(fit=True)
    qi = q.make_image(fill_color=(15, 12, 10), back_color='white').convert('RGB')
    inner = int(size * 0.84)
    qi = qi.resize((inner, inner), Image.NEAREST)
    card = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    radius = radius or size // 12
    ImageDraw.Draw(card).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=(255, 255, 255, 255))
    card.paste(qi, ((size - inner) // 2, (size - inner) // 2))
    return card

def bora_logo(width):
    lg = Image.open(B + 'bora_logo_transp.png').convert('RGBA')
    return lg.resize((width, int(lg.height * width / lg.width)), Image.LANCZOS)

def art(path, W, H, crop_top_frac):
    a = Image.open(path).convert('RGB')
    s = W / a.width
    a = a.resize((W, int(a.height * s)), Image.LANCZOS)
    extra = a.height - H
    top = int(extra * crop_top_frac)
    return a.crop((0, top, W, top + H)).convert('RGBA'), s, top
