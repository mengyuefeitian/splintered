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
import { ScreenRect, solvedImageRect, solvedLift, solvedPlatformRect, easeOutCubic, fitZoom, VIEW_HALF_HEIGHT } from '../core/SolvedLayout';
import { CollectTarget, puzzleTriangles, containRect, shardCentroid, shardPose, COLLECT_HOLD, COLLECT_LAND, COLLECT_LANDING_MS, COLLECT_DURATION_MS } from '../core/CollectMotion';
import { AccountProfile, authorizationFailureText, normalizeProfile, profileKeys, silentLoginHint } from '../core/AuthPolicy';
import { GameAudio } from '../core/GameAudio';
import { PRIVACY_POLICY, USER_TERMS } from '../core/LegalText';
import { shouldShowSplash, splashAdId } from '../core/AdPolicy';
import { SplashAd } from '../components/SplashAd';
import { clampVolume } from '../core/AudioPolicy';

const BG: string = '#0B1020';
const SURFACE: string = '#18243B';
const BLUE: string = '#79A9FF';
const GOLD: string = '#E6C58B';
const TEXT: string = '#F0F4FF';
const MUTED: string = '#B5C3DF';
const CONSENT_VERSION: string = '1';
const SOLVED_REVEAL_MS: number = 650;

@Entry
@Component
struct Index {
  @State screen: string = 'loading';
  // System bar heights in px, published by EntryAbility; the window is laid out full screen.
  @StorageProp('topInsetPx') topPx: number = 0;
  @StorageProp('bottomInsetPx') bottomPx: number = 0;
  private navStack: NavPathStack = new NavPathStack();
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
  @State collectFade: number = 1;
  @State collectCardScale: number = 1;
  @State collectCardOpacity: number = 1;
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
  private collectCardRect: ScreenRect | null = null;
  private collectShards: number[][] = [];
  private collectCanvasReady: boolean = false;
  private collectPositioned: boolean = false;
  private collectWidth: number = 360;
  private collectHeight: number = 640;
  private collectStarting: boolean = false;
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
    if (this.solved && this.screen === 'puzzle') {
      // The result is already saved; leave the 3D scene instead of keeping a GPU surface
      // alive in the background, without replaying the collection animation later.
      const first = this.firstCompletion;
      this.destroyPuzzleScene();
      if (first) this.galleryTargetId = this.activeLevelId;
      this.screen = successExitRoute(first);
      return;
    }
    this.screen = backgroundRoute(this.screen);
  }

  // System back gesture / button: step out of the current screen one level at a time.
  onBackPress(): boolean {
    if (this.collecting) return true;
    switch (this.screen) {
      case 'puzzle':
        if (this.solved) this.leaveSolved(); else this.exitPuzzle().catch(() => {});
        return true;
      case 'detail':
        this.screen = 'gallery';
        return true;
      case 'consent':
        this.screen = 'welcome';
        return true;
      default:
        return false;
    }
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

  private topInset(): number {
    return this.getUIContext().px2vp(this.topPx);
  }

  private bottomInset(): number {
    return this.getUIContext().px2vp(this.bottomPx);
  }

  private openLegal(page: string): void {
    this.navStack.pushPathByName(page, null);
  }

  private async checkConsent(): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_consent');
      const version = await prefs.get('accepted_version', '');
      this.consentSaved = version === CONSENT_VERSION;
      this.updateLoginAgreement();
      if (!this.consentSaved) { this.screen = 'welcome'; return; }
      if (shouldShowSplash(this.consentSaved, splashAdId(DEBUG))) { this.screen = 'splash'; return; }
      await this.enterAfterSplash();
    } catch (_) { this.screen = 'welcome'; }
  }

  // Continue the launch flow once the splash ad is done: silent sign-in, or the welcome page.
  private async enterAfterSplash(): Promise<void> {
    try {
      const session = await preferences.getPreferences(this.context(), 'space_odyssey_session');
      const signedOut = await session.get('signed_out', true);
      if (signedOut === true) this.screen = 'welcome';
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
        await session.flush();
      }
      if (epoch !== this.authEpoch) return;
      this.accountKey = openID;
      this.completedIds = completedIds;
      this.completed = completedIds.includes(this.activeLevelId);
      this.info = '';
      this.screen = 'gallery';
      await this.showCachedProfile(openID);
      this.refreshAccountProfile(interactive);
    } catch (error) {
      const code = (error as BusinessError)?.code || 0;
      console.error('Huawei sign-in failed, stage=' + stage + ', code=' + code);
      if (epoch === this.authEpoch) {
        this.screen = interactive ? 'consent' : 'welcome';
        const hint = silentLoginHint(code);
        this.info = hint || (interactive ? `${stage}失败，请重试${DEBUG && code ? `（${code}）` : ''}` : '');
      }
    } finally {
      if (epoch === this.authEpoch) this.authBusy = false;
    }
  }

  // Show the last known nickname and avatar at once so the account card is filled offline
  // and before the Huawei ID profile request returns.
  private async showCachedProfile(openID: string): Promise<void> {
    const epoch = this.authEpoch;
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_profile');
      const keys = profileKeys(openID);
      const cached = normalizeProfile(String(await prefs.get(keys.nickname, '')),
        String(await prefs.get(keys.avatar, '')));
      if (epoch !== this.authEpoch || openID !== this.accountKey) return;
      this.accountNickname = cached.nickname;
      this.accountAvatar = cached.avatar;
    } catch (_) { console.warn('Cached account profile unavailable'); }
  }

  private async saveCachedProfile(openID: string, profile: AccountProfile): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_profile');
      const keys = profileKeys(openID);
      await prefs.put(keys.nickname, profile.nickname);
      await prefs.put(keys.avatar, profile.avatar);
      await prefs.flush();
    } catch (_) { console.warn('Account profile cache write failed'); }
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
      const profile = normalizeProfile(data.nickName, data.avatarUri);
      this.accountNickname = profile.nickname;
      this.accountAvatar = profile.avatar;
      await this.saveCachedProfile(account, profile);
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

  private async clearCachedProfile(openID: string): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(this.context(), 'space_odyssey_profile');
      const keys = profileKeys(openID);
      await prefs.delete(keys.nickname);
      await prefs.delete(keys.avatar);
      await prefs.flush();
    } catch (_) { console.warn('Account profile cache clear failed'); }
  }

  private async signOut(): Promise<void> {
    const leaving = this.accountKey;
    try {
      const session = await preferences.getPreferences(this.context(), 'space_odyssey_session');
      await session.put('signed_out', true);
      await session.flush();
      this.authEpoch++;
      this.authBusy = false;
      this.accountKey = '';
      if (leaving) await this.clearCachedProfile(leaving);
      this.accountNickname = '';
      this.accountAvatar = '';
      this.profileBusy = false;
      this.profileMessage = '';
      this.completed = false;
      this.completedIds = [];
      this.gameAudio?.release().catch(() => console.warn('Game audio release failed'));
      this.gameAudio = null;
      this.navStack.clear();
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
    this.fitPuzzleZoom();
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

  // No manual zoom: the view always shows the artifact as large as the screen allows
  // while every shard stays on screen, whatever the rotation.
  private fitPuzzleZoom(): void {
    this.scaleValue = fitZoom(this.puzzleWidth / this.puzzleHeight);
    this.updatePuzzleZoom();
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
    const lift = this.solvedLiftValue();
    const apply = (progress: number): void => {
      this.solvedProgress = progress;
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

  private solvedLiftValue(): number {
    return solvedLift(this.scaleValue, this.currentLevel().stage.anchorY);
  }

  private solvedPlatform(): ScreenRect {
    return solvedPlatformRect({ x: 0, y: 0, width: this.puzzleWidth, height: this.puzzleHeight },
      this.currentLevel().stage, this.solvedLiftValue(), this.scaleValue);
  }

  private leaveSolved(): void {
    if (!this.solved || this.solvedProgress < 1 || this.screen !== 'puzzle') return;
    const first = this.firstCompletion;
    const animate = first && !this.reducedMotion;
    this.collectSource = animate ? solvedImageRect(
      { x: this.puzzleOrigin.x, y: this.puzzleOrigin.y, width: this.puzzleWidth, height: this.puzzleHeight },
      this.currentLevel().plane, this.solvedLiftValue(), this.scaleValue) : null;
    this.destroyPuzzleScene();
    if (first) {
      this.galleryTargetId = this.activeLevelId;
      this.collecting = animate;
      if (this.collecting) {
        this.collectCardScale = 1;
        this.collectCardOpacity = .35;
        this.collectFade = 0;
        const epoch = ++this.collectEpoch;
        setTimeout(() => {
          if (epoch === this.collectEpoch && this.collectTimer < 0) this.stopCollect();
        }, 2500);
      }
    }
    this.screen = successExitRoute(first);
  }

  private stopCollect(): void {
    this.collectEpoch++;
    this.collecting = false;
    this.collectRevealed = false;
    this.collectFade = 1;
    this.collectCardScale = 1;
    this.collectCardOpacity = 1;
    this.collectCanvasReady = false;
    this.collectPositioned = false;
    this.collectStarting = false;
    this.collectCanvasOrigin = null;
    this.collectCardRect = null;
    this.collectSource = null;
    if (this.collectTimer >= 0) clearInterval(this.collectTimer);
    this.collectTimer = -1;
    this.collectTexture?.close();
    this.collectTexture = null;
  }

  // The result page picture is drawn at once, exactly where the solved artifact was,
  // so there is no gap between leaving the puzzle and the animation. The break-up
  // starts as soon as the gallery has scrolled the card into place.
  private startCollectCanvas(): void {
    if (!this.collecting || !this.collectCanvasReady || !this.collectCanvasOrigin || !this.collectSource) return;
    try {
      if (!this.collectTexture) this.collectTexture = new ImageBitmap(levelImage(this.activeLevelId));
      // A canvas resize clears its bitmap, so redraw the held picture until the timer takes over.
      if (this.collectTimer < 0 && !this.collectStarting) this.drawCollect(0);
    } catch (_) {
      this.stopCollect();
      return;
    }
    if (this.collectTimer >= 0 || this.collectStarting || !this.collectPositioned || !this.collectCardRect) return;
    this.collectStarting = true;
    this.collectShards = puzzleTriangles(this.currentLevel().grid);
    this.collectStarted = Date.now();
    this.gameAudio?.playEffect('collect_whoosh');
    this.collectTimer = setInterval(() => {
      const elapsed = Date.now() - this.collectStarted;
      if (elapsed >= COLLECT_DURATION_MS || !this.collectCardRect) {
        this.stopCollect();
        return;
      }
      this.collectFade = elapsed < 360 ? easeOutCubic(elapsed / 360) : 1;
      if (elapsed >= COLLECT_LANDING_MS) {
        this.collectRevealed = true;
        const k = (elapsed - COLLECT_LANDING_MS) / (COLLECT_DURATION_MS - COLLECT_LANDING_MS);
        this.collectCardOpacity = .35 + .65 * easeOutCubic(k * 2);
        this.collectCardScale = 1 + .05 * Math.sin(Math.PI * Math.min(1, k));
      }
      try {
        this.drawCollect(elapsed);
      } catch (_) {
        this.stopCollect();
      }
    }, 16);
  }

  private toCanvas(rect: ScreenRect): ScreenRect {
    const origin: CollectTarget = this.collectCanvasOrigin ?? { x: 0, y: 0 };
    return { x: rect.x - origin.x, y: rect.y - origin.y, width: rect.width, height: rect.height };
  }

  private drawCollect(elapsed: number): void {
    const texture = this.collectTexture;
    if (!texture || !this.collectSource || texture.width <= 0 || texture.height <= 0) return;
    const ctx = this.collectContext;
    const t = elapsed / COLLECT_DURATION_MS;
    const source = this.toCanvas(this.collectSource);
    const card = this.collectCardRect ? this.toCanvas(this.collectCardRect) : source;
    ctx.clearRect(0, 0, this.collectWidth, this.collectHeight);
    if (t < COLLECT_HOLD) {
      ctx.drawImage(texture, source.x, source.y, source.width, source.height);
    } else if (t < COLLECT_LAND) {
      for (let index = 0; index < this.collectShards.length; index++) {
        this.drawCollectShard(texture, this.collectShards[index], index, t, source, card);
      }
    } else {
      // The shards are home. Keep the picture over the card for a few frames, until the
      // real card picture underneath is on screen, then only the light remains.
      if (t < COLLECT_LAND + .07) {
        const bounce = this.collectCardScale;
        const cx = card.x + card.width / 2;
        const cy = card.y + card.height / 2;
        ctx.drawImage(texture, cx - card.width * bounce / 2, cy - card.height * bounce / 2,
          card.width * bounce, card.height * bounce);
      }
      this.drawCollectLight((t - COLLECT_LAND) / (1 - COLLECT_LAND), card);
    }
  }

  private drawCollectShard(texture: ImageBitmap, triangle: number[], index: number, t: number,
    source: ScreenRect, card: ScreenRect): void {
    const pose = shardPose(t, index, triangle, source, card);
    const centroid = shardCentroid(triangle);
    const ctx = this.collectContext;
    ctx.save();
    try {
      ctx.translate(pose.x, pose.y);
      ctx.rotate(pose.angle);
      ctx.scale(pose.scale * pose.squeeze, pose.scale);
      ctx.beginPath();
      ctx.moveTo((triangle[0] - centroid[0]) * source.width, (triangle[1] - centroid[1]) * source.height);
      ctx.lineTo((triangle[2] - centroid[0]) * source.width, (triangle[3] - centroid[1]) * source.height);
      ctx.lineTo((triangle[4] - centroid[0]) * source.width, (triangle[5] - centroid[1]) * source.height);
      ctx.closePath();
      ctx.save();
      try {
        ctx.clip();
        ctx.drawImage(texture, -centroid[0] * source.width, -centroid[1] * source.height,
          source.width, source.height);
        // A shard turned away from the viewer is darker, which reads as depth.
        ctx.fillStyle = '#050A1E';
        ctx.globalAlpha = (1 - pose.squeeze) * .5;
        ctx.fill();
      } finally {
        ctx.restore();
      }
      ctx.globalAlpha = .3;
      ctx.strokeStyle = '#FFF4D8';
      ctx.lineWidth = .8 / pose.scale;
      ctx.stroke();
    } finally {
      ctx.restore();
    }
  }

  // A soft ring of light spreads from the card when the picture is whole again.
  private drawCollectLight(progress: number, card: ScreenRect): void {
    const ctx = this.collectContext;
    const ease = easeOutCubic(progress);
    ctx.save();
    try {
      ctx.globalAlpha = Math.max(0, 1 - progress) * .7;
      ctx.strokeStyle = '#FDE68A';
      ctx.lineWidth = 2.5 * (1 - progress * .7);
      ctx.beginPath();
      ctx.arc(card.x + card.width / 2, card.y + card.height / 2, card.width * (.55 + ease * .55), 0, Math.PI * 2);
      ctx.stroke();
    } finally {
      ctx.restore();
    }
  }

  private recordCollectCard(id: string, area: Area): void {
    if (!this.collecting || this.collectRevealed || id !== this.activeLevelId) return;
    const plane = this.currentLevel().plane;
    this.collectCardRect = containRect({
      x: Number(area.globalPosition.x), y: Number(area.globalPosition.y),
      width: Number(area.width), height: Number(area.height)
    }, plane.width / plane.height);
    this.startCollectCanvas();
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
        this.current = multiply(axisAngle(0,0,1,screenRollDelta(angle,this.pinchAngle)),this.current);
        this.applyPuzzleView();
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
  private legalBody(terms: boolean) {
    Scroll() {
      Text(terms ? USER_TERMS : PRIVACY_POLICY)
        .fontSize(15).fontColor(MUTED).lineHeight(24).width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset() + 16 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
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
            .accessibilityText('设置').onClick(() => { if (!this.collecting) this.navStack.pushPathByName('settings', null); })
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
                if (this.completedIds.includes(level.id)) {
                  // While the shards fly in, the picture slot is laid out but invisible, so its
                  // real position is known and the card picture appears exactly where they land.
                  Image(levelImage(level.id)).width('86%').height('72%').objectFit(ImageFit.Contain)
                    .opacity(this.collecting && !this.collectRevealed && level.id === this.activeLevelId ? 0 : 1)
                    .onAreaChange((_, area) => this.recordCollectCard(level.id, area))
                  Text(level.title).width('88%').fontSize(14).fontColor(TEXT).fontWeight(FontWeight.Medium)
                    .opacity(this.collecting && !this.collectRevealed && level.id === this.activeLevelId ? 0 : 1)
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
            }
          }, (level: LevelSpec) => level.id)
        }.columnsTemplate('1fr 1fr').columnsGap(12).rowsGap(12).width('100%').layoutWeight(1)
          // Cards scroll beneath the navigation indicator; the end padding keeps the last row reachable.
          .padding({ bottom: this.bottomInset() + 16 })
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
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 16 }).opacity(this.collecting ? this.collectFade : 1)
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
          Image($r('app.media.platform_success')).width(this.solvedPlatform().width)
            .height(this.solvedPlatform().height).objectFit(ImageFit.Contain).opacity(this.solvedProgress)
            .position({ x: this.solvedPlatform().x, y: this.solvedPlatform().y })
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          Image($r('app.media.success_glow')).width(this.puzzleWidth * .82).aspectRatio(1)
            .objectFit(ImageFit.Contain).opacity(this.solvedProgress * .85)
            .position({ x: this.puzzleWidth * .09,
              y: this.puzzleHeight / 2 - this.solvedLiftValue() * this.solvedProgress *
                this.scaleValue * this.puzzleHeight / (2 * VIEW_HALF_HEIGHT) - this.puzzleWidth * .41 })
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
          if (!this.solved) this.fitPuzzleZoom();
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
          this.current = this.initial;
          this.applyPuzzleView();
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
      Column({ space: 8 }) {
        Text(this.currentLevel().title).fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT)
          .width('100%').textAlign(TextAlign.Center)
        Text(this.currentLevel().description).fontSize(15).fontColor(MUTED).lineHeight(22)
          .width('100%').maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('86%').padding(14).backgroundColor('#1A2852').borderRadius(12)
        .border({ width: 1, color: '#52679A' })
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
  private settingsBody() {
    Scroll() {
    Column({ space: 16 }) {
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
        .borderRadius(12).onClick(() => this.navStack.pushPathByName('about', null))
      Text(this.info).fontSize(12).fontColor(GOLD)
      Button('退出登录').onClick(() => this.signOut())
    }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset() + 16 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  @Builder
  private aboutBody() {
    Column({ space: 16 }) {
      Image($r('app.media.foreground')).width(96).height(96).objectFit(ImageFit.Contain)
      Text('空间迷踪').fontSize(28).fontColor(TEXT).fontWeight(FontWeight.Bold)
      Text('版本 0.1.0').fontSize(14).fontColor(MUTED)
      Text('邮箱：mengyuefeitian@live.cn').fontSize(14).fontColor(MUTED)
      Text('客服微信：xiaoanhome925').fontSize(14).fontColor(MUTED)
      Text('隐私政策').fontSize(14).fontColor(BLUE).onClick(() => this.openLegal('privacy'))
      Text('用户协议').fontSize(14).fontColor(BLUE).onClick(() => this.openLegal('terms'))
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }

  // Secondary pages are NavDestinations: the system draws the round back button with the
  // immersive light material and handles the back gesture one level at a time.
  @Builder
  private destinations(name: string) {
    NavDestination() {
      if (name === 'settings') { this.settingsBody() }
      else if (name === 'about') { this.aboutBody() }
      else { this.legalBody(name === 'terms') }
    }
    .title(name === 'settings' ? '设置' : name === 'about' ? '关于空间迷踪' : name === 'terms' ? '用户协议' : '隐私政策',
      { backgroundColor: Color.Transparent })
    .backgroundImage($r('app.media.ui_space'), ImageRepeat.NoRepeat)
    .backgroundImageSize(ImageSize.Cover)
  }

  build() {
    Navigation(this.navStack) {
      Stack() {
        Image(this.screen === 'loading' || this.screen === 'splash' ? $r('app.media.background') : $r('app.media.ui_space'))
          .width('100%').height('100%').objectFit(ImageFit.Cover)
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        Column() {
          this.pageContent()
        }.width('100%').height('100%')
          .padding({
            top: this.screen === 'splash' ? 0 : this.topInset(),
            bottom: this.screen === 'splash' || this.screen === 'gallery' ? 0 : this.bottomInset()
          })
      }.width('100%').height('100%')
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.destinations)
    .width('100%').height('100%')
  }

  @Builder
  private pageContent() {
    if (this.screen === 'loading') {
      Column({space: 16}) {
        Text('空间迷踪').fontSize(36).fontWeight(FontWeight.Bold).fontColor(TEXT)
        Image($r('app.media.foreground')).width('78%').aspectRatio(1).objectFit(ImageFit.Contain)
        Text('转动空间，发现隐藏的美').fontSize(14).fontColor(TEXT)
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.screen === 'splash') {
      SplashAd({ adId: splashAdId(DEBUG), onFinish: () => {
        if (this.screen === 'splash') this.enterAfterSplash().catch(() => { this.screen = 'welcome'; });
      } })
    } else if (this.screen === 'consent') { this.consentView() }
    else if (this.screen === 'welcome') { this.welcomeView() }
    else if (this.screen === 'puzzle') { this.puzzleView() }
    else if (this.screen === 'detail') { this.detailView() }
    else { this.galleryView() }
  }
}
