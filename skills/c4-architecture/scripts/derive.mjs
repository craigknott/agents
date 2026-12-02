export const DENSE_EDGE_LIMIT = 14;

export function isDenseView(view) {
  return view.edges.length > DENSE_EDGE_LIMIT;
}

export function indexModel(model) {
  const elements = new Map();
  const children = new Map([[null, []]]);
  for (const element of model.elements) {
    elements.set(element.id, element);
    children.set(element.id, []);
  }
  for (const element of model.elements) {
    children.get(element.parent ?? null).push(element.id);
  }
  const relationships = model.relationships.map((rel, i) => ({ ...rel, key: rel.id ?? `#${i + 1}` }));
  return { model, elements, children, relationships };
}

export function ancestry(index, id) {
  const chain = [];
  for (let current = id; current; current = index.elements.get(current).parent) {
    chain.push(current);
  }
  return chain;
}

export function hasChildren(index, id) {
  return index.children.get(id).length > 0;
}

export function viewFoci(index) {
  return [null, ...index.model.elements.filter((e) => hasChildren(index, e.id)).map((e) => e.id)];
}

export function liftEndpoint(index, focus, id) {
  const chain = ancestry(index, id);
  const root = chain[chain.length - 1];
  if (focus === null) return root;
  const focusChain = ancestry(index, focus);
  if (focusChain.includes(id)) return null;
  const inside = chain.indexOf(focus);
  if (inside > 0) return chain[inside - 1];
  const common = chain.find((ancestor) => focusChain.includes(ancestor));
  if (common === undefined) return root;
  return chain[chain.indexOf(common) - 1];
}

function unique(values) {
  return [...new Set(values)];
}

function mergeEdge(from, to, relationships) {
  const labels = unique(relationships.map((r) => r.label));
  const technologies = unique(relationships.map((r) => r.technology).filter(Boolean));
  return {
    id: `${from}->${to}`,
    from,
    to,
    label: labels.length === 1 ? labels[0] : `${labels[0]} (+${labels.length - 1} more)`,
    technology: technologies.join(', '),
    async: relationships.every((r) => r.async === true),
    relationships,
  };
}

export function deriveView(index, focus) {
  const inner = index.children.get(focus);
  const innerSet = new Set(inner);
  const lifted = [];
  for (const rel of index.relationships) {
    const from = liftEndpoint(index, focus, rel.from);
    const to = liftEndpoint(index, focus, rel.to);
    if (from === null || to === null || from === to) continue;
    lifted.push({ from, to, rel });
  }
  const shown = new Set(inner);
  for (const { from, to } of lifted) {
    if (innerSet.has(from) || innerSet.has(to)) {
      shown.add(from);
      shown.add(to);
    }
  }
  const groups = new Map();
  for (const { from, to, rel } of lifted) {
    if (!shown.has(from) || !shown.has(to)) continue;
    const id = `${from}->${to}`;
    if (!groups.has(id)) groups.set(id, { from, to, relationships: [] });
    groups.get(id).relationships.push(rel);
  }
  const outside = index.model.elements.map((e) => e.id).filter((id) => shown.has(id) && !innerSet.has(id));
  const ancestors = focus === null ? [] : ancestry(index, focus).slice(1);
  const boundaryIds = new Set(focus === null ? [] : [focus]);
  for (const ancestor of ancestors) {
    if (outside.some((id) => index.elements.get(id).parent === ancestor)) boundaryIds.add(ancestor);
  }
  const enclosing = (id) => {
    for (let current = index.elements.get(id).parent; current; current = index.elements.get(current).parent) {
      if (boundaryIds.has(current)) return current;
    }
    return null;
  };
  const boundaries = [...ancestors.slice().reverse(), ...(focus === null ? [] : [focus])]
    .filter((id) => boundaryIds.has(id))
    .map((id) => ({ id, parent: enclosing(id) }));
  return {
    focus,
    nodes: [
      ...inner.map((id) => ({ id, parent: focus, inner: true })),
      ...outside.map((id) => ({ id, parent: enclosing(id), inner: false })),
    ],
    boundaries,
    edges: [...groups.values()].map((g) => mergeEdge(g.from, g.to, g.relationships)),
  };
}

export function findStepRelationship(index, step) {
  const [from, to] = step.reply === true ? [step.to, step.from] : [step.from, step.to];
  const matches = index.relationships.filter((r) => r.from === from && r.to === to);
  return (step.relationship && matches.find((r) => r.id === step.relationship)) || matches[0];
}

export function liftFlow(index, view, flow) {
  const edgeIds = new Set(view.edges.map((e) => e.id));
  const segments = [];
  flow.steps.forEach((step, i) => {
    const from = liftEndpoint(index, view.focus, step.from);
    const to = liftEndpoint(index, view.focus, step.to);
    const last = segments[segments.length - 1];
    if (from === null || to === null) {
      if (last && last.kind === 'hidden') last.steps.push(i);
      else segments.push({ kind: 'hidden', steps: [i] });
    } else if (from === to) {
      if (last && last.kind === 'internal' && last.element === from) last.steps.push(i);
      else segments.push({ kind: 'internal', element: from, steps: [i] });
    } else {
      const reply = step.reply === true;
      const edge = reply ? `${to}->${from}` : `${from}->${to}`;
      const rel = findStepRelationship(index, step);
      segments.push({
        kind: 'step',
        from,
        to,
        reply,
        async: Boolean(rel && rel.async === true),
        edge: edgeIds.has(edge) ? edge : null,
        steps: [i],
      });
    }
  });
  const participants = unique(
    segments.flatMap((s) => (s.kind === 'step' ? [s.from, s.to] : s.kind === 'internal' ? [s.element] : [])),
  );
  return { segments, participants };
}
