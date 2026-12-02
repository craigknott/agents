import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync, existsSync, rmSync, symlinkSync, linkSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buildHtml, pageTitle } from '../../skills/c4-architecture/scripts/page.mjs';
import { smallModel, exampleModel, ringModel, buildScript, exampleModelPath } from './fixtures.mjs';

const ICON_LINK = '<link rel="icon" href="data:,">';
const hostile = '</script><img src=x onerror=alert(1)>';
let workDir;

before(() => {
  workDir = mkdtempSync(join(tmpdir(), 'c4-build-test-'));
});

after(() => {
  rmSync(workDir, { recursive: true, force: true });
});

function embeddedModel(html) {
  const match = html.match(/<script type="application\/json" id="c4-model">([\s\S]*?)<\/script>/);
  assert.ok(match, 'model script block not found');
  return JSON.parse(match[1]);
}

function withoutModel(html) {
  return html.replace(/<script type="application\/json" id="c4-model">[\s\S]*?<\/script>/, '');
}

function run(args, options = {}) {
  return spawnSync(process.execPath, [buildScript, ...args], { encoding: 'utf8', ...options });
}

function writeModel(name, value) {
  const path = join(workDir, name);
  writeFileSync(path, typeof value === 'string' ? value : JSON.stringify(value, null, 2));
  return path;
}

test('model strings that look like markup stay inert data', () => {
  const model = smallModel();
  model.title = hostile;
  model.elements[0].name = hostile;
  model.elements[1].summary = `<!-- ${hostile} \u2028 \u2029 -->`;
  const html = buildHtml(model);
  assert.ok(!html.includes('<img'), 'raw <img found in output');
  assert.ok(!html.includes('<!-- '), 'raw HTML comment opener found in output');
  assert.ok(!/[\u2028\u2029]/.test(html), 'raw line or paragraph separator found in output');
  assert.equal(html.match(/<\/script/gi).length, 3);
  assert.equal(html.match(/<script/gi).length, 3);
  assert.deepEqual(embeddedModel(html), model);
  assert.match(html, /<title>[^<]*<\/title>/);
  assert.ok(html.includes('<h1 id="model-title">&lt;/script&gt;&lt;img src=x onerror=alert(1)&gt;</h1>'), 'heading was not escaped');
});

test('the viewer never assigns model text through innerHTML', () => {
  const html = withoutModel(buildHtml(smallModel()));
  const viewer = html.slice(html.lastIndexOf('<script>'));
  assert.ok(!/innerHTML|outerHTML|insertAdjacentHTML|document\.write/.test(viewer));
});

test('two builds of the same model are byte-identical', () => {
  const model = exampleModel();
  assert.equal(buildHtml(model), buildHtml(structuredClone(model)));
  const a = join(workDir, 'a.html');
  const b = join(workDir, 'b.html');
  assert.equal(run([exampleModelPath, '-o', a]).status, 0);
  assert.equal(run([exampleModelPath, '-o', b]).status, 0);
  assert.ok(readFileSync(a).equals(readFileSync(b)));
});

