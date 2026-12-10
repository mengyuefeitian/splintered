import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { authentication, LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Scene, Node, Camera, LightType, EnvironmentBackgroundType } from '@kit.ArkGraphics3D';
import { vibrator } from '@kit.SensorServiceKit';
import { DEBUG } from 'BuildProfile';
import { Quat, identity, drag, screenRollDelta, frontTilt, frontPoseWithRoll, initialRotation, multiply, axisAngle, parsePose, interpolate } from '../core/PuzzleMath';
import { listCompleted, completeOnce, loadPose, savePose } from '../core/ProgressStore';
import { backgroundRoute, completionRoute, successExitRoute } from '../core/SessionPolicy';
import { LEVELS, LevelSpec } from '../core/LevelCatalog';
import { levelImage, levelModel } from '../core/LevelAssets';
import { ArtifactStage } from '../components/ArtifactStage';
import { ScreenRect, SOLVED_CENTER_Y, solvedImageRect, solvedLift, easeOutCubic } from '../core/SolvedLayout';
import { CollectPoint, CollectTarget, collectOrigin, collectShard, COLLECT_LANDING_MS, COLLECT_DURATION_MS } from '../core/CollectMotion';
import { authorizationFailureText } from '../core/AuthPolicy';
import { GameAudio } from '../core/GameAudio';
import { clampVolume } from '../core/AudioPolicy';

const BG: string = '#0B1020';
const SURFACE: string = '#18243B';
const BLUE: string = '#79A9FF';
const GOLD: string = '#E6C58B';
const TEXT: string = '#F0F4FF';
const MUTED: string = '#B5C3DF';
interface CollectRenderShard {
  uv: number[];
  index: number;
  offset: CollectTarget;
  point: CollectPoint;
}

const CONSENT_VERSION: string = '1';
const SOLVED_REVEAL_MS: number = 650;

@Entry
@Component
struct Index {
  @State screen: string = 'loading';
  @State agreed: boolean = false;
  @State info: string = '';
  @State accountKey: string = '';
  @State accountNickname: string = '';
  @State accountAvatar: string = '';
  @State profileBusy: boolean = false;
  @State profileMessage: string = '';
  @State completed: boolean = false;
  @State completedIds: string[] = [];
  @State activeLevelId: string = '001';
  @State scene: Scene | null = null;
  @State sceneReady: boolean = false;
  @State sceneError: boolean = false;
  @State scaleValue: number = 1;
  @State completionGlow: number = 0;
  @State solved: boolean = false;
  @State solvedProgress: number = 0;
  @State reducedMotion: boolean = false;
  @State vibrationEnabled: boolean = true;
  @State musicEnabled: boolean = true;
  @State effectsEnabled: boolean = true;
  @State musicVolume: number = 0.45;
  @State effectsVolume: number = 0.7;
  @State authBusy: boolean = false;
  @State consentSaved: boolean = false;
  private loginController: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController();
  @State collecting: boolean = false;
  @State collectRevealed: boolean = false;
  @State collectCardScale: number = 1;
  @State collectCardOpacity: number = 1;
  @State legalReturn: string = 'consent';
  @State galleryTargetId: string = '';
  private galleryScroller: Scroller = new Scroller();
  private node: Node | null = null;
  private puzzleCamera: Camera | null = null;
  private current: Quat = identity();
  private initial: Quat = identity();
  private lastX: number = 0;
  private lastY: number = 0;
  private pinchDistance: number = 0;
  private pinchAngle: number = 0;
  private touchCount: number = 0;
  private puzzleWidth: number = 360;
  private puzzleHeight: number = 440;
  private puzzleOrigin: CollectTarget = { x: 0, y: 0 };
  private collectSource: ScreenRect | null = null;
  private stableTimer: number = -1;
  private playing: boolean = false;
  private firstCompletion: boolean = false;
  private skipCompletionAnimation: boolean = false;
  private pageVisible: boolean = true;
  private authEpoch: number = 0;
  private sceneEpoch: number = 0;
  private poseWrite: Promise<void> = Promise.resolve();
  private activeFingers: Set<number> = new Set<number>();
  private collectContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private collectTimer: number = -1;
  private collectEpoch: number = 0;
  private collectStarted: number = 0;
  private collectCanvasOrigin: CollectTarget | null = null;
  private collectCardCenter: CollectTarget | null = null;
  private collectCardRadius: number = 46;
  private collectCanvasReady: boolean = false;
  private collectPositioned: boolean = false;
  private collectWidth: number = 360;
  private collectHeight: number = 640;
  private collectTexture: ImageBitmap | null = null;
  private gameAudio: GameAudio | null = null;
  private audioWrite: Promise<void> = Promise.resolve();

  aboutToAppear(): void {
    this.loginController.onClickLoginWithHuaweiIDButton((error, credential) => {
      if (this.screen !== 'consent' || this.authBusy || (!this.consentSaved && !this.agreed)) return;
      if (error) {
        this.info = authorizationFailureText(error.code, DEBUG);
        console.error('Huawei Account Kit button failed, code=' + error.code);
        return;
      }
      this.authorize(credential?.openID || '').catch(() => {});
    });
    this.checkConsent();
  }

  onPageShow(): void {
    this.pageVisible = true;
    this.gameAudio?.setVisible(true);
    if (this.screen === 'puzzle' && !this.playing && this.activeFingers.size === 0) this.checkStable();
  }

  onPageHide(): void {
    this.pageVisible = false;
    this.stopCollect();
    this.gameAudio?.setVisible(false);
    this.cancelStable();
    if (this.screen === 'puzzle' && this.playing) this.skipCompletionAnimation = true;
    if (this.screen === 'puzzle' && !this.playing) {
      this.queuePoseSave().catch(() => console.error('Puzzle pose save failed on background'));
    }
    this.screen = backgroundRoute(this.screen);
  }

