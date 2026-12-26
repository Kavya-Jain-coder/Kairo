'use strict';
/* Streaming Markdown. Only blocks that changed are rebuilt, all HTML is sanitised, and
   remote images are never loaded (an answer can quote a web page, so nothing in it is trusted). */
const Doc = (() => {
  const esc = s => s.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const FADE = 420;

  marked.use({
    gfm: true, breaks: false,
    extensions: [
      {
        name: 'mathBlock', level: 'block',
        start: s => { const m = s.match(/\$\$|\\\[/); return m ? m.index : undefined; },
        tokenizer(s) { const m = /^\$\$([\s\S]+?)\$\$(?:\n|$)/.exec(s) || /^\\\[([\s\S]+?)\\\](?:\n|$)/.exec(s); if (m) return { type: 'mathBlock', raw: m[0], tex: m[1].trim() }; },
        renderer: t => `<div class="math" data-d="1" data-tex="${esc(t.tex)}"></div>`
      },
      {
        name: 'mathInline', level: 'inline',
        start: s => { const m = s.match(/\$|\\\(/); return m ? m.index : undefined; },
        // "$5 and $10" is money, not maths: no space inside the delimiters, no digit after the closer
        tokenizer(s) { const m = /^\$\$([^$\n]+?)\$\$/.exec(s) || /^\$(?![\s$])((?:\\.|[^$\\\n])+?)(?<!\s)\$(?!\d)/.exec(s) || /^\\\(([\s\S]+?)\\\)/.exec(s); if (m) return { type: 'mathInline', raw: m[0], tex: m[1].trim() }; },
        renderer: t => `<span class="math" data-tex="${esc(t.tex)}"></span>`
      }
    ]
  });

  function build(token, links) {
    const one = [token]; one.links = links;
    const el = document.createElement('div'); el.className = 'blk';
    el.append(DOMPurify.sanitize(marked.parser(one), {
      RETURN_DOM_FRAGMENT: true, ADD_ATTR: ['data-tex', 'data-d'],
      FORBID_TAGS: ['style', 'img', 'picture', 'video', 'audio', 'iframe', 'form', 'input', 'button', 'svg'], FORBID_ATTR: ['style', 'id', 'class', 'srcset']
    }));
    // DOMPurify drops our class names on purpose; recover the maths by its data attribute
    for (const m of el.querySelectorAll('[data-tex]')) { m.className = 'math'; try { katex.render(m.dataset.tex, m, { displayMode: !!m.dataset.d, throwOnError: false, strict: false, trust: false }); } catch { m.textContent = m.dataset.tex; } }
    for (const a of el.querySelectorAll('a')) {
      let host = ''; try { const u = new URL(a.getAttribute('href')); if (/^https?:$/.test(u.protocol)) host = u.hostname.replace(/^www\./, ''); } catch { }
      if (host) { a.title = a.href; a.dataset.url = a.href; } a.removeAttribute('href'); if (host) { a.tabIndex = 0; a.setAttribute('role', 'link'); }
    }
    for (const t of el.querySelectorAll('table')) { const w = document.createElement('div'); w.className = 'scroll'; t.replaceWith(w); w.append(t); }
    for (const p of el.querySelectorAll('pre')) {
      const w = document.createElement('figure'), bar = document.createElement('figcaption'), btn = document.createElement('button');
      bar.textContent = (token.lang || 'code').split(/\s/)[0]; btn.type = 'button'; btn.className = 'copy'; btn.textContent = 'Copy'; btn.dataset.copy = p.textContent;
      bar.append(btn); p.replaceWith(w); w.append(bar, p);
    }
    return el;
  }

  // New words settle in from bright; the negative delay lets the fade survive a re-render.
  function freshen(el, births, now) {
    if (!births.length) return;
    const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, { acceptNode: n => n.parentElement.closest('.math,figcaption') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT });
    const nodes = []; let at = 0, n; while ((n = walk.nextNode())) { nodes.push([n, at]); at += n.length; }
    for (const [node, off] of nodes) {
      if (!node.data.trim()) continue; // a span between list items would break `li + li`
      const cuts = births.filter(b => b.to > off && b.from < off + node.length); if (!cuts.length) continue;
      const s = node.data, f = document.createDocumentFragment(); let p = 0;
      for (const b of cuts) {
        const i = Math.max(p, b.from - off), j = Math.min(s.length, b.to - off); if (j <= i) continue;
        if (i > p) f.append(s.slice(p, i));
        const sp = document.createElement('span'); sp.className = 'fresh'; sp.style.animationDelay = -(now - b.t) + 'ms'; sp.textContent = s.slice(i, j); f.append(sp); p = j;
      }
      if (p < s.length) f.append(s.slice(p)); node.replaceWith(f);
    }
  }

  const plain = el => { let n = 0; const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, { acceptNode: x => x.parentElement.closest('.math,figcaption') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT }); while (w.nextNode()) n += w.currentNode.length; return n; };

  function render(box, text, animate) {
    const toks = marked.lexer(text), now = performance.now(); let i = 0;
    for (const t of toks) {
      if (t.type === 'space' || t.type === 'def') continue;
      let el = box.children[i];
      if (!el || el._raw !== t.raw) {
        const nw = build(t, toks.links); nw._raw = t.raw; const len = plain(nw);
        if (animate) {
          const old = el ? (el._births || []).filter(b => now - b.t < FADE) : [], was = el ? el._len || 0 : 0;
          nw._births = len > was ? [...old, { from: was, to: len, t: now }] : old; freshen(nw, nw._births, now);
        }
        nw._len = len; el ? el.replaceWith(nw) : box.append(nw);
      }
      i++;
    }
    while (box.children.length > i) box.lastChild.remove();
  }
  return { render };
})();