test('the example builds to one self-contained file with no external resources', () => {
  const html = buildHtml(exampleModel());
  assert.ok(html.includes(ICON_LINK), 'inline icon link missing');
  const code = withoutModel(html).replace(ICON_LINK, '');
  const urls = [...code.matchAll(/(?:https?:)?\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)+/gi)].map((m) => m[0]);
  assert.deepEqual(urls.filter((u) => !/^http:\/\/www\.w3\.org$/.test(u)), []);
  for (const pattern of [/<link\b/i, /@import/i, /<script[^>]*\bsrc=/i, /\bsrc=/i, /\bhref=/i, /url\((?!#)/i, /<iframe/i, /\bfetch\(/, /XMLHttpRequest/, /\bimport\(/, /sourceMappingURL/]) {
    assert.ok(!pattern.test(code), `found ${pattern}`);
  }
  assert.ok(Buffer.byteLength(html) < 250 * 1024, `example output is ${Buffer.byteLength(html)} bytes`);
});

test('the page follows the artifact contract', () => {
  const html = buildHtml(exampleModel());
  assert.match(html, /^<!doctype html>\n<html lang="en">/);
  assert.match(html, /<meta name="viewport" content="width=device-width, initial-scale=1">/);
  assert.match(html, /@media \(prefers-color-scheme: dark\) \{\s*:root:not\(\[data-theme="light"\]\) \{/);
  assert.match(html, /:root\[data-theme="dark"\] \{/);
  assert.match(html, /\bbody \{[^}]*background:/);
  assert.match(html, /Copyright \(c\) 2012-2014 Chris Pettitt/);
  assert.ok(!/^export /m.test(html), 'module syntax leaked into the inline script');
});

test('page titles are two to four words taken from the model title', () => {
  assert.equal(pageTitle('Acme Shop: checkout, payments and fulfilment'), 'Acme Shop checkout payments');
  assert.equal(pageTitle('Acme Shop'), 'Acme Shop');
  assert.equal(pageTitle('Billing'), 'Billing architecture');
  assert.equal(pageTitle('  ---  '), 'Architecture model');
});

test('the CLI writes the page and reports success', () => {
  const out = join(workDir, 'nested', 'site', 'architecture.html');
  const result = run([exampleModelPath, '-o', out]);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /^Wrote .*architecture\.html \(\d+ views, \d+ flows, \d+ KB\)\n$/);
  assert.ok(readFileSync(out, 'utf8').startsWith('<!doctype html>'));
});

test('the CLI defaults the output path next to the model', () => {
  const input = writeModel('tiny.json', smallModel());
  assert.equal(run([input]).status, 0);
  assert.ok(existsSync(join(workDir, 'tiny.html')));
});

test('--check validates without writing anything', () => {
  const input = writeModel('check.json', smallModel());
  const out = join(workDir, 'check.html');
  const result = run([input, '--check', '-o', out]);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /is valid: 8 elements, 6 relationships, 1 flows, 3 views/);
  assert.ok(!existsSync(out));
});

test('validation errors exit 1, list every problem and write nothing', () => {
  const model = smallModel();
  model.elements[0].kind = 'actor';
  model.relationships[0].from = 'client';
  const input = writeModel('invalid.json', model);
  const out = join(workDir, 'invalid.html');
  const result = run([input, '-o', out]);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /error: elements\[0\] "customer": kind must be one of/);
  assert.match(result.stderr, /error: relationships\[0\] "r1": from "client" does not exist/);
  assert.match(result.stderr, /problems found; no output written/);
  assert.ok(!existsSync(out));
});

test('invalid JSON exits 1', () => {
  const input = writeModel('broken.json', '{"title": ');
  const result = run([input, '--check']);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /is not valid JSON/);
});

test('warnings are printed but do not fail the build', () => {
  const model = smallModel();
  model.elements.push({ id: 'lonely', kind: 'system', name: 'Lonely', description: 'Unconnected' });
  const result = run([writeModel('warn.json', model), '--check']);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stderr, /warning: element "lonely" has no relationships/);
});

test('usage errors exit 2', () => {
  assert.equal(run([]).status, 2);
  assert.equal(run([exampleModelPath, '--verbose']).status, 2);
  assert.equal(run([exampleModelPath, '-o']).status, 2);
  assert.equal(run([exampleModelPath, exampleModelPath]).status, 2);
  const missing = run([join(workDir, 'does-not-exist.json')]);
  assert.equal(missing.status, 2);
  assert.match(missing.stderr, /cannot read/);
  assert.match(run([]).stderr, /usage: node build\.mjs <model\.json> \[-o out\.html\] \[--check\]/);
});

test('an output path that is the model file is a usage error and leaves the model untouched', () => {
  const original = JSON.stringify(smallModel(), null, 2);
  const input = writeModel('same.json', original);
  const result = run([input, '-o', input]);
  assert.equal(result.status, 2);
  assert.match(result.stderr, /output .* is the model file/);
  assert.equal(readFileSync(input, 'utf8'), original);
});

