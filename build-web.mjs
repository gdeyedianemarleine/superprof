import { dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { main } from './apps/build-web.mjs';
export { config, prepare } from './apps/build-web.mjs';

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(dirname(fileURLToPath(import.meta.url)));
}
