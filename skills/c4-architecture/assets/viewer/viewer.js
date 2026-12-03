const SVG_NS = 'http://www.w3.org/2000/svg';
const model = JSON.parse(document.getElementById('c4-model').textContent);
const index = indexModel(model);
const flows = model.flows ?? [];
const flowById = new Map(flows.map((flow) => [flow.id, flow]));
const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const narrowQuery = window.matchMedia('(max-width: 720px)');

const dom = Object.fromEntries(
  [
    'canvas', 'viewport', 'stage', 'crumbs', 'view-kind', 'flow-select', 'mode-diagram', 'mode-sequence', 'legend',
    'legend-toggle', 'labels-toggle', 'theme-toggle', 'flowbar', 'flow-name', 'flow-count', 'step-prev', 'step-play', 'step-next',
    'step-text', 'step-sub', 'step-dots', 'panel', 'panel-chips', 'panel-title', 'panel-tech', 'panel-body',
    'panel-close', 'tooltip', 'zoom-in', 'zoom-out', 'zoom-fit', 'model-source',
  ].map((id) => [id.replace(/-(\w)/g, (_, c) => c.toUpperCase()), document.getElementById(id)]),
);

const KIND_NAMES = { person: 'Person', system: 'Software system', container: 'Container', component: 'Component' };
const CHILD_NAMES = { system: ['container', 'containers'], container: ['component', 'components'] };
const RADIUS = { default: 10, webapp: 8, queue: 10, mobile: 18, person: 20 };
const NODE_W = 240;
const COMPACT_NODE_W = 200;
const SPACING = { roomy: { nodesep: 44, ranksep: 56, edgesep: 18 }, tight: { nodesep: 20, ranksep: 28, edgesep: 6 } };
const PAD = 14;
const MIN_ZOOM = 0.15;
const MAX_ZOOM = 3;
const READABLE_ZOOM = 0.7;
const DOUBLE_TAP_MS = 300;

const state = { focus: null, selected: null, flow: null, step: 0, mode: 'diagram', labels: false };
const viewCache = new Map();
let rendered = { key: null };
let transform = { x: 0, y: 0, k: 1 };
let userMoved = false;
let panelKey = null;
let playTimer = null;
let dotFrame = null;
let pendingFocus = null;
let focusFirstNode = false;
let pendingTap = null;
let tooltipTarget = null;
let lastSelected = null;
let theme = 'auto';

function setAttrs(node, attrs) {
  for (const [key, value] of Object.entries(attrs)) {
    if (value === undefined || value === null || value === false) continue;
    if (key === 'text') node.textContent = value;
    else if (key.startsWith('on')) node.addEventListener(key.slice(2), value);
    else node.setAttribute(key, value === true ? '' : String(value));
  }
  return node;
}

function h(tag, attrs = {}, children = []) {
  const node = setAttrs(document.createElement(tag), attrs);
  for (const child of [].concat(children)) if (child !== null && child !== undefined && child !== false) node.append(child);
  return node;
}

function s(tag, attrs = {}, children = []) {
  const node = setAttrs(document.createElementNS(SVG_NS, tag), attrs);
  for (const child of [].concat(children)) if (child) node.append(child);
  return node;
}

function round(n) {
  return Math.round(n * 10) / 10;
}

function plural(count, one, many = `${one}s`) {
  return `${count} ${count === 1 ? one : many}`;
}

const element = (id) => index.elements.get(id);
const nameOf = (id) => element(id).name;
const isWithin = (id, ancestor) => ancestry(index, id).includes(ancestor);

function kindName(el) {
  if (!el.external) return KIND_NAMES[el.kind];
  return el.kind === 'system' ? 'External system' : `External ${KIND_NAMES[el.kind].toLowerCase()}`;
}

function childLabel(id) {
  const [one, many] = CHILD_NAMES[element(id).kind];
  return plural(index.children.get(id).length, one, many);
}

function getView(focus) {
  const key = focus ?? '';
  if (!viewCache.has(key)) viewCache.set(key, deriveView(index, focus));
  return viewCache.get(key);
}

function viewHas(view, id) {
  return view.nodes.some((n) => n.id === id);
}

const measure = document.createElement('canvas').getContext('2d');
const family = getComputedStyle(document.body).fontFamily;
const FONT = {
  kind: `700 10.5px ${family}`,
  tech: `400 11px ${family}`,
  name: `600 15px ${family}`,
  desc: `400 12.5px ${family}`,
  edge: `500 12px ${family}`,
  edgeTech: `400 11px ${family}`,
  badge: `700 11.5px ${family}`,
  boundary: `700 13px ${family}`,
  seqName: `600 14px ${family}`,
  seqMeta: `600 11px ${family}`,
  msg: `500 12.5px ${family}`,
  msgData: `400 11.5px ${family}`,
};

function textWidth(text, font) {
  measure.font = font;
  return measure.measureText(text).width;
}

function fitText(text, font, max) {
  if (textWidth(text, font) <= max) return text;
  let cut = text;
  while (cut.length > 1 && textWidth(`${cut}…`, font) > max) cut = cut.slice(0, -1);
  return `${cut.trimEnd()}…`;
}

function wrapText(text, font, max, maxLines) {
  const lines = [];
  let line = '';
  for (const word of text.split(/\s+/).filter(Boolean)) {
    const candidate = line ? `${line} ${word}` : word;
    if (!line || textWidth(candidate, font) <= max) line = candidate;
    else {
      lines.push(line);
      line = word;
    }
  }
  if (line) lines.push(line);
  if (lines.length > maxLines) {
    const kept = lines.slice(0, maxLines);
    kept[maxLines - 1] = fitText(`${kept[maxLines - 1]} ${lines[maxLines]}`, font, max);
    return kept;
  }
  return lines.map((l) => fitText(l, font, max));
}

function roundedRect(x, y, w, h, r) {
  return `M${x + r},${y} H${x + w - r} A${r},${r} 0 0 1 ${x + w},${y + r} V${y + h - r} A${r},${r} 0 0 1 ${x + w - r},${y + h} H${x + r} A${r},${r} 0 0 1 ${x},${y + h - r} V${y + r} A${r},${r} 0 0 1 ${x + r},${y} Z`;
}

function shapePath(geo, dx = 0, dy = 0) {
  const { w, h } = geo;
  if (geo.shape === 'database') {
    return `M${dx},${dy + 9} A${w / 2},9 0 0 1 ${dx + w},${dy + 9} V${dy + h - 9} A${w / 2},9 0 0 1 ${dx},${dy + h - 9} Z`;
  }
  return roundedRect(dx, dy, w, h, RADIUS[geo.look]);
}

function nodeGeometry(id, compact) {
  const el = element(id);
  const shape = el.shape ?? 'default';
  const look = el.kind === 'person' && shape === 'default' ? 'person' : shape;
  const glyph = look === 'person' || look === 'queue' || look === 'mobile';
  const top = shape === 'database' || shape === 'webapp' ? 16 : 0;
  const width = compact ? COMPACT_NODE_W : NODE_W;
  const inner = width - PAD * 2;
  const kind = fitText(kindName(el).toUpperCase(), FONT.kind, inner - (glyph ? 26 : 0));
  const nameLines = wrapText(el.name, FONT.name, inner, 2);
  const tech = el.technology ? fitText(el.technology, FONT.tech, inner) : null;
  const descLines = compact ? [] : wrapText(el.description, FONT.desc, inner, 3);
  const more = hasChildren(index, id) ? `${childLabel(id)} inside ›` : null;
  const kindY = top + (compact ? 20 : 24);
  const nameY = kindY + (compact ? 19 : 21);
  let y = nameY + (nameLines.length - 1) * 19;
  const techY = tech ? (y += compact ? 16 : 17) : null;
  const descY = y + 19;
  if (descLines.length) y = descY + (descLines.length - 1) * 16.5;
  const moreY = more ? (y += compact ? 20 : 24) : null;
  const h = Math.ceil(y + (shape === 'database' ? 22 : compact ? 12 : 16));
  return { id, shape, look, glyph, top, w: width, h, kind, nameLines, tech, descLines, more, kindY, nameY, techY, descY, moreY };
}

