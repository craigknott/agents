import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  indexModel,
  liftEndpoint,
  deriveView,
  viewFoci,
  liftFlow,
  isDenseView,
  DENSE_EDGE_LIMIT,
} from '../../skills/c4-architecture/scripts/derive.mjs';
import { smallModel, exampleModel, ringModel } from './fixtures.mjs';

function edgeSummary(view) {
  return view.edges.map((e) => [e.id, e.relationships.map((r) => r.key)]);
}

function nodeSummary(view) {
  return view.nodes.map((n) => [n.id, n.parent, n.inner]);
}

function withOtherSystem(model) {
  model.elements.push(
    { id: 'other', kind: 'system', name: 'Other', description: 'Another system' },
    { id: 'other.svc', kind: 'container', parent: 'other', name: 'Svc', description: 'A service' },
    { id: 'other.svc.x', kind: 'component', parent: 'other.svc', name: 'X', description: 'A component' },
  );
  return model;
}

test('views exist for the context and every element with children', () => {
  assert.deepEqual(viewFoci(indexModel(smallModel())), [null, 'shop', 'shop.api']);
});

test('endpoints lift to the child of the deepest common ancestor', () => {
  const index = indexModel(withOtherSystem(smallModel()));
  assert.equal(liftEndpoint(index, null, 'shop.api.orders'), 'shop');
  assert.equal(liftEndpoint(index, null, 'customer'), 'customer');
  assert.equal(liftEndpoint(index, 'shop', 'shop.api.orders'), 'shop.api');
  assert.equal(liftEndpoint(index, 'shop', 'shop.db'), 'shop.db');
  assert.equal(liftEndpoint(index, 'shop', 'other.svc.x'), 'other');
  assert.equal(liftEndpoint(index, 'shop.api', 'shop.api.pay'), 'shop.api.pay');
  assert.equal(liftEndpoint(index, 'shop.api', 'shop.web'), 'shop.web');
  assert.equal(liftEndpoint(index, 'shop.api', 'other.svc.x'), 'other');
  assert.equal(liftEndpoint(index, 'shop.api', 'customer'), 'customer');
  assert.equal(liftEndpoint(index, 'shop.api', 'shop.api'), null);
  assert.equal(liftEndpoint(index, 'shop.api', 'shop'), null);
});

test('the context view shows persons and systems with lifted, directed edges and no self-loops', () => {
  const view = deriveView(indexModel(smallModel()), null);
  assert.equal(view.focus, null);
  assert.deepEqual(nodeSummary(view), [
    ['customer', null, true],
    ['shop', null, true],
    ['payco', null, true],
  ]);
  assert.deepEqual(view.boundaries, []);
  assert.deepEqual(edgeSummary(view), [
    ['customer->shop', ['r1']],
    ['shop->payco', ['r4']],
    ['payco->shop', ['r6']],
  ]);
});

test('a container view shows the containers in a boundary plus connected outside elements', () => {
  const view = deriveView(indexModel(smallModel()), 'shop');
  assert.deepEqual(nodeSummary(view), [
    ['shop.web', 'shop', true],
    ['shop.api', 'shop', true],
    ['shop.db', 'shop', true],
    ['customer', null, false],
    ['payco', null, false],
  ]);
  assert.deepEqual(view.boundaries, [{ id: 'shop', parent: null }]);
  assert.deepEqual(edgeSummary(view), [
    ['customer->shop.web', ['r1']],
    ['shop.web->shop.api', ['r2']],
    ['shop.api->payco', ['r4']],
    ['shop.api->shop.db', ['r5']],
    ['payco->shop.api', ['r6']],
  ]);
});

test('a component view keeps sibling containers, collapses other systems and nests boundaries', () => {
  const model = withOtherSystem(smallModel());
  model.relationships.push({ id: 'r7', from: 'shop.api.pay', to: 'other.svc.x', label: 'Reports' });
  const view = deriveView(indexModel(model), 'shop.api');
  assert.deepEqual(nodeSummary(view), [
    ['shop.api.orders', 'shop.api', true],
    ['shop.api.pay', 'shop.api', true],
    ['shop.web', 'shop', false],
    ['shop.db', 'shop', false],
    ['payco', null, false],
    ['other', null, false],
  ]);
  assert.deepEqual(view.boundaries, [
    { id: 'shop', parent: null },
    { id: 'shop.api', parent: 'shop' },
  ]);
  assert.deepEqual(edgeSummary(view), [
    ['shop.web->shop.api.orders', ['r2']],
    ['shop.api.orders->shop.api.pay', ['r3']],
    ['shop.api.pay->payco', ['r4']],
    ['shop.api.orders->shop.db', ['r5']],
    ['payco->shop.api.orders', ['r6']],
    ['shop.api.pay->other', ['r7']],
  ]);
});

test('outside elements that only touch other outside elements stay out of the view', () => {
  const view = deriveView(indexModel(smallModel()), 'shop.api');
  assert.ok(!view.nodes.some((n) => n.id === 'customer'));
  assert.ok(!view.edges.some((e) => e.from === 'customer'));
});

