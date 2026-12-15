import { createHash } from 'node:crypto';
import { readFileSync, readdirSync, cpSync, mkdirSync, lstatSync, mkdtempSync, existsSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { fileURLToPath, pathToFileURL } from 'node:url';

export function config(env) {
  if (env.MINPROF_API_URL || env.MINPROF_VALIDATED_HOST) {
    throw Error('Retirer les anciennes variables du proxy externe sur Vercel.');
  }
  if (env.VERCEL_ENV && env.VERCEL_ENV !== 'production') return false;
  const host = 'superprof-apps.vercel.app';
  if (env.VERCEL_ENV === 'production' && env.VERCEL_PROJECT_PRODUCTION_URL === host) {
    const key = env.DJANGO_SECRET || '';
    if (key.trim().length < 50 || new Set(key).size < 15 || key.startsWith('django-insecure-')
        || !env.DATABASE_URL || env.MINPROF_DB_SCHEMA !== 'minprof') return false;
    env = { MINPROF_TRUST_PROXY: 'true', MINPROF_ALLOWED_HOSTS: host, MINPROF_OPEN: 'true',
      ...env, MINPROF_ENV: env.MINPROF_ENV || 'production' };
  }
  if (!env.MINPROF_ENV) return false;
  const required = ['DJANGO_SECRET','MINPROF_ALLOWED_HOSTS','REDIS_URL','SMS_GATEWAY_URL','SMS_GATEWAY_USER','SMS_GATEWAY_PASSWORD'];
  const fields = ['DB_HOST','DB_NAME','DB_USER','DB_PASSWORD'];
  if (env.DATABASE_URL) {
    if (fields.some(k => env[k]) || !env.DATABASE_URL.trim()) {
      throw Error('Choisir DATABASE_URL ou les paramètres DB_*.');
    }
  } else required.push(...fields);
  if (env.MINPROF_ENV !== 'production' || env.SMS_MODE !== 'gateway'
      || env.MINPROF_TRUST_PROXY !== 'true' || required.some(key => !env[key]?.trim())) {
    throw Error('Configuration Django incomplète sur Vercel.');
  }
  return env.MINPROF_OPEN === 'true';
}

export function prepare(env, web, out) {
  config(env);
  for (const file of ['index.html', 'main.dart.js', 'flutter_bootstrap.js']) {
    const info = lstatSync(join(web, file));
    if (!info.isFile() || !info.size) throw Error('Build Flutter incomplet.');
  }
  mkdirSync(out);
  cpSync(web, out, { recursive: true, filter(path) {
    if (path.endsWith("/.last_build_id") || path.endsWith(".map")) return false;
    if (lstatSync(path).isSymbolicLink() || /(?:^|\/)\.|\.(?:map|key|pem|env|p12|jks)$/i.test(path)) {
      throw Error('Fichier inattendu dans le build Flutter.');
    }
    return true;
  }});
}

const apps = dirname(fileURLToPath(import.meta.url));
const app = join(apps, 'flutter');
const version = '3.35.7';
const revision = 'adc901062556672b4138e18a4dc62a4be8f4b3c2';

// Un export périmé ne doit jamais remplacer le client correspondant au commit.
function fingerprint(app) {
  const hash = createHash('sha256').update(revision);
  function include(rel) {
    const file = join(app, rel);
    if (lstatSync(file).isDirectory()) {
      for (const child of readdirSync(file).sort()) include(rel + '/' + child);
    } else {
      hash.update(rel).update(createHash('sha256').update(readFileSync(file)).digest());
    }
  }
  for (const input of ['pubspec.yaml', 'pubspec.lock', 'lib', 'assets/manrope.ttf', 'assets/OFL.txt', 'web']) include(input);
  return hash.digest('hex');
}

function restore(root, temp, online) {
  const archive = join(apps, 'minprof-web.tgz');
  if (!existsSync(archive)) return false;
  execFileSync('tar', ['-xzf', archive, '-C', temp]);
  if (readFileSync(join(temp, 'source.sha256'), 'utf8').trim() !== fingerprint(app)) return false;
  const web = join(temp, 'static');
  if (!online) cpSync(join(temp, 'offline.js'), join(web, 'main.dart.js'));
  prepare(process.env, web, join(root, 'public'));
  console.log('Export Flutter vérifié et installé.');
  return true;
}

function build(root) {
  if (!existsSync(join(app, 'pubspec.lock'))) {
    throw Error('apps/flutter/pubspec.lock introuvable. Choisir apps ou la racine du dépôt comme Root Directory.');
  }
  const online = config(process.env);
  if (!online) console.warn('Préouverture Flutter. Connexions fermées.');
  const output = join(root, 'public');
  if (existsSync(join(output, 'flutter_bootstrap.js'))) {
    rmSync(output, {recursive:true});
  }
  const temp = mkdtempSync(join(tmpdir(), 'minprof-web-'));
  try {
    if (restore(root, temp, online)) return;
    const sdk = process.env.FLUTTER_ROOT || join(temp, 'flutter');
    if (!process.env.FLUTTER_ROOT) {
      execFileSync('git', ['clone', '--depth', '1', '--branch', version,
        'https://github.com/flutter/flutter.git', sdk], { stdio: 'inherit' });
    }
    const head = execFileSync('git', ['-C', sdk, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
    if (head !== revision) throw Error('Révision Flutter incompatible. Utiliser Flutter ' + version);
    const run = (...args) => execFileSync(join(sdk, 'bin', 'flutter'), args, {
      cwd: app, stdio: 'inherit',
      env: { ...process.env, FLUTTER_SUPPRESS_ANALYTICS: 'true' },
    });
    run('pub', 'get', '--enforce-lockfile');
    run('build', 'web', '--release', '--no-pub', '--no-web-resources-cdn',
      '--no-wasm-dry-run', '--pwa-strategy=none', '--dart-define=MINPROF_API_READY=' + online);
    prepare(process.env, join(app, 'build', 'web'), join(root, 'public'));
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

export function main(root) {
  if (process.argv[2] === '--check') config(process.env);
  else if (process.argv[2] === '--fingerprint') console.log(fingerprint(app));
  else build(root);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(apps);
}