function glyph(geo) {
  const x = geo.w - PAD - 18;
  const y = geo.top + 12;
  if (geo.look === 'person') {
    return [
      s('circle', { class: 'glyph', cx: x + 9, cy: y + 4, r: 4 }),
      s('path', { class: 'glyph', d: `M${x + 1},${y + 17} C${x + 1},${y + 9} ${x + 17},${y + 9} ${x + 17},${y + 17}` }),
    ];
  }
  if (geo.look === 'queue') {
    return [
      s('rect', { class: 'glyph', x, y: y + 3, width: 18, height: 11, rx: 5.5 }),
      s('path', { class: 'glyph', d: `M${x + 6},${y + 3} V${y + 14} M${x + 12},${y + 3} V${y + 14}` }),
    ];
  }
  return [
    s('rect', { class: 'glyph', x: x + 4, y, width: 11, height: 17, rx: 2.5 }),
    s('path', { class: 'glyph', d: `M${x + 8},${y + 14} H${x + 11}` }),
  ];
}

function nodeLabel(el) {
  const parts = [`${kindName(el)}: ${el.name}.`, el.technology ? `${el.technology}.` : '', el.description];
  if (el.confidence === 'inferred') parts.push('Inferred.');
  if (hasChildren(index, el.id)) parts.push(`Contains ${childLabel(el.id)}; press Enter to open.`);
  return parts.filter(Boolean).join(' ');
}

function focusNode(node) {
  node.g.querySelector('.focus-ring')?.focus({ preventScroll: true });
}

function kindClasses(el, base) {
  const classes = [base, `kind-${el.kind}`];
  if (el.external) classes.push('external');
  if (el.confidence === 'inferred') classes.push('inferred');
  return classes.join(' ');
}

function drawNode(geo, cx, cy) {
  const el = element(geo.id);
  const g = s('g', {
    class: kindClasses(el, 'node'),
    transform: `translate(${round(cx - geo.w / 2)},${round(cy - geo.h / 2)})`,
    'data-node': geo.id,
  });
  if (geo.more) g.append(s('path', { class: 'stack', d: shapePath(geo, 6, 6) }));
  g.append(s('path', { class: 'box', d: shapePath(geo) }));
  if (geo.shape === 'database') g.append(s('path', { class: 'rim', d: `M0,9 A${geo.w / 2},9 0 0 0 ${geo.w},9` }));
  if (geo.shape === 'webapp') {
    g.append(s('path', { class: 'rim', d: `M0,16 H${geo.w}` }));
    for (const x of [12, 20, 28]) g.append(s('circle', { class: 'glyph-dot', cx: x, cy: 8, r: 2.2 }));
  }
  if (geo.glyph) g.append(...glyph(geo));
  g.append(s('text', { class: 'kind-label', x: PAD, y: geo.kindY, text: geo.kind }));
  geo.nameLines.forEach((line, i) => g.append(s('text', { class: 'name', x: PAD, y: geo.nameY + i * 19, text: line })));
  if (geo.tech) g.append(s('text', { class: 'tech-label', x: PAD, y: geo.techY, text: geo.tech }));
  geo.descLines.forEach((line, i) => g.append(s('text', { class: 'desc', x: PAD, y: round(geo.descY + i * 16.5), text: line })));
  if (geo.more) g.append(s('text', { class: 'more', x: PAD, y: geo.moreY, text: geo.more }));
  const extra = geo.more ? 6 : 0;
  g.append(
    s('rect', {
      class: 'focus-ring',
      x: -5,
      y: -5,
      width: geo.w + 10 + extra,
      height: geo.h + 10 + extra,
      rx: 14,
      tabindex: '0',
      role: 'button',
      'aria-label': nodeLabel(el),
    }),
  );
  return g;
}

function edgeGeometry(edge) {
  const lines = wrapText(edge.label, FONT.edge, 150, 2);
  const tech = edge.technology ? fitText(`[${edge.technology}]`, FONT.edgeTech, 150) : null;
  const widths = lines.map((l) => textWidth(l, FONT.edge));
  if (tech) widths.push(textWidth(tech, FONT.edgeTech));
  return { lines, tech, w: Math.ceil(Math.max(...widths) + 16), h: lines.length * 15 + (tech ? 14 : 0) + 9 };
}

function curve(points) {
  const p = points.map((pt) => ({ x: round(pt.x), y: round(pt.y) }));
  let d = `M${p[0].x},${p[0].y}`;
  if (p.length === 2) return `${d} L${p[1].x},${p[1].y}`;
  for (let i = 1; i < p.length - 1; i += 1) {
    const end = i === p.length - 2 ? p[i + 1] : { x: round((p[i].x + p[i + 1].x) / 2), y: round((p[i].y + p[i + 1].y) / 2) };
    d += ` Q${p[i].x},${p[i].y} ${end.x},${end.y}`;
  }
  return d;
}

function layoutGraph(view, rankdir, geos, labels, spacing, acyclicer) {
  const g = new dagre.graphlib.Graph({ compound: true, multigraph: true });
  g.setGraph({ rankdir, acyclicer, ...spacing, marginx: 36, marginy: 36 });
  g.setDefaultEdgeLabel(() => ({}));
  for (const b of view.boundaries) g.setNode(`b:${b.id}`, {});
  for (const b of view.boundaries) if (b.parent) g.setParent(`b:${b.id}`, `b:${b.parent}`);
  for (const n of view.nodes) {
    const geo = geos.get(n.id);
    g.setNode(`n:${n.id}`, { width: geo.w + (geo.more ? 6 : 0), height: geo.h + (geo.more ? 6 : 0) });
    if (n.parent) g.setParent(`n:${n.id}`, `b:${n.parent}`);
  }
  const ends = new Map();
  for (const e of view.edges) {
    const label = labels.get(e.id);
    const upward = element(e.to).kind === 'person' && element(e.from).kind !== 'person';
    const [v, w] = upward ? [e.to, e.from] : [e.from, e.to];
    ends.set(e.id, { v: `n:${v}`, w: `n:${w}`, name: e.id, upward });
    g.setEdge(`n:${v}`, `n:${w}`, label ? { width: label.w, height: label.h, labelpos: 'c' } : {}, e.id);
  }
  dagre.layout(g);
  return { g, ends, rankdir };
}

function fitScale(width, height) {
  const rect = dom.canvas.getBoundingClientRect();
  const insets = overlayInsets(rect);
  return Math.min((rect.width - insets.left - insets.right) / width, (rect.height - insets.top - insets.bottom) / height);
}

function labelsAlwaysShown(view) {
  return !isDenseView(view) || state.labels;
}

function edgeLabelNode(label, x, y, edgeId) {
  const group = s('g', { class: 'edge-label', transform: `translate(${round(x - label.w / 2)},${round(y - label.h / 2)})` });
  if (edgeId) group.setAttribute('data-label-for', edgeId);
  group.append(s('rect', { class: 'label-bg', width: label.w, height: label.h, rx: 6 }));
  label.lines.forEach((text, i) => {
    group.append(s('text', { class: 'label-text', x: label.w / 2, y: 16 + i * 15, 'text-anchor': 'middle', text }));
  });
  if (label.tech) {
    group.append(s('text', { class: 'label-tech', x: label.w / 2, y: 16 + label.lines.length * 15 - 1, 'text-anchor': 'middle', text: label.tech }));
  }
  return group;
}

