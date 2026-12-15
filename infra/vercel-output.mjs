import { cpSync, mkdirSync, lstatSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

export function config(env) {
  const api = env.MINPROF_API_URL;
  // Public hostname only. Credentials, ports, query strings and IPs are forbidden.
  if (!/^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(api)
      || /\.(localhost|local|internal|invalid|test|example)$/.test(api)
      || new URL(api).hostname === env.VERCEL_URL) {
    throw Error('MINPROF_API_URL doit désigner une origine HTTPS dédiée sans chemin.');
  }
  if (env.MINPROF_VALIDATED_HOST !== new URL(api).hostname) {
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
      { src: '/api/v1/([A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*)$', dest: api + '/api/v1/$1', headers: privateHeaders },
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

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.argv[2] === '--check') config(process.env);
  else prepare(process.env, 'apps/flutter/build/web', '.vercel/output');
}
