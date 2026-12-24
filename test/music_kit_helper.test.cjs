const assert = require('node:assert/strict');
const {test} = require('node:test');
const {readFileSync} = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// No network, Apple account or audio device. Only the public bridge contract.
function fixture() {
  const item = {id:'lib-1',type:'library-songs',attributes:{
    name:'Test track',artistName:'Test artist',playParams:{id:'lib-1'},durationInMillis:210000
  }};
  const requests = [];
  const player = {
    isAuthorized:false,playbackState:0,
    async authorize(){this.isAuthorized = true;},
    api:{async music(route,params) {
      requests.push([route,params]);
      if (route.endsWith('/playlists')) return {data:{data:[{id:'p',attributes:{name:'Class'}}]}};
      if (route.endsWith('/search')) return {data:{results:{'library-songs':{data:[item]}}}};
      if (route.endsWith('/missing')) return {data:{data:[]}};
      return {data:{data:[item]}};
    }},
    async setQueue({items}){this.queue=items;},
    async seekToTime(n){this.currentPlaybackTime=n;},
    async play(){this.playbackState=1;},
    async pause(){this.playbackState=2;},
    async stop(){this.playbackState=0;}
  };
  const MusicKit={configure:async({app})=>{player.app=app;},getInstance:()=>player,
    PlaybackStates:{stopped:0,playing:1,paused:2,ended:5}};
  const window={MusicKit};
  vm.runInNewContext(readFileSync(path.join(__dirname,'../web/music_kit_helper.js'),'utf8'),{window,MusicKit});
  const call=async (method,args={})=>JSON.parse(await window.cycleCoachMusicKit.call(method,JSON.stringify(args)));
  return {call,player,requests};
}

test('uses the deployed build metadata and tolerates an absent version file',async()=>{
  const {call,player}=fixture();
  await call('configure',{token:'simulated',build:'132'});
  assert.equal(player.app.build,'132');
  await call('configure',{token:'refreshed'});
  assert.equal(player.app.build,'unknown');
});

test('browses approved library and treats search text as data',async()=>{
  const {call,requests}=fixture();
  await call('configure',{token:'simulated'});
  assert.equal(await call('status'),'undetermined');
  await assert.rejects(call('browse',{offset:0}));
  await call('authorize');
  assert.equal(await call('status'),'authorized');
  const first=await call('browse',{offset:0});
  assert.equal(first.playlists[0].name,'Class');
  assert.equal(first.tracks[0].seconds,210);
  const term='Test "song"';
  await call('browse',{offset:0,query:term});
  assert.equal(requests.at(-1)[1].term,term);
  await call('browse',{offset:0,playlist:'p'});
  assert.equal(requests.at(-1)[0],'/v1/me/library/playlists/p/tracks');
  assert.ok(requests.every(([url])=>url.startsWith('/v1/me/library/')));
});

test('an unavailable track cannot be queued, full-item position and end reach Flutter',async()=>{
  const {call,player}=fixture();
  await call('configure',{token:'simulated'});
  await call('authorize');
  await assert.rejects(call('load',{id:'missing'}));
  assert.equal(player.queue,undefined);
  await call('load',{id:'lib-1'});
  assert.equal(player.queue[0].id,'lib-1');
  await call('play');
  await call('seek',{seconds:113});
  assert.deepEqual(await call('position'),{seconds:113,playing:true,ended:false});
  player.playbackState=5;
  assert.equal((await call('position')).ended,true);
  await call('stop');
  await assert.rejects(call('play'));
});
