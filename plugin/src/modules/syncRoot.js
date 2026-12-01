// modules/syncRoot.js
// The folder a sync library lives in. Libraries made before the rename lie in 'aish-sync': a place keeps the folder it
// was saved with, and where no folder was chosen the old one is still looked in, so that a second device joins the
// library that is there instead of starting an empty one beside it.
export const SYNC_ROOT = 'kaivo-sync';
export const OLD_SYNC_ROOT = 'aish-sync';

/** `root`, or the old folder when `root` is the one every new library gets and only the old one holds a library.
 *  `holds(folder)` → whether there is a library in it. */
export async function findRoot(root, holds) {
    if (root !== SYNC_ROOT || await holds(root)) return root;
    return (await holds(OLD_SYNC_ROOT)) ? OLD_SYNC_ROOT : root;
}