function renderDiagram(view) {
  const labelled = labelsAlwaysShown(view);
  const dense = isDenseView(view);
  const spacing = dense ? SPACING.tight : SPACING.roomy;
  const geos = new Map(view.nodes.map((n) => [n.id, nodeGeometry(n.id, dense)]));
  const labels = new Map(view.edges.map((e) => [e.id, edgeGeometry(e)]));
  const acyclicers = dense ? ['dfs', 'greedy'] : ['dfs'];
  const { g, ends, rankdir } = acyclicers
    .flatMap((acyclicer) => ['TB', 'LR'].map((dir) => layoutGraph(view, dir, geos, labelled ? labels : new Map(), spacing, acyclicer)))
    .reduce((best, next) => {
      const a = best.g.graph();
      const b = next.g.graph();
      if (narrowQuery.matches) return b.width < a.width ? next : best;
      return fitScale(b.width, b.height) > fitScale(a.width, a.height) * 1.08 ? next : best;
    });

  const boundaryLayer = s('g', { class: 'boundaries' });
  const edgeLayer = s('g', { class: labelled ? 'edges' : 'edges unlabelled' });
  const nodeLayer = s('g', { class: 'nodes' });
  const overlay = s('g', { class: 'overlay' });
  for (const b of view.boundaries) {
    const box = g.node(`b:${b.id}`);
    const el = element(b.id);
    const x = box.x - box.width / 2 - 4;
    const y = box.y - box.height / 2 - 4;
    const kind = ` [${kindName(el)}]`;
    const title = fitText(el.name, FONT.boundary, Math.max(60, box.width - 28 - textWidth(kind, FONT.boundary)));
    boundaryLayer.append(
      s('g', { class: 'boundary' }, [
        s('rect', { class: 'frame', x: round(x), y: round(y), width: round(box.width + 8), height: round(box.height + 8), rx: 14 }),
        s('text', { class: 'title', x: round(x + 14), y: round(y + 20) }, [s('tspan', { text: title }), s('tspan', { class: 'subtitle', text: kind })]),
      ]),
    );
  }
  const edges = new Map();
  for (const e of view.edges) {
    const end = ends.get(e.id);
    const data = g.edge(end);
    const label = labels.get(e.id);
    const d = curve(end.upward ? data.points.slice().reverse() : data.points);
    const line = s('path', { class: 'line', d });
    const group = s('g', { class: `edge${e.async ? ' async' : ''}`, 'data-edge': e.id }, [s('path', { class: 'hit', d }), line]);
    if (labelled) group.append(edgeLabelNode(label, data.x, data.y));
    edgeLayer.append(group);
    edges.set(e.id, { g: group, line, geo: label, label: { x: data.x, y: data.y, w: label.w, h: label.h } });
  }
  const nodes = new Map();
  for (const n of view.nodes) {
    const box = g.node(`n:${n.id}`);
    const geo = geos.get(n.id);
    const extra = geo.more ? 3 : 0;
    const node = drawNode(geo, box.x - extra, box.y - extra);
    nodeLayer.append(node);
    nodes.set(n.id, { g: node, x: box.x - extra, y: box.y - extra, w: geo.w, h: geo.h });
  }
  dom.viewport.replaceChildren(boundaryLayer, edgeLayer, nodeLayer, overlay);
  if (!labelled) {
    for (const edge of edges.values()) {
      const mid = edge.line.getPointAtLength(edge.line.getTotalLength() / 2);
      edge.label.x = mid.x;
      edge.label.y = mid.y;
    }
  }
  const graph = g.graph();
  return { kind: 'diagram', rankdir, labelled, width: graph.width, height: graph.height, nodes, edges, overlay };
}

function stepOf(flow, seg) {
  return flow.steps[seg.steps[0]];
}

function segmentLabels(flow, seg) {
  return seg.steps.map((i) => flow.steps[i].label);
}

function renderSequence(view, flow) {
  const { segments, participants } = liftFlow(index, view, flow);
  const colW = Math.max(180, ...participants.map((id) => Math.min(280, textWidth(nameOf(id), FONT.seqName) + 44)));
  const left = 24;
  const headY = 20;
  const headH = 62;
  const bodyW = Math.max(participants.length * colW, 380);
  const xOf = (id) => left + participants.indexOf(id) * colW + colW / 2;
  const heads = s('g', { class: 'seq-heads' });
  for (const id of participants) {
    const el = element(id);
    const x = xOf(id);
    const w = colW - 20;
    heads.append(
      s('g', { class: kindClasses(el, 'seq-head'), 'data-head': id }, [
        s('rect', { class: 'box', x: round(x - w / 2), y: headY, width: w, height: headH, rx: el.kind === 'person' ? 18 : 10 }),
        s('text', { class: 'name', x: round(x), y: headY + 27, 'text-anchor': 'middle', text: fitText(el.name, FONT.seqName, w - 16) }),
        s('text', {
          class: 'meta',
          x: round(x),
          y: headY + 45,
          'text-anchor': 'middle',
          text: fitText([kindName(el), el.technology].filter(Boolean).join(' · '), FONT.seqMeta, w - 16),
        }),
      ]),
    );
  }
  const rowsLayer = s('g', { class: 'seq-rows' });
  const rows = [];
  let y = headY + headH + 22;
  let extraRight = 0;
  segments.forEach((seg, i) => {
    const number = String(i + 1);
    const row = s('g', { class: 'seq-row', 'data-seg': String(i) });
    const bg = s('rect', { class: 'row-bg', x: 4, y: y - 4, rx: 8 });
    row.append(bg);
    let rowH;
    if (seg.kind === 'step') {
      const step = stepOf(flow, seg);
      const xa = xOf(seg.from);
      const xb = xOf(seg.to);
      const dir = Math.sign(xb - xa);
      const span = Math.max(210, Math.abs(xb - xa) - 20);
      const labelLines = wrapText(step.label, FONT.msg, span, 2);
      const data = step.data ? fitText(step.data, FONT.msgData, span) : null;
      const mid = (xa + xb) / 2;
      labelLines.forEach((text, k) => row.append(s('text', { class: 'msg-label', x: round(mid), y: y + 14 + k * 16, 'text-anchor': 'middle', text })));
      const lineY = y + 14 + (labelLines.length - 1) * 16 + 14;
      const style = seg.reply || seg.async ? 'open' : 'sync';
      row.append(s('path', { class: `msg ${style}${seg.reply ? ' reply' : ''}`, d: `M${round(xa + dir * 12)},${lineY} H${round(xb - dir * 2)}` }));
      row.append(badge(number, xa, lineY, false));
      if (data) row.append(s('text', { class: 'msg-data', x: round(mid), y: lineY + 17, 'text-anchor': 'middle', text: data }));
      rowH = lineY - y + (data ? 26 : 14);
    } else if (seg.kind === 'internal') {
      const x = xOf(seg.element);
      const top = y + 8;
      const sub = fitText(segmentLabels(flow, seg).join(' → '), FONT.msgData, 300);
      row.append(s('path', { class: 'msg sync', d: `M${round(x + 10)},${top} H${round(x + 44)} V${top + 22} H${round(x + 12)}` }));
      row.append(badge(number, x, top, false));
      row.append(s('text', { class: 'msg-label', x: round(x + 54), y: top + 9, text: plural(seg.steps.length, 'internal step') }));
      row.append(s('text', { class: 'msg-data', x: round(x + 54), y: top + 26, text: sub }));
      extraRight = Math.max(extraRight, x + 54 + textWidth(sub, FONT.msgData) + 16 - (left + bodyW));
      rowH = 46;
    } else {
      const x0 = left + 10;
      const width = bodyW - 20;
      row.append(s('rect', { class: 'note-box', x: x0, y: y + 2, width, height: 42, rx: 8 }));
      row.append(badge(number, x0 + 18, y + 23, false));
      row.append(s('text', { class: 'msg-label', x: x0 + 36, y: y + 19, text: `${plural(seg.steps.length, 'step')} not shown at this level` }));
      row.append(s('text', { class: 'msg-data', x: x0 + 36, y: y + 35, text: fitText(segmentLabels(flow, seg).join(' → '), FONT.msgData, width - 50) }));
      rowH = 50;
    }
    bg.setAttribute('height', String(rowH));
    rows.push({ g: row, bg, y, h: rowH });
    rowsLayer.append(row);
    y += rowH + 6;
  });
  const width = left * 2 + bodyW + Math.max(0, extraRight);
  for (const row of rows) row.bg.setAttribute('width', String(round(width - 8)));
  const lifelines = s('g', { class: 'lifelines' });
  for (const id of participants) {
    lifelines.append(s('path', { class: 'lifeline', d: `M${round(xOf(id))},${headY + headH} V${y + 6}` }));
  }
  const overlay = s('g', { class: 'overlay' });
  dom.viewport.replaceChildren(lifelines, heads, rowsLayer, overlay);
  return { kind: 'sequence', width, height: y + 24, rows, heads, overlay };
}

function badge(text, cx, cy, current) {
  const w = Math.max(20, textWidth(text, FONT.badge) + 12);
  return s('g', { class: `badge${current ? ' current' : ''}` }, [
    s('rect', { class: 'pill', x: round(cx - w / 2), y: round(cy - 10), width: round(w), height: 20, rx: 10 }),
    s('text', { x: round(cx), y: round(cy + 4), 'text-anchor': 'middle', text }),
  ]);
}

function applyTransform() {
  dom.viewport.setAttribute('transform', `translate(${round(transform.x)},${round(transform.y)}) scale(${Number(transform.k.toPrecision(4))})`);
}

