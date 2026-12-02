import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validateModel } from '../../skills/c4-architecture/scripts/validate.mjs';
import { readFileSync } from 'node:fs';
import { smallModel, exampleModel, skillDir } from './fixtures.mjs';

function errorsOf(mutate) {
  const model = smallModel();
  mutate(model);
  return validateModel(model).errors;
}

function element(model, id) {
  return model.elements.find((e) => e.id === id);
}

function assertError(errors, expected) {
  assert.ok(
    errors.some((e) => e === expected),
    `expected error ${JSON.stringify(expected)}\nactual:\n${errors.join('\n')}`,
  );
}

test('the small fixture and the example model are valid', () => {
  assert.deepEqual(validateModel(smallModel()).errors, []);
  assert.deepEqual(validateModel(exampleModel()).errors, []);
});

test('the model must be an object with the required top-level fields', () => {
  assert.deepEqual(validateModel([]).errors, ['model: must be a JSON object']);
  const errors = errorsOf((m) => {
    m.title = '';
    delete m.scope;
    m.elements = {};
    m.relationships = 'none';
    m.flows = 3;
  });
  assertError(errors, 'title: must be a non-empty string');
  assertError(errors, 'scope: must be a non-empty string');
  assertError(errors, 'elements: must be a non-empty array');
  assertError(errors, 'relationships: must be an array');
  assertError(errors, 'flows: must be an array');
});

test('source needs a repository and a commit', () => {
  const errors = errorsOf((m) => {
    m.source = { repository: ' ', branch: 'main' };
  });
  assertError(errors, 'source.repository: must be a non-empty string');
  assertError(errors, 'source.commit: must be a non-empty string');
  assertError(errors, 'source: unknown key "branch"');
});

test('ids are unique across elements, relationships and flows', () => {
  const errors = errorsOf((m) => {
    m.elements.push({ id: 'shop', kind: 'system', name: 'Shop again', description: 'Duplicate' });
    m.relationships[0].id = 'checkout';
  });
  assertError(errors, 'elements[8] "shop": duplicate id "shop" (first used at elements[1])');
  assertError(errors, 'flows[0] "checkout": duplicate id "checkout" (first used at relationships[0])');
});

test('ids must match the id pattern', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').id = 'Customer';
    m.relationships[1].id = 'r 2';
    m.flows[0].id = '-checkout';
  });
  assertError(errors, 'elements[0] "Customer": id must match ^[a-z0-9][a-z0-9._-]*$');
  assertError(errors, 'relationships[1] "r 2": id must match ^[a-z0-9][a-z0-9._-]*$');
  assertError(errors, 'flows[0] "-checkout": id must match ^[a-z0-9][a-z0-9._-]*$');
});

test('elements need an id', () => {
  const errors = errorsOf((m) => {
    delete m.elements[0].id;
  });
  assertError(errors, 'elements[0]: id must be a non-empty string');
});

test('kind must be one of the four C4 kinds', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').kind = 'actor';
  });
  assertError(errors, 'elements[0] "customer": kind must be one of person, system, container, component');
});

test('persons and systems have no parent', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').parent = 'shop';
    element(m, 'payco').parent = 'shop';
  });
  assertError(errors, 'elements[0] "customer": a person cannot have a parent');
  assertError(errors, 'elements[7] "payco": a system cannot have a parent');
});

test("a container's parent is a system", () => {
  const errors = errorsOf((m) => {
    delete element(m, 'shop.web').parent;
    element(m, 'shop.db').parent = 'shop.api';
  });
  assertError(errors, 'elements[2] "shop.web": a container needs a parent system');
  assertError(errors, `elements[4] "shop.db": parent "shop.api" is a container; a container's parent must be a system`);
});