  aboutToDisappear(): void {
    this.stopCollect();
    this.skipCompletionAnimation = true;
    this.gameAudio?.release().catch(() => console.warn('Game audio release failed'));
    this.gameAudio = null;
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private currentLevel(): LevelSpec {
    return LEVELS.find(level => level.id === this.activeLevelId) || LEVELS[0];
  }

  private openLevel(id: string): void {
    this.gameAudio?.playEffect('tap_chime');
    this.activeLevelId = id;
    this.completed = this.completedIds.includes(id);
    if (this.completed) this.screen = 'detail';
    else this.openPuzzle();
  }

  private openLegal(page: string): void {
    this.legalReturn = this.screen;
    this.screen = page;
  }

  private async checkConsent(): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_consent');
      const version = await prefs.get('accepted_version', '');
      this.consentSaved = version === CONSENT_VERSION;
      this.updateLoginAgreement();
      if (!this.consentSaved) { this.screen = 'welcome'; return; }
      const session = await preferences.getPreferences(this.context(), 'space_odyssey_session');
      const signedOut = await session.get('signed_out', true);
      const guestActive = await session.get('guest_active', false);
      if (signedOut === true || guestActive === true) this.screen = 'welcome';
      else await this.authorize();
    } catch (_) { this.screen = 'welcome'; }
  }

  private updateLoginAgreement(): void {
    this.loginController.setAgreementStatus(this.consentSaved || this.agreed
      ? loginComponentManager.AgreementStatus.ACCEPTED
      : loginComponentManager.AgreementStatus.NOT_ACCEPTED);
  }

  private async authorize(buttonOpenID?: string): Promise<void> {
    const interactive = buttonOpenID !== undefined;
    if (this.authBusy || (!this.consentSaved && (!interactive || !this.agreed))) return;
    this.authBusy = true;
    const epoch = ++this.authEpoch;
    let stage = '授权';
    try {
      let openID = buttonOpenID || '';
      if (!interactive) {
        const request = new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
        request.forceLogin = false;
        request.state = util.generateRandomUUID().replace(/-/g, '');
        const controller = new authentication.AuthenticationController(this.context());
        const response = await controller.executeRequest(request) as authentication.LoginWithHuaweiIDResponse;
        if (epoch !== this.authEpoch) return;
        stage = '授权响应校验';
        if (response.state !== request.state) throw new Error('state mismatch');
        openID = response.data?.openID || '';
      }
      stage = '读取账号标识';
      if (!openID) throw new Error('missing OpenID');
      this.info = '正在加载收藏进度…';
      stage = '读取本地收藏进度';
      const completedIds = (await listCompleted(this.context(), openID))
        .filter(id => LEVELS.some(level => level.id === id));
      stage = '加载本地设置';
      await this.loadSettings();
      if (epoch !== this.authEpoch) return;
      if (interactive) {
        stage = '保存本地会话';
        if (!this.consentSaved) {
          const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_consent');
          await prefs.put('accepted_version', CONSENT_VERSION);
          await prefs.put('accepted_at', Date.now());
          await prefs.flush();
          this.consentSaved = true;
        }
        const session = await preferences.getPreferences(this.context(), 'space_odyssey_session');
        await session.put('signed_out', false);
        await session.put('guest_active', false);
        await session.flush();
      }
      if (epoch !== this.authEpoch) return;
      this.accountKey = openID;
      this.completedIds = completedIds;
      this.completed = completedIds.includes(this.activeLevelId);
      this.info = '';
      this.screen = 'gallery';
      this.refreshAccountProfile(interactive);
    } catch (error) {
      const code = (error as BusinessError)?.code || 0;
      console.error('Huawei sign-in failed, stage=' + stage + ', code=' + code);
      if (epoch === this.authEpoch) {
        this.screen = interactive ? 'consent' : 'welcome';
        this.info = interactive ? `${stage}失败，请重试${DEBUG && code ? `（${code}）` : ''}` : '';
      }
    } finally {
      if (epoch === this.authEpoch) this.authBusy = false;
    }
  }

  private async refreshAccountProfile(prompt: boolean): Promise<void> {
    const account = this.accountKey;
    const epoch = this.authEpoch;
    if (!account || this.profileBusy) return;
    this.profileBusy = true;
    this.profileMessage = '';
    try {
      const request = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      request.scopes = ['profile'];
      request.forceAuthorization = prompt;
      request.state = util.generateRandomUUID().replace(/-/g, '');
      const controller = new authentication.AuthenticationController(this.context());
      const response = await controller.executeRequest(request) as authentication.AuthorizationWithHuaweiIDResponse;
      if (epoch !== this.authEpoch || account !== this.accountKey) return;
      const data = response.data;
      if (response.state !== request.state || !data || data.openID !== account) {
        throw new Error('profile response mismatch');
      }
      this.accountNickname = data.nickName?.trim() || '';
      const avatar = data.avatarUri?.trim() || '';
      this.accountAvatar = avatar.startsWith('https://') ? avatar : '';
      if (prompt && !this.accountNickname && !this.accountAvatar) {
        this.profileMessage = '华为账号未返回昵称或头像';
      }
    } catch (error) {
      const code = (error as BusinessError)?.code || 0;
      console.warn('Huawei account profile unavailable, code=' + code);
      if (prompt && epoch === this.authEpoch && account === this.accountKey) {
        this.profileMessage = code === 1001502012 ? '已取消头像昵称授权' :
          `头像昵称获取失败${code ? `（${code}）` : ''}，可再试一次`;
      }
    } finally {
      if (epoch === this.authEpoch) this.profileBusy = false;
    }
  }

  private async signOut(): Promise<void> {
    try {
      const session = await preferences.getPreferences(this.context(), 'space_odyssey_session');
      await session.put('signed_out', true);
      await session.put('guest_active', false);
      await session.flush();
      this.authEpoch++;
      this.authBusy = false;
      this.accountKey = '';
      this.accountNickname = '';
      this.accountAvatar = '';
      this.profileBusy = false;
      this.profileMessage = '';
      this.completed = false;
      this.completedIds = [];
      this.gameAudio?.release().catch(() => console.warn('Game audio release failed'));
      this.gameAudio = null;
      this.screen = 'consent';
      this.info = '';
    } catch (_) { this.info = '退出登录失败，请重试'; }
  }

  private async loadSettings(): Promise<void> {
    const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_settings');
    const value = await prefs.get('reduced_motion', false);
    this.reducedMotion = typeof value === 'boolean' ? value : false;
    this.vibrationEnabled = await prefs.get('vibration_enabled', true) === true;
    this.musicEnabled = await prefs.get('music_enabled', true) === true;
    this.effectsEnabled = await prefs.get('effects_enabled', true) === true;
    this.musicVolume = clampVolume(Number(await prefs.get('music_volume', 0.45)));
    this.effectsVolume = clampVolume(Number(await prefs.get('effects_volume', 0.7)));
    if (!this.gameAudio) {
      this.gameAudio = new GameAudio(this.context());
      this.gameAudio.setVisible(this.pageVisible);
      this.gameAudio.setSettings(this.musicEnabled, this.musicVolume, this.effectsEnabled, this.effectsVolume);
      this.gameAudio.start().catch(() => console.warn('Game audio startup failed'));
    } else this.gameAudio.setSettings(this.musicEnabled, this.musicVolume, this.effectsEnabled, this.effectsVolume);
  }

  private setAudioSettings(): void {
    this.gameAudio?.setSettings(this.musicEnabled, this.musicVolume, this.effectsEnabled, this.effectsVolume);
    const musicEnabled = this.musicEnabled;
    const effectsEnabled = this.effectsEnabled;
    const vibrationEnabled = this.vibrationEnabled;
    const musicVolume = this.musicVolume;
    const effectsVolume = this.effectsVolume;
    this.audioWrite = this.audioWrite.catch(() => {}).then(async () => {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_settings');
      await prefs.put('music_enabled', musicEnabled);
      await prefs.put('effects_enabled', effectsEnabled);
      await prefs.put('vibration_enabled', vibrationEnabled);
      await prefs.put('music_volume', musicVolume);
      await prefs.put('effects_volume', effectsVolume);
      await prefs.flush();
    });
    this.audioWrite.catch(() => { this.info = '音频设置保存失败，请重试'; });
  }

  private async setReducedMotion(value: boolean): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_settings');
      await prefs.put('reduced_motion', value);
      await prefs.flush();
      this.reducedMotion = value;
      this.info = '';
    } catch (_) { this.info = '设置保存失败，请重试'; }
  }

  private async openPuzzle(): Promise<void> {
    const epoch: number = ++this.sceneEpoch;
    this.playing = false;
    this.skipCompletionAnimation = false;
    this.cancelStable();
    this.activeFingers.clear();
    this.screen = 'puzzle';
    this.info = '正在加载三维关卡…';
    this.sceneReady = false;
    this.sceneError = false;
    this.scaleValue = 1;
    this.solved = false;
    this.solvedProgress = 0;
    this.collectSource = null;
    this.initial = initialRotation();
    this.current = this.initial;
    let stage: string = '读取进度';
    try {
      const saved = this.completed ? '' : await loadPose(this.context(), this.accountKey, this.activeLevelId);
      if (epoch !== this.sceneEpoch) return;
      if (saved) {
        const parsed = parsePose(saved);
        if (parsed) { this.initial = parsed; this.current = parsed; }
      }
      stage = '加载模型';
      const loaded = await Scene.load(levelModel(this.activeLevelId));
      if (epoch !== this.sceneEpoch) { loaded.destroy(); return; }
      this.scene = loaded;
      stage = '查找模型节点';
      this.node = (loaded.getNodeByPath('rootNode_/puzzle_root') ||
        loaded.root?.getNodeByPath('puzzle_root') ||
        loaded.root?.children.get(0)?.getNodeByPath('puzzle_root')) as Node | null;
      if (!this.node) throw new Error('puzzle_root 节点缺失');
      const display = this.node.getNodeByPath('puzzle_display');
      if (!display || !this.node.getNodeByPath('puzzle_shards')) throw new Error('拼图模型节点缺失');
      display.visible = false;
      let camera = (loaded.getNodeByPath('rootNode_/Camera') ||
        loaded.root?.getNodeByPath('Camera') ||
        loaded.root?.children.get(0)?.getNodeByPath('Camera')) as Camera | null;
      if (!camera) {
        stage = '创建相机';
        camera = await loaded.getResourceFactory().createCamera({ name: 'PuzzleCamera' });
        if (epoch !== this.sceneEpoch) return;
        camera.position.z = 3.6;
      }
      this.puzzleCamera = camera;
      this.updatePuzzleZoom();
      camera.enabled = true;
      stage = '准备光照';
      try {
        const light = await loaded.getResourceFactory().createLight({ name: 'PuzzleLight' }, LightType.DIRECTIONAL);
        if (epoch !== this.sceneEpoch) return;
        light.color = { r: 1, g: 1, b: 1, a: 1 };
      } catch (error) {
        console.warn('Puzzle light unavailable: ' + String(error));
      }
      stage = '配置透明场景';
      const environment = await loaded.getResourceFactory().createEnvironment({ name: 'PuzzleEnvironment' });
      if (epoch !== this.sceneEpoch) return;
      environment.backgroundType = EnvironmentBackgroundType.BACKGROUND_NONE;
      loaded.environment = environment;
      camera.clearColor = { r: 0, g: 0, b: 0, a: 0 };
      if (!this.node) throw new Error('puzzle_root 节点已释放');
      this.applyPuzzleView();
      this.sceneReady = true;
      this.info = '';
    } catch (error) {
      if (epoch === this.sceneEpoch) {
        console.error('Puzzle opening failed at ' + stage + ': ' + String(error));
        const failedScene = this.scene;
        this.scene = null;
        this.node = null;
        this.puzzleCamera = null;
        this.sceneReady = false;
        this.sceneError = true;
        failedScene?.destroy();
        this.info = DEBUG ? '关卡打开失败（' + stage + '）：' + String(error) : '关卡打开失败，请重试';
      }
    }
  }

  private applyPuzzleView(): void {
    if (this.node) this.node.rotation = this.current;
  }

  private updatePuzzleZoom(): void {
    if (this.puzzleCamera) {
      this.puzzleCamera.fov = 2 * Math.atan(2.65 / 3.6 / this.scaleValue);
    }
  }

  private cancelStable(): void {
    if (this.stableTimer >= 0) clearTimeout(this.stableTimer);
    this.stableTimer = -1;
  }

  private isAligned(): boolean {
    return frontTilt(this.current) <= 0.045;
  }

  private checkStable(): void {
    this.cancelStable();
    if (!this.node || this.playing || this.activeFingers.size > 0 || !this.isAligned()) return;
    this.stableTimer = setTimeout(() => {
      this.stableTimer = -1;
      if (this.activeFingers.size === 0 && this.isAligned()) this.finishPuzzle();
    }, 400);
  }

  private async finishPuzzle(): Promise<void> {
    if (this.playing || !this.pageVisible) return;
    this.skipCompletionAnimation = false;
    this.playing = true;
    this.info = '';
    try {
      await this.poseWrite.catch(() => {});
      const first = await completeOnce(this.context(), this.accountKey, this.activeLevelId, JSON.stringify(this.current));
      this.completed = true;
      if (this.vibrationEnabled && this.pageVisible) {
        try {
          vibrator.startVibration({ type: 'time', duration: 28 }, { usage: 'touch' })
            .catch(() => console.warn('Vibration unavailable'));
        } catch (_) {
          console.warn('Vibration unavailable');
        }
      }
      if (!this.completedIds.includes(this.activeLevelId)) this.completedIds = [...this.completedIds, this.activeLevelId];
      await this.playPuzzleCompletion();
      this.info = '';
      const route = completionRoute(first, this.skipCompletionAnimation, this.reducedMotion);
      this.firstCompletion = first;
      if (route === 'success') {
        await this.presentSolved();
        return;
      }
      this.destroyPuzzleScene();
      this.screen = route;
    } catch (_) {
      this.playing = false;
      this.info = '保存失败，请重试';
    }
  }

  private async playPuzzleCompletion(): Promise<void> {
    const node = this.node;
    if (!node) return;
    if (this.reducedMotion || this.skipCompletionAnimation) {
      node.rotation = identity();
      if (this.pageVisible) this.gameAudio?.playEffect('success_chime');
      return;
    }
    const from = this.current;
    const joined = frontPoseWithRoll(from);
    const closeEnd = 300;
    const turnStart = closeEnd + 180;
    const turnEnd = turnStart + 480;
    const flashStart = turnEnd + 280;
    const flashEnd = flashStart + 620;
    const started = Date.now();
    let confirmed = false;
    await new Promise<void>((resolve) => {
      const timer = setInterval(() => {
        if (this.node !== node || this.skipCompletionAnimation) {
          this.completionGlow = 0;
          clearInterval(timer);
          resolve();
          return;
        }
        const elapsed = Date.now() - started;
        if (elapsed < closeEnd) {
          const t = elapsed / closeEnd;
          node.rotation = interpolate(from, joined, t * t * (3 - 2 * t));
        } else if (elapsed < turnStart) {
          node.rotation = joined;
        } else if (elapsed < turnEnd) {
          const t = (elapsed - turnStart) / (turnEnd - turnStart);
          node.rotation = interpolate(joined, identity(), t * t * (3 - 2 * t));
        } else {
          node.rotation = identity();
        }
        if (elapsed >= flashStart && !confirmed) {
          confirmed = true;
          this.gameAudio?.playEffect('success_chime');
        }
        if (confirmed) {
          const flashAge = elapsed - flashStart;
          this.completionGlow = .8 * Math.min(1, flashAge / 90) *
            Math.max(0, 1 - (flashAge - 90) / 530);
        }
        if (elapsed >= flashEnd) {
          this.completionGlow = 0;
          clearInterval(timer);
          resolve();
        }
      }, 16);
    });
  }

  private queuePoseSave(): Promise<void> {
    const snapshot: string = JSON.stringify(this.current);
    const account: string = this.accountKey;
    const levelId: string = this.activeLevelId;
    this.poseWrite = this.poseWrite.catch(() => {}).then(() =>
      savePose(this.context(), account, levelId, snapshot));
    return this.poseWrite;
  }

  private destroyPuzzleScene(): void {
    const oldScene = this.scene;
    this.scene = null;
    this.node = null;
    this.puzzleCamera = null;
    this.sceneReady = false;
    this.solved = false;
    this.solvedProgress = 0;
    oldScene?.destroy();
  }

  // The solved picture stays in the very scene, camera and view rectangle the
  // puzzle used: only the flat picture replaces the shards (identical pixels at
  // the solved pose), then it glides up while the result panel fades in.
  private async presentSolved(): Promise<void> {
    const node = this.node;
    if (!node) return;
    node.rotation = identity();
    const display = node.getNodeByPath('puzzle_display');
    const shards = node.getNodeByPath('puzzle_shards');
    if (display) display.visible = true;
    if (shards) shards.visible = false;
    this.solved = true;
    const startZoom = this.scaleValue;
    const lift = solvedLift();
    const apply = (progress: number): void => {
      this.solvedProgress = progress;
      this.scaleValue = startZoom + (1 - startZoom) * progress;
      this.updatePuzzleZoom();
      node.position = { x: 0, y: lift * progress, z: 0 };
    };
    if (this.reducedMotion || this.skipCompletionAnimation) {
      apply(1);
      return;
    }
    await new Promise<void>((resolve) => {
      const started = Date.now();
      const timer = setInterval(() => {
        const t = (Date.now() - started) / SOLVED_REVEAL_MS;
        if (this.node !== node) {
          clearInterval(timer);
          resolve();
          return;
        }
        apply(easeOutCubic(t));
        if (t >= 1) {
          clearInterval(timer);
          resolve();
        }
      }, 16);
    });
  }

  private leaveSolved(): void {
    if (!this.solved || this.screen !== 'puzzle') return;
    const first = this.firstCompletion;
    const animate = first && !this.reducedMotion;
    this.collectSource = animate ? solvedImageRect(
      { x: this.puzzleOrigin.x, y: this.puzzleOrigin.y, width: this.puzzleWidth, height: this.puzzleHeight },
      this.currentLevel().plane, solvedLift()) : null;
    this.destroyPuzzleScene();
    if (first) {
      this.galleryTargetId = this.activeLevelId;
      this.collecting = animate;
      if (this.collecting) {
        this.collectCardScale = .86;
        this.collectCardOpacity = .08;
        const epoch = ++this.collectEpoch;
        setTimeout(() => {
          if (epoch === this.collectEpoch && this.collectTimer < 0) this.stopCollect();
        }, 900);
      }
    }
    this.screen = successExitRoute(first);
  }

  private stopCollect(): void {
    this.collectEpoch++;
    this.collecting = false;
    this.collectRevealed = false;
    this.collectCardScale = 1;
    this.collectCardOpacity = 1;
    this.collectCanvasReady = false;
    this.collectPositioned = false;
    this.collectCanvasOrigin = null;
    this.collectCardCenter = null;
    if (this.collectTimer >= 0) clearInterval(this.collectTimer);
    this.collectTimer = -1;
    this.collectTexture?.close();
    this.collectTexture = null;
  }

  private startCollectCanvas(): void {
    if (!this.collecting || !this.collectPositioned || !this.collectCanvasReady || this.collectTimer >= 0) return;
    const target = this.collectTarget();
    if (!target) return;
    const shards = this.currentLevel().collectShards;
    try {
      this.collectTexture = new ImageBitmap(levelImage(this.activeLevelId));
      this.collectStarted = Date.now();
      this.drawCollect(0, target, shards);
      this.gameAudio?.playEffect('collect_whoosh');
    } catch (_) {
      this.stopCollect();
      return;
    }
    this.collectTimer = setInterval(() => {
      const elapsed = Date.now() - this.collectStarted;
      const currentTarget = this.collectTarget();
      if (elapsed >= COLLECT_DURATION_MS || !currentTarget) {
        this.stopCollect();
        return;
      }
      if (elapsed >= COLLECT_LANDING_MS) {
        this.collectRevealed = true;
        const t = Math.min(1, (elapsed - COLLECT_LANDING_MS) / 220);
        this.collectCardOpacity = .08 + .92 * (1 - Math.pow(1 - t, 3));
        this.collectCardScale = .86 + .14 * (1 + 2.4 * Math.pow(t - 1, 3) + 1.4 * Math.pow(t - 1, 2));
      }
      try {
        this.drawCollect(elapsed, currentTarget, shards);
      } catch (_) {
        this.stopCollect();
      }
    }, 16);
  }

  private collectTarget(): CollectTarget | null {
    if (!this.collectCanvasOrigin || !this.collectCardCenter) return null;
    const x = this.collectCardCenter.x - this.collectCanvasOrigin.x;
    const y = this.collectCardCenter.y - this.collectCanvasOrigin.y;
    if (x > 0 && y > 0 && x < this.collectWidth && y < this.collectHeight) return { x, y };
    return null;
  }

  private drawCollect(elapsed: number, target: CollectTarget, shards: number[][]): void {
    const ctx = this.collectContext;
    const width = this.collectWidth;
    const height = this.collectHeight;
    const t = elapsed / COLLECT_DURATION_MS;
    ctx.clearRect(0, 0, width, height);
    ctx.save();
    try {
      ctx.globalAlpha = Math.max(0, (1 - t / .8) * .42);
      ctx.fillStyle = '#050812';
      ctx.fillRect(0, 0, width, height);

      const origin = collectOrigin(width, height);
      if (t < .38) {
        const pulse = t / .38;
        const ease = 1 - Math.pow(1 - pulse, 3);
        this.drawCollectRing(origin, 24 + ease * width * .43, '#F59E0B', (1 - pulse) * .75, 2.5);
        this.drawCollectRing(origin, 12 + ease * width * .32, '#38BDF8', (1 - pulse) * .68, 1.8);
      }
      if (t > .14 && t < .88) {
        const lock = Math.min(1, (t - .14) / .35);
        const alpha = lock * Math.min(1, (.88 - t) / .10);
        const r = this.collectCardRadius;
        ctx.save();
        try {
          ctx.translate(target.x, target.y);
          ctx.rotate(t * 7.5);
          ctx.setLineDash([10, 7]);
          this.drawCollectRing({ x: 0, y: 0 }, r * (1.18 - lock * .18), '#38BDF8', alpha * .85, 2);
          ctx.rotate(-t * 17.5);
          ctx.setLineDash([5, 6]);
          this.drawCollectRing({ x: 0, y: 0 }, r * .72, '#F59E0B', alpha * .9, 1.6);
          const halo = ctx.createRadialGradient(0, 0, 1, 0, 0, r * .85);
          halo.addColorStop(0, '#FEF3C7');
          halo.addColorStop(.5, '#38BDF84D');
          halo.addColorStop(1, '#38BDF800');
          ctx.globalAlpha = alpha * .55;
          ctx.fillStyle = halo;
          ctx.fillRect(-r, -r, 2 * r, 2 * r);
        } finally {
          ctx.restore();
        }
      }
      if (t < .84) this.drawCollectFlight(elapsed, target, shards);
      if (elapsed >= COLLECT_LANDING_MS) this.drawCollectImpact(t, target);
    } finally {
      ctx.restore();
    }
  }

  private drawCollectRing(center: CollectTarget, radius: number, color: string,
    opacity: number, lineWidth: number): void {
    const ctx = this.collectContext;
    ctx.globalAlpha = opacity;
    ctx.strokeStyle = color;
    ctx.lineWidth = lineWidth;
    ctx.beginPath();
    ctx.arc(center.x, center.y, radius, 0, Math.PI * 2);
    ctx.stroke();
  }

  private drawCollectFlight(elapsed: number, target: CollectTarget, shards: number[][]): void {
    const texture = this.collectTexture;
    if (!texture || !texture.width || !texture.height) return;
    const ctx = this.collectContext;
    const width = this.collectWidth;
    const height = this.collectHeight;
    const scale = width * .72 / Math.max(texture.width, texture.height);
    const imageWidth = texture.width * scale;
    const imageHeight = texture.height * scale;
    const origin = collectOrigin(width, height);
    const t = elapsed / COLLECT_DURATION_MS;
    const assemble = Math.max(0, 1 - t / .105);
    if (assemble > 0) {
      ctx.globalAlpha = assemble;
      ctx.drawImage(texture, origin.x - imageWidth / 2, origin.y - imageHeight / 2, imageWidth, imageHeight);
    }
    const items: CollectRenderShard[] = shards.map((uv: number[], index: number): CollectRenderShard => {
      const offset: CollectTarget = {
        x: ((uv[0] + uv[2] + uv[4]) / 3 - .5) * imageWidth,
        y: ((uv[1] + uv[3] + uv[5]) / 3 - .5) * imageHeight
      };
      return { uv, index, offset, point: collectShard(elapsed, index, width, height, target, offset) };
    });
    items.sort((a, b) => a.point.depth - b.point.depth);
    ctx.lineCap = 'round';
    for (const item of items) {
      if (t > .26) {
        ctx.strokeStyle = item.index % 2 === 0 ? '#FDE68A' : '#7DD3FC';
        ctx.globalAlpha = .34 * Math.max(0, 1 - (t - .26) / .58);
        ctx.lineWidth = 1.1;
        ctx.beginPath();
        const tail = collectShard(elapsed - 63, item.index, width, height, target, item.offset);
        ctx.moveTo(tail.x, tail.y);
        for (let step = 2; step >= 0; step--) {
          const trail = collectShard(elapsed - step * 21, item.index, width, height, target, item.offset);
          ctx.lineTo(trail.x, trail.y);
        }
        ctx.stroke();
      }
      this.drawCollectShard(item.uv, item.point, 1 - assemble);
    }
  }

  private drawCollectImpact(t: number, target: CollectTarget): void {
    const ctx = this.collectContext;
    const p = (t - .82) / .18;
    const ease = 1 - Math.pow(1 - p, 3);
    const alpha = 1 - p;
    const width = this.collectWidth;
    this.drawCollectRing(target, 16 + ease * width * .32, '#FBBF24', alpha * .95, 3.5 * (1 - p * .7));
    this.drawCollectRing(target, 10 + ease * width * .23, '#38BDF8', alpha * .75, 1.8);
    ctx.globalAlpha = alpha;
    for (let i = 0; i < 34; i++) {
      const angle = i * 2.399963;
      const distance = ease * width * (.21 + (i % 11) * .031);
      ctx.fillStyle = i % 2 === 0 ? '#FDE047' : '#7DD3FC';
      ctx.beginPath();
      ctx.arc(target.x + Math.cos(angle) * distance, target.y + Math.sin(angle) * distance,
        (1.8 + (i % 6) * .48) * (1 - p * .5), 0, Math.PI * 2);
      ctx.fill();
    }
  }

  private drawCollectShard(uv: number[], point: CollectPoint, opacity: number): void {
    const texture = this.collectTexture;
    if (!texture || texture.width <= 0 || texture.height <= 0) return;
    const ctx = this.collectContext;
    const scale = point.size * 5 / Math.max(texture.width, texture.height);
    const w = texture.width * scale;
    const h = texture.height * scale;
    const u = (uv[0] + uv[2] + uv[4]) / 3;
    const v = (uv[1] + uv[3] + uv[5]) / 3;
    ctx.save();
    try {
      ctx.globalAlpha = opacity;
      ctx.translate(point.x, point.y);
      ctx.rotate(point.angle);
      const yaw = Math.cos(point.yaw);
      const pitch = Math.cos(point.pitch);
      ctx.transform(yaw, 0, Math.sin(point.yaw) * Math.sin(point.pitch), pitch, 0, 0);
      const facing = Math.abs(yaw * pitch);
      const glint = Math.pow(Math.max(0, (facing - .86) / .14), 1.8);
      ctx.shadowColor = '#FEF3C7';
      ctx.shadowBlur = 12 * glint;
      ctx.beginPath();
      ctx.moveTo((uv[0] - u) * w, (uv[1] - v) * h);
      ctx.lineTo((uv[2] - u) * w, (uv[3] - v) * h);
      ctx.lineTo((uv[4] - u) * w, (uv[5] - v) * h);
      ctx.closePath();
      ctx.save();
      try {
        ctx.clip();
        ctx.drawImage(texture, -u * w, -v * h, w, h);
      } finally {
        ctx.restore();
      }
      ctx.globalAlpha = opacity * (.35 + glint * .65);
      ctx.strokeStyle = '#FFF4D8';
      ctx.lineWidth = .8 + glint * .8;
      ctx.stroke();
    } finally {
      ctx.restore();
    }
  }

  private touchPuzzle(event: TouchEvent): void {
    if (!this.node || this.playing) return;
    const touches = event.touches;
    if (event.type === TouchType.Down) {
      this.cancelStable();
      for (const touch of event.changedTouches) this.activeFingers.add(touch.id);
      if (event.changedTouches.length === 0) {
        for (const touch of touches) this.activeFingers.add(touch.id);
      }
    }
    if (touches.length === 1) {
      const x = touches[0].x, y = touches[0].y;
      if (event.type === TouchType.Move && this.touchCount === 1) {
        const radius = Math.hypot(this.puzzleWidth,this.puzzleHeight)/2;
        this.current = drag(this.current,
          this.lastX-this.puzzleWidth/2, this.lastY-this.puzzleHeight/2,
          x-this.puzzleWidth/2, y-this.puzzleHeight/2, radius);
        this.applyPuzzleView();
        this.cancelStable();
      }
      this.lastX = x; this.lastY = y;
    } else if (touches.length === 2) {
      const dx = touches[1].x-touches[0].x, dy = touches[1].y-touches[0].y;
      const distance = Math.hypot(dx,dy), angle = Math.atan2(dy,dx);
      if (event.type === TouchType.Move && this.pinchDistance > 0) {
        this.scaleValue = Math.max(.7,Math.min(1.5,this.scaleValue*distance/this.pinchDistance));
        this.current = multiply(axisAngle(0,0,1,screenRollDelta(angle,this.pinchAngle)),this.current);
        this.applyPuzzleView();
        this.updatePuzzleZoom();
      }
      this.pinchDistance = distance; this.pinchAngle = angle;
      this.cancelStable();
    }
    this.touchCount = touches.length;
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.pinchDistance = 0;
      this.activeFingers.clear();
      if (event.type === TouchType.Up) {
        for (const touch of touches) {
          if (!event.changedTouches.some((released) => released.id === touch.id)) {
            this.activeFingers.add(touch.id);
          }
        }
      }
      this.touchCount = this.activeFingers.size;
      if (event.type === TouchType.Up && this.activeFingers.size === 0) this.checkStable();
      if (event.type === TouchType.Up) {
        this.queuePoseSave().catch(() => { if (!this.playing) this.info = '进度保存失败'; });
      }
    }
  }

  private async exitPuzzle(): Promise<void> {
    if (this.playing) return;
    this.cancelStable();
    this.activeFingers.clear();
    try {
      await this.queuePoseSave();
    } catch (_) { this.info = '进度保存失败，请重试'; return; }
    ++this.sceneEpoch;
    const oldScene = this.scene;
    this.scene = null;
    this.node = null;
    this.puzzleCamera = null;
    this.sceneReady = false;
    this.screen = 'gallery';
    oldScene?.destroy();
  }

  @Builder
  private consentView() {
    Column({ space: 16 }) {
      Blank()
      Image($r('app.media.foreground')).width(116).height(116).objectFit(ImageFit.Contain)
      Text('空间迷踪').fontSize(30).fontColor(TEXT).fontWeight(FontWeight.Bold)
      Text('欢迎开启你的空间探索之旅').fontSize(14).fontColor(MUTED)
      Row() {
        Column({space: 4}) {
          Text('隐私政策').fontSize(16).fontColor(TEXT)
          Text('了解我们如何收集、使用和保护您的个人信息').fontSize(11).fontColor(MUTED)
        }.layoutWeight(1)
        Text('›').fontSize(26).fontColor(TEXT)
      }.width('100%').padding(14).backgroundColor('#25345F').borderRadius(12)
        .onClick(() => this.openLegal('privacy'))
      Row() {
        Column({space: 4}) {
          Text('用户许可协议').fontSize(16).fontColor(TEXT)
          Text('了解游戏服务的使用规则').fontSize(11).fontColor(MUTED)
        }.layoutWeight(1)
        Text('›').fontSize(26).fontColor(TEXT)
      }.width('100%').padding(14).backgroundColor('#25345F').borderRadius(12)
        .onClick(() => this.openLegal('terms'))
      if (!this.consentSaved) {
        Row({ space: 10 }) {
          Checkbox().select(this.agreed).onChange((v: boolean) => {
            this.agreed = v;
            this.updateLoginAgreement();
          })
          Text('我已阅读并同意《隐私政策》和《用户许可协议》').fontSize(12).fontColor(TEXT).layoutWeight(1)
        }
      }
      LoginWithHuaweiIDButton({
        controller: this.loginController,
        params: { style: loginComponentManager.Style.BUTTON_WHITE, textAndIconStyle: true }
      }).width('100%').height(48).enabled((this.consentSaved || this.agreed) && !this.authBusy)
      Text(this.info).fontSize(12).fontColor(GOLD)
      Blank()
    }.width('100%').height('100%').padding(24)
  }

  @Builder
  private legalView() {
    Column({ space: 18 }) {
      Text(this.screen === 'terms' ? '用户协议（开发稿）' : '隐私说明（开发稿）').fontSize(28).fontColor(TEXT)
      Text(this.screen === 'terms' ?
        '本开发版本用于验证空间旋转解谜。关卡素材仅供当前开发测试。正式用户协议将在发布前提供。' :
        '同意后可使用华为账号授权。你也可以授权读取昵称和头像，用于收藏馆展示。应用在本机保存协议版本与按账号区分的解谜进度。正式隐私说明将在发布前提供。')
        .fontSize(16).fontColor(MUTED)
      Button('返回').onClick(() => this.screen = this.legalReturn)
    }.width('100%').height('100%').padding(24)
  }

  @Builder
  private welcomeView() {
    Column({ space: 16 }) {
      Blank()
      Text('空间迷踪').fontSize(36).fontColor(TEXT).fontWeight(FontWeight.Bold).fontStyle(FontStyle.Italic)
      Text('转动空间，发现隐藏的美').fontSize(14).fontColor(TEXT)
      Stack({ alignContent: Alignment.Bottom }) {
        Image($r('app.media.platform')).width('98%').aspectRatio(2).accessibilityLevel('no')
        Image($r('app.media.foreground')).width('85%').aspectRatio(1).objectFit(ImageFit.Contain)
          .offset({ y: '-14%' }).accessibilityLevel('no')
      }.width('100%').aspectRatio(1)
      Blank()
      Button() {
        Image($r('app.media.design_start_button')).width('100%').height('100%').objectFit(ImageFit.Contain)
      }.width('70%').height(48).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText('开始探索').onClick(() => this.screen = 'consent')
      Blank().height(32)
    }.width('100%').height('100%').padding(16)
  }

  @Builder
  private galleryView() {
    Stack() {
      Column({ space: 16 }) {
        Row({ space: 8 }) {
          Image(this.accountAvatar || $r('app.media.design_avatar')).width(40).height(40)
            .borderRadius(20).objectFit(ImageFit.Cover)
            .accessibilityText(this.accountAvatar ? '华为账号头像' : '默认晶体头像')
            .onError(() => { if (this.accountAvatar) this.accountAvatar = ''; })
          Column({ space: 3 }) {
            Text(this.accountNickname || '探索者').fontSize(16).fontColor(TEXT)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('华为账号').fontSize(12).fontColor(MUTED)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          if (!this.accountNickname || !this.accountAvatar) {
            Button(this.profileBusy ? '获取中…' : '获取头像昵称').fontSize(12)
              .enabled(!this.profileBusy && !this.collecting)
              .onClick(() => this.refreshAccountProfile(true))
          }
          Button() {
            Image($r('app.media.design_settings')).width(32).height(32).accessibilityLevel('no')
          }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('设置').onClick(() => { if (!this.collecting) this.screen = 'settings'; })
        }.width('100%')
        if (this.profileMessage) {
          Text(this.profileMessage).fontSize(12).fontColor(MUTED).width('100%')
        }
        Text('空间迷踪').fontSize(32).fontWeight(FontWeight.Bold).fontColor(TEXT)
          .width('100%').textAlign(TextAlign.Center)
        Text('每一块碎片，都藏着一个完整的世界').fontSize(12).fontColor(MUTED)
          .width('100%').textAlign(TextAlign.Center)
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text('我的空间收藏馆').fontSize(16).fontColor(TEXT).layoutWeight(1)
            Text(`${this.completedIds.length} / ${LEVELS.length}`).fontSize(14).fontColor(GOLD)
          }.width('100%')
          Progress({ value: this.completedIds.length, total: LEVELS.length, type: ProgressType.Linear })
            .width('100%').color('#A38CFF').backgroundColor('#405080').style({ strokeWidth: 5 })
            .accessibilityText(`已收藏 ${this.completedIds.length} 件，共 ${LEVELS.length} 件`)
        }.width('100%').padding(12).backgroundColor('#1C2B58').borderRadius(12)
          .border({ width: 1, color: '#4A5C9B' })
        Grid(this.galleryScroller) {
          ForEach(LEVELS, (level: LevelSpec) => {
            GridItem() {
              Column({ space: 6 }) {
                if (this.completedIds.includes(level.id) && (!this.collecting || this.collectRevealed || level.id !== this.activeLevelId)) {
                  Image(levelImage(level.id)).width('86%').height('72%').objectFit(ImageFit.Contain)
                  Text(level.title).width('88%').fontSize(14).fontColor(TEXT).fontWeight(FontWeight.Medium)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center)
                } else {
                  Text(level.id.slice(1)).fontSize(36).fontColor(TEXT).fontWeight(FontWeight.Medium)
                }
              }.width('100%').aspectRatio(1).justifyContent(FlexAlign.Center)
                .backgroundImage(this.completedIds.includes(level.id) &&
                  (!this.collecting || this.collectRevealed || level.id !== this.activeLevelId) ?
                  $r('app.media.design_card_completed') : $r('app.media.design_card'), ImageRepeat.NoRepeat)
                .backgroundImageSize({ width: '100%', height: '100%' })
                .opacity(this.collecting && level.id === this.activeLevelId ? this.collectCardOpacity : 1)
                .scale({ x: this.collecting && level.id === this.activeLevelId ? this.collectCardScale : 1,
                  y: this.collecting && level.id === this.activeLevelId ? this.collectCardScale : 1 })
                .onClick(() => { if (!this.collecting) this.openLevel(level.id); })
                .onAreaChange((_, area) => {
                  if (!this.collecting || this.collectRevealed || level.id !== this.activeLevelId) return;
                  this.collectCardRadius = Math.min(Number(area.width), Number(area.height)) * .44;
                  this.collectCardCenter = {
                    x: Number(area.globalPosition.x) + Number(area.width) / 2,
                    y: Number(area.globalPosition.y) + Number(area.height) / 2
                  };
                  this.startCollectCanvas();
                })
            }
          }, (level: LevelSpec) => level.id)
        }.columnsTemplate('1fr 1fr').columnsGap(12).rowsGap(12).width('100%').layoutWeight(1)
          .onAreaChange((_, area) => {
            const target = this.galleryTargetId;
            if (!target || Number(area.height) <= 0) return;
            setTimeout(() => {
              if (this.screen !== 'gallery' || this.galleryTargetId !== target) return;
              const index = LEVELS.findIndex(level => level.id === target);
              if (index >= 0) this.galleryScroller.scrollToIndex(index, false, ScrollAlign.CENTER);
              this.galleryTargetId = '';
              const epoch = this.collectEpoch;
              setTimeout(() => {
                if (epoch !== this.collectEpoch || !this.collecting) return;
                this.collectPositioned = true;
                this.startCollectCanvas();
              }, 48);
            }, 16);
          })
      }.width('100%').height('100%').padding(16)
      if (this.collecting) {
        Canvas(this.collectContext).width('100%').height('100%')
          .hitTestBehavior(HitTestMode.Block)
          .accessibilityLevel('no')
          .onAreaChange((_, area) => {
            this.collectWidth = Number(area.width);
            this.collectHeight = Number(area.height);
            this.collectCanvasOrigin = { x: Number(area.globalPosition.x), y: Number(area.globalPosition.y) };
            this.startCollectCanvas();
          })
          .onReady(() => {
            this.collectCanvasReady = true;
            this.startCollectCanvas();
          })
      }
    }.width('100%').height('100%')
  }

  @Builder
  private puzzleView() {
    Column({ space: 16 }) {
      Row() {
        Image($r('app.media.design_back')).width(48).height(48).padding(12)
          .objectFit(ImageFit.Contain).accessibilityText('返回')
          .onClick(() => { if (this.solved) this.leaveSolved(); else this.exitPuzzle(); })
        Blank()
        Text(`第 ${this.activeLevelId.slice(1)} 关`).fontSize(18).fontColor(TEXT)
        Blank()
        Text(' ').fontSize(32)
      }.width('100%')
      Stack({ alignContent: Alignment.Bottom }) {
        Image($r('app.media.platform')).width('90%').aspectRatio(2)
          .objectFit(ImageFit.Contain).opacity(1 - this.solvedProgress).accessibilityLevel('no')
        if (this.solved) {
          Image($r('app.media.success_glow')).width(this.puzzleWidth * .82).aspectRatio(1)
            .objectFit(ImageFit.Contain).opacity(this.solvedProgress * .85)
            .position({ x: this.puzzleWidth * .09,
              y: this.puzzleHeight * (.5 - (.5 - SOLVED_CENTER_Y) * this.solvedProgress) - this.puzzleWidth * .41 })
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        }
        if (this.sceneReady && this.scene) {
          Component3D({scene:this.scene,modelType:ModelType.TEXTURE})
            .width('100%').height('100%').backgroundColor(Color.Transparent)
        } else {
          Text(this.info).fontColor(MUTED)
        }
        if (this.sceneReady && this.completionGlow > 0) {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.success_glow')).width('82%').aspectRatio(1)
              .objectFit(ImageFit.Contain).opacity(this.completionGlow)
          }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
        }
        if (this.sceneReady && this.info) {
          Text(this.info).fontSize(14).fontColor(GOLD).width('100%').textAlign(TextAlign.Center)
            .position({ x: 0, y: 12 }).hitTestBehavior(HitTestMode.None)
        }
        if (this.solved) {
          Image($r('app.media.success_title')).width('76%').height(88)
            .objectFit(ImageFit.Contain).opacity(this.solvedProgress).position({ x: '12%', y: 4 })
            .hitTestBehavior(HitTestMode.None).accessibilityText('解谜成功')
          this.solvedPanel()
        }
      }.width('100%').layoutWeight(1)
        .onAreaChange((_, area) => {
          this.puzzleWidth = Number(area.width);
          this.puzzleHeight = Number(area.height);
          this.puzzleOrigin = { x: Number(area.globalPosition.x), y: Number(area.globalPosition.y) };
        })
        .onTouch((event: TouchEvent) => this.touchPuzzle(event))
      if (this.sceneError) { Button('重试加载').onClick(() => this.openPuzzle()) }
      Row({space: 12}) {
        Button() {
          Image($r('app.media.design_reset_button')).width('100%').height('100%').objectFit(ImageFit.Contain)
        }.layoutWeight(1).height(48).padding(0).backgroundColor(Color.Transparent).accessibilityText('重置')
          .onClick(() => {
          if (this.playing) return;
          this.current = this.initial; this.scaleValue = 1;
          this.applyPuzzleView();
          this.updatePuzzleZoom();
          this.cancelStable();
        })
        Button() {
          Image($r('app.media.design_exit_button')).width('100%').height('100%').objectFit(ImageFit.Contain)
        }.layoutWeight(1).height(48).padding(0).backgroundColor(Color.Transparent).accessibilityText('退出')
          .onClick(() => this.exitPuzzle())
      }.opacity(1 - this.solvedProgress).enabled(!this.solved)
    }.width('100%').height('100%').padding(16)
  }

  @Builder
  private solvedPanel() {
    Column({ space: 10 }) {
      if (this.firstCompletion) {
        Column({ space: 9 }) {
          Text(this.currentLevel().title).fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT)
            .width('100%').textAlign(TextAlign.Center)
          Text(this.currentLevel().description).fontSize(15).fontColor(MUTED).lineHeight(23)
            .width('100%')
        }.width('86%').padding(16).backgroundColor('#1A2852').borderRadius(12)
          .border({ width: 1, color: '#52679A' })
      } else {
        Text('恭喜！你还原了').fontSize(16).fontColor(TEXT)
        Text(`「${this.currentLevel().title}」`).fontSize(20).fontColor(TEXT)
      }
      Column() {
        this.artifactMetadata()
      }.width('86%')
      Button(this.firstCompletion ? '返回收藏馆' : '返回详情').width('72%').height(50)
        .fontSize(18).fontColor('#332044').backgroundColor(Color.Transparent).borderRadius(0)
        .backgroundImage($r('app.media.design_success_button'), ImageRepeat.NoRepeat)
        .backgroundImageSize({ width: '100%', height: '100%' })
        .onClick(() => this.leaveSolved())
    }.width('100%').padding({ bottom: 8 }).opacity(this.solvedProgress)
  }

  @Builder
  private artifactMetadata() {
      Row({space: 12}) {
        Column({space: 4}) {
          Text('所属年代').fontSize(11).fontColor(MUTED)
          Text(this.currentLevel().era).fontSize(15).fontColor(TEXT)
        }.layoutWeight(1).padding(12).backgroundColor('#1A2852').borderRadius(10)
          .border({width:1,color:'#52679A'})
        Column({space: 4}) {
          Text('收藏类别').fontSize(11).fontColor(MUTED)
          Text(this.currentLevel().category).fontSize(15).fontColor(TEXT)
        }.layoutWeight(1).padding(12).backgroundColor('#1A2852').borderRadius(10)
          .border({width:1,color:'#52679A'})
        if (this.currentLevel().collectionLocation) {
          Column({ space: 4 }) {
            Text('收藏位置').fontSize(11).fontColor(MUTED)
            Text(this.currentLevel().collectionLocation ?? '').fontSize(15).fontColor(TEXT)
          }.layoutWeight(1).padding(12).backgroundColor('#1C2B58').borderRadius(10)
            .border({ width: 1, color: '#52679A' })
        }
      }.width('100%')
  }

  @Builder
  private detailView() {
    Scroll() {
      Column({ space: 12 }) {
      Row() {
        Image($r('app.media.design_back')).width(48).height(48).padding(12)
          .objectFit(ImageFit.Contain).accessibilityText('返回')
          .onClick(() => this.screen = 'gallery')
        Text('藏品详情').fontSize(20).fontColor(TEXT).layoutWeight(1).textAlign(TextAlign.Center)
        Text(' ').fontSize(32)
      }.width('100%')
      ArtifactStage({ model: levelModel(this.activeLevelId), placement: this.currentLevel().stage })
      Text(this.currentLevel().title).fontSize(28).fontColor(TEXT).fontWeight(FontWeight.Bold)
      Text(this.currentLevel().era).fontSize(13).fontColor(GOLD)
        .padding({left:14,right:14,top:4,bottom:4})
        .border({width:1,color:GOLD}).borderRadius(16)
      Column({ space: 5 }) {
        Text('藏品简介').fontSize(15).fontColor(TEXT).fontWeight(FontWeight.Medium)
        Text(this.currentLevel().description).fontSize(14).fontColor(MUTED)

      }.alignItems(HorizontalAlign.Start).width('100%').padding(16).backgroundColor('#1A2852')
        .borderRadius(12).border({ width: 1, color: '#52679A' })
      this.artifactMetadata()
      Row({space:12}) {
        Button('重新解谜').layoutWeight(1).height(48).fontColor(TEXT).backgroundColor('#1C2B58')
          .border({ width: 1, color: BLUE }).onClick(() => this.openPuzzle())
        Button('返回').layoutWeight(1).height(48).fontColor(TEXT).backgroundColor('#1C2B58')
          .border({ width: 1, color: BLUE }).onClick(() => this.screen = 'gallery')
      }
      }.width('100%').padding(16)
    }.width('100%').height('100%').align(Alignment.Top)
  }

  @Builder
  private settingsView() {
    Scroll() {
    Column({ space: 16 }) {
      Row() {
        Image($r('app.media.design_back')).width(48).height(48).padding(12)
          .objectFit(ImageFit.Contain).accessibilityText('返回')
          .onClick(() => this.screen = 'gallery')
        Text('设置').fontSize(22).fontColor(TEXT).layoutWeight(1).textAlign(TextAlign.Center)
        Text(' ').fontSize(32)
      }.width('100%')
      Text('音乐与音效').fontSize(16).fontColor(TEXT).width('100%')
      Column({space: 0}) {
        Row({space: 12}) {
          Image($r('app.media.design_music')).width(24).height(24).accessibilityLevel('no')
          Text('背景音乐').fontSize(16).fontColor(TEXT).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.musicEnabled }).selectedColor(BLUE).onChange((value: boolean) => {
            this.musicEnabled = value; this.setAudioSettings();
          })
        }
          .width('100%').height(52)
        Slider({value: this.musicVolume * 100, min: 0, max: 100, step: 1})
          .width('100%').enabled(this.musicEnabled).onChange((value: number) => {
            this.musicVolume = value / 100; this.setAudioSettings();
          })
        Divider().color('#52679A')
        Row({space: 12}) {
          Image($r('app.media.design_sound')).width(24).height(24).accessibilityLevel('no')
          Text('游戏音效').fontSize(16).fontColor(TEXT).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.effectsEnabled }).selectedColor(BLUE).onChange((value: boolean) => {
            this.effectsEnabled = value; this.setAudioSettings();
          })
        }
          .width('100%').height(52)
        Slider({value: this.effectsVolume * 100, min: 0, max: 100, step: 1})
          .width('100%').enabled(this.effectsEnabled).onChange((value: number) => {
            this.effectsVolume = value / 100; this.setAudioSettings();
          })
        Divider().color('#52679A')
        Row({ space: 12 }) {
          Image($r('app.media.design_motion')).width(24).height(24).accessibilityLevel('no')
          Text('振动反馈').fontSize(16).fontColor(TEXT).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.vibrationEnabled }).selectedColor(BLUE)
            .onChange((value: boolean) => { this.vibrationEnabled = value; this.setAudioSettings(); })
        }.width('100%').height(52)
      }.width('100%').padding({left: 14, right: 14}).backgroundColor('#22315C').borderRadius(12)
      Text('其他').fontSize(16).fontColor(TEXT).width('100%')
      Column({space: 0}) {
        Row({space: 12}) {
          Image($r('app.media.design_motion')).width(24).height(24).accessibilityLevel('no')
          Text('减少动态效果').fontSize(16).fontColor(TEXT).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.reducedMotion }).selectedColor(BLUE).onChange((value: boolean) => this.setReducedMotion(value))
        }.width('100%').height(52)
        Divider().color('#52679A')
        Row({ space: 12 }) { Image($r('app.media.design_privacy')).width(24).height(24).accessibilityLevel('no'); Text('隐私政策').fontSize(16).fontColor(TEXT).layoutWeight(1); Text('›').fontSize(22).fontColor(TEXT) }
          .width('100%').height(52).onClick(() => this.openLegal('privacy'))
        Divider().color('#52679A')
        Row({ space: 12 }) { Image($r('app.media.design_terms')).width(24).height(24).accessibilityLevel('no'); Text('用户许可协议').fontSize(16).fontColor(TEXT).layoutWeight(1); Text('›').fontSize(22).fontColor(TEXT) }
          .width('100%').height(52).onClick(() => this.openLegal('terms'))
      }.width('100%').padding({left: 14, right: 14}).backgroundColor('#22315C').borderRadius(12)
      Row({ space: 12 }) {
        Image($r('app.media.design_about')).width(24).height(24).accessibilityLevel('no')
        Text('关于空间迷踪').fontSize(16).fontColor(TEXT).layoutWeight(1)
        Text('›').fontSize(22).fontColor(TEXT)
      }.width('100%').height(52).padding({ left: 14, right: 14 }).backgroundColor('#22315C')
        .borderRadius(12).onClick(() => this.screen = 'about')
      Text(this.info).fontSize(12).fontColor(GOLD)
      Button('退出登录').onClick(() => this.signOut())
    }.width('100%').padding(16)
    }.width('100%').height('100%').align(Alignment.Top)
  }

  build() {
    Stack() {
      Image(this.screen === 'loading' ? $r('app.media.background') : $r('app.media.ui_space'))
        .width('100%').height('100%').objectFit(ImageFit.Cover)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      this.pageContent()
    }.width('100%').height('100%')
  }

  @Builder
  private pageContent() {
    if (this.screen === 'loading') {
      Column({space: 16}) {
        Text('空间迷踪').fontSize(36).fontWeight(FontWeight.Bold).fontColor(TEXT)
        Image($r('app.media.foreground')).width('78%').aspectRatio(1).objectFit(ImageFit.Contain)
        Text('转动空间，发现隐藏的美').fontSize(14).fontColor(TEXT)
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.screen === 'consent') { this.consentView() }
    else if (this.screen === 'terms' || this.screen === 'privacy') { this.legalView() }
    else if (this.screen === 'welcome') { this.welcomeView() }
    else if (this.screen === 'gallery') { this.galleryView() }
    else if (this.screen === 'puzzle') { this.puzzleView() }
    else if (this.screen === 'detail') { this.detailView() }
    else if (this.screen === 'about') {
      Column({ space: 16 }) {
        Image($r('app.media.foreground')).width(96).height(96).objectFit(ImageFit.Contain)
        Text('空间迷踪').fontSize(28).fontColor(TEXT).fontWeight(FontWeight.Bold)
        Text('版本 0.1.0').fontSize(14).fontColor(MUTED)
        Button('返回设置').onClick(() => this.screen = 'settings')
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
    else { this.settingsView() }
  }
}
