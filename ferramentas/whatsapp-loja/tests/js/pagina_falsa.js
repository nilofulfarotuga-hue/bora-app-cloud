// Pagina falsa do WhatsApp Web (jsdom) para provar a extensao Vigia sem Chrome. Junta o que o jsdom nao tem
// (innerText, execCommand, createObjectURL) e um `chrome` falso que guarda o que a extensao pede ao servidor.
'use strict';
const fs = require('fs');
const path = require('path');
const { JSDOM, VirtualConsole } = require('jsdom');

const EXT = path.join(__dirname, '..', '..', 'vigia-whatsapp-bora');

const paginas = [];
function pararTodas() { for (const p of paginas.splice(0)) p(); }

function criarPagina(html, { localStorage = {}, respostas = {}, scripts = ['content.js'] } = {}) {
  const vc = new VirtualConsole();          // "Not implemented: navigation" etc. ficam calados
  const dom = new JSDOM(`<!DOCTYPE html><html><body>${html}</body></html>`, { url: 'https://web.whatsapp.com/', runScripts: 'outside-only', virtualConsole: vc });
  const w = dom.window;
  // temporizadores guardados: parar() desliga todos sem fechar a janela (fechar a janela partia o arranque da
  // extensao a meio, com "localStorage is not defined" depois do teste)
  const ids = { t: new Set(), i: new Set() };
  let parado = false;
  const [sT, sI, cT, cI] = [w.setTimeout.bind(w), w.setInterval.bind(w), w.clearTimeout.bind(w), w.clearInterval.bind(w)];
  w.setTimeout = (f, ms, ...a) => { if (parado) return 0; const id = sT(() => { ids.t.delete(id); f(...a); }, ms); ids.t.add(id); return id; };
  w.setInterval = (f, ms, ...a) => { if (parado) return 0; const id = sI(f, ms, ...a); ids.i.add(id); return id; };
  w.clearTimeout = (id) => { ids.t.delete(id); cT(id); };
  w.clearInterval = (id) => { ids.i.delete(id); cI(id); };
  const parar = () => { parado = true; for (const id of ids.t) cT(id); for (const id of ids.i) cI(id); ids.t.clear(); ids.i.clear(); };
  for (const [k, v] of Object.entries(localStorage)) w.localStorage.setItem(k, typeof v === 'string' ? v : JSON.stringify(v));
  Object.defineProperty(w.HTMLElement.prototype, 'innerText', {
    get() { return this.textContent; }, set(v) { this.textContent = v; }, configurable: true,
  });
  let focado = null;
  const focoOriginal = w.HTMLElement.prototype.focus;
  w.HTMLElement.prototype.focus = function () { focado = this; try { focoOriginal.call(this); } catch (_) {} };
  w.document.execCommand = (cmd, _ui, valor) => {
    const el = focado; if (!el) return false;
    if (cmd === 'insertText') el.textContent = (el.__selecionado ? '' : el.textContent) + valor;
    if (cmd === 'delete' && el.__selecionado) el.textContent = '';
    el.__selecionado = cmd === 'selectAll';
    return true;
  };
  w.getSelection = () => ({ removeAllRanges() {}, addRange() { if (focado) focado.__selecionado = true; } });
  w.URL.createObjectURL = () => 'blob:https://web.whatsapp.com/falso';
  const pedidos = [];
  const navegacoes = [];
  w.chrome = {
    runtime: {
      lastError: null,
      sendMessage(msg, cb) {
        pedidos.push(msg);
        const r = typeof respostas[msg.tipo] === 'function' ? respostas[msg.tipo](msg) : (respostas[msg.tipo] || { ok: true });
        setTimeout(() => cb && cb(r), 0);
      },
      connect() { return { onMessage: { addListener() {} }, onDisconnect: { addListener() {} }, postMessage() {}, disconnect() {} }; },
    },
  };
  paginas.push(parar);
  for (const s of scripts) w.eval(fs.readFileSync(path.join(EXT, s), 'utf8'));
  return { dom, w, doc: w.document, pedidos, navegacoes, parar };
}

const esperar = (ms) => new Promise((r) => setTimeout(r, ms));
async function ate(cond, ms = 8000, passo = 50) {
  const fim = Date.now() + ms;
  while (Date.now() < fim) { const v = cond(); if (v) return v; await esperar(passo); }
  return cond();
}

module.exports = { criarPagina, pararTodas, esperar, ate, EXT };
