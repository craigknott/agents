import { indexModel, deriveView, viewFoci, ancestry, hasChildren } from './derive.mjs';

export const ID_PATTERN = /^[a-z0-9][a-z0-9._-]*$/;
export const KINDS = ['person', 'system', 'container', 'component'];
export const SHAPES = ['default', 'database', 'queue', 'webapp', 'mobile'];
export const CONFIDENCE = ['confirmed', 'inferred'];
export const MAX_VIEW_ELEMENTS = 15;

const KEYS = {
  model: ['title', 'scope', 'source', 'elements', 'relationships', 'flows'],
  source: ['repository', 'commit'],
  element: ['id', 'kind', 'name', 'parent', 'technology', 'description', 'summary', 'facts', 'details', 'source', 'external', 'shape', 'confidence'],
  section: ['title', 'items'],
  evidence: ['path', 'line'],
  relationship: ['id', 'from', 'to', 'label', 'technology', 'async', 'details', 'source'],
  flow: ['id', 'name', 'description', 'steps'],
  step: ['from', 'to', 'label', 'data', 'reply', 'relationship'],
};

const REQUIRED_PARENT = { container: 'system', component: 'container' };

function isObject(value) {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isText(value) {
  return typeof value === 'string' && value.trim() !== '';
}

function distance(a, b) {
  const row = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i += 1) {
    let previous = row[0];
    row[0] = i;
    for (let j = 1; j <= b.length; j += 1) {
      const current = row[j];
      row[j] = Math.min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] === b[j - 1] ? 0 : 1));
      previous = current;
    }
  }
  return row[b.length];
}

function label(path, item) {
  return isObject(item) && typeof item.id === 'string' ? `${path} "${item.id}"` : path;
}

function differ(entries) {
  const variants = entries.map(({ rel }) => JSON.stringify([rel.async === true, rel.label, rel.technology ?? '']));
  return new Set(variants).size > 1;
}

function plural(count, word) {
  return `${count} ${word}${count === 1 ? '' : 's'}`;
}