function overlayInsets(rect) {
  const insets = { top: 58, right: 16, bottom: 16, left: 16 };
  if (!dom.legend.hidden && !narrowQuery.matches) {
    insets.left = Math.max(insets.left, dom.legend.getBoundingClientRect().right - rect.left + 16);
  }
  if (!dom.flowbar.hidden && getComputedStyle(dom.flowbar).display !== 'none') {
    insets.bottom = Math.max(insets.bottom, rect.bottom - dom.flowbar.getBoundingClientRect().top + 12);
  }
  if (!dom.panel.hidden) {
    const panel = dom.panel.getBoundingClientRect();
    if (panel.top > rect.top + rect.height / 3) insets.bottom = Math.max(insets.bottom, rect.bottom - panel.top + 12);
    else insets.right = Math.max(insets.right, rect.right - panel.left + 12);
  }
  return insets;
}

function fit(overview = false) {
  if (!rendered.width) return;
  const rect = dom.canvas.getBoundingClientRect();
  const insets = overlayInsets(rect);
  const availW = Math.max(rect.width - insets.left - insets.right, 80);
  const availH = Math.max(rect.height - insets.top - insets.bottom, 80);
  let k = Math.min(availW / rendered.width, availH / rendered.height, 1);
  let y = insets.top + (availH - rendered.height * k) / 2;
  let alignLeft = false;
  if (!overview) {
    if (rendered.kind === 'sequence' && k < 0.6) {
      k = Math.min(availW / rendered.width, 1);
      y = insets.top;
    }
    if (narrowQuery.matches && k < READABLE_ZOOM) {
      k = READABLE_ZOOM;
      y = insets.top;
      alignLeft = true;
    }
  } else if (rendered.kind === 'sequence' && k < 0.6) {
    y = insets.top;
  }
  k = overview ? k : Math.max(k, MIN_ZOOM);
  const x = alignLeft ? insets.left : insets.left + (availW - rendered.width * k) / 2;
  transform = { x, y, k };
  applyTransform();
  userMoved = false;
}

function revealNode(node) {
  const rect = dom.canvas.getBoundingClientRect();
  const insets = overlayInsets(rect);
  const left = transform.x + (node.x - node.w / 2) * transform.k;
  const right = transform.x + (node.x + node.w / 2) * transform.k;
  const top = transform.y + (node.y - node.h / 2) * transform.k;
  const bottom = transform.y + (node.y + node.h / 2) * transform.k;
  const inside = left >= insets.left && right <= rect.width - insets.right && top >= insets.top && bottom <= rect.height - insets.bottom;
  if (inside) return;
  const cx = (insets.left + rect.width - insets.right) / 2;
  const cy = (insets.top + rect.height - insets.bottom) / 2;
  transform = { ...transform, x: transform.x + cx - (left + right) / 2, y: transform.y + cy - (top + bottom) / 2 };
  applyTransform();
}

function zoomAt(clientX, clientY, factor) {
  const rect = dom.canvas.getBoundingClientRect();
  const px = clientX - rect.left;
  const py = clientY - rect.top;
  const k = Math.min(MAX_ZOOM, Math.max(Math.min(MIN_ZOOM, transform.k), transform.k * factor));
  const wx = (px - transform.x) / transform.k;
  const wy = (py - transform.y) / transform.k;
  transform = { k, x: px - wx * k, y: py - wy * k };
  applyTransform();
  userMoved = true;
}

function zoomCenter(factor) {
  const rect = dom.canvas.getBoundingClientRect();
  zoomAt(rect.left + rect.width / 2, rect.top + rect.height / 2, factor);
}

function panBy(dx, dy) {
  transform = { ...transform, x: transform.x + dx, y: transform.y + dy };
  applyTransform();
  userMoved = true;
}

function hashFor(next) {
  const params = new URLSearchParams();
  if (next.focus) params.set('view', next.focus);
  if (next.flow) {
    params.set('flow', next.flow);
    params.set('step', String(next.step + 1));
  }
  if (next.mode === 'sequence' && next.flow) params.set('mode', 'sequence');
  if (next.selected) params.set('sel', next.selected);
  if (next.labels) params.set('labels', 'all');
  return params.toString();
}

function validSelection(selection, focus) {
  if (!selection) return false;
  if (selection.startsWith('edge:')) return getView(focus).edges.some((e) => e.id === selection.slice(5));
  return index.elements.has(selection);
}

function readHash() {
  const params = new URLSearchParams(location.hash.slice(1));
  const view = params.get('view');
  const focus = view && index.elements.has(view) && hasChildren(index, view) ? view : null;
  const flowParam = params.get('flow');
  const flow = flowParam && flowById.has(flowParam) ? flowParam : null;
  const stepNumber = Number.parseInt(params.get('step') ?? '1', 10);
  const step = flow && stepNumber >= 1 && stepNumber <= flowById.get(flow).steps.length ? stepNumber - 1 : 0;
  const mode = params.get('mode') === 'sequence' && flow ? 'sequence' : 'diagram';
  const selection = params.get('sel');
  return { focus, flow, step, mode, labels: params.get('labels') === 'all', selected: validSelection(selection, focus) ? selection : null };
}

function navigate(patch, push = false) {
  const next = { ...state, ...patch };
  const hash = hashFor(next);
  if (hash === location.hash.slice(1)) {
    Object.assign(state, next);
    update();
  } else if (push) {
    location.hash = hash;
  } else {
    location.replace(`#${hash}`);
  }
}

function select(selection) {
  navigate({ selected: selection }, false);
}

function drill(id) {
  if (!hasChildren(index, id)) {
    select(id);
    return;
  }
  stopPlay();
  hideTooltip();
  navigate({ focus: id, selected: null }, true);
}

function goUp() {
  if (state.focus === null) return;
  pendingFocus = state.focus;
  navigate({ focus: element(state.focus).parent ?? null, selected: null }, true);
}

function reveal(id) {
  if (state.mode === 'diagram' && viewHas(getView(state.focus), id)) {
    select(id);
    return;
  }
  navigate({ focus: element(id).parent ?? null, selected: id, mode: 'diagram' }, true);
}

function currentFlow() {
  return state.flow ? flowById.get(state.flow) : null;
}

function currentSegments() {
  const flow = currentFlow();
  return flow ? liftFlow(index, getView(state.focus), flow).segments : [];
}

function segmentIndex(segments) {
  const i = segments.findIndex((seg) => seg.steps.includes(state.step));
  return i < 0 ? 0 : i;
}

function goToSegment(i) {
  const segments = currentSegments();
  if (i < 0 || i >= segments.length) return;
  navigate({ step: segments[i].steps[0] }, false);
}

function stopPlay() {
  if (playTimer) clearInterval(playTimer);
  playTimer = null;
  updatePlayButton();
}

function startPlay() {
  const segments = currentSegments();
  if (segments.length === 0) return;
  if (segmentIndex(segments) >= segments.length - 1) goToSegment(0);
  playTimer = setInterval(() => {
    const all = currentSegments();
    const i = segmentIndex(all);
    if (i >= all.length - 1) stopPlay();
    else goToSegment(i + 1);
  }, 1700);
  updatePlayButton();
}

function updatePlayButton() {
  dom.stepPlay.textContent = playTimer ? 'Pause' : 'Play';
  dom.stepPlay.setAttribute('aria-pressed', playTimer ? 'true' : 'false');
  dom.stepPlay.setAttribute('aria-label', playTimer ? 'Pause the flow' : 'Play the flow');
}

function stopDot() {
  if (dotFrame) cancelAnimationFrame(dotFrame);
  dotFrame = null;
}

function animateDot(path, reverse, overlay) {
  if (reduceMotion) return;
  const length = path.getTotalLength();
  const dot = s('circle', { class: 'flow-dot', r: 5.5 });
  overlay.append(dot);
  const start = performance.now();
  const period = Math.min(2200, Math.max(900, length * 5));
  const tick = (now) => {
    const t = ((now - start) % period) / period;
    const point = path.getPointAtLength((reverse ? 1 - t : t) * length);
    dot.setAttribute('cx', round(point.x));
    dot.setAttribute('cy', round(point.y));
    dotFrame = requestAnimationFrame(tick);
  };
  dotFrame = requestAnimationFrame(tick);
}

