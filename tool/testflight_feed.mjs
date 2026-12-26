// GitHub Actions only. Never package the App Store Connect key with the app.
import { execFileSync } from 'node:child_process';
import { sign } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const origin = 'https://api.appstoreconnect.apple.com';
const app = '6755092147';
const bundle = 'com.electrotraide.cycle-coach';
const version = /^\d{1,9}(\.\d{1,9}){0,2}$/;
const hour = 3600000;

export function token({ ASC_KEY_ID, ASC_PRIVATE_KEY, ASC_ISSUER_ID }) {
  if (!ASC_KEY_ID || !ASC_PRIVATE_KEY) throw new Error('Missing App Store Connect credentials');
  const iat = Math.floor(Date.now() / 1000);
  const identity = ASC_ISSUER_ID ? { iss: ASC_ISSUER_ID } : { sub: 'user' };
  const encoded = obj => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const input = encoded({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' }) + '.' +
    encoded({ ...identity, iat, exp: iat + 300, aud: 'appstoreconnect-v1' });
  const signature = sign('sha256', Buffer.from(input), {
    key: ASC_PRIVATE_KEY, dsaEncoding: 'ieee-p1363',
  });
  return input + '.' + signature.toString('base64url');
}

function newer(a, b) {
  if (!b) return true;
  const left = a.latest.split('.').map(Number);
  const right = b.latest.split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    const difference = (left[i] ?? 0) - (right[i] ?? 0);
    if (difference) return difference > 0;
  }
  return a.build > b.build;
}

export async function betaFeed({ jwt, group, request = fetch, now = Date.now() }) {
  async function read(path, params) {
    const url = new URL(path, origin);
    if (url.origin !== origin || !url.pathname.startsWith('/v1/')) {
      throw new Error('Unexpected pagination URL');
    }
    if (params) url.search = new URLSearchParams(params);
    const response = await request(url, {
      headers: { Authorization: 'Bearer ' + jwt },
      redirect: 'error', signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error('Apple returned HTTP ' + response.status + ' for ' + url.pathname);
    const page = await response.json();
    if (!Array.isArray(page.data)) throw new Error('Missing Apple data');
    return page;
  }

  const groups = await read('/v1/betaGroups', {
    'filter[app]': app, 'filter[name]': group, 'filter[isInternalGroup]': 'true',
    'fields[betaGroups]': 'name,isInternalGroup',
  });
  const matches = groups.data.filter(g => g.id && g.attributes?.name === group &&
    g.attributes.isInternalGroup === true);
  if (matches.length !== 1 || groups.links?.next) throw new Error('Expected one matching internal beta group');

  let page = await read('/v1/builds', {
    'filter[app]': app, 'filter[betaGroups]': matches[0].id,
    'filter[processingState]': 'VALID', 'filter[expired]': 'false',
    include: 'preReleaseVersion,buildBetaDetail', limit: '200',
    'fields[builds]': 'version,processingState,expired,expirationDate,minOsVersion,preReleaseVersion,buildBetaDetail',
    'fields[preReleaseVersions]': 'version,platform',
    'fields[buildBetaDetails]': 'internalBuildState',
  });
  let testflight = null;
  for (let pages = 0; ; pages++) {
    if (pages >= 25) throw new Error('Too many result pages');
    const included = new Map((page.included ?? []).map(row => [row.type + '/' + row.id, row.attributes]));
    function related(build, name) {
      const ref = build.relationships?.[name]?.data;
      const value = ref && included.get(ref.type + '/' + ref.id);
      if (!value) throw new Error('Missing build relationship ' + name);
      return value;
    }
    for (const item of page.data) {
      const attrs = item.attributes;
      if (attrs.processingState !== 'VALID' || attrs.expired !== false) continue;
      const release = related(item, 'preReleaseVersion');
      if (release.platform !== 'IOS') continue;
      const detail = related(item, 'buildBetaDetail');
      if (detail.internalBuildState !== 'IN_BETA_TESTING') continue;
      const expiry = Date.parse(attrs.expirationDate);
      if (!Number.isFinite(expiry) || expiry <= now ||
          !version.test(release.version) || !version.test(attrs.minOsVersion) ||
          !/^[1-9]\d{0,8}$/.test(attrs.version)) continue;
      const candidate = {
        latest: release.version, build: Number(attrs.version), minOS: attrs.minOsVersion,
        expiresAt: new Date(expiry).toISOString(),
      };
      if (newer(candidate, testflight)) testflight = candidate;
    }
    if (!page.links?.next) break;
    page = await read(page.links.next);
  }
  // Renew twice a day even if the build is unchanged. A stopped workflow must
  // not keep forcing a withdrawn beta indefinitely.
  const windowStart = Math.floor(now / (12 * hour)) * 12 * hour;
  const validUntil = new Date(windowStart + 24 * hour).toISOString();
  return { schema: 2, bundle, validUntil, testflight };
}

// The source version tells us when to stop watching. Only Apple supplies the
// release in the feed, including any earlier build available on the first check.
export async function syncFeed({ target, read, publish, wait = delay }) {
  if (target !== undefined && !version.test(target)) throw new Error('Invalid push version');
  const attempts = target ? 11 : 1;
  let previous;
  for (let attempt = 1; attempt <= attempts; attempt++) {
    if (attempt > 1) await wait(3 * 60 * 1000);
    const feed = await read();
    const json = JSON.stringify(feed, null, 2) + '\n';
    if (json !== previous) {
      await publish(json);
      previous = json;
    }
    const available = feed.testflight;
    const label = available ? available.latest + ' (' + available.build + ')' : 'none';
    console.log('Check %d/%d: available to internal testers: %s', attempt, attempts, label);
    if (!target || !newer({ latest: target, build: 0 }, available)) return;
  }
  console.log('Version %s is still pending. Scheduled checks will continue.', target);
}

function publishToGit(json) {
  // Git uses the checkout credential. Keep Apple's key out of child processes.
  const env = { ...process.env };
  for (const key of Object.keys(env)) {
    if (key.startsWith('ASC_')) delete env[key];
  }
  execFileSync('bash', ['tool/publish_testflight_feed.sh'], {
    input: json, env, stdio: ['pipe', 'inherit', 'inherit'],
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  // Each read gets a new short-lived token, even late in a push watch.
  const read = () => betaFeed({
    jwt: token(process.env),
    group: process.env.CYCLE_COACH_BETA_GROUP || 'CB CycleCoach Beta',
  });
  if (process.argv[2] === '--sync') {
    const target = process.env.GITHUB_EVENT_NAME === 'push'
      ? readFileSync('pubspec.yaml', 'utf8').match(/^version:[ \t]+(\S+)/m)?.[1] ?? ''
      : undefined;
    await syncFeed({ target, read, publish: publishToGit });
  } else {
    process.stdout.write(JSON.stringify(await read(), null, 2) + '\n');
  }
}
