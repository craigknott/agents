---
name: c4-architecture
description: Use when the user wants to see or understand how a system or codebase is built, such as an architecture diagram, a C4 model, a system map, a container or component diagram, or a visual of how a request or data flows through its services, even if they do not say C4. Also use when onboarding someone to the structure of an unfamiliar codebase. Not for one small flowchart in a README.
---

# C4 Architecture

## Overview

Build an interactive C4 model of the scope the user names. The result is one static HTML file: double-click drills
from System Context to Containers to Components, each box shows its key facts, tooltips and a detail panel hold the
rest, and each request or data flow can be stepped through on the diagram and as a sequence diagram.

You write only a JSON model. `<skill>/scripts/build.mjs` validates it and generates the page, where `<skill>` is the
folder that contains this file. Never hand-write the HTML, a Mermaid diagram, or another viewer instead: only the
builder gives drill-down, tooltips, flows, and sequence views.

**Core principle:** every element, relationship, and flow step comes from evidence in the code or configuration, or
is marked as inferred.

## Where the Output Goes

- When the user asks to add, generate, or document the architecture in the repository: write
  `docs/architecture/c4-model.json` and `docs/architecture/architecture.html`, or use the repository's existing
  architecture folder. The JSON model is the source; commit it with the page.
- When the user only wants to see or understand the system: write both files to a temporary folder outside the
  repository, and offer to add them to the repository.
- When a model already exists: update it instead of starting over. Keep ids stable, re-check the areas that changed
  since `source.commit`, and rebuild.

## Workflow

1. **Scope.** State the scope in one sentence: the whole repository, one service, or one path such as checkout.
   When the request names no scope, use the repository that contains the working directory.
2. **Evidence.** Read; do not guess. Record `path:line` for each finding in the element's `source`.

   | Look at | To find |
   |---|---|
   | Compose files, Kubernetes, Helm, Terraform, serverless config, Procfiles, Dockerfiles, deploy jobs | Containers, datastores, queues, ports, runtimes |
   | Workspace manifests (`package.json` workspaces, `go.mod`, Cargo workspaces, `pyproject.toml`, Gradle settings) | Container boundaries and technology |
   | Entrypoints, HTTP routers, CLI commands, consumers, schedulers | What each container does and what calls it |
   | Environment variables, config files, SDK clients (payments, email, storage, AI APIs) | External systems and the relationships to them |
   | Database clients, migrations, ORM models | Datastores and who reads or writes them |
   | Imports between modules inside a container | Components and their relationships |
   | README, ADRs, docs | People (users, admins, operators) and names; confirm claims against code |

3. **Model.** Read [references/model-format.md](references/model-format.md) before you write a model.
   - Context: the system in scope, every person who uses it, and every external system it talks to.
   - Containers are separately running or deployed units and datastores, not source folders.
   - Components are the main modules of one container. Aim for 3–10 per container; group by package or folder when
     there are more.
   - Write each relationship at the most specific level you have evidence for. The viewer lifts it to the higher
     levels. Label it with a verb phrase and its technology, such as "Enqueues receipt jobs" over "Redis LPUSH".
   - Fill the detail tiers. `description` is one line on the box. `summary` and `facts` (runtime, port, owner,
     scaling, key configuration) go in the tooltip. `details` sections (responsibilities, interfaces, data owned,
     configuration, risks) go in the panel.
   - Mark anything you did not see in code or configuration `"confidence": "inferred"`, and say why in `details`.
4. **Flows.** Choose 1–3 flows that explain the system: the main user request, a write path, and an asynchronous or
   background path when one exists. Trace each hop in the code (handler, service, client) and add one step per hop,
   with its data. A step must follow a modelled relationship, so add the relationship first. When two relationships
   join the same elements, such as a synchronous call and a queued message, give each an `id` and name the one the
   step follows in its `relationship` field. Add reply steps only where the response matters.
5. **Build.** Run `node <skill>/scripts/build.mjs <model.json> -o <page.html>` (Node 18 or later), with the page path
   different from the model path. Fix every error.
   Act on the warnings: split or coarsen a view with more than about 15 elements, and connect or remove isolated
   elements.
6. **Look at it.** When a browser tool is available, open the page, check the console for errors, drill into the
   system and one container, and step through one flow. When none is available, say that the page was not opened.
7. **Report.** Give the page path and how to open it, the scope, what each level shows, the flows, each inferred
   element with its reason, evidence gaps, and what you did not check. When the harness can preview or publish an
   HTML page, show the page there.

## C4 Levels

| Level | Shows | Kinds | Opens on double-click |
|---|---|---|---|
| System Context | The system, its users, and external systems | `person`, `system` | A system's containers |
| Container | Deployed apps, services, datastores, and queues of one system | `container` | A container's components |
| Component | Main modules inside one container | `component` | Nothing; it is the deepest level |

## Common Mistakes

| Mistake | Fix |
|---|---|
| Source folders drawn as containers | A container runs or stores data on its own; folders are components at most |
| Drawing what the docs claim | Confirm in code; otherwise mark the element inferred |
| A flow that skips a hop, such as web straight to the database | Trace every call; add the missing relationship |
| A component view with 30 boxes | Group components by package or folder |
| Editing the generated HTML | Edit the model and rebuild |
| Producing a Mermaid diagram or a custom page instead | Use the builder |
