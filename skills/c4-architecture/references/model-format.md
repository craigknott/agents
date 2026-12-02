# C4 Model Format

The model is one JSON file, usually `docs/architecture/c4-model.json`. You write only elements, relationships, and
flows. The builder derives every view from them, checks the model, and writes one self-contained HTML page:

```sh
node <skill>/scripts/build.mjs docs/architecture/c4-model.json -o docs/architecture/architecture.html
node <skill>/scripts/build.mjs docs/architecture/c4-model.json --check
```

| Exit code | Meaning |
|---|---|
| 0 | Valid. The page was written, or with `--check` nothing was written. Warnings may still be printed. |
| 1 | The model is invalid JSON or breaks a rule. Every problem is listed and no page is written. |
| 2 | Usage error, such as a missing argument, an unknown option, an unreadable file, or an `-o` path that is the model file itself (including a symlink or hard link to it). Nothing is written. |

Without `-o`, the page is written next to the model with an `.html` extension. Node 18 or later; no install step.

## Top Level

| Key | Required | Value |
|---|---|---|
| `title` | yes | Name of the model, such as `"Acme Shop architecture"`. The page title is its first two to four words. |
| `scope` | yes | One sentence on what part of the system the model covers. |
| `source` | no | `{"repository": "org/repo", "commit": "4f2c9e1"}`, both non-empty strings. Shown in the header. |
| `elements` | yes | Non-empty array of elements. |
| `relationships` | yes | Array of relationships; may be empty. |
| `flows` | no | Array of flows. |

Every object rejects unknown keys, so a typo such as `techology` is an error, not a silently ignored field.

## Elements

| Key | Required | Value |
|---|---|---|
| `id` | yes | Matches `^[a-z0-9][a-z0-9._-]*$`. Use dotted paths for nesting, such as `shop.api.orders`. |
| `kind` | yes | `person`, `system`, `container`, or `component`. |
| `name` | yes | Short display name. |
| `parent` | see rules | Id of the enclosing element. |
| `technology` | no | Runtime, framework, or product, such as `"Node.js 22, Fastify"`. |
| `description` | yes | One line shown on the box. |
| `summary` | no | Two or three sentences, shown in the hover tooltip and the detail panel. |
| `facts` | no | Object of short string pairs, such as `{"Port": "8080", "Replicas": "3"}`. Shown in the tooltip and panel. |
| `details` | no | Array of `{"title": "Endpoints", "items": ["GET /orders", "..."]}` sections, shown in the panel. Lists longer than four items collapse behind "Show more". |
| `source` | no | Array of `{"path": "src/server.ts", "line": 18}` code evidence; `line` is optional and a positive integer. |
| `external` | no | `true` for things outside the codebase in scope, such as a payment provider. Drawn in grey. |
| `shape` | no | `default`, `database`, `queue`, `webapp`, or `mobile`. Persons get a person glyph automatically. |
| `confidence` | no | `confirmed` (the default) or `inferred`. Inferred elements get a dashed border; say why in `details` or `summary`. |

Hierarchy rules:

- A `person` or `system` has no `parent`.
- A `container` needs a `parent` that is a `system`.
- A `component` needs a `parent` that is a `container`.

## Relationships

| Key | Required | Value |
|---|---|---|
| `id` | no | Same pattern as element ids. Unnamed relationships are referred to by position, such as `relationships[3]`. |
| `from`, `to` | yes | Element ids. |
| `label` | yes | Verb phrase, such as `"Enqueues fulfilment jobs"`. |
| `technology` | no | Protocol or mechanism, such as `"JSON/HTTPS"` or `"BullMQ"`. |
| `async` | no | `true` draws a dashed line and an open arrowhead in sequence views. |
| `details` | no | One or two sentences, shown in the edge tooltip and panel. |
| `source` | no | Code evidence, as for elements. |

Write each relationship at the most specific level you have evidence for: component to component, or component to an
external system. Do not also add the same relationship at the container or system level; the viewer lifts it.

Rules: both endpoints exist, `from` and `to` differ, and neither endpoint is inside the other.

## Flows

| Key | Required | Value |
|---|---|---|
| `id` | yes | Same pattern as element ids. |
| `name` | yes | Shown in the flow picker. |
| `description` | no | One sentence. |
| `steps` | yes | Non-empty array of steps, in order. |

| Step key | Required | Value |
|---|---|---|
| `from`, `to` | yes | Element ids, usually the most specific ones. |
| `label` | yes | What happens, such as `"POST /orders"`. |
| `data` | no | What travels, such as `"order id, amount"`. |
| `reply` | no | `true` for a response travelling back along an existing relationship. Drawn dashed. |
| `relationship` | see rules | Id of the relationship this step follows. Required when more than one relationship matches the step and they differ in `async`, `label`, or `technology`. |