test('edges between two outside elements that are both shown are kept', () => {
  const model = smallModel();
  model.relationships.push({ id: 'r7', from: 'shop.web', to: 'shop.db', label: 'Reads cache' });
  const view = deriveView(indexModel(model), 'shop.api');
  assert.ok(view.edges.some((e) => e.id === 'shop.web->shop.db'));
});

test('an ancestor boundary is omitted when no sibling of the focus is shown', () => {
  const model = smallModel();
  model.relationships = model.relationships.filter((r) => r.id !== 'r2' && r.id !== 'r5');
  model.flows = [];
  const view = deriveView(indexModel(model), 'shop.api');
  assert.deepEqual(view.boundaries, [{ id: 'shop.api', parent: null }]);
});

test('parallel lifted edges merge into one edge that lists the originals', () => {
  const model = smallModel();
  model.relationships.push(
    { id: 'r7', from: 'shop.web', to: 'shop.api.pay', label: 'Lists saved cards', technology: 'JSON/HTTPS' },
    { id: 'r8', from: 'shop.web', to: 'shop.api.orders', label: 'Submits orders', technology: 'gRPC' },
  );
  const view = deriveView(indexModel(model), 'shop');
  const merged = view.edges.find((e) => e.id === 'shop.web->shop.api');
  assert.deepEqual(merged.relationships.map((r) => r.key), ['r2', 'r7', 'r8']);
  assert.equal(merged.label, 'Submits orders (+1 more)');
  assert.equal(merged.technology, 'JSON/HTTPS, gRPC');
  assert.equal(merged.async, false);
  assert.equal(view.edges.filter((e) => e.from === 'shop.web' && e.to === 'shop.api').length, 1);
});

test('a merged edge is async only when every original is async', () => {
  const model = smallModel();
  model.relationships.push({ id: 'r7', from: 'payco', to: 'shop.api.pay', label: 'Sends refunds', async: true });
  const context = deriveView(indexModel(model), null);
  assert.equal(context.edges.find((e) => e.id === 'payco->shop').async, true);
  model.relationships.push({ id: 'r8', from: 'payco', to: 'shop.api.pay', label: 'Answers lookups' });
  const mixed = deriveView(indexModel(model), null);
  assert.equal(mixed.edges.find((e) => e.id === 'payco->shop').async, false);
});

test('relationships without ids get positional keys', () => {
  const model = smallModel();
  delete model.relationships[0].id;
  const view = deriveView(indexModel(model), null);
  assert.deepEqual(view.edges[0].relationships.map((r) => r.key), ['#1']);
});

test('a flow in the context view collapses consecutive internal steps', () => {
  const index = indexModel(smallModel());
  const view = deriveView(index, null);
  const { segments, participants } = liftFlow(index, view, index.model.flows[0]);
  assert.deepEqual(
    segments.map((s) => [s.kind, s.from ?? s.element ?? null, s.to ?? null, s.edge ?? null, s.steps]),
    [
      ['step', 'customer', 'shop', 'customer->shop', [0]],
      ['internal', 'shop', null, null, [1, 2, 3]],
      ['step', 'shop', 'payco', 'shop->payco', [4]],
      ['step', 'payco', 'shop', 'shop->payco', [5]],
      ['internal', 'shop', null, null, [6, 7]],
      ['step', 'shop', 'customer', 'customer->shop', [8]],
    ],
  );
  assert.equal(segments[3].reply, true);
  assert.deepEqual(participants, ['customer', 'shop', 'payco']);
});

test('a flow in a container view lifts steps to containers and keeps single internal steps separate', () => {
  const index = indexModel(smallModel());
  const view = deriveView(index, 'shop');
  const { segments, participants } = liftFlow(index, view, index.model.flows[0]);
  assert.deepEqual(
    segments.map((s) => [s.kind, s.edge ?? s.element, s.steps]),
    [
      ['step', 'customer->shop.web', [0]],
      ['step', 'shop.web->shop.api', [1]],
      ['step', 'shop.api->shop.db', [2]],
      ['internal', 'shop.api', [3]],
      ['step', 'shop.api->payco', [4]],
      ['step', 'shop.api->payco', [5]],
      ['internal', 'shop.api', [6]],
      ['step', 'shop.web->shop.api', [7]],
      ['step', 'customer->shop.web', [8]],
    ],
  );
  assert.deepEqual(participants, ['customer', 'shop.web', 'shop.api', 'shop.db', 'payco']);
});

test('a flow step whose edge is not drawn in the view keeps its lifted endpoints with no edge', () => {
  const index = indexModel(smallModel());
  const view = deriveView(index, 'shop.api');
  const { segments, participants } = liftFlow(index, view, index.model.flows[0]);
  assert.deepEqual([segments[0].kind, segments[0].from, segments[0].to, segments[0].edge], ['step', 'customer', 'shop.web', null]);
  assert.equal(segments[1].edge, 'shop.web->shop.api.orders');
  assert.equal(participants[0], 'customer');
});

