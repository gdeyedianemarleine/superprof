import test from 'node:test';
import { execFileSync } from 'node:child_process';
import { copyFileSync, cpSync, mkdirSync } from 'node:fs';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { config, prepare } from '../build-web.mjs';

const env = Object.fromEntries(['DJANGO_SECRET','MINPROF_ALLOWED_HOSTS','DB_HOST','DB_NAME',
  'DB_USER','DB_PASSWORD','REDIS_URL','SMS_GATEWAY_URL','SMS_GATEWAY_USER','SMS_GATEWAY_PASSWORD']
  .map(k => [k,'only-for-build-test']));
Object.assign(env,{MINPROF_ENV:'production',MINPROF_TRUST_PROXY:'true',SMS_MODE:'gateway',MINPROF_OPEN:'true'});

test('activation uniquement après configuration et ouverture explicite', () => {
  assert.equal(config({}),false);
  assert.equal(config({...env,MINPROF_OPEN:''}),false);
  assert.equal(config(env),true);
  assert.throws(()=>config({...env,DB_PASSWORD:''}));
  assert.throws(()=>config({...env,MINPROF_API_URL:'https://example.org'}));
});

test('Neon remplace les quatre paramètres séparés sans les mélanger', () => {
  const settings = {...env, DATABASE_URL:'only-for-build-test'};
  assert.throws(() => config(settings));
  for (const key of ['DB_NAME','DB_PASSWORD','DB_HOST','DB_USER']) delete settings[key];
  assert.equal(config(settings),true);
  assert.equal(config({DATABASE_URL:settings.DATABASE_URL}),false);
});

test('export Web dans un dossier isolé', () => {
  const out = join(mkdtempSync(join(tmpdir(),'minprof-export-')),'public');
  const web = mkdtempSync(join(tmpdir(),'minprof-static-'));
  try {
    assert.throws(() => prepare(env, web, out));
    for (const file of ['index.html','main.dart.js','flutter_bootstrap.js']) {
      writeFileSync(join(web,file), 'test');
    }
    prepare(env, web, out);
    assert.ok(statSync(join(out,'main.dart.js')).size > 0);
    assert.equal(readFileSync(join(out,'main.dart.js'),'utf8'),'test');
    assert.throws(() => prepare(env, web, out));
  } finally {
    rmSync(web, {recursive:true});
    rmSync(out, {recursive:true});
  }
});

for (const nested of [true, false]) {
  test('export complet depuis ' + (nested ? 'apps seul' : 'la racine'), () => {
    const root = mkdtempSync(join(tmpdir(), 'minprof-root-'));
    try {
      const apps = nested ? root : join(root, 'apps');
      mkdirSync(join(apps, 'flutter', 'assets'), { recursive: true });
      for (const name of ['build-web.mjs', 'vercel.json', 'minprof-web.tgz']) {
        copyFileSync(new URL('../apps/' + name, import.meta.url), join(apps, name));
      }
      for (const name of ['lib', 'web', 'assets/manrope.ttf', 'assets/OFL.txt', 'pubspec.yaml', 'pubspec.lock']) {
        cpSync(new URL('../apps/flutter/' + name, import.meta.url), join(apps, 'flutter', name), {recursive: true});
      }
      if (!nested) {
        for (const name of ['build-web.mjs', 'vercel.json']) {
          copyFileSync(new URL('../' + name, import.meta.url), join(root, name));
        }
      }
      const options = JSON.parse(readFileSync(join(root, 'vercel.json')));
      assert.equal(options.buildCommand, 'node build-web.mjs');
      const settings = {PATH: process.env.PATH, FLUTTER_ROOT: join(root,'no-sdk'), ...(nested ? {} : env)};
      execFileSync(process.execPath, ['build-web.mjs'], { cwd: root, env: settings });
      assert.equal(options.outputDirectory,'public');
      assert.equal(options.installCommand,undefined);
      assert.ok(options.functions['api/index.py']);
      assert.equal(options.rewrites[0].destination,'/api/index');
      assert.equal(options.rewrites.at(-1).destination,'/index.html');
      const js = readFileSync(join(root, 'public', 'main.dart.js'));
      assert.ok(js.length > 100000);
      assert.equal(js.includes('only-for-build-test'),false);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
}

test('ouverture du domaine canonique, fermeture explicite et isolation des aperçus', () => {
  const release = {
    ...env, VERCEL_ENV: 'production', VERCEL_PROJECT_PRODUCTION_URL: 'superprof-apps.vercel.app',
    DJANGO_SECRET: '0123456789abcdef'.repeat(4), MINPROF_DB_SCHEMA: 'minprof', DATABASE_URL: 'only-for-build-test',
  };
  for (const name of ['DB_HOST','DB_NAME','DB_USER','DB_PASSWORD','MINPROF_ENV',
    'MINPROF_OPEN','MINPROF_ALLOWED_HOSTS','MINPROF_TRUST_PROXY']) delete release[name];
  assert.equal(config(release), true);
  assert.equal(config({...release, MINPROF_OPEN: 'false'}), false);
  assert.equal(config({...release, DJANGO_SECRET: ''}), false);
  assert.equal(config({...release, VERCEL_PROJECT_PRODUCTION_URL: 'other.vercel.app'}), false);
  assert.equal(config({...env, VERCEL_ENV: 'preview'}), false);
});