test("a component's parent is a container", () => {
  const errors = errorsOf((m) => {
    delete element(m, 'shop.api.orders').parent;
    element(m, 'shop.api.pay').parent = 'shop';
  });
  assertError(errors, 'elements[5] "shop.api.orders": a component needs a parent container');
  assertError(errors, `elements[6] "shop.api.pay": parent "shop" is a system; a component's parent must be a container`);
});

test('a parent must exist', () => {
  const errors = errorsOf((m) => {
    element(m, 'shop.web').parent = 'shopp';
  });
  assertError(errors, 'elements[2] "shop.web": parent "shopp" does not exist');
});

test('relationship endpoints must exist', () => {
  const errors = errorsOf((m) => {
    m.relationships[0].from = 'client';
    m.relationships[1].to = 'shop.api.order';
  });
  assertError(errors, 'relationships[0] "r1": from "client" does not exist');
  assertError(errors, 'relationships[1] "r2": to "shop.api.order" does not exist');
});

test('self-relationships are rejected', () => {
  const errors = errorsOf((m) => {
    m.relationships[2].to = 'shop.api.orders';
  });
  assertError(errors, 'relationships[2] "r3": from and to are both "shop.api.orders"');
});

test('relationships between an element and its own ancestor are rejected', () => {
  const errors = errorsOf((m) => {
    m.relationships[2].to = 'shop.api';
  });
  assertError(errors, 'relationships[2] "r3": "shop.api.orders" is inside "shop.api"; relate it to a sibling or an outside element');
});

test('flow step endpoints must exist', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps[0].from = 'ghost';
  });
  assertError(errors, 'flows[0] "checkout" steps[0]: from "ghost" does not exist');
});

test('every flow step follows an existing relationship between exactly those elements', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps[1].to = 'shop.api';
    m.flows[0].steps.push({ from: 'customer', to: 'payco', label: 'Pays directly' });
  });
  assertError(errors, 'flows[0] "checkout" steps[1]: no relationship from "shop.web" to "shop.api"');
  assertError(errors, 'flows[0] "checkout" steps[9]: no relationship from "customer" to "payco"');
});

test('reply steps follow the reverse relationship, and a reverse-only step needs reply', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps[5].reply = false;
    m.flows[0].steps[1].reply = true;
  });
  assertError(errors, 'flows[0] "checkout" steps[5]: no relationship from "payco" to "shop.api.pay" (set reply: true if this step answers "shop.api.pay")');
  assertError(errors, 'flows[0] "checkout" steps[1]: reply step needs a relationship from "shop.api.orders" to "shop.web"');
});

function withParallelRelationships(mutate = () => {}) {
  return errorsOf((m) => {
    m.relationships.push({ id: 'r7', from: 'shop.api.orders', to: 'shop.api.pay', label: 'Queues a charge', async: true });
    mutate(m);
  });
}

test('a step needs a relationship id when parallel relationships differ', () => {
  const errors = withParallelRelationships();
  assertError(
    errors,
    'flows[0] "checkout" steps[3]: 2 relationships go from "shop.api.orders" to "shop.api.pay" and differ in async, label or technology; set relationship to one of: r3, r7',
  );
});

test('a step with a relationship id resolves the ambiguity', () => {
  const errors = withParallelRelationships((m) => {
    m.flows[0].steps[3].relationship = 'r7';
    m.flows[0].steps[6].relationship = 'r3';
  });
  assert.deepEqual(errors, []);
});

test('identical parallel relationships do not need a relationship id', () => {
  const errors = errorsOf((m) => {
    m.relationships.push({ id: 'r7', from: 'shop.api.orders', to: 'shop.api.pay', label: 'Requests charge' });
  });
  assert.deepEqual(errors, []);
});

test('ambiguous unnamed relationships are listed by position', () => {
  const errors = errorsOf((m) => {
    m.relationships.push({ from: 'shop.api.orders', to: 'shop.api.pay', label: 'Queues a charge', async: true });
  });
  assertError(
    errors,
    'flows[0] "checkout" steps[3]: 2 relationships go from "shop.api.orders" to "shop.api.pay" and differ in async, label or technology; set relationship to one of: r3, relationships[6] (give it an id first)',
  );
});

