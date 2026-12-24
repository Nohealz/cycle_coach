// The browser only receives a developer token. MusicKit owns the user's session.
(() => {
  let sdk, music, configuredToken, current, wake;
  let lastPosition = 0, generation = 0, wakeGeneration = 0;
  function loadSdk() {
    if (window.MusicKit) return Promise.resolve();
    if (!sdk) {
      sdk = new Promise((resolve, reject) => {
        const s = document.createElement('script');
        s.src = 'https://js-cdn.music.apple.com/musickit/v3/musickit.js';
        s.crossOrigin = 'anonymous';
        s.setAttribute('data-prevent-reload', 'true');
        s.onload = () => window.MusicKit ? resolve() : reject(new Error('MusicKit unavailable'));
        s.onerror = () => reject(new Error('Could not load MusicKit'));
        document.head.appendChild(s);
      }).catch(error => { sdk = null; throw error; });
    }
    return sdk;
  }
  async function request(path, params = {}) {
    if (!music?.isAuthorized) throw new Error('Sign in to your music library.');
    const response = await music.api.music('/v1/me/library/' + path, params);
    return response.data;
  }
  async function librarySong(id) {
    const result = await request('songs/' + encodeURIComponent(id));
    const song = result.data?.[0];
    if (!song || song.type !== 'library-songs' || song.id !== id || !song.attributes?.playParams) {
      throw new Error('Song unavailable in library.');
    }
    return song;
  }
  async function browse({playlist, query, offset}) {
    const limit = 25;
    const listing = !playlist && !query;
    const page = playlist ? await request('playlists/' + encodeURIComponent(playlist) + '/tracks', {limit, offset})
      : query ? (await request('search', {term: query, types: 'library-songs', limit, offset})).results?.['library-songs']
      : await request('songs', {limit, offset});
    const playlists = [];
    if (listing && offset === 0) {
      for (let at = 0; ; at += 100) {
        const lists = await request('playlists', {limit: 100, offset: at});
        for (const list of lists.data || []) playlists.push({id: list.id, name: list.attributes.name});
        if (!lists.next || !lists.data?.length) break;
      }
    }
    const tracks = (page?.data || []).filter(s => s.type === 'library-songs' && s.attributes?.playParams)
      .map(s => ({id:s.id, title:s.attributes.name, artist:s.attributes.artistName || 'Unknown artist',
        seconds:(s.attributes.durationInMillis || 0) / 1000}));
    return {tracks, playlists, more:Boolean(page?.next)};
  }
  async function run(method,args) {
    switch(method) {
      case 'awake': {
        const requestId = ++wakeGeneration;
        if (args.active && !wake && navigator.wakeLock) {
          const lock = await navigator.wakeLock.request('screen');
          if (requestId !== wakeGeneration) { await lock.release(); break; }
          wake = lock;
          lock.addEventListener('release', () => { if (wake === lock) wake = null; });
        } else if (!args.active && wake) {
          const lock = wake;
          wake = null;
          await lock.release();
        }
        break;
      }
      case 'status': return music?.isAuthorized ? 'authorized' : 'undetermined';
      case 'configure':
        if (music && args.token === configuredToken) break;
        await loadSdk();
        await MusicKit.configure({developerToken:args.token, app:{name:'Cycle Coach',build:args.build || 'unknown'}});
        music = MusicKit.getInstance();
        configuredToken = args.token;
        break;
      case 'authorize':
        if (!music.isAuthorized) await music.authorize();
        if (!music.isAuthorized) throw new Error('Library permission required');
        break;
      case 'browse': return browse(args);
      case 'available': return Boolean(await librarySong(args.id));
      case 'load': {
        const requestId = ++generation;
        const item = await librarySong(args.id);
        if (requestId !== generation) throw new Error('Track changed');
        await music.setQueue({items:[item]});
        if (requestId !== generation) throw new Error('Track changed');
        current = item;
        lastPosition = 0;
        break;
      }
      case 'play':
        if (!current) throw new Error('Select a track first');
        await music.play();
        break;
      case 'pause': await music.pause(); break;
      case 'stop':
        generation++;
        current = null;
        await music.stop();
        break;
      case 'seek':
        await music.seekToTime(args.seconds);
        lastPosition = args.seconds;
        break;
      case 'position': {
        const state = music.playbackState;
        const states = MusicKit.PlaybackStates || {};
        if (state == null) throw new Error('No player state');
        if (Number.isFinite(music.currentPlaybackTime) && music.currentPlaybackTime > 0) {
          lastPosition = music.currentPlaybackTime;
        }
        const ended = state === states.ended || state === states.completed ||
          (state === states.stopped && lastPosition >= current.attributes.durationInMillis / 1000 - 1);
        return {seconds:lastPosition,playing:Boolean(music.isPlaying || state === states.playing || state === states.loading || state === states.waiting || state === states.stalled),ended};
      }
      default: throw new Error('Unsupported library operation');
    }
    return null;
  }
  window.cycleCoachMusicKit = {async call(method,payload) {
    return JSON.stringify(await run(method,JSON.parse(payload)));
  }};
})();
