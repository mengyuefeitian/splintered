import { common } from '@kit.AbilityKit';
import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { clampVolume, nextTrack, shouldPlayEffect, shouldPlayMusic } from './AudioPolicy';

const TRACKS: string[] = ['ambience_01.wav', 'ambience_02.wav'];

export class GameAudio {
  private context: common.UIAbilityContext;
  private player: media.AVPlayer | null = null;
  private pool: media.SoundPool | null = null;
  private effects: Map<string, number> = new Map<string, number>();
  private loaded: Set<number> = new Set<number>();
  private track: number = -1;
  private epoch: number = 0;
  private disposed: boolean = false;
  private visible: boolean = true;
  private musicEnabled: boolean = true;
  private effectsEnabled: boolean = true;
  private musicVolume: number = 0.45;
  private effectsVolume: number = 0.7;

  constructor(context: common.UIAbilityContext) { this.context = context; }

  async start(): Promise<void> {
    if (this.disposed) return;
    await this.loadEffects();
    if (this.disposed) return;
    await this.advanceMusic();
  }

  setSettings(musicEnabled: boolean, musicVolume: number, effectsEnabled: boolean, effectsVolume: number): void {
    if (this.disposed) return;
    this.musicEnabled = musicEnabled;
    this.musicVolume = clampVolume(musicVolume);
    this.effectsEnabled = effectsEnabled;
    this.effectsVolume = clampVolume(effectsVolume);
    this.syncMusic();
  }

  setVisible(visible: boolean): void {
    if (this.disposed) return;
    this.visible = visible;
    this.syncMusic();
  }

  playEffect(name: string): void {
    if (this.disposed) return;
    if (!this.visible || !shouldPlayEffect(this.effectsEnabled, this.effectsVolume)) return;
    const id: number | undefined = this.effects.get(name);
    if (!id || !this.loaded.has(id) || !this.pool) return;
    const params: media.PlayParameters = {
      loop: 0, rate: 1, leftVolume: this.effectsVolume, rightVolume: this.effectsVolume, priority: 0
    };
    this.pool.play(id, params).catch(() => console.warn('Game sound effect failed'));
  }

  private async loadEffects(): Promise<void> {
    const epoch = this.epoch;
    try {
      const info: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 1 };
      const pool = await media.createSoundPool(4, info);
      if (this.disposed || epoch !== this.epoch) { await pool.release(); return; }
      this.pool = pool;
      pool.on('loadComplete', (id: number) => this.loaded.add(id));
      pool.on('error', () => console.warn('Game sound pool error'));
      for (const name of ['success_chime', 'tap_chime', 'collect_whoosh']) {
        const fd = await this.context.resourceManager.getRawFd(`${name}.wav`);
        if (this.disposed || epoch !== this.epoch) return;
        const id = await pool.load(fd.fd, fd.offset, fd.length);
        if (this.disposed || epoch !== this.epoch) return;
        this.effects.set(name, id);
      }
    } catch (_) { console.warn('Game sound effects unavailable'); }
  }

  private async advanceMusic(): Promise<void> {
    if (this.disposed) return;
    const epoch = ++this.epoch;
    try {
      const oldPlayer = this.player;
      this.player = null;
      if (oldPlayer) await oldPlayer.release();
      if (this.disposed || epoch !== this.epoch) return;
      const player = await media.createAVPlayer();
      if (this.disposed || epoch !== this.epoch) { await player.release(); return; }
      this.player = player;
      player.on('stateChange', (state: string) => {
        if (this.disposed || epoch !== this.epoch) return;
        if (state === 'initialized') {
          Promise.resolve(player.prepare()).catch(() => console.warn('Game music prepare failed'));
        }
        if (state === 'prepared') this.syncMusic();
        if (state === 'completed') this.advanceMusic().catch(() => console.warn('Game music next track failed'));
      });
      player.on('error', () => console.warn('Game music unavailable'));
      this.track = nextTrack(this.track, Math.random(), TRACKS.length);
      const fd = await this.context.resourceManager.getRawFd(TRACKS[this.track]);
      if (this.disposed || epoch !== this.epoch) return;
      const src: media.AVFileDescriptor = { fd: fd.fd, offset: fd.offset, length: fd.length };
      player.fdSrc = src;
    } catch (_) { console.warn('Game music unavailable'); }
  }

  private syncMusic(): void {
    const player = this.player;
    if (!player) return;
    try {
      const shouldPlay = shouldPlayMusic(this.musicEnabled, this.musicVolume, this.visible);
      if (player.state === 'prepared' || player.state === 'playing' || player.state === 'paused') {
        Promise.resolve(player.setVolume(this.musicVolume)).catch(() => console.warn('Game music volume failed'));
        if (shouldPlay && player.state !== 'playing') {
          Promise.resolve(player.play()).catch(() => console.warn('Game music play failed'));
        }
        if (!shouldPlay && player.state === 'playing') {
          Promise.resolve(player.pause()).catch(() => console.warn('Game music pause failed'));
        }
      }
    } catch (_) { console.warn('Game music state unavailable'); }
  }

  async release(): Promise<void> {
    if (this.disposed) return;
    this.disposed = true;
    ++this.epoch;
    const player = this.player;
    const pool = this.pool;
    this.player = null;
    this.pool = null;
    try { if (player) await player.release(); }
    catch (_) { console.warn('Game music release failed'); }
    try { if (pool) await pool.release(); }
    catch (_) { console.warn('Game sound pool release failed'); }
  }
}
