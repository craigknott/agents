#!/usr/bin/env node
import { readFileSync, writeFileSync, mkdirSync, statSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { validateModel } from './validate.mjs';
import { indexModel, viewFoci } from './derive.mjs';
import { buildHtml } from './page.mjs';

const USAGE = 'usage: node build.mjs <model.json> [-o out.html] [--check]';

class UsageError extends Error {}

function parseArgs(argv) {
  const options = { input: null, output: null, check: false };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--check') options.check = true;
    else if (arg === '-o' || arg === '--output') {
      if (i + 1 >= argv.length || argv[i + 1].startsWith('-')) throw new UsageError(`${arg} needs a file path`);
      options.output = argv[(i += 1)];
    } else if (arg === '-h' || arg === '--help') throw new UsageError('');
    else if (arg.startsWith('-')) throw new UsageError(`unknown option ${arg}`);
    else if (options.input === null) options.input = arg;
    else throw new UsageError(`unexpected argument ${arg}`);
  }
  if (options.input === null) throw new UsageError('missing the model file');
  options.output ??= options.input.replace(/(\.json)?$/i, '.html');
  options.outputPath = resolve(options.output);
  if (sameFile(options.input, options.outputPath)) throw new UsageError(`output ${options.output} is the model file; choose a different -o path`);
  return options;
}

function sameFile(inputPath, outputPath) {
  if (resolve(inputPath) === outputPath) return true;
  try {
    const input = statSync(inputPath);
    const output = statSync(outputPath);
    return input.dev === output.dev && input.ino === output.ino;
  } catch {
    return false;
  }
}

function main(argv) {
  let options;
  try {
    options = parseArgs(argv);
  } catch (error) {
    if (!(error instanceof UsageError)) throw error;
    if (error.message) console.error(`error: ${error.message}`);
    console.error(USAGE);
    return 2;
  }

  let text;
  try {
    text = readFileSync(options.input, 'utf8');
  } catch (error) {
    console.error(`error: cannot read ${options.input}: ${error.message}`);
    return 2;
  }

  let model;
  try {
    model = JSON.parse(text);
  } catch (error) {
    console.error(`error: ${options.input} is not valid JSON: ${error.message}`);
    return 1;
  }

  const { errors, warnings } = validateModel(model);
  for (const warning of warnings) console.error(`warning: ${warning}`);
  if (errors.length > 0) {
    for (const problem of errors) console.error(`error: ${problem}`);
    console.error(`${errors.length} problem${errors.length === 1 ? '' : 's'} found; no output written`);
    return 1;
  }

  const views = viewFoci(indexModel(model)).length;
  const flows = (model.flows ?? []).length;
  if (options.check) {
    console.log(
      `${options.input} is valid: ${model.elements.length} elements, ${model.relationships.length} relationships, ${flows} flows, ${views} views`,
    );
    return 0;
  }

  const html = buildHtml(model);
  mkdirSync(dirname(options.outputPath), { recursive: true });
  writeFileSync(options.outputPath, html);
  console.log(`Wrote ${options.output} (${views} views, ${flows} flows, ${Math.ceil(Buffer.byteLength(html) / 1024)} KB)`);
  return 0;
}

process.exitCode = main(process.argv.slice(2));
