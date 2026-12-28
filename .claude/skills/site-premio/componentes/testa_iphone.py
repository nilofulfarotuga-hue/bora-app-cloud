# Prova no iPhone (WebKit): python3 testa.py <pasta-site> <lang>. O servidor responde SEM Range, como os .pages.dev.
import asyncio,sys,functools,threading,http.server
from playwright.async_api import async_playwright
D,L=sys.argv[1],sys.argv[2]
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(s,*a):pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=D));threading.Thread(target=srv.serve_forever,daemon=True).start()
U=f'http://127.0.0.1:{srv.server_port}/?lang={L}'
async def main():
    async with async_playwright() as p:
        b=await p.webkit.launch(env={**__import__("os").environ,"GST_PLUGIN_PATH_1_0":"/usr/lib/x86_64-linux-gnu/gstreamer-1.0","GST_PLUGIN_PATH":"/usr/lib/x86_64-linux-gnu/gstreamer-1.0"})
        for nome,rm,rec in(('normal','no-preference',0),('reduzir','reduce',0),('poupanca','reduce',1)):
            c=await b.new_context(**p.devices['iPhone 13'],reduced_motion=rm);g=await c.new_page();er=[];g.on('pageerror',lambda e:er.append(str(e)))
            if rec: await g.add_init_script("HTMLMediaElement.prototype.play=()=>Promise.reject(new DOMException('x','NotAllowedError'))")
            await g.goto(U);await g.wait_for_timeout(5000)
            print('iPhone',nome,await g.evaluate("({modo:window.__FILME__,t:vd.currentTime,parado:vd.paused,larg:document.documentElement.scrollWidth})"),er)
            await g.screenshot(path=f'ip-{nome}.png');await c.close()
        await b.close()
        b=await p.chromium.launch(executable_path='/usr/bin/google-chrome')
        for n,w,h,l in(('d',1440,900,'pt'),('m',390,844,L),('s',360,640,'pt')):
            c=await b.new_context(viewport={'width':w,'height':h},device_scale_factor=1,is_mobile=w<800,has_touch=w<800);g=await c.new_page();er=[];g.on('pageerror',lambda e:er.append(str(e)))
            await g.goto(U.split('?')[0]+'?lang='+l);await g.wait_for_timeout(3500);await g.screenshot(path=f'shot-{n}-hero.png')
            await g.evaluate("(async()=>{for(let y=0;y<document.body.scrollHeight;y+=600){scrollTo(0,y);await new Promise(r=>setTimeout(r,60))}scrollTo(0,0)})()");await g.wait_for_timeout(900)
            print('Chrome',w,await g.evaluate("({modo:window.__FILME__,t:vd.currentTime,larg:document.documentElement.scrollWidth,H:document.body.scrollHeight,mas:[...document.images].filter(i=>i.src&&i.complete&&!i.naturalWidth).map(i=>i.src)})"),er)
            await g.screenshot(path=f'shot-{n}.png',full_page=True);await c.close()
        await b.close()
asyncio.run(main())
from PIL import Image
for n,w,H in(('d',800,1700),('m',390,1700)):
    i=Image.open(f'shot-{n}.png').convert('RGB');i=i.resize((w,int(i.height*w/i.width)))
    parts=[(0,1700),(1700,3400)] if n=='m' else [(0,1700)]
    parts+=[(i.height-H,i.height)] ;o=Image.new('RGB',((w+10)*len(parts),H),'white')
    for j,(a,z) in enumerate(parts):o.paste(i.crop((0,a,w,z)),(j*(w+10),0))
    o.save(f'sheet-{n}.jpg',quality=82)
o=Image.new('RGB',(1600,850),'white')
for j,f in enumerate(('ip-normal','ip-reduzir','ip-poupanca','shot-s-hero')):
    x=Image.open(f+'.png').convert('RGB');x=x.resize((390,int(x.height*390/x.width)));o.paste(x,(j*400,0))
o.save('sheet-ip.jpg',quality=84)