function applyDiagramState(view, flow) {
  stopDot();
  rendered.overlay.replaceChildren();
  for (const [id, node] of rendered.nodes) {
    node.g.classList.toggle('selected', state.selected === id);
    node.g.classList.remove('dim', 'flow-current');
  }
  for (const [id, edge] of rendered.edges) {
    edge.g.classList.toggle('selected', state.selected === `edge:${id}`);
    edge.g.classList.remove('dim', 'in-flow', 'current', 'linked', 'faded');
  }
  const segments = flow ? liftFlow(index, view, flow).segments : [];
  const current = flow ? segmentIndex(segments) : 0;
  const seg = segments[current];
  const withLabel = new Set();
  if (!rendered.labelled) {
    if (state.selected?.startsWith('edge:')) withLabel.add(state.selected.slice(5));
    else if (state.selected && rendered.nodes.has(state.selected)) {
      for (const e of view.edges) if (e.from === state.selected || e.to === state.selected) withLabel.add(e.id);
    }
    if (seg?.kind === 'step' && seg.edge) withLabel.add(seg.edge);
    if (!flow) {
      for (const [id, edge] of rendered.edges) {
        edge.g.classList.toggle('linked', withLabel.has(id));
        edge.g.classList.toggle('faded', withLabel.size > 0 && !withLabel.has(id));
      }
    }
    for (const id of withLabel) {
      const edge = rendered.edges.get(id);
      rendered.overlay.append(edgeLabelNode(edge.geo, edge.label.x, edge.label.y, id));
    }
  }
  if (!flow) return;
  const involved = new Set();
  const edgeNumbers = new Map();
  const internalNumbers = new Map();
  const push = (map, key, value) => map.set(key, [...(map.get(key) ?? []), value]);
  segments.forEach((seg, i) => {
    if (seg.kind === 'step') {
      involved.add(seg.from);
      involved.add(seg.to);
      if (seg.edge) push(edgeNumbers, seg.edge, i);
    } else if (seg.kind === 'internal') {
      involved.add(seg.element);
      push(internalNumbers, seg.element, i);
    }
  });
  for (const [id, node] of rendered.nodes) node.g.classList.toggle('dim', !involved.has(id));
  for (const [id, edge] of rendered.edges) {
    edge.g.classList.toggle('dim', !edgeNumbers.has(id));
    edge.g.classList.toggle('in-flow', edgeNumbers.has(id));
  }
  for (const [id, numbers] of edgeNumbers) {
    const { label } = rendered.edges.get(id);
    const text = numbers.map((n) => n + 1).join(', ');
    const w = Math.max(20, textWidth(text, FONT.badge) + 12);
    const beside = rendered.labelled || withLabel.has(id);
    rendered.overlay.append(badge(text, beside ? label.x - label.w / 2 - w / 2 - 4 : label.x, label.y, numbers.includes(current)));
  }
  for (const [id, numbers] of internalNumbers) {
    const node = rendered.nodes.get(id);
    if (!node) continue;
    const text = `${numbers.map((n) => n + 1).join(', ')} internal`;
    const w = textWidth(text, FONT.badge) + 12;
    rendered.overlay.append(badge(text, node.x - node.w / 2 + 12 + w / 2, node.y - node.h / 2, numbers.includes(current)));
  }
  if (seg && seg.kind === 'step' && seg.edge) {
    const edge = rendered.edges.get(seg.edge);
    edge.g.classList.add('current');
    edge.g.parentNode.append(edge.g);
    animateDot(edge.line, seg.reply, rendered.overlay);
  } else if (seg && seg.kind === 'internal' && rendered.nodes.has(seg.element)) {
    rendered.nodes.get(seg.element).g.classList.add('flow-current');
  }
}

function applySequenceState(flow) {
  const segments = liftFlow(index, getView(state.focus), flow).segments;
  const current = segmentIndex(segments);
  rendered.rows.forEach((row, i) => {
    row.g.classList.toggle('current', i === current);
    const pill = row.g.querySelector('.badge');
    if (pill) pill.classList.toggle('current', i === current);
  });
  for (const head of rendered.heads.children) head.classList.toggle('selected', head.getAttribute('data-head') === state.selected);
  const row = rendered.rows[current];
  if (row && !userMoved) {
    const rect = dom.canvas.getBoundingClientRect();
    const top = transform.y + row.y * transform.k;
    const bottom = transform.y + (row.y + row.h) * transform.k;
    const insets = overlayInsets(rect);
    if (top < insets.top || bottom > rect.height - insets.bottom) {
      transform = { ...transform, y: transform.y + (insets.top + 20 - top) };
      applyTransform();
    }
  }
}

function renderCrumbs() {
  const chain = state.focus ? ancestry(index, state.focus).reverse() : [];
  const items = [{ id: null, label: 'Context' }, ...chain.map((id) => ({ id, label: nameOf(id) }))];
  dom.crumbs.replaceChildren(
    ...items.map((item, i) =>
      h('li', {}, [
        i === items.length - 1
          ? h('span', { 'aria-current': 'page', text: item.label })
          : h('button', { type: 'button', text: item.label, onclick: () => navigate({ focus: item.id, selected: null }, true) }),
      ]),
    ),
  );
  dom.viewKind.textContent =
    state.focus === null
      ? 'System context view'
      : `${element(state.focus).kind === 'system' ? 'Container' : 'Component'} view · ${childLabel(state.focus)}`;
}

function renderToolbar() {
  dom.flowSelect.value = state.flow ?? '';
  const sequence = state.mode === 'sequence' && Boolean(state.flow);
  const dense = !sequence && isDenseView(getView(state.focus));
  dom.labelsToggle.hidden = !dense;
  dom.labelsToggle.setAttribute('aria-pressed', String(state.labels));
  dom.modeDiagram.setAttribute('aria-pressed', String(!sequence));
  dom.modeSequence.setAttribute('aria-pressed', String(sequence));
}

function stepDescription(flow, seg) {
  if (seg.kind === 'step') {
    const step = stepOf(flow, seg);
    const notes = [];
    if (step.data) notes.push(`Data: ${step.data}`);
    if (seg.reply) notes.push('Reply');
    if (seg.async) notes.push('Asynchronous');
    if (!seg.edge && state.mode === 'diagram') notes.push('Not drawn in this view');
    return { text: `${nameOf(seg.from)} → ${nameOf(seg.to)}: ${step.label}`, sub: notes.join(' · ') };
  }
  const labels = segmentLabels(flow, seg).join(' → ');
  if (seg.kind === 'internal') {
    const hint = hasChildren(index, seg.element) ? ' · open it to see these steps' : '';
    return { text: `${nameOf(seg.element)}: ${plural(seg.steps.length, 'internal step')}`, sub: `${labels}${hint}` };
  }
  return { text: `${plural(seg.steps.length, 'step')} not shown at this level`, sub: labels };
}

function renderFlowbar(view, flow) {
  dom.stage.classList.toggle('flow-open', Boolean(flow));
  if (!flow) {
    dom.flowbar.hidden = true;
    return;
  }
  dom.flowbar.hidden = false;
  const { segments } = liftFlow(index, view, flow);
  const current = segmentIndex(segments);
  dom.flowName.textContent = flow.name;
  dom.flowName.title = flow.description ?? '';
  const total = segments.length === flow.steps.length ? '' : ` (${plural(flow.steps.length, 'step')} in full)`;
  dom.flowCount.textContent = `Step ${current + 1} of ${segments.length}${total}`;
  const { text, sub } = stepDescription(flow, segments[current]);
  dom.stepText.textContent = text;
  dom.stepSub.textContent = sub;
  dom.stepPrev.disabled = current === 0;
  dom.stepNext.disabled = current === segments.length - 1;
  const hadFocus = dom.stepDots.contains(document.activeElement);
  dom.stepDots.replaceChildren(
    ...segments.map((seg, i) => {
      const { text: label } = stepDescription(flow, seg);
      return h('li', {}, [
        h('button', {
          type: 'button',
          class: `kind-${seg.kind}`,
          'aria-label': `Step ${i + 1}: ${label}`,
          'aria-current': i === current ? 'step' : false,
          text: String(i + 1),
          onclick: () => {
            stopPlay();
            goToSegment(i);
          },
        }),
      ]);
    }),
  );
  const active = dom.stepDots.children[current]?.firstChild;
  if (active) {
    if (hadFocus) active.focus();
    const list = dom.stepDots;
    const offset = active.offsetLeft - list.offsetLeft;
    if (offset < list.scrollLeft || offset + active.offsetWidth > list.scrollLeft + list.clientWidth) list.scrollLeft = offset - 40;
  }
}

