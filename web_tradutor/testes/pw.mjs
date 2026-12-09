// Carrega o Playwright: do projeto, se existir; senão da instalação que já há no PC.
import { createRequire } from 'node:module';
const req = createRequire(import.meta.url);
let pw;
for (const p of ['playwright', 'C:/BoraLocal/projetosflutter/partsflow_demo/node_modules/playwright']) { try { pw = req(p); break; } catch {} }
if (!pw) throw new Error('Playwright não encontrado');
export const { chromium, webkit } = pw;
