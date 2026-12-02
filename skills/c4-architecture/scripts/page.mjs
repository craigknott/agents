import { readFileSync } from 'node:fs';

const assets = new URL('../assets/', import.meta.url);
const scripts = new URL('./', import.meta.url);
const LICENSE_POINTER = '/*! For license information please see dagre.min.js.LEGAL.txt */';

function read(relative, base = assets) {
  return readFileSync(new URL(relative, base), 'utf8');
}

const HTML_ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };

export function escapeHtml(text) {
  return text.replace(/[&<>"']/g, (c) => HTML_ESCAPES[c]);
}

export function embedJson(value) {
  return JSON.stringify(value).replace(/[<>&\u2028\u2029]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`);
}

export function pageTitle(title) {
  const words = title
    .split(/\s+/)
    .map((word) => word.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, ''))
    .filter(Boolean);
  if (words.length === 0) return 'Architecture model';
  if (words.length === 1) return `${words[0]} architecture`;
  return words.slice(0, 4).join(' ');
}

function inlineScript(name, code) {
  if (/<\/script|<!--|<script/i.test(code)) {
    throw new Error(`${name} contains markup that would end an inline script`);
  }
  return code;
}

function vendorScript() {
  const dagre = read('vendor/dagre.min.js')
    .replace(LICENSE_POINTER, '')
    .replace(/\/\/# sourceMappingURL=\S+/, '')
    .trimEnd();
  const license = read('vendor/LICENSE').trimEnd();
  return inlineScript('dagre', `/*! @dagrejs/dagre, MIT License\n\n${license}\n*/\n${dagre}`);
}

function viewerScript() {
  const derive = read('derive.mjs', scripts).replace(/^export /gm, '').trim();
  if (/^\s*(import|export)\b/m.test(derive)) throw new Error('derive.mjs must not import or re-export modules');
  const viewer = read('viewer/viewer.js').trim();
  return inlineScript('viewer', `(() => {\n'use strict';\n${derive}\n${viewer}\n})();`);
}

export function buildHtml(model) {
  const values = {
    title: escapeHtml(pageTitle(model.title)),
    heading: escapeHtml(model.title),
    scope: escapeHtml(model.scope),
    css: read('viewer/viewer.css').trim(),
    model: embedJson(model),
    vendor: vendorScript(),
    app: viewerScript(),
  };
  return read('viewer/template.html').replace(/\{\{(\w+)\}\}/g, (token, key) => {
    if (!(key in values)) throw new Error(`template token ${token} has no value`);
    return values[key];
  });
}