function factsList(facts, limit = Infinity) {
  const entries = Object.entries(facts);
  const dl = h('dl', { class: 'facts' });
  for (const [key, value] of entries.slice(0, limit)) dl.append(h('dt', { text: key }), h('dd', { text: value }));
  if (entries.length > limit) dl.append(h('dt', { text: '…' }), h('dd', { text: `${entries.length - limit} more in details` }));
  return dl;
}

function collapsibleList(items, render, { plain = false, limit = 4 } = {}) {
  const list = h('ul', { class: `items${plain ? ' plain' : ''}` });
  items.forEach((item, i) => list.append(h('li', i >= limit ? { class: 'hidden-item' } : {}, [render(item)])));
  if (items.length <= limit) return [list];
  const label = `Show ${items.length - limit} more`;
  const toggle = h('button', { type: 'button', class: 'more-toggle', 'aria-expanded': 'false', text: label });
  toggle.addEventListener('click', () => {
    const open = list.classList.toggle('expanded');
    toggle.setAttribute('aria-expanded', String(open));
    toggle.textContent = open ? 'Show fewer' : label;
  });
  return [list, toggle];
}

function section(title, count, content, open) {
  const details = h('details', open ? { open: true } : {});
  details.append(h('summary', {}, [title, count === null ? null : h('span', { class: 'count', text: String(count) })]), ...content);
  return details;
}

function chip(text, classes) {
  return h('span', { class: `chip ${classes}`, text });
}

function evidence(refs) {
  return collapsibleList(refs, (ref) => h('span', { class: 'code', text: ref.line ? `${ref.path}:${ref.line}` : ref.path }), { plain: true });
}

function sourceNote() {
  return model.source ? h('p', { class: 'muted', text: `In ${model.source.repository} at ${model.source.commit}` }) : null;
}

function relationRows(id) {
  const view = getView(state.focus);
  if (state.mode === 'diagram' && viewHas(view, id)) {
    return view.edges
      .filter((e) => e.from === id || e.to === id)
      .map((e) => ({ out: e.from === id, other: e.from === id ? e.to : e.from, label: e.label, technology: e.technology, edge: e }));
  }
  return index.relationships
    .filter((r) => isWithin(r.from, id) !== isWithin(r.to, id))
    .map((r) => {
      const out = isWithin(r.from, id);
      return { out, other: out ? r.to : r.from, label: r.label, technology: r.technology, edge: null };
    });
}

function relationRow(row) {
  return h('div', { class: 'rel-row' }, [
    h('div', { class: 'rel-head' }, [
      h('span', { class: 'rel-dir', 'aria-label': row.out ? 'Outgoing to' : 'Incoming from', text: row.out ? 'to →' : 'from ←' }),
      h('button', { type: 'button', class: 'link', text: nameOf(row.other), onclick: () => reveal(row.other) }),
    ]),
    h('div', { class: 'rel-label', text: row.label }),
    row.technology ? h('div', { class: 'rel-tech', text: row.technology }) : null,
    row.edge && row.edge.relationships.length > 1
      ? h('button', {
          type: 'button',
          class: 'more-toggle',
          text: `${row.edge.relationships.length} relationships merged ›`,
          onclick: () => select(`edge:${row.edge.id}`),
        })
      : null,
  ]);
}

function flowButton(flow, firstStep) {
  return h('button', {
    type: 'button',
    class: 'link',
    text: `${flow.name} (${plural(flow.steps.length, 'step')})`,
    onclick: () => {
      stopPlay();
      navigate({ flow: flow.id, step: firstStep }, false);
    },
  });
}

function renderElementPanel(id) {
  const el = element(id);
  dom.panelChips.replaceChildren(
    ...[
      chip(kindName(el), `kind-${el.kind}${el.external ? ' external' : ''}`),
      el.confidence === 'inferred' ? chip('Inferred', 'plain inferred') : null,
    ].filter(Boolean),
  );
  dom.panelTitle.textContent = el.name;
  dom.panelTech.textContent = el.technology ?? '';
  const body = [h('p', { class: 'lead', text: el.description })];
  if (el.summary) body.push(h('p', { text: el.summary }));
  if (el.facts) body.push(factsList(el.facts));
  if (el.confidence === 'inferred') body.push(h('p', { class: 'notice', text: 'Inferred from indirect evidence; not confirmed in the code.' }));
  if (hasChildren(index, id)) {
    body.push(h('button', { type: 'button', class: 'primary', text: `Open ${childLabel(id)} ›`, onclick: () => {
      focusFirstNode = true;
      drill(id);
    } }));
  }
  const relations = relationRows(id);
  if (relations.length) body.push(section('Relationships', relations.length, collapsibleList(relations, relationRow, { plain: true, limit: 5 }), true));
  (el.details ?? []).forEach((detail, i) => {
    body.push(section(detail.title, detail.items.length, collapsibleList(detail.items, (item) => item), i === 0));
  });
  const involved = flows
    .map((flow) => ({ flow, first: flow.steps.findIndex((st) => isWithin(st.from, id) || isWithin(st.to, id)) }))
    .filter((f) => f.first >= 0);
  if (involved.length) {
    body.push(section('Flows', involved.length, collapsibleList(involved, (f) => flowButton(f.flow, f.first), { plain: true }), true));
  }
  if (el.source?.length) body.push(section('Code evidence', el.source.length, [sourceNote(), ...evidence(el.source)].filter(Boolean), false));
  dom.panelBody.replaceChildren(...body);
}

function renderEdgePanel(edgeId) {
  const edge = getView(state.focus).edges.find((e) => e.id === edgeId);
  dom.panelChips.replaceChildren(
    ...[
      chip('Relationship', 'plain'),
      edge.async ? chip('Async', 'plain') : null,
      edge.relationships.length > 1 ? chip(`${edge.relationships.length} merged`, 'plain') : null,
    ].filter(Boolean),
  );
  dom.panelTitle.textContent = `${nameOf(edge.from)} → ${nameOf(edge.to)}`;
  dom.panelTech.textContent = edge.technology;
  const body = [];
  if (edge.relationships.length > 1) {
    body.push(h('p', { class: 'muted', text: 'Several relationships between elements inside these boxes are drawn as this one line.' }));
  }
  const rows = edge.relationships.map((rel) =>
    h('div', { class: 'rel-row' }, [
      h('div', { class: 'rel-head' }, [
        h('button', { type: 'button', class: 'link', text: nameOf(rel.from), onclick: () => reveal(rel.from) }),
        h('span', { class: 'rel-dir', text: '→' }),
        h('button', { type: 'button', class: 'link', text: nameOf(rel.to), onclick: () => reveal(rel.to) }),
      ]),
      h('div', { class: 'rel-label', text: rel.label }),
      rel.technology || rel.async
        ? h('div', { class: 'rel-tech', text: [rel.technology, rel.async ? 'asynchronous' : null].filter(Boolean).join(' · ') })
        : null,
      rel.details ? h('div', { class: 'rel-tech', text: rel.details }) : null,
      ...(rel.source?.length ? evidence(rel.source) : []),
    ]),
  );
  body.push(section(edge.relationships.length > 1 ? 'Relationships' : 'Relationship', edge.relationships.length, rows, true));
  const view = getView(state.focus);
  const using = flows
    .map((flow) => ({ flow, seg: liftFlow(index, view, flow).segments.find((seg) => seg.edge === edge.id) }))
    .filter((f) => f.seg);
  if (using.length) {
    body.push(section('Flows', using.length, collapsibleList(using, (f) => flowButton(f.flow, f.seg.steps[0]), { plain: true }), true));
  }
  dom.panelBody.replaceChildren(...body);
}

function renderPanel() {
  const key = `${state.focus}|${state.mode}|${state.selected}`;
  const open = Boolean(state.selected);
  dom.panel.hidden = !open;
  dom.stage.classList.toggle('panel-open', open);
  if (!open || key === panelKey) {
    panelKey = open ? key : null;
    return;
  }
  panelKey = key;
  if (state.selected.startsWith('edge:')) renderEdgePanel(state.selected.slice(5));
  else renderElementPanel(state.selected);
  dom.panelBody.scrollTop = 0;
}

