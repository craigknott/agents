import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const skillDir = fileURLToPath(new URL('../../skills/c4-architecture/', import.meta.url));
export const buildScript = `${skillDir}scripts/build.mjs`;
export const exampleModelPath = `${skillDir}assets/example-model.json`;

export function exampleModel() {
  return JSON.parse(readFileSync(exampleModelPath, 'utf8'));
}

export function smallModel() {
  return {
    title: 'Tiny shop',
    scope: 'Checkout path of the tiny shop',
    source: { repository: 'example/tiny-shop', commit: 'abc1234' },
    elements: [
      { id: 'customer', kind: 'person', name: 'Customer', description: 'Buys things' },
      { id: 'shop', kind: 'system', name: 'Shop', description: 'Sells things' },
      { id: 'shop.web', kind: 'container', parent: 'shop', name: 'Web app', technology: 'React', description: 'Storefront', shape: 'webapp' },
      { id: 'shop.api', kind: 'container', parent: 'shop', name: 'API', technology: 'Node.js', description: 'Business logic' },
      { id: 'shop.db', kind: 'container', parent: 'shop', name: 'Database', technology: 'PostgreSQL', description: 'Orders and products', shape: 'database' },
      { id: 'shop.api.orders', kind: 'component', parent: 'shop.api', name: 'Orders', description: 'Creates orders' },
      { id: 'shop.api.pay', kind: 'component', parent: 'shop.api', name: 'Payments', description: 'Charges cards' },
      { id: 'payco', kind: 'system', name: 'PayCo', description: 'Card payments', external: true },
    ],
    relationships: [
      { id: 'r1', from: 'customer', to: 'shop.web', label: 'Places orders', technology: 'HTTPS' },
      { id: 'r2', from: 'shop.web', to: 'shop.api.orders', label: 'Submits orders', technology: 'JSON/HTTPS' },
      { id: 'r3', from: 'shop.api.orders', to: 'shop.api.pay', label: 'Requests charge' },
      { id: 'r4', from: 'shop.api.pay', to: 'payco', label: 'Charges card', technology: 'HTTPS' },
      { id: 'r5', from: 'shop.api.orders', to: 'shop.db', label: 'Writes orders', technology: 'SQL' },
      { id: 'r6', from: 'payco', to: 'shop.api.orders', label: 'Sends payment events', async: true },
    ],
    flows: [
      {
        id: 'checkout',
        name: 'Checkout',
        steps: [
          { from: 'customer', to: 'shop.web', label: 'Clicks buy' },
          { from: 'shop.web', to: 'shop.api.orders', label: 'POST /orders', data: 'cart' },
          { from: 'shop.api.orders', to: 'shop.db', label: 'Insert order' },
          { from: 'shop.api.orders', to: 'shop.api.pay', label: 'Charge' },
          { from: 'shop.api.pay', to: 'payco', label: 'Create charge' },
          { from: 'payco', to: 'shop.api.pay', label: 'Charge accepted', reply: true },
          { from: 'shop.api.pay', to: 'shop.api.orders', label: 'Paid', reply: true },
          { from: 'shop.api.orders', to: 'shop.web', label: '201 Created', reply: true },
          { from: 'shop.web', to: 'customer', label: 'Shows receipt', reply: true },
        ],
      },
    ],
  };
}

export function ringModel(size, extraPerNode) {
  const elements = [{ id: 'sys', kind: 'system', name: 'System', description: 'The system' }];
  for (let i = 0; i < size; i += 1) {
    elements.push({ id: `sys.c${i}`, kind: 'container', parent: 'sys', name: `Container ${i}`, description: 'A container' });
  }
  const relationships = [];
  for (let i = 0; i < size; i += 1) {
    for (let step = 1; step <= extraPerNode; step += 1) {
      relationships.push({ from: `sys.c${i}`, to: `sys.c${(i + step) % size}`, label: `Calls ${i} ${step}` });
    }
  }
  return { title: 'Ring', scope: 'Ring', elements, relationships };
}