test('relative and dotted spellings of the model path are caught', () => {
  const original = JSON.stringify(smallModel(), null, 2);
  const dir = join(workDir, 'rel');
  mkdirSync(dir, { recursive: true });
  const input = join(dir, 'm.json');
  writeFileSync(input, original);
  const result = run(['m.json', '-o', './sub/../m.json'], { cwd: dir });
  assert.equal(result.status, 2);
  assert.equal(readFileSync(input, 'utf8'), original);
});

test('symlink and hard link aliases of the model are rejected as output', () => {
  const original = JSON.stringify(smallModel(), null, 2);
  const input = writeModel('aliased.json', original);
  const soft = join(workDir, 'aliased-soft.html');
  const hard = join(workDir, 'aliased-hard.html');
  symlinkSync(input, soft);
  linkSync(input, hard);
  for (const alias of [soft, hard]) {
    const result = run([input, '-o', alias]);
    assert.equal(result.status, 2, alias);
    assert.equal(readFileSync(input, 'utf8'), original, alias);
  }
  const reversed = run([soft, '-o', input]);
  assert.equal(reversed.status, 2);
  assert.equal(readFileSync(input, 'utf8'), original);
});

test('a hard link reached through a symlinked directory and .. is rejected as output', () => {
  const original = JSON.stringify(smallModel(), null, 2);
  const dir = mkdtempSync(join(workDir, 'jump-'));
  const input = join(dir, 'model.json');
  writeFileSync(input, original);
  linkSync(input, join(dir, 'hard.json'));
  mkdirSync(join(dir, 'elsewhere', 'deep'), { recursive: true });
  symlinkSync(join(dir, 'elsewhere', 'deep'), join(dir, 'jump'));
  for (const args of [['model.json', '-o', 'jump/../hard.json', '--check'], ['model.json', '-o', 'jump/../hard.json']]) {
    const result = run(args, { cwd: dir });
    assert.equal(result.status, 2, args.join(' '));
    assert.equal(readFileSync(input, 'utf8'), original, args.join(' '));
  }
});

test('an input path through a symlinked directory and .. is matched against a hard-linked output', () => {
  const original = JSON.stringify(smallModel(), null, 2);
  const dir = mkdtempSync(join(workDir, 'input-jump-'));
  mkdirSync(join(dir, 'elsewhere', 'deep'), { recursive: true });
  const model = join(dir, 'elsewhere', 'model.json');
  writeFileSync(model, original);
  linkSync(model, join(dir, 'output.html'));
  symlinkSync(join(dir, 'elsewhere', 'deep'), join(dir, 'jump'));
  for (const args of [['jump/../model.json', '-o', 'output.html', '--check'], ['jump/../model.json', '-o', 'output.html']]) {
    const result = run(args, { cwd: dir });
    assert.equal(result.status, 2, args.join(' '));
    assert.equal(readFileSync(model, 'utf8'), original, args.join(' '));
  }
});

test('an output path next to the model that is a different file is still written', () => {
  const input = writeModel('different.json', smallModel());
  const out = join(workDir, 'different.out.html');
  assert.equal(run([input, '-o', out]).status, 0);
  assert.ok(readFileSync(out, 'utf8').startsWith('<!doctype html>'));
});

test('a dense model builds deterministically with the all-labels control present but hidden', () => {
  const model = ringModel(10, 2);
  const html = buildHtml(model);
  assert.equal(html, buildHtml(structuredClone(model)));
  assert.match(html, /<button type="button" id="labels-toggle"[^>]*aria-pressed="false"[^>]*\bhidden>/);
  const viewer = withoutModel(html).slice(html.lastIndexOf('<script>'));
  assert.ok(!/innerHTML|outerHTML|insertAdjacentHTML|document\.write/.test(viewer));
});