export function validateModel(model) {
  const errors = [];
  const fail = (path, message) => errors.push(`${path}: ${message}`);

  const checkKeys = (path, value, allowed) => {
    for (const key of Object.keys(value)) {
      if (allowed.includes(key)) continue;
      const near = allowed.find((candidate) => distance(key, candidate) <= 2);
      fail(path, `unknown key "${key}"${near ? ` (did you mean "${near}"?)` : ''}`);
    }
  };
  const requireText = (path, value, key) => {
    if (!isText(value[key])) fail(path, `${key} must be a non-empty string`);
  };
  const optionalText = (path, value, key) => {
    if (key in value && !isText(value[key])) fail(path, `${key} must be a non-empty string`);
  };
  const optionalBoolean = (path, value, key) => {
    if (key in value && typeof value[key] !== 'boolean') fail(path, `${key} must be true or false`);
  };
  const optionalChoice = (path, value, key, choices) => {
    if (key in value && !choices.includes(value[key])) fail(path, `${key} must be one of ${choices.join(', ')}`);
  };
  const checkEvidence = (path, value) => {
    if (!('source' in value)) return;
    if (!Array.isArray(value.source)) {
      fail(path, 'source must be an array of {path, line} objects');
      return;
    }
    value.source.forEach((ref, i) => {
      const at = `${path} source[${i}]`;
      if (!isObject(ref)) {
        fail(at, 'must be an object with a path');
        return;
      }
      checkKeys(at, ref, KEYS.evidence);
      requireText(at, ref, 'path');
      if ('line' in ref && !(Number.isInteger(ref.line) && ref.line > 0)) fail(at, 'line must be a positive integer');
    });
  };

  if (!isObject(model)) return { errors: ['model: must be a JSON object'], warnings: [] };
  checkKeys('model', model, KEYS.model);
  if (!isText(model.title)) fail('title', 'must be a non-empty string');
  if (!isText(model.scope)) fail('scope', 'must be a non-empty string');
  if ('source' in model) {
    if (!isObject(model.source)) fail('source', 'must be an object with repository and commit');
    else {
      checkKeys('source', model.source, KEYS.source);
      if (!isText(model.source.repository)) fail('source.repository', 'must be a non-empty string');
      if (!isText(model.source.commit)) fail('source.commit', 'must be a non-empty string');
    }
  }
  const elements = Array.isArray(model.elements) && model.elements.length > 0 ? model.elements : null;
  const relationships = Array.isArray(model.relationships) ? model.relationships : null;
  const flows = model.flows === undefined ? [] : Array.isArray(model.flows) ? model.flows : null;
  if (!elements) fail('elements', 'must be a non-empty array');
  if (!relationships) fail('relationships', 'must be an array');
  if (!flows) fail('flows', 'must be an array');

  const seen = new Map();
  const claimId = (path, item, required) => {
    if (!('id' in item) && !required) return;
    if (!isText(item.id)) {
      fail(path, 'id must be a non-empty string');
      return;
    }
    const at = label(path, item);
    if (!ID_PATTERN.test(item.id)) fail(at, `id must match ${ID_PATTERN.source}`);
    if (seen.has(item.id)) fail(at, `duplicate id "${item.id}" (first used at ${seen.get(item.id)})`);
    else seen.set(item.id, path);
  };

  const byId = new Map();
  (elements ?? []).forEach((element, i) => {
    const path = `elements[${i}]`;
    if (!isObject(element)) {
      fail(path, 'must be an object');
      return;
    }
    claimId(path, element, true);
    const at = label(path, element);
    checkKeys(at, element, KEYS.element);
    if (!KINDS.includes(element.kind)) fail(at, `kind must be one of ${KINDS.join(', ')}`);
    requireText(at, element, 'name');
    requireText(at, element, 'description');
    optionalText(at, element, 'technology');
    optionalText(at, element, 'summary');
    optionalBoolean(at, element, 'external');
    optionalChoice(at, element, 'shape', SHAPES);
    optionalChoice(at, element, 'confidence', CONFIDENCE);
    if ('parent' in element && !isText(element.parent)) fail(at, 'parent must be a non-empty string');
    if ('facts' in element) {
      if (!isObject(element.facts)) fail(at, 'facts must be an object of short strings');
      else {
        for (const [key, value] of Object.entries(element.facts)) {
          if (!isText(value)) fail(at, `facts.${key} must be a non-empty string`);
        }
      }
    }
    if ('details' in element) {
      if (!Array.isArray(element.details)) fail(at, 'details must be an array of {title, items} sections');
      else {
        element.details.forEach((section, j) => {
          const sectionAt = `${at} details[${j}]`;
          if (!isObject(section)) {
            fail(sectionAt, 'must be an object with title and items');
            return;
          }
          checkKeys(sectionAt, section, KEYS.section);
          requireText(sectionAt, section, 'title');
          if (!Array.isArray(section.items) || section.items.length === 0) {
            fail(sectionAt, 'items must be a non-empty array of strings');
          } else {
            section.items.forEach((item, k) => {
              if (!isText(item)) fail(sectionAt, `items[${k}] must be a non-empty string`);
            });
          }
        });
      }
    }
    checkEvidence(at, element);
    if (typeof element.id === 'string' && !byId.has(element.id)) byId.set(element.id, { element, at });
  });

  for (const { element, at } of byId.values()) {
    const required = REQUIRED_PARENT[element.kind];
    const hasParent = 'parent' in element;
    if ((element.kind === 'person' || element.kind === 'system') && hasParent) {
      fail(at, `a ${element.kind} cannot have a parent`);
    } else if (required && !hasParent) {
      fail(at, `a ${element.kind} needs a parent ${required}`);
    } else if (required && isText(element.parent)) {
      const parent = byId.get(element.parent);
      if (!parent) fail(at, `parent "${element.parent}" does not exist`);
      else if (parent.element.kind !== required) {
        fail(at, `parent "${element.parent}" is a ${parent.element.kind}; a ${element.kind}'s parent must be a ${required}`);
      }
    }
  }

  const isInside = (id, ancestor) => {
    const visited = new Set();
    for (let current = byId.get(id)?.element.parent; isText(current) && !visited.has(current); current = byId.get(current)?.element.parent) {
      if (current === ancestor) return true;
      visited.add(current);
    }
    return false;
  };

  const pairs = new Set();
  const relationshipEntries = [];
  const relationshipById = new Map();
  (relationships ?? []).forEach((rel, i) => {
    const path = `relationships[${i}]`;
    if (!isObject(rel)) {
      fail(path, 'must be an object');
      return;
    }
    claimId(path, rel, false);
    const entry = { rel, path: i };
    relationshipEntries.push(entry);
    if (isText(rel.id) && !relationshipById.has(rel.id)) relationshipById.set(rel.id, entry);
    const at = label(path, rel);
    checkKeys(at, rel, KEYS.relationship);
    requireText(at, rel, 'from');
    requireText(at, rel, 'to');
    requireText(at, rel, 'label');
    optionalText(at, rel, 'technology');
    optionalText(at, rel, 'details');
    optionalBoolean(at, rel, 'async');
    checkEvidence(at, rel);
    let endpointsExist = true;
    for (const end of ['from', 'to']) {
      if (isText(rel[end]) && !byId.has(rel[end])) {
        fail(at, `${end} "${rel[end]}" does not exist`);
        endpointsExist = false;
      }
    }
    if (!isText(rel.from) || !isText(rel.to) || !endpointsExist) return;
    pairs.add(`${rel.from}\n${rel.to}`);
    if (rel.from === rel.to) fail(at, `from and to are both "${rel.from}"`);
    else if (isInside(rel.from, rel.to)) {
      fail(at, `"${rel.from}" is inside "${rel.to}"; relate it to a sibling or an outside element`);
    } else if (isInside(rel.to, rel.from)) {
      fail(at, `"${rel.to}" is inside "${rel.from}"; relate it to a sibling or an outside element`);
    }
  });

  (flows ?? []).forEach((flow, i) => {
    const path = `flows[${i}]`;
    if (!isObject(flow)) {
      fail(path, 'must be an object');
      return;
    }
    claimId(path, flow, true);
    const at = label(path, flow);
    checkKeys(at, flow, KEYS.flow);
    requireText(at, flow, 'name');
    optionalText(at, flow, 'description');
    if (!Array.isArray(flow.steps) || flow.steps.length === 0) {
      fail(at, 'steps must be a non-empty array');
      return;
    }
    flow.steps.forEach((step, j) => {
      const stepAt = `${at} steps[${j}]`;
      if (!isObject(step)) {
        fail(stepAt, 'must be an object');
        return;
      }
      checkKeys(stepAt, step, KEYS.step);
      requireText(stepAt, step, 'from');
      requireText(stepAt, step, 'to');
      requireText(stepAt, step, 'label');
      optionalText(stepAt, step, 'data');
      optionalBoolean(stepAt, step, 'reply');
      optionalText(stepAt, step, 'relationship');
      const named = isText(step.relationship) && relationships ? relationshipById.get(step.relationship) : undefined;
      if (isText(step.relationship) && relationships && !named) fail(stepAt, `relationship "${step.relationship}" does not exist`);
      let endpointsExist = isText(step.from) && isText(step.to);
      for (const end of ['from', 'to']) {
        if (isText(step[end]) && !byId.has(step[end])) {
          fail(stepAt, `${end} "${step[end]}" does not exist`);
          endpointsExist = false;
        }
      }
      if (!endpointsExist || !relationships) return;
      const forward = pairs.has(`${step.from}\n${step.to}`);
      const backward = pairs.has(`${step.to}\n${step.from}`);
      if (step.reply === true && !backward) {
        fail(stepAt, `reply step needs a relationship from "${step.to}" to "${step.from}"`);
      } else if (step.reply !== true && !forward) {
        const hint = backward ? ` (set reply: true if this step answers "${step.to}")` : '';
        fail(stepAt, `no relationship from "${step.from}" to "${step.to}"${hint}`);
      } else {
        const [start, end] = step.reply === true ? [step.to, step.from] : [step.from, step.to];
        const matching = relationshipEntries.filter(({ rel }) => rel.from === start && rel.to === end);
        if (named) {
          if (!matching.includes(named)) fail(stepAt, `relationship "${step.relationship}" does not go from "${start}" to "${end}"`);
        } else if (!('relationship' in step) && matching.length > 1 && differ(matching)) {
          const choices = matching.map(({ rel, path }) => (isText(rel.id) ? rel.id : `relationships[${path}] (give it an id first)`));
          fail(
            stepAt,
            `${matching.length} relationships go from "${start}" to "${end}" and differ in async, label or technology; set relationship to one of: ${choices.join(', ')}`,
          );
        }
      }
    });
  });

  if (errors.length > 0) return { errors, warnings: [] };
  return { errors, warnings: collectWarnings(model) };
}