function update() {
  const view = getView(state.focus);
  const flow = currentFlow();
  const sequence = state.mode === 'sequence' && flow;
  const key = sequence
    ? `sequence|${state.focus ?? ''}|${flow.id}`
    : `diagram|${state.focus ?? ''}|${labelsAlwaysShown(view) ? 'labelled' : 'unlabelled'}`;
  const relayout = key !== rendered.key;
  const flowbarWasOpen = !dom.flowbar.hidden;
  renderCrumbs();
  renderToolbar();
  renderFlowbar(view, flow);
  renderPanel();
  if (relayout) {
    stopDot();
    hideTooltip();
    rendered = sequence ? renderSequence(view, flow) : renderDiagram(view);
    rendered.key = key;
    fit();
  } else if (flowbarWasOpen !== !dom.flowbar.hidden && !userMoved) {
    fit();
  }
  if (sequence) applySequenceState(flow);
  else applyDiagramState(view, flow);
  if (state.selected !== lastSelected) {
    lastSelected = state.selected;
    if (!sequence && state.selected && rendered.nodes.has(state.selected)) revealNode(rendered.nodes.get(state.selected));
  }
  if (pendingFocus) {
    const node = rendered.nodes?.get(pendingFocus);
    pendingFocus = null;
    if (node) focusNode(node);
    else dom.canvas.focus({ preventScroll: true });
  }
  if (focusFirstNode) {
    focusFirstNode = false;
    const first = rendered.nodes?.values().next().value;
    if (first) focusNode(first);
    else dom.canvas.focus({ preventScroll: true });
  }
}

function nodeTooltip(id) {
  const el = element(id);
  const parts = [
    h('div', { class: 'tip-title', text: el.name }),
    h('div', { class: 'tip-meta', text: [kindName(el), el.technology].filter(Boolean).join(' · ') }),
    h('p', { text: el.summary ?? el.description }),
  ];
  if (el.facts) parts.push(factsList(el.facts, 6));
  if (el.confidence === 'inferred') parts.push(h('p', { class: 'tip-meta', text: 'Inferred: not confirmed in the code' }));
  parts.push(h('div', { class: 'tip-hint', text: hasChildren(index, id) ? `Double-click to open ${childLabel(id)}` : 'Click for details' }));
  return parts;
}

function edgeTooltip(edgeId) {
  const edge = getView(state.focus).edges.find((e) => e.id === edgeId);
  const meta = [edge.technology, edge.async ? 'asynchronous' : null].filter(Boolean).join(' · ');
  const parts = [h('div', { class: 'tip-title', text: `${nameOf(edge.from)} → ${nameOf(edge.to)}` })];
  if (meta) parts.push(h('div', { class: 'tip-meta', text: meta }));
  const lifted = (rel) => rel.from !== edge.from || rel.to !== edge.to;
  if (edge.relationships.length === 1 && !lifted(edge.relationships[0])) {
    parts.push(h('p', { text: edge.label }));
    if (edge.relationships[0].details) parts.push(h('p', { class: 'tip-meta', text: edge.relationships[0].details }));
  } else {
    parts.push(h('p', { text: edge.relationships.length > 1 ? `${edge.relationships.length} relationships:` : 'Lifted from:' }));
    const list = h('ul');
    for (const rel of edge.relationships.slice(0, 6)) {
      list.append(
        h('li', {}, [
          rel.label,
          h('div', { class: 'tip-meta', text: [`${nameOf(rel.from)} → ${nameOf(rel.to)}`, rel.technology].filter(Boolean).join(' · ') }),
        ]),
      );
    }
    if (edge.relationships.length > 6) list.append(h('li', { text: `${edge.relationships.length - 6} more` }));
    parts.push(list);
  }
  parts.push(h('div', { class: 'tip-hint', text: 'Click for details' }));
  return parts;
}

function placeTooltip(anchor) {
  const tip = dom.tooltip;
  const tw = tip.offsetWidth;
  const th = tip.offsetHeight;
  let x;
  let y;
  if ('width' in anchor) {
    x = anchor.left + anchor.width / 2 - tw / 2;
    y = anchor.bottom + 8;
    if (y + th > window.innerHeight - 8) y = anchor.top - th - 8;
  } else {
    x = anchor.x + 14;
    y = anchor.y + 18;
    if (x + tw > window.innerWidth - 8) x = anchor.x - tw - 14;
    if (y + th > window.innerHeight - 8) y = anchor.y - th - 14;
  }
  tip.style.left = `${Math.round(Math.max(8, Math.min(x, window.innerWidth - tw - 8)))}px`;
  tip.style.top = `${Math.round(Math.max(8, Math.min(y, window.innerHeight - th - 8)))}px`;
}

function showTooltip(target, anchor) {
  if (target !== tooltipTarget) {
    const [type, id] = target.split('|');
    if (type === 'node') dom.tooltip.replaceChildren(...nodeTooltip(id));
    else dom.tooltip.replaceChildren(...edgeTooltip(id));
    tooltipTarget = target;
  }
  dom.tooltip.hidden = false;
  placeTooltip(anchor);
}

function hideTooltip() {
  dom.tooltip.hidden = true;
  tooltipTarget = null;
}

const lineSamples = new WeakMap();

function sampledLine(line) {
  let points = lineSamples.get(line);
  if (!points) {
    const length = line.getTotalLength();
    const steps = Math.max(16, Math.ceil(length / 3));
    points = [];
    for (let i = 0; i <= steps; i += 1) {
      const p = line.getPointAtLength((length * i) / steps);
      points.push({ x: p.x, y: p.y });
    }
    lineSamples.set(line, points);
  }
  return points;
}

function nearestEdge(own, point) {
  const candidates = [...new Set(document.elementsFromPoint(point.x, point.y).map((el) => el.closest?.('[data-edge]')).filter(Boolean))];
  if (candidates.length < 2) return own;
  const local = new DOMPoint(point.x, point.y).matrixTransform(dom.viewport.getScreenCTM().inverse());
  let best = own;
  let bestDistance = Infinity;
  for (const group of candidates) {
    const line = group.querySelector('path.line');
    if (!line) continue;
    for (const p of sampledLine(line)) {
      const d = Math.hypot(p.x - local.x, p.y - local.y);
      if (d < bestDistance) {
        bestDistance = d;
        best = group;
      }
    }
  }
  return best;
}

function hoverTarget(node, point) {
  const el = node.closest?.('[data-node], [data-edge], [data-head]');
  if (!el) return null;
  if (el.hasAttribute('data-edge')) return `edge|${nearestEdge(el, point).getAttribute('data-edge')}`;
  return `node|${el.getAttribute('data-node') ?? el.getAttribute('data-head')}`;
}

const pointers = new Map();
let gesture = null;

function distance(a, b) {
  return Math.hypot(a.x - b.x, a.y - b.y);
}

function commitTap() {
  if (!pendingTap) return;
  const { id } = pendingTap;
  cancelTap();
  select(id);
}

function cancelTap() {
  if (pendingTap) clearTimeout(pendingTap.timer);
  pendingTap = null;
}

function handleTap(target, pointerType, point) {
  const nodeEl = target.closest?.('[data-node]');
  const headEl = target.closest?.('[data-head]');
  const hitEdge = target.closest?.('[data-edge]');
  const edgeEl = hitEdge ? nearestEdge(hitEdge, point) : null;
  const rowEl = target.closest?.('[data-seg]');
  const id = nodeEl?.getAttribute('data-node') ?? headEl?.getAttribute('data-head');
  if (id) {
    if (pointerType !== 'mouse' && hasChildren(index, id)) {
      if (pendingTap?.id === id) {
        cancelTap();
        drill(id);
        return;
      }
      cancelTap();
      pendingTap = { id, timer: setTimeout(commitTap, DOUBLE_TAP_MS) };
      return;
    }
    cancelTap();
    select(id);
    return;
  }
  cancelTap();
  if (edgeEl) {
    select(`edge:${edgeEl.getAttribute('data-edge')}`);
  } else if (rowEl) {
    stopPlay();
    goToSegment(Number(rowEl.getAttribute('data-seg')));
  } else if (state.selected) {
    select(null);
  }
}

document.addEventListener(
  'pointerdown',
  (e) => {
    if (!e.target.closest?.('[data-node], [data-head]')) cancelTap();
  },
  true,
);

