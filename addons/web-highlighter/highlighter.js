(() => {
  if (globalThis.__hiveHighlighter) return;
  globalThis.__hiveHighlighter = true;
  const KEY = 'hive-highlights:' + location.origin + location.pathname;
  const load = () => { try { return JSON.parse(localStorage.getItem(KEY) || '[]'); } catch { return []; } };
  const save = (list) => { try { localStorage.setItem(KEY, JSON.stringify(list.slice(-100))); } catch {} };
  const applyAnchor = (a) => {
    if (!a?.exact || document.querySelector(`mark[data-hive-hl="${CSS.escape(a.id)}"]`)) return;
    const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = w.nextNode())) {
      const txt = node.nodeValue || '', idx = txt.indexOf(a.exact);
      if (idx < 0 || node.parentElement?.closest('script,style,textarea,input,mark[data-hive-hl]')) continue;
      if (a.prefix && !txt.slice(0, idx).endsWith(a.prefix.slice(-8)) && idx > 0) continue;
      const r = document.createRange();
      r.setStart(node, idx); r.setEnd(node, idx + a.exact.length);
      const m = document.createElement('mark');
      m.dataset.hiveHl = a.id;
      m.style.cssText = 'background:rgba(240,180,58,.32);color:inherit;border-bottom:1.5px solid #f0b43a;border-radius:2px;cursor:pointer;padding:0 1px';
      m.title = 'Hive highlight (click to remove)';
      m.onclick = (e) => { e.stopPropagation(); const p = m.parentNode; while (m.firstChild) p.insertBefore(m.firstChild, m); m.remove(); save(load().filter((x) => x.id !== a.id)); };
      try { r.surroundContents(m); return; } catch {}
    }
  };
  load().forEach(applyAnchor);
  const host = document.createElement('div');
  host.style.cssText = 'position:fixed;z-index:2147483647;display:none';
  const rootEl = host.attachShadow({ mode: 'open' });
  rootEl.innerHTML = '<button style="background:#1c1916;color:#f6f1e6;border:1px solid #48413a;border-radius:999px;padding:6px 12px;font:600 12px/1 system-ui,sans-serif;cursor:pointer;box-shadow:0 6px 20px rgba(0,0,0,.45)">Highlight & Save</button>';
  const btn = rootEl.querySelector('button');
  document.documentElement.appendChild(host);
  let curRange = null, curText = '';
  const hide = () => { host.style.display = 'none'; curRange = null; curText = ''; };
  document.addEventListener('mouseup', () => setTimeout(() => {
    const sel = window.getSelection();
    const t = String(sel || '').trim();
    if (!t || t.length < 3 || !sel.rangeCount) return hide();
    const r = sel.getRangeAt(0);
    if (r.commonAncestorContainer?.parentElement?.closest?.('input,textarea,[contenteditable]')) return hide();
    const rect = r.getBoundingClientRect();
    if (!rect.width && !rect.height) return hide();
    curRange = r.cloneRange(); curText = t;
    host.style.left = Math.max(8, Math.min(innerWidth - 150, rect.left + rect.width / 2 - 65)) + 'px';
    host.style.top = Math.max(8, rect.top - 38) + 'px';
    host.style.display = 'block';
  }, 10));
  document.addEventListener('mousedown', (e) => { if (!host.contains(e.target)) hide(); });
  btn.onclick = async () => {
    if (!curText || !curRange) return;
    const id = 'hl-' + Date.now().toString(36);
    const parentTxt = curRange.startContainer.nodeValue || '';
    const anchor = { id, exact: curText, prefix: parentTxt.slice(Math.max(0, curRange.startOffset - 16), curRange.startOffset), url: location.href, title: document.title };
    save([...load(), anchor]);
    applyAnchor(anchor);
    window.getSelection()?.removeAllRanges();
    hide();
    try {
      await fetch('http://127.0.0.1:8790/api/objects', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ kind: 'note', status: 'open', title: curText.slice(0, 120), data: { text: `${curText}\n${location.href}`, url: location.href, quote: curText, clip_kind: 'highlight', saved_at: Date.now() } }),
      });
    } catch {}
  };
})();