test('reply steps resolve ambiguity in the reverse direction', () => {
  const errors = errorsOf((m) => {
    m.relationships.push({ id: 'r7', from: 'shop.api.orders', to: 'shop.api.pay', label: 'Queues a charge', async: true });
    m.flows[0].steps[3].relationship = 'r3';
  });
  assertError(
    errors,
    'flows[0] "checkout" steps[6]: 2 relationships go from "shop.api.orders" to "shop.api.pay" and differ in async, label or technology; set relationship to one of: r3, r7',
  );
  assert.ok(!errors.some((e) => e.includes('steps[3]')), errors.join('\n'));
});

test('a step relationship must exist and match the step endpoints and direction', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps[0].relationship = 'nope';
    m.flows[0].steps[1].relationship = 'r3';
    m.flows[0].steps[7].relationship = 'r1';
    m.flows[0].steps[8].relationship = '';
    m.flows[0].steps[2].relationship = 'shop';
  });
  assertError(errors, 'flows[0] "checkout" steps[0]: relationship "nope" does not exist');
  assertError(errors, 'flows[0] "checkout" steps[1]: relationship "r3" does not go from "shop.web" to "shop.api.orders"');
  assertError(errors, 'flows[0] "checkout" steps[7]: relationship "r1" does not go from "shop.web" to "shop.api.orders"');
  assertError(errors, 'flows[0] "checkout" steps[8]: relationship must be a non-empty string');
  assertError(errors, 'flows[0] "checkout" steps[2]: relationship "shop" does not exist');
});

test('a step relationship that matches is accepted', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps[1].relationship = 'r2';
    m.flows[0].steps[5].relationship = 'r4';
  });
  assert.deepEqual(errors, []);
});

test('independent problems are reported even when the hierarchy is broken', () => {
  const errors = errorsOf((m) => {
    m.title = '';
    m.relationships[2].to = 'shop.api';
  });
  assertError(errors, 'title: must be a non-empty string');
  assertError(errors, 'relationships[2] "r3": "shop.api.orders" is inside "shop.api"; relate it to a sibling or an outside element');
});

test('a parent-child relationship is still reported when another element is invalid', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').kind = 'actor';
    element(m, 'payco').name = '';
    m.relationships[2].to = 'shop.api';
  });
  assertError(errors, 'relationships[2] "r3": "shop.api.orders" is inside "shop.api"; relate it to a sibling or an outside element');
  assertError(errors, 'elements[7] "payco": name must be a non-empty string');
});

test('required strings must be non-empty', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').name = '';
    element(m, 'shop').description = '   ';
    m.relationships[0].label = '';
    m.flows[0].name = '';
    m.flows[0].steps[0].label = '';
  });
  assertError(errors, 'elements[0] "customer": name must be a non-empty string');
  assertError(errors, 'elements[1] "shop": description must be a non-empty string');
  assertError(errors, 'relationships[0] "r1": label must be a non-empty string');
  assertError(errors, 'flows[0] "checkout": name must be a non-empty string');
  assertError(errors, 'flows[0] "checkout" steps[0]: label must be a non-empty string');
});

test('flows need at least one step', () => {
  const errors = errorsOf((m) => {
    m.flows[0].steps = [];
  });
  assertError(errors, 'flows[0] "checkout": steps must be a non-empty array');
});

