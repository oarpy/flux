import fs from 'fs/promises';
import path from 'path';
import type {LoadContext, Plugin} from '@docusaurus/types';

// Publishes install/get.sh at /install, so the site serves
//   curl -fsSL https://flux.oarpy.com/install | bash
export default function installScriptPlugin(context: LoadContext): Plugin {
  const source = path.resolve(context.siteDir, '..', 'install', 'get.sh');
  return {
    name: 'flux-install-script',
    getPathsToWatch() {
      return [source];
    },
    async postBuild({outDir}) {
      await fs.copyFile(source, path.join(outDir, 'install'));
    },
  };
}
