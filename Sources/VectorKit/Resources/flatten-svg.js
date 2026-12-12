// SPDX-License-Identifier: Apache-2.0
// Swift-VectorKit SVG flattener. Load into a page that has rendered an SVG, then call
//
//   vectorKitFlattenSVG(svgElement, { vectorShadows: true })
//
// It turns browser-only SVG into static SVG that VectorRenderer draws like the browser:
// - every <foreignObject> becomes one <text> per line the browser laid out, at the measured
//   baseline, with its font, colour and decoration, plus <rect>s for label backgrounds; each
//   text gets the browser's width as textLength;
// - every computed style is written as a presentation attribute and <style> is removed, so
//   the SVG no longer depends on a CSS engine;
// - with vectorShadows (the default), CSS drop-shadow() filters become an offset, translucent
//   copy of the shape, because PDF can hold filters only as images.
// The element is changed in place; the function returns the number of foreignObjects replaced.
'use strict';

globalThis.vectorKitFlattenSVG = function (svg, options) {
  const vectorShadows = !options || options.vectorShadows !== false;
  const NS = 'http://www.w3.org/2000/svg';
  const canvas = document.createElement('canvas').getContext('2d');
  const transparent = (c) => !c || c === 'transparent' || /rgba\(.*,\s*0\)$/.test(c);
  let replaced = 0;
  for (const fo of [...svg.querySelectorAll('foreignObject')]) {
    const parent = fo.parentNode;
    const inv = parent.getScreenCTM().inverse();
    const toUser = (x, y) => new DOMPoint(x, y).matrixTransform(inv);
    const scale = Math.hypot(inv.a, inv.b);
    const group = document.createElementNS(NS, 'g');
    // Backgrounds (edge labels, highlighted spans).
    for (const el of fo.querySelectorAll('*')) {
      const cs = getComputedStyle(el);
      if (transparent(cs.backgroundColor)) continue;
      for (const r of el.getClientRects()) {
        if (r.width < 0.5 || r.height < 0.5) continue;
        const p = toUser(r.left, r.top);
        const rect = document.createElementNS(NS, 'rect');
        rect.setAttribute('x', p.x); rect.setAttribute('y', p.y);
        rect.setAttribute('width', r.width * scale); rect.setAttribute('height', r.height * scale);
        rect.setAttribute('fill', cs.backgroundColor);
        group.appendChild(rect);
      }
    }
    // Text: one <text> per laid-out line of every text node.
    const walker = document.createTreeWalker(fo, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.data;
      if (!text.trim()) continue;
      const cs = getComputedStyle(node.parentElement);
      if (cs.display === 'none' || cs.visibility === 'hidden') continue;
      // Text decoration propagates from ancestors without being inherited as a property.
      const decorations = new Set();
      for (let el = node.parentElement; el && el !== fo; el = el.parentElement) {
        const d = getComputedStyle(el).textDecorationLine;
        if (d && d !== 'none') d.split(' ').forEach((v) => decorations.add(v));
      }
      const lines = [];
      for (let i = 0; i < text.length; i++) {
        range.setStart(node, i); range.setEnd(node, i + 1);
        const r = range.getClientRects()[0];
        if (!r || r.width === 0 && /\s/.test(text[i])) continue;
        const line = lines[lines.length - 1];
        const newLine = !line || Math.abs(line.top - r.top) > r.height / 2;
        // A line starts at its first visible character: SVG renderers drop leading spaces.
        if (newLine && /\s/.test(text[i])) continue;
        if (newLine) lines.push({ top: r.top, bottom: r.bottom, left: r.left, right: r.right, start: i, end: i + 1 });
        else { line.end = i + 1; line.bottom = Math.max(line.bottom, r.bottom); if (!/\s/.test(text[i])) line.right = r.right; }
      }
      const font = `${cs.fontStyle} ${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily}`;
      canvas.font = font;
      for (const line of lines) {
        const content = text.slice(line.start, line.end).replace(/\s+$/, '');
        if (!content) continue;
        const m = canvas.measureText(content);
        const ascent = m.fontBoundingBoxAscent, descent = m.fontBoundingBoxDescent;
        const baseline = line.top + ((line.bottom - line.top) - (ascent + descent)) / 2 + ascent;
        const p = toUser(line.left, baseline);
        const t = document.createElementNS(NS, 'text');
        t.setAttribute('x', p.x); t.setAttribute('y', p.y);
        // Inline style: Mermaid's <style> rules would override presentation attributes.
        // Positions are left edges on the baseline; nothing may be inherited from Mermaid's groups.
        Object.assign(t.style, {
          fontFamily: cs.fontFamily, fontSize: `${parseFloat(cs.fontSize) * scale}px`, fontWeight: cs.fontWeight,
          fontStyle: cs.fontStyle, textDecoration: decorations.size ? [...decorations].join(' ') : 'none',
          fill: cs.color, stroke: 'none', textAnchor: 'start', dominantBaseline: 'alphabetic',
        });
        // The browser's width: renderers with other font matching still fit the laid-out box.
        t.setAttribute('textLength', (line.right - line.left) * scale);
        t.setAttribute('lengthAdjust', 'spacingAndGlyphs');
        t.setAttribute('xml:space', 'preserve');
        t.textContent = content;
        group.appendChild(t);
      }
    }
    parent.insertBefore(group, fo);
    fo.remove();
    replaced++;
  }
  // Inline computed styles so the SVG no longer depends on a CSS engine.
  const props = ['fill', 'fill-opacity', 'stroke', 'stroke-width', 'stroke-opacity', 'stroke-dasharray', 'stroke-linecap',
    'stroke-linejoin', 'opacity', 'font-family', 'font-size', 'font-weight', 'font-style', 'text-anchor', 'dominant-baseline',
    'marker-start', 'marker-end', 'display', 'visibility', 'filter', 'fill-rule', 'stroke-miterlimit', 'stroke-dashoffset', 'text-decoration-line', 'letter-spacing'];
  // Read every computed style first: removing a class changes the styles of its descendants.
  const elements = [...svg.querySelectorAll('*')].filter((el) => !['style', 'defs', 'title', 'desc', 'metadata'].includes(el.localName));
  const computed = elements.map((el) => {
    const cs = getComputedStyle(el);
    return props.map((p) => [p, cs.getPropertyValue(p)]);
  });
  elements.forEach((el, i) => {
    for (const [p, v] of computed[i]) {
      if (v === '' || (p === 'filter' && v === 'none')) continue;
      el.setAttribute(p === 'text-decoration-line' ? 'text-decoration' : p, v);
    }
    el.removeAttribute('style');
    el.removeAttribute('class');
  });
  svg.querySelectorAll('style').forEach((s) => s.remove());
  // CSS drop shadows become a vector copy of the shape: PDF writers rasterize filters.
  if (vectorShadows) {
    for (const el of [...svg.querySelectorAll('[filter^="drop-shadow("]')]) {
      const m = /^drop-shadow\((rgba?\([^)]*\)|#[0-9a-f]+|\w+)\s+(-?[\d.]+)px\s+(-?[\d.]+)px(?:\s+([\d.]+)px)?\)$/i.exec(el.getAttribute('filter'));
      el.removeAttribute('filter');
      if (!m) continue;
      const shadow = el.cloneNode(true);
      shadow.querySelectorAll('*').forEach((c) => { c.removeAttribute('id'); });
      shadow.removeAttribute('id');
      for (const node of [shadow, ...shadow.querySelectorAll('*')]) {
        if (node.localName === 'text') { node.remove(); continue; }
        if (node.getAttribute('fill') && node.getAttribute('fill') !== 'none') node.setAttribute('fill', m[1]);
        if (node.getAttribute('stroke') && node.getAttribute('stroke') !== 'none') node.setAttribute('stroke', m[1]);
      }
      shadow.setAttribute('opacity', '0.45');
      const t = shadow.getAttribute('transform') || '';
      shadow.setAttribute('transform', `translate(${m[2]} ${m[3]}) ${t}`);
      el.parentNode.insertBefore(shadow, el);
    }
  }
  return replaced;
};