test('unknown keys are rejected at every level, with a suggestion for near misses', () => {
  const errors = errorsOf((m) => {
    m.titel = 'typo';
    element(m, 'shop.api').techology = 'Node.js';
    element(m, 'shop.api').details = [{ title: 'Endpoints', items: ['GET /x'], extra: true }];
    element(m, 'shop.api').source = [{ path: 'src/a.ts', lines: 3 }];
    m.relationships[0].sync = true;
    m.flows[0].steps[0].note = 'x';
    m.flows[0].owner = 'team';
  });
  assertError(errors, 'model: unknown key "titel" (did you mean "title"?)');
  assertError(errors, 'elements[3] "shop.api": unknown key "techology" (did you mean "technology"?)');
  assertError(errors, 'elements[3] "shop.api" details[0]: unknown key "extra"');
  assertError(errors, 'elements[3] "shop.api" source[0]: unknown key "lines" (did you mean "line"?)');
  assertError(errors, 'relationships[0] "r1": unknown key "sync" (did you mean "async"?)');
  assertError(errors, 'flows[0] "checkout" steps[0]: unknown key "note"');
  assertError(errors, 'flows[0] "checkout": unknown key "owner"');
});

test('optional fields are type-checked', () => {
  const errors = errorsOf((m) => {
    const api = element(m, 'shop.api');
    api.facts = { Port: 8080 };
    api.details = [{ title: 'Endpoints', items: [] }];
    api.source = [{ path: 'src/a.ts', line: 0 }];
    api.external = 'no';
    api.shape = 'cylinder';
    api.confidence = 'maybe';
    m.relationships[0].async = 'yes';
    m.flows[0].steps[0].reply = 1;
  });
  assertError(errors, 'elements[3] "shop.api": facts.Port must be a non-empty string');
  assertError(errors, 'elements[3] "shop.api" details[0]: items must be a non-empty array of strings');
  assertError(errors, 'elements[3] "shop.api" source[0]: line must be a positive integer');
  assertError(errors, 'elements[3] "shop.api": external must be true or false');
  assertError(errors, 'elements[3] "shop.api": shape must be one of default, database, queue, webapp, mobile');
  assertError(errors, 'elements[3] "shop.api": confidence must be one of confirmed, inferred');
  assertError(errors, 'relationships[0] "r1": async must be true or false');
  assertError(errors, 'flows[0] "checkout" steps[0]: reply must be true or false');
});

test('all problems are reported together', () => {
  const errors = errorsOf((m) => {
    element(m, 'customer').kind = 'actor';
    m.relationships[0].from = 'client';
    m.flows[0].steps[0].label = '';
    m.typo = 1;
  });
  assert.ok(errors.length >= 4, errors.join('\n'));
});

test('warnings flag large views, unconnected elements, inferred elements and relationships hidden by children', () => {
  const model = smallModel();
  for (let i = 0; i < 14; i += 1) {
    model.elements.push({ id: `shop.c${i}`, kind: 'container', parent: 'shop', name: `C${i}`, description: 'Filler' });
  }
  element(model, 'payco').confidence = 'inferred';
  model.relationships.push({ from: 'customer', to: 'shop', label: 'Uses' });
  const { errors, warnings } = validateModel(model);
  assert.deepEqual(errors, []);
  assert.ok(warnings.includes('view "shop" shows 19 elements (more than 15); consider splitting or grouping it'), warnings.join('\n'));
  assert.ok(warnings.includes('element "shop.c0" has no relationships'), warnings.join('\n'));
  assert.ok(warnings.includes('1 element is inferred: payco'), warnings.join('\n'));
  assert.ok(
    warnings.includes('relationships[6]: "shop" has children, so this relationship is hidden in its view; connect a specific child instead'),
    warnings.join('\n'),
  );
});

test('the small fixture has no warnings', () => {
  assert.deepEqual(validateModel(smallModel()).warnings, []);
});

test('the example in the model format reference is valid and warning-free', () => {
  const doc = readFileSync(`${skillDir}references/model-format.md`, 'utf8');
  const block = doc.match(/## Example\n\n```json\n([\s\S]*?)\n```/);
  assert.ok(block, 'example block not found');
  assert.deepEqual(validateModel(JSON.parse(block[1])), { errors: [], warnings: [] });
});
