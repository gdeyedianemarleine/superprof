import test from 'node:test';
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync } from 'node:fs';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { config, prepare } from '../build-web.mjs';

const env = { MINPROF_API_URL: 'https://api.example.org', MINPROF_VALIDATED_HOST: 'api.example.org' };
test('origine contrôlée au moment du build', () => {
  for (const url of [undefined, 'http://api.example.org', 'https://127.0.0.1', 'https://api.example.org/',
    'https://api.example.org?q=1', 'https://admin@api.example.org', 'https://other.example.org']) {
    assert.throws(() => config({...env, MINPROF_API_URL:url}));
  }
  assert.throws(() => config({...env, VERCEL_URL:env.MINPROF_VALIDATED_HOST}));
});

test('confidentialité du proxy et accès refusés', () => {
  function route(url) {
    return config(env).routes.find(r => r.src && !r.continue && new RegExp('^' + r.src).test(url));
  }
  assert.equal(route('/api/v1/auth/demo').status, 403);
  assert.equal(route('/api/v1/../../private').status, 404);
  assert.equal(route('/events').status, 404);
  const api = route('/api/v1/bookings/123-456/messages');
  assert.equal(api.headers['Cache-Control'], 'private, no-store');
  assert.equal('/api/v1/locations'.replace(new RegExp(api.src),api.dest), env.MINPROF_API_URL+'/api/v1/locations');
});

test('export Web dans un dossier isolé', () => {
  const out = mkdtempSync(join(tmpdir(),'minprof-export-'));
  const web = mkdtempSync(join(tmpdir(),'minprof-static-'));
  try {
    assert.throws(() => prepare(env, web, out));
    for (const file of ['index.html','main.dart.js','flutter_bootstrap.js']) {
      writeFileSync(join(web,file), 'test');
    }
    prepare(env, web, out);
    assert.ok(statSync(join(out,'static/main.dart.js')).size > 0);
    assert.deepEqual(JSON.parse(readFileSync(join(out,'config.json'))), config(env));
    assert.throws(() => prepare(env, web, out));
  } finally {
    rmSync(web, {recursive:true});
    rmSync(out, {recursive:true});
  }
});

test('entrée Vercel exécutable depuis un export sans infra', () => {
  const root = mkdtempSync(join(tmpdir(), 'minprof-root-'));
  try {
    const options = JSON.parse(readFileSync(new URL('../vercel.json', import.meta.url)));
    assert.equal(options.buildCommand, 'node build-web.mjs');
    copyFileSync(new URL('../build-web.mjs', import.meta.url), join(root, 'build-web.mjs'));
    const app = join(root, 'apps', 'flutter');
    mkdirSync(app, { recursive: true });
    copyFileSync(new URL('../apps/flutter/pubspec.lock', import.meta.url), join(app, 'pubspec.lock'));
    execFileSync(process.execPath, ['build-web.mjs', '--check'], { cwd: root, env });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('sans API, aucun relais et aucune collecte de compte', () => {
  const rules = config({}).routes;
  assert.equal(rules.some(r => r.dest?.startsWith('https://')), false);
  assert.equal(rules.find(r => r.src && !r.continue && new RegExp('^'+r.src).test('/api/v1/auth/verify')).status, 503);
  assert.throws(() => config({MINPROF_API_URL: env.MINPROF_API_URL}));
});