function collectWarnings(model) {
  const warnings = [];
  const index = indexModel({ ...model, flows: model.flows ?? [] });
  for (const focus of viewFoci(index)) {
    const view = deriveView(index, focus);
    if (view.nodes.length > MAX_VIEW_ELEMENTS) {
      warnings.push(
        `view "${focus ?? 'context'}" shows ${view.nodes.length} elements (more than ${MAX_VIEW_ELEMENTS}); consider splitting or grouping it`,
      );
    }
  }
  const connected = new Set();
  for (const rel of model.relationships) {
    for (const id of [...ancestry(index, rel.from), ...ancestry(index, rel.to)]) connected.add(id);
  }
  for (const element of model.elements) {
    if (!connected.has(element.id)) warnings.push(`element "${element.id}" has no relationships`);
  }
  const inferred = model.elements.filter((e) => e.confidence === 'inferred').map((e) => e.id);
  if (inferred.length > 0) {
    warnings.push(`${plural(inferred.length, 'element')} ${inferred.length === 1 ? 'is' : 'are'} inferred: ${inferred.join(', ')}`);
  }
  model.relationships.forEach((rel, i) => {
    for (const end of [rel.from, rel.to]) {
      if (hasChildren(index, end)) {
        warnings.push(
          `relationships[${i}]: "${end}" has children, so this relationship is hidden in its view; connect a specific child instead`,
        );
      }
    }
  });
  return warnings;
}
