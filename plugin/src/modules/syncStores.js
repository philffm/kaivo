// modules/syncStores.js — the store for a place, by the service of its server. One place to add S3 and the folder later.
import { createWebdavStore } from './syncWebdav.js';
import { createFolderStore } from './syncFolder.js';
import { createS3Store } from './syncS3.js';
import { createHandleVault } from './syncFolderHandles.js';
import { createCloudStore } from './syncCloud.js';
import { SK } from './storageKeys.js';

// the account's session, as the popup and the background keep it
const sessionToken = () => new Promise((resolve) => globalThis.chrome.storage.local.get([SK.token], (d) => resolve((d && d[SK.token]) || '')));

/** connection = the server (url, username, ...), place = the folder on it (root), secret = the server's login. */
export async function makeStore(connection, place, secret = {}, opts = {}) {
    if (connection && connection.service === 'cloud') return createCloudStore({ root: place ? place.root : '' }, { getToken: sessionToken, ...opts });
    if (connection && connection.service === 's3') return createS3Store({ endpoint: connection.url, region: connection.region, bucket: connection.bucket, accessKeyId: connection.username, secretAccessKey: secret.password, root: place ? place.root : '' }, opts);
    if (connection && connection.service === 'folder') return createFolderStore({ handle: await (opts.vault || createHandleVault()).load(connection.id), root: place ? place.root : '' });
    if (connection && connection.service === 'webdav') {
        return createWebdavStore({ url: connection.url, root: place ? place.root : '', username: connection.username, password: secret.password, allowInsecureLan: connection.allowInsecureLan }, opts);
    }
    throw new Error('This kind of place is not available yet.');
}
