import { createHash } from 'node:crypto';
import { readFileSync, readdirSync, cpSync, mkdirSync, lstatSync, writeFileSync, mkdtempSync, existsSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { fileURLToPath, pathToFileURL } from 'node:url';

export function config(env) {
  const api = env.MINPROF_API_URL;
  const offline = !api && !env.MINPROF_VALIDATED_HOST;
  // Public hostname only. Credentials, ports, query strings and IPs are forbidden.
  if (!offline && (!/^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(api)
      || /\.(localhost|local|internal|invalid|test|example)$/.test(api)
      || new URL(api).hostname === env.VERCEL_URL)) {
    throw Error('MINPROF_API_URL doit désigner une origine HTTPS dédiée sans chemin.');
  }
  if (!offline && env.MINPROF_VALIDATED_HOST !== new URL(api).hostname) {
    throw Error('Le nom de domaine doit correspondre à MINPROF_VALIDATED_HOST.');
  }
  const privateHeaders = { 'Cache-Control': 'private, no-store', 'CDN-Cache-Control': 'no-store' };
  return {
    version: 3,
    routes: [
      { src: '/(.*)', headers: {
        'X-Content-Type-Options': 'nosniff',
        'Referrer-Policy': 'no-referrer',
        'X-Frame-Options': 'DENY',
        'Permissions-Policy': 'geolocation=(self), camera=(), microphone=()',
        'Content-Security-Policy': "frame-ancestors 'none'; object-src 'none'; base-uri 'self'",
      }, continue: true },
      { src: '/api/v1/auth/demo/?$', status: 403, headers: privateHeaders },
      offline
        ? { src: '/api/v1/.*', status: 503, headers: privateHeaders }
        : { src: '/api/v1/([A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*)$', dest: api + '/api/v1/$1', headers: privateHeaders },
      { src: '/(?:api|events)(?:/.*)?$', status: 404, headers: privateHeaders },
      { src: '/(?:|index.html|main.dart.js|flutter_bootstrap.js|flutter_service_worker.js)$',
        headers: { 'Cache-Control': 'no-cache, must-revalidate' }, continue: true },
      { handle: 'filesystem' },
      { src: '/[^.]*$', dest: '/index.html' }
    ]
  };
}

export function prepare(env, web, out) {
  const routes = config(env);
  for (const file of ['index.html', 'main.dart.js', 'flutter_bootstrap.js']) {
    const info = lstatSync(join(web, file));
    if (!info.isFile() || !info.size) throw Error('Build Flutter incomplet.');
  }
  mkdirSync(out, { recursive: true });
  mkdirSync(join(out, 'static'));
  cpSync(web, join(out, 'static'), { recursive: true, filter(path) {
    if (path.endsWith("/.last_build_id") || path.endsWith(".map")) return false;
    if (lstatSync(path).isSymbolicLink() || /(?:^|\/)\.|\.(?:map|key|pem|env|p12|jks)$/i.test(path)) {
      throw Error('Fichier inattendu dans le build Flutter.');
    }
    return true;
  }});
  writeFileSync(join(out, 'config.json'), JSON.stringify(routes, null, 2));
}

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

function restore(root, app, temp, online) {
  const archive = join(root, 'minprof-web.tgz');
  if (!existsSync(archive)) return false;
  execFileSync('tar', ['-xzf', archive, '-C', temp]);
  if (readFileSync(join(temp, 'source.sha256'), 'utf8').trim() !== fingerprint(app)) return false;
  const web = join(temp, 'static');
  if (!online) cpSync(join(temp, 'offline.js'), join(web, 'main.dart.js'));
  prepare(process.env, web, join(root, '.vercel', 'output'));
  console.log('Export Flutter vérifié et installé.');
  return true;
}

function build() {
  const root = dirname(fileURLToPath(import.meta.url));
  const app = join(root, 'apps', 'flutter');
  if (!existsSync(join(app, 'pubspec.lock'))) {
    throw Error('apps/flutter/pubspec.lock introuvable. Régler Root Directory sur la racine du dépôt.');
  }
  // Vérifier la destination avant de télécharger le SDK ou de publier des fichiers.
  config(process.env);
  const online = Boolean(process.env.MINPROF_API_URL);
  if (!online) console.warn('API non configurée. Connexion fermée. Définir MINPROF_API_URL et MINPROF_VALIDATED_HOST puis redéployer.');
  const temp = mkdtempSync(join(tmpdir(), 'minprof-web-'));
  try {
    if (restore(root, app, temp, online)) return;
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
    prepare(process.env, join(app, 'build', 'web'), join(root, '.vercel', 'output'));
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.argv[2] === '--check') config(process.env);
  else if (process.argv[2] === '--fingerprint') console.log(fingerprint(join(dirname(fileURLToPath(import.meta.url)), 'apps/flutter')));
  else build();
}
