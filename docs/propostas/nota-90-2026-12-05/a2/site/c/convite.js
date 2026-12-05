// Página do convite da Bora — boraguarda.com/c/<código>
// nota-90 · Adendo 2 (05/12/2026). Sem dependências e SEM chaves neste ficheiro.
//
// O que faz:
//  - iPhone  → App Store (antes mostra o código em grande, com botão de copiar:
//              a app lê-o da área de transferência no registo);
//  - Android → Play Store, com o código no "referrer" (a app lê-o ao abrir);
//  - computador → app.boraguarda.com/?c=<código>.
//  - Diz ao servidor que o link foi aberto (código, plataforma e dia; nada de
//    dados pessoais) e mostra só o PRIMEIRO nome de quem convidou.
//
// Configuração pública do site (NÃO escrever aqui): antes deste ficheiro, a
// página tem de ter `window.BORA_CONFIG = { supabaseUrl, supabaseKey }` com a
// configuração pública que o site já usa. Sem ela a página continua a levar a
// pessoa ao sítio certo; só não mostra o nome nem conta o clique.
(function (raiz) {
  'use strict';

  var PLAY = 'https://play.google.com/store/apps/details?id=pt.boraapp.bora';
  var APP_STORE = 'https://apps.apple.com/app/id6809954739';
  var WEB = 'https://app.boraguarda.com/';

  // A mesma forma que a app e o servidor aceitam.
  function normalizarCodigo(texto) {
    var c = String(texto == null ? '' : texto).trim().toUpperCase();
    return /^[A-Z0-9][A-Z0-9-]{2,31}$/.test(c) ? c : null;
  }

  function normalizarLoja(texto) {
    var v = String(texto == null ? '' : texto).trim();
    return /^[A-Za-z0-9_-]{1,64}$/.test(v) ? v : null;
  }

  // 'ios' | 'android' | 'outro' (computador e tudo o resto).
  function plataformaDe(userAgent, pontosDeToque) {
    var ua = String(userAgent || '');
    if (/android/i.test(ua)) return 'android';
    if (/iphone|ipad|ipod/i.test(ua)) return 'ios';
    // O iPad apresenta-se como Mac; distingue-se por ter ecrã de toque.
    if (/macintosh/i.test(ua) && Number(pontosDeToque) > 1) return 'ios';
    return 'outro';
  }

  // Lê o código do caminho (/c/<código>) e a loja opcional (?loja=<id>).
  function lerPedido(caminho, pesquisa) {
    var m = /\/c\/([^/?#]+)\/?$/.exec(String(caminho || ''));
    var bruto = null;
    if (m) {
      try { bruto = decodeURIComponent(m[1]); } catch (e) { bruto = null; }
    }
    var params = new URLSearchParams(String(pesquisa || ''));
    if (!bruto) bruto = params.get('c');
    return {
      codigo: normalizarCodigo(bruto),
      loja: normalizarLoja(params.get('loja')),
    };
  }

  // Para onde vai a pessoa. Sem código válido, vai à loja/app sem convite.
  function destino(pedido, plataforma) {
    var codigo = normalizarCodigo(pedido && pedido.codigo);
    var loja = normalizarLoja(pedido && pedido.loja);
    if (plataforma === 'ios') return APP_STORE;
    if (plataforma === 'android') {
      if (!codigo) return PLAY;
      var referrer = 'convite=' + codigo + (loja ? '&loja=' + loja : '');
      return PLAY + '&referrer=' + encodeURIComponent(referrer);
    }
    if (!codigo) return WEB;
    return WEB + '?c=' + encodeURIComponent(codigo) +
      (loja ? '&loja=' + encodeURIComponent(loja) : '');
  }

  // 500 → "5,00 €".
  function euros(centimos) {
    var n = Number(centimos);
    if (!isFinite(n)) return null;
    return (n / 100).toFixed(2).replace('.', ',') + ' €';
  }

  // Só o primeiro nome, e só letras: nunca apelidos, emails ou telefones.
  function primeiroNome(texto) {
    var p = String(texto == null ? '' : texto).trim().split(/\s+/)[0] || '';
    return /^[A-Za-zÀ-ÖØ-öø-ÿ'-]{2,30}$/.test(p) ? p : null;
  }

  // O que a página escreve, conforme o que o servidor respondeu.
  function textos(resposta, plataforma) {
    var r = resposta || {};
    var valido = r.valido === true && r.ativo === true;
    var nome = valido ? primeiroNome(r.primeiro_nome) : null;
    var premio = valido ? euros(r.premio_amigo_cents) : null;
    var minimo = valido ? euros(r.minimo_cents) : null;
    var titulo = nome
      ? nome + ' convidou-te para a Bora'
      : 'Bora: entregas na Guarda';
    var oferta = (premio && minimo && Number(r.premio_amigo_cents) > 0)
      ? 'Cria conta e ganha ' + premio + ' em Bora Tokens quando receberes o teu 1.º pedido (de ' + minimo + ' ou mais).'
      : 'Restaurantes, mercados e farmácias da Guarda, entregues em tua casa.';
    var botao = plataforma === 'ios'
      ? 'Copiar o código e abrir a App Store'
      : plataforma === 'android'
        ? 'Abrir na Play Store'
        : 'Abrir a Bora';
    return { titulo: titulo, oferta: oferta, botao: botao, comConvite: valido };
  }

  var api = {
    normalizarCodigo: normalizarCodigo,
    normalizarLoja: normalizarLoja,
    plataformaDe: plataformaDe,
    lerPedido: lerPedido,
    destino: destino,
    euros: euros,
    primeiroNome: primeiroNome,
    textos: textos,
  };

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = api; // testes em Node
    return;
  }
  raiz.BoraConvite = api;

  // ── Daqui para baixo só corre no navegador ────────────────────────────────
  function el(id) { return document.getElementById(id); }

  function abrirLink(pedido, plataforma) {
    var cfg = raiz.BORA_CONFIG || {};
    if (!pedido.codigo || !cfg.supabaseUrl || !cfg.supabaseKey || !raiz.fetch) {
      return Promise.resolve(null);
    }
    var limite = new Promise(function (ok) { setTimeout(function () { ok(null); }, 2500); });
    var pedidoRede = raiz.fetch(
      String(cfg.supabaseUrl).replace(/\/$/, '') + '/rest/v1/rpc/convite_abrir_link', {
        method: 'POST',
        keepalive: true,
        headers: {
          'Content-Type': 'application/json',
          apikey: cfg.supabaseKey,
          Authorization: 'Bearer ' + cfg.supabaseKey,
        },
        body: JSON.stringify({ p_codigo: pedido.codigo, p_plataforma: plataforma }),
      })
      .then(function (r) { return r.ok ? r.json() : null; })
      .catch(function () { return null; });
    return Promise.race([pedidoRede, limite]);
  }

  function copiar(texto) {
    if (raiz.navigator.clipboard && raiz.navigator.clipboard.writeText) {
      return raiz.navigator.clipboard.writeText(texto).then(
        function () { return true; }, function () { return false; });
    }
    return Promise.resolve(false);
  }

  function arrancar() {
    var pedido = lerPedido(raiz.location.pathname, raiz.location.search);
    var plataforma = plataformaDe(raiz.navigator.userAgent, raiz.navigator.maxTouchPoints);
    var para = destino(pedido, plataforma);
    var botao = el('abrir');
    botao.setAttribute('href', para);
    botao.textContent = textos(null, plataforma).botao;

    abrirLink(pedido, plataforma).then(function (resposta) {
      var t = textos(resposta, plataforma);
      el('titulo').textContent = t.titulo;
      el('oferta').textContent = t.oferta;
      botao.textContent = t.botao;

      // iPhone: o código em grande e o botão copia-o antes de ir à App Store
      // (a app lê-o no registo). Sem convite válido, vai direto.
      if (plataforma === 'ios' && pedido.codigo && (t.comConvite || resposta === null)) {
        el('codigo').textContent = pedido.codigo;
        el('bloco-codigo').hidden = false;
        botao.addEventListener('click', function (ev) {
          ev.preventDefault();
          copiar(pedido.codigo).then(function (ok) {
            el('nota').textContent = ok
              ? 'Código copiado. Ao criares conta na app, ele aparece já preenchido.'
              : 'Aponta o código: vais escrevê-lo ao criar conta na app.';
            setTimeout(function () { raiz.location.href = para; }, ok ? 600 : 2500);
          });
        });
        return;
      }
      // Android e computador: segue sozinho; o botão fica para quem preferir.
      setTimeout(function () { raiz.location.replace(para); }, 900);
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', arrancar);
  } else {
    arrancar();
  }
})(typeof window !== 'undefined' ? window : globalThis);