dom.canvas.addEventListener('pointerdown', (e) => {
  if (e.pointerType === 'mouse' && e.button !== 0) return;
  pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
  if (pointers.size === 1) {
    gesture = { type: 'pending', pointer: e.pointerId, start: { x: e.clientX, y: e.clientY }, origin: { ...transform }, target: e.target };
  } else if (pointers.size === 2) {
    const [a, b] = [...pointers.values()];
    gesture = { type: 'pinch', dist: distance(a, b), mid: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, origin: { ...transform } };
    hideTooltip();
  }
});

dom.canvas.addEventListener('pointermove', (e) => {
  if (!pointers.has(e.pointerId)) {
    if (e.pointerType !== 'mouse' || gesture) return;
    const target = hoverTarget(e.target, { x: e.clientX, y: e.clientY });
    if (target) showTooltip(target, { x: e.clientX, y: e.clientY });
    else if (tooltipTarget) hideTooltip();
    return;
  }
  pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
  if (!gesture) return;
  if (gesture.type === 'pending' && distance(gesture.start, { x: e.clientX, y: e.clientY }) > 5) {
    gesture.type = 'pan';
    dom.canvas.setPointerCapture(e.pointerId);
    dom.canvas.classList.add('panning');
    hideTooltip();
  }
  if (gesture.type === 'pan' && e.pointerId === gesture.pointer) {
    transform = { ...gesture.origin, x: gesture.origin.x + e.clientX - gesture.start.x, y: gesture.origin.y + e.clientY - gesture.start.y };
    applyTransform();
    userMoved = true;
  } else if (gesture.type === 'pinch' && pointers.size === 2) {
    const [a, b] = [...pointers.values()];
    const rect = dom.canvas.getBoundingClientRect();
    const k = Math.min(MAX_ZOOM, Math.max(Math.min(MIN_ZOOM, gesture.origin.k), (gesture.origin.k * distance(a, b)) / gesture.dist));
    const wx = (gesture.mid.x - rect.left - gesture.origin.x) / gesture.origin.k;
    const wy = (gesture.mid.y - rect.top - gesture.origin.y) / gesture.origin.k;
    const mid = { x: (a.x + b.x) / 2 - rect.left, y: (a.y + b.y) / 2 - rect.top };
    transform = { k, x: mid.x - wx * k, y: mid.y - wy * k };
    applyTransform();
    userMoved = true;
  }
});

function endPointer(e) {
  if (!pointers.has(e.pointerId)) return;
  pointers.delete(e.pointerId);
  if (gesture?.type === 'pending' && e.type === 'pointerup') handleTap(gesture.target, e.pointerType, gesture.start);
  if (pointers.size === 0) {
    gesture = null;
    dom.canvas.classList.remove('panning');
  } else if (gesture?.type === 'pinch') {
    gesture = { type: 'done' };
  }
}

dom.canvas.addEventListener('pointerup', endPointer);
dom.canvas.addEventListener('pointercancel', endPointer);
dom.canvas.addEventListener('pointerleave', (e) => {
  if (e.pointerType === 'mouse' && !pointers.size) hideTooltip();
});

dom.canvas.addEventListener('dblclick', (e) => {
  const el = e.target.closest?.('[data-node], [data-head]');
  if (el) drill(el.getAttribute('data-node') ?? el.getAttribute('data-head'));
});

dom.canvas.addEventListener(
  'wheel',
  (e) => {
    e.preventDefault();
    hideTooltip();
    zoomAt(e.clientX, e.clientY, Math.exp(-e.deltaY * (e.deltaMode === 1 ? 0.05 : 0.002)));
  },
  { passive: false },
);

dom.canvas.addEventListener('focusin', (e) => {
  const node = e.target.closest?.('[data-node]');
  if (node && e.target.matches(':focus-visible')) showTooltip(`node|${node.getAttribute('data-node')}`, node.getBoundingClientRect());
});

dom.canvas.addEventListener('focusout', () => hideTooltip());

function handleEscape() {
  hideTooltip();
  if (playTimer) stopPlay();
  else if (state.selected) select(null);
  else if (narrowQuery.matches && !dom.legend.hidden) setLegend(false);
  else goUp();
}

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    e.preventDefault();
    handleEscape();
    return;
  }
  if (e.metaKey || e.ctrlKey || e.altKey || /^(SELECT|INPUT|TEXTAREA)$/.test(e.target.tagName)) return;
  const node = e.target.closest?.('[data-node]');
  if (node && (e.key === 'Enter' || e.key === ' ')) {
    e.preventDefault();
    const id = node.getAttribute('data-node');
    if (e.key === 'Enter' && hasChildren(index, id)) {
      focusFirstNode = true;
      drill(id);
    } else select(id);
    return;
  }
  if (!dom.canvas.contains(e.target)) return;
  const pans = { ArrowLeft: [60, 0], ArrowRight: [-60, 0], ArrowUp: [0, 60], ArrowDown: [0, -60] };
  if (e.key === '+' || e.key === '=') zoomCenter(1.2);
  else if (e.key === '-' || e.key === '_') zoomCenter(1 / 1.2);
  else if (e.key === '0') fit(true);
  else if (pans[e.key] && e.target === dom.canvas) panBy(...pans[e.key]);
  else return;
  e.preventDefault();
});

function setLegend(open) {
  dom.legend.hidden = !open;
  dom.legendToggle.setAttribute('aria-expanded', String(open));
}

function applyTheme() {
  if (theme === 'auto') delete document.documentElement.dataset.theme;
  else document.documentElement.dataset.theme = theme;
  const label = { auto: 'Auto', light: 'Light', dark: 'Dark' }[theme];
  dom.themeToggle.textContent = label;
  dom.themeToggle.setAttribute('aria-label', `Colour theme: ${label.toLowerCase()}. Change theme`);
}

function storedTheme() {
  try {
    const saved = localStorage.getItem('c4-viewer-theme');
    return saved === 'light' || saved === 'dark' ? saved : 'auto';
  } catch {
    return 'auto';
  }
}

function storeTheme(value) {
  try {
    localStorage.setItem('c4-viewer-theme', value);
    return true;
  } catch {
    return false;
  }
}

theme = storedTheme();

dom.themeToggle.addEventListener('click', () => {
  theme = { auto: 'light', light: 'dark', dark: 'auto' }[theme];
  storeTheme(theme);
  applyTheme();
});

dom.legendToggle.addEventListener('click', () => setLegend(dom.legend.hidden));
dom.labelsToggle.addEventListener('click', () => navigate({ labels: !state.labels }, false));
dom.zoomIn.addEventListener('click', () => zoomCenter(1.25));
dom.zoomOut.addEventListener('click', () => zoomCenter(1 / 1.25));
dom.zoomFit.addEventListener('click', () => fit(true));
dom.panelClose.addEventListener('click', () => {
  pendingFocus = state.selected;
  select(null);
});
dom.stepPrev.addEventListener('click', () => {
  stopPlay();
  goToSegment(segmentIndex(currentSegments()) - 1);
});
dom.stepNext.addEventListener('click', () => {
  stopPlay();
  goToSegment(segmentIndex(currentSegments()) + 1);
});
dom.stepPlay.addEventListener('click', () => (playTimer ? stopPlay() : startPlay()));
dom.flowSelect.addEventListener('change', () => {
  stopPlay();
  const flow = dom.flowSelect.value || null;
  navigate({ flow, step: 0, mode: flow ? state.mode : 'diagram' }, false);
});
dom.modeDiagram.addEventListener('click', () => navigate({ mode: 'diagram' }, false));
dom.modeSequence.addEventListener('click', () => {
  if (state.flow) navigate({ mode: 'sequence' }, false);
  else if (flows.length) navigate({ mode: 'sequence', flow: flows[0].id, step: 0 }, false);
});

window.addEventListener('hashchange', () => {
  cancelTap();
  Object.assign(state, readHash());
  update();
});

window.addEventListener('resize', () => {
  hideTooltip();
  if (userMoved) return;
  if (rendered.kind === 'diagram') {
    rendered.key = null;
    update();
  } else {
    fit();
  }
});

for (const flow of flows) dom.flowSelect.append(h('option', { value: flow.id, text: flow.name }));
if (!flows.length) {
  dom.flowSelect.closest('label').hidden = true;
  dom.modeSequence.disabled = true;
}
if (model.source) dom.modelSource.textContent = `${model.source.repository} @ ${model.source.commit}`;
applyTheme();
setLegend(false);
updatePlayButton();
Object.assign(state, readHash());
update();