test('steps that touch the focus itself are hidden and collapsed', () => {
  const model = smallModel();
  model.relationships.push({ id: 'r7', from: 'customer', to: 'shop', label: 'Visits' });
  model.flows.push({
    id: 'visit',
    name: 'Visit',
    steps: [
      { from: 'customer', to: 'shop', label: 'Visits' },
      { from: 'customer', to: 'shop', label: 'Visits again' },
      { from: 'customer', to: 'shop.web', label: 'Places order' },
    ],
  });
  const index = indexModel(model);
  const flow = index.model.flows[1];
  const inShop = liftFlow(index, deriveView(index, 'shop'), flow).segments;
  assert.deepEqual(inShop.map((s) => [s.kind, s.steps]), [['hidden', [0, 1]], ['step', [2]]]);
  const inContext = liftFlow(index, deriveView(index, null), flow).segments;
  assert.deepEqual(inContext.map((s) => [s.kind, s.steps]), [['step', [0]], ['step', [1]], ['step', [2]]]);
});

test('a step inherits async from the relationship it follows', () => {
  const model = smallModel();
  model.flows.push({ id: 'events', name: 'Events', steps: [{ from: 'payco', to: 'shop.api.orders', label: 'Webhook' }] });
  const index = indexModel(model);
  const [segment] = liftFlow(index, deriveView(index, null), index.model.flows[1]).segments;
  assert.equal(segment.async, true);
  assert.equal(segment.edge, 'payco->shop');
});

test('a step follows the relationship it names when several join the same endpoints', () => {
  const model = smallModel();
  model.relationships.push({ id: 'r7', from: 'shop.api.orders', to: 'shop.api.pay', label: 'Queues a charge', async: true });
  model.flows = [
    {
      id: 'pair',
      name: 'Pair',
      steps: [
        { from: 'shop.api.orders', to: 'shop.api.pay', label: 'Charge now', relationship: 'r3' },
        { from: 'shop.api.orders', to: 'shop.api.pay', label: 'Charge later', relationship: 'r7' },
      ],
    },
  ];
  const index = indexModel(model);
  const view = deriveView(index, 'shop.api');
  const flipped = structuredClone(model);
  flipped.relationships.reverse();
  const flippedIndex = indexModel(flipped);
  for (const [idx, v] of [[index, view], [flippedIndex, deriveView(flippedIndex, 'shop.api')]]) {
    const segments = liftFlow(idx, v, idx.model.flows[0]).segments;
    assert.deepEqual(segments.map((s) => s.async), [false, true]);
  }
});

test('a reply step follows the named reverse relationship', () => {
  const model = smallModel();
  model.relationships.push({ id: 'r7', from: 'shop.api.pay', to: 'shop.api.orders', label: 'Confirms', async: true });
  model.flows = [
    {
      id: 'back',
      name: 'Back',
      steps: [{ from: 'shop.api.orders', to: 'shop.api.pay', label: 'Confirmed', reply: true, relationship: 'r7' }],
    },
  ];
  const index = indexModel(model);
  const [segment] = liftFlow(index, deriveView(index, 'shop.api'), index.model.flows[0]).segments;
  assert.equal(segment.async, true);
});

test('every example flow lifts in every view without losing steps', () => {
  const index = indexModel(exampleModel());
  for (const focus of viewFoci(index)) {
    const view = deriveView(index, focus);
    for (const flow of index.model.flows) {
      const steps = liftFlow(index, view, flow).segments.flatMap((s) => s.steps);
      assert.deepEqual(steps, flow.steps.map((_, i) => i), `${flow.id} in ${focus}`);
    }
  }
});

test('a view is dense only when it has more edges than the limit', () => {
  const index = indexModel(ringModel(8, 2));
  const view = deriveView(index, 'sys');
  assert.equal(view.edges.length, 16);
  assert.equal(DENSE_EDGE_LIMIT, 14);
  assert.equal(isDenseView(view), true);
  assert.equal(isDenseView({ edges: new Array(DENSE_EDGE_LIMIT).fill({}) }), false);
  assert.equal(isDenseView({ edges: new Array(DENSE_EDGE_LIMIT + 1).fill({}) }), true);
});

test('merged parallel relationships count once toward density', () => {
  const model = ringModel(6, 1);
  for (let i = 0; i < 6; i += 1) {
    model.relationships.push({ from: `sys.c${i}`, to: `sys.c${(i + 1) % 6}`, label: `Also ${i}` });
  }
  const view = deriveView(indexModel(model), 'sys');
  assert.equal(model.relationships.length, 12);
  assert.equal(view.edges.length, 6);
  assert.equal(isDenseView(view), false);
});

test('no example view is dense so its edge labels stay visible', () => {
  const index = indexModel(exampleModel());
  for (const focus of viewFoci(index)) {
    const view = deriveView(index, focus);
    assert.equal(isDenseView(view), false, `${focus} has ${view.edges.length} edges`);
  }
});
