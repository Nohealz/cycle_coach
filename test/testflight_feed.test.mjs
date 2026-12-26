import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, verify } from 'node:crypto';
import { betaFeed, syncFeed, token } from '../tool/testflight_feed.mjs';

const now = Date.parse('2026-12-25T08:00:00Z');
const group = 'CB CycleCoach Beta';
const groups = { data: [{ id: 'g', attributes: { name: group, isInternalGroup: true } }] };
const expiresAt = '2027-02-01T00:00:00.000Z';
function builds(rows, next) {
  const included = [];
  const data = rows.map(({ latest='0.4.9', build='40', state='IN_BETA_TESTING',
    platform='IOS', ...overrides }, i) => {
    const release = { type: 'preReleaseVersions', id: 'v'+i };
    const detail = { type: 'buildBetaDetails', id: 'b'+i };
    included.push({ ...release, attributes: { version: latest, platform } },
      { ...detail, attributes: { internalBuildState: state } });
    return {
      attributes: { version: build, processingState: 'VALID', expired:false, expirationDate: expiresAt,
        minOsVersion: '16.0', ...overrides },
      relationships: { preReleaseVersion: {data: release}, buildBetaDetail: {data: detail} },
    };
  });
  return { data, included, links: { next } };
}

function query(...pages) {
  return betaFeed({ group, now, jwt:'test-token', request: async (url, options) => {
    assert.equal(url.origin, 'https://api.appstoreconnect.apple.com');
    assert.equal(options.headers.Authorization, 'Bearer test-token');
    assert.equal(options.redirect, 'error');
    if (!url.searchParams.has('cursor')) {
      assert.equal(url.searchParams.get('filter[app]'), '6755092147');
      if (url.pathname.endsWith('betaGroups')) {
        assert.equal(url.searchParams.get('filter[name]'),group);
        assert.equal(url.searchParams.get('filter[isInternalGroup]'),'true');
      } else {
        assert.equal(url.searchParams.get('filter[betaGroups]'),'g');
        assert.equal(url.searchParams.get('include'),'preReleaseVersion,buildBetaDetail');
      }
    }
    const page = pages.shift();
    return page instanceof Response ? page : Response.json(page);
  }});
}

test('selects the greatest iOS version and rebuild across every group page',async () => {
  const result = await query(groups, builds([{ build:'99' }, { latest:'0.4.10', build:'7' }],
    'https://api.appstoreconnect.apple.com/v1/builds?cursor=abc'),
    builds([{ latest:'0.4.10',build:'12' }, { latest:'0.4.10',build:'9' }]));
  assert.deepEqual(result, {
    bundle:'com.electrotraide.cycle-coach',schema:2,validUntil:'2026-12-26T00:00:00.000Z',
    testflight: { latest:'0.4.10',build:12,minOS:'16.0',expiresAt },
  });
});
test('no mandatory beta for processing, invalid, unassigned, expired or incompatible data',async()=>{
  const result=await query(groups,builds([
    {processingState:'PROCESSING'}, {processingState:'INVALID'}, {state:'READY_FOR_BETA_TESTING'},
    {state:'MISSING_EXPORT_COMPLIANCE'}, {expired:true}, {expirationDate:'2026-12-10T00:00:00Z'},
    {platform:'TV_OS'}, {latest:'broken'}, {build:'abc'}, {minOsVersion:null},
  ]));
  assert.equal(result.testflight,null);
});
test('incomplete or failed Apple queries cannot revoke or replace a working feed',async()=>{
  await assert.rejects(query({data:[]}), /matching internal/);
  await assert.rejects(query(groups,new Response('',{status:403})),/403/);
  await assert.rejects(query(groups,{...builds([{}]),included:[]}),/Missing build/);
  await assert.rejects(query(groups,builds([],'https://example.com/v1/builds')),/pagination/);
});
test('authenticates team and individual API requests with short lived Apple tokens',()=>{
  const {privateKey,publicKey}=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
  for(const issuer of ['team',undefined]){
    const jwt=token({ ASC_KEY_ID:'id', ASC_PRIVATE_KEY:privateKey, ASC_ISSUER_ID:issuer });
    const [header,claims,signature]=jwt.split('.');
    const data=JSON.parse(Buffer.from(claims,'base64url'));
    assert.equal(data.aud,'appstoreconnect-v1');
    assert.equal(data.exp-data.iat,300);
    assert.equal(data.iss,issuer);
    assert.equal(data.sub,issuer?undefined:'user');
    assert.ok(verify('sha256',Buffer.from(header+'.'+claims), {key:publicKey,dsaEncoding:'ieee-p1363'},
      Buffer.from(signature,'base64url')));
  }
});

async function simulate(target, releases) {
  const writes = [];
  let reads = 0, waits = 0;
  await syncFeed({
    target,
    read: async () => {
      const latest = releases[Math.min(reads++, releases.length - 1)];
      return { testflight: latest ? { latest, build: 21 } : null };
    },
    publish: json => writes.push(JSON.parse(json).testflight?.latest ?? null),
    wait: async ms => {
      assert.equal(ms, 180000);
      waits++;
    },
  });
  return { reads, waits, writes };
}

test('push publishes the available beta immediately and waits for the actual upload', async () => {
  assert.deepEqual(await simulate('0.4.8', ['0.4.7', '0.4.7', '0.4.8']), {
    reads: 3, waits: 2, writes: ['0.4.7', '0.4.8'],
  });
  assert.deepEqual(await simulate('0.4.10', [null, '0.4.9', '0.4.11']), {
    reads: 3, waits: 2, writes: [null, '0.4.9', '0.4.11'],
  });
});

test('an unbuilt push stops after 30 minutes without inventing an update', async () => {
  assert.deepEqual(await simulate('0.4.8', ['0.4.7']), {
    reads: 11, waits: 10, writes: ['0.4.7'],
  });
});

test('scheduled, manual and already available checks finish immediately', async () => {
  for (const target of [undefined, '0.4.7']) {
    assert.deepEqual(await simulate(target, ['0.4.7']), {
      reads: 1, waits: 0, writes: ['0.4.7'],
    });
  }
  await assert.rejects(simulate('', ['0.4.7']), /Invalid push version/);
});