Every step follows a relationship between exactly those two elements: `from` → `to`, or `to` → `from` when `reply`
is `true`. Add the relationship first when the validator reports a missing one.

When two relationships join the same elements in that direction, such as a synchronous RPC and an asynchronous queue
operation, give each an `id` and name the one a step follows in `relationship`. The step is drawn with that
relationship's arrow style. The validator rejects an id that does not exist or does not join the step's elements in
the step's direction. For a reply step, the relationship runs from the step's `to` to its `from`. The field is
optional when every matching relationship has the same `async`, `label`, and `technology`.

## Ids and Errors

Ids are unique across elements, relationships, and flows together. Each error names its JSON path and id, such as
`relationships[4] "web-orders": to "shop.api.order" does not exist`. Fix every error and rebuild.

Warnings do not fail the build:

- a derived view shows more than 15 elements; split the parent or group its children;
- an element has no relationships, directly or through its children;
- some elements are inferred; the count and ids are listed so you can report them;
- a relationship points at an element that has children, so it is hidden in that element's own view; connect a
  specific child instead.

## How Views Are Derived

There is one view for the context and one for each element that has children. The viewer and the validator use the
same functions in `scripts/derive.mjs`.

- **Context view:** every person and system.
- **Container view of a system:** its containers inside a labelled boundary, plus the outside elements connected to
  them.
- **Component view of a container:** its components inside a boundary, plus the connected outside elements. Sibling
  containers in the same system sit inside an outer system boundary.

Relationships are lifted into each view. For an endpoint inside the focus, use the focus's child that contains it.
For an endpoint outside the focus, find the deepest common ancestor of the endpoint and the focus, and use the
endpoint's ancestor that is a direct child of it. Sibling containers therefore stay containers in a component view,
other systems collapse to the system, and persons stay persons. An endpoint that is the focus itself, or one of its
ancestors, is not shown. Edges that become self-loops are dropped. Parallel edges with the same lifted ends merge
into one edge, labelled with the first label and "(+N more)", whose tooltip lists the original relationships.

A view with more than 14 edges after merging is dense. The viewer draws it with compact boxes and no edge label
boxes: a label shows in the line's tooltip, on the lines of the selected box, and on the active flow step. The "All
labels" toolbar button draws every label again. Keep views under 15 edges when labels matter.

Flows use the same lifting. In each view, consecutive steps that fall inside one element collapse into "N internal
steps", and steps that touch the focus itself become "N steps not shown at this level". The sequence view draws the
same steps, with the lifted elements as participants in order of first appearance.

## Example

```json
{
  "title": "Tiny shop",
  "scope": "Checkout in the tiny shop",
  "source": { "repository": "example/tiny-shop", "commit": "abc1234" },
  "elements": [
    { "id": "customer", "kind": "person", "name": "Customer", "description": "Buys things" },
    { "id": "shop", "kind": "system", "name": "Shop", "description": "Sells things" },
    { "id": "shop.api", "kind": "container", "parent": "shop", "name": "API", "technology": "Node.js",
      "description": "Business logic", "facts": { "Port": "8080" },
      "source": [{ "path": "api/src/server.ts", "line": 12 }] },
    { "id": "shop.db", "kind": "container", "parent": "shop", "name": "Database", "technology": "PostgreSQL",
      "description": "Orders", "shape": "database" },
    { "id": "payco", "kind": "system", "name": "PayCo", "description": "Card payments", "external": true }
  ],
  "relationships": [
    { "from": "customer", "to": "shop.api", "label": "Places orders", "technology": "HTTPS" },
    { "from": "shop.api", "to": "shop.db", "label": "Writes orders", "technology": "SQL" },
    { "from": "shop.api", "to": "payco", "label": "Charges cards", "technology": "HTTPS" }
  ],
  "flows": [
    { "id": "checkout", "name": "Checkout", "steps": [
      { "from": "customer", "to": "shop.api", "label": "POST /orders", "data": "cart" },
      { "from": "shop.api", "to": "shop.db", "label": "Insert order" },
      { "from": "shop.api", "to": "payco", "label": "Charge card", "data": "amount" },
      { "from": "payco", "to": "shop.api", "label": "Charge accepted", "reply": true },
      { "from": "shop.api", "to": "customer", "label": "201 Created", "reply": true }
    ] }
  ]
}
```

A full example with components, three flows, and an inferred external system is in `assets/example-model.json`.

## Page Notes

The page is one static file with no external requests, so it opens from disk and can be published unchanged. It
inlines the viewer and `@dagrejs/dagre` for layout; `assets/vendor/README.md` records the vendored version and its
SHA-256. The same model always produces byte-identical output. Model text is embedded as escaped JSON and rendered
only as text, so markup in names or labels shows literally.
