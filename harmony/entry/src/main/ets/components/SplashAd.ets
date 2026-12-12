import { abilityAccessCtrl, common, PermissionRequestResult } from '@kit.AbilityKit';
import { AdComponent, advertising, identifier } from '@kit.AdsKit';
import { SPLASH_AD_TYPE, SPLASH_TIMEOUT_MS } from '../core/AdPolicy';

const TEXT: string = '#F0F4FF';
const FOOTER_HEIGHT: string = '13%';
const HALF_SCREEN_AD_HEIGHT: string = '87%';

// Splash ad shown over the launch slogan. `onFinish` runs exactly once: when the ad closes,
// fails, or does not arrive in time, so the app always continues into its normal flow.
@Component
export struct SplashAd {
  adId: string = '';
  onFinish: () => void = () => {};
  @State ad: advertising.Advertisement | undefined = undefined;
  private finished: boolean = false;
  private timeoutHandle: number = -1;

  aboutToAppear(): void {
    this.loadAd().catch(() => this.finish());
  }

  aboutToDisappear(): void {
    this.finished = true;
    this.clearTimeout();
  }

  private clearTimeout(): void {
    if (this.timeoutHandle >= 0) clearTimeout(this.timeoutHandle);
    this.timeoutHandle = -1;
  }

  private finish(): void {
    if (this.finished) return;
    this.finished = true;
    this.clearTimeout();
    this.onFinish();
  }

  private async loadAd(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const params: advertising.AdRequestParams = {
      adId: this.adId,
      adType: SPLASH_AD_TYPE,
      adCount: 1,
      orientation: 1,
      oaid: await requestOaid(context)
    };
    if (this.finished) return;
    const listener: advertising.AdLoadListener = {
      onAdLoadFailure: (code: number, message: string) => {
        console.warn(`Splash ad load failed, code=${code}, message=${message}`);
        this.finish();
      },
      onAdLoadSuccess: (ads: Array<advertising.Advertisement>) => {
        if (this.finished) return;
        this.clearTimeout();
        if (ads.length === 0) { this.finish(); return; }
        this.ad = ads[0];
      }
    };
    this.timeoutHandle = setTimeout(() => {
      this.timeoutHandle = -1;
      console.warn('Splash ad load timed out');
      this.finish();
    }, SPLASH_TIMEOUT_MS);
    try {
      new advertising.AdLoader(context).loadAd(params, {}, listener);
    } catch (_) {
      console.warn('Splash ad request failed');
      this.finish();
    }
  }

  build() {
    Column() {
      if (this.ad) {
        AdComponent({
          ads: [this.ad],
          displayOptions: { mute: true },
          interactionListener: {
            onStatusChanged: (status: string) => {
              if (status === 'onAdClose' || status === 'onAdFail') this.finish();
            }
          }
        })
          .width('100%')
          .height(this.ad.isFullScreen ? '100%' : HALF_SCREEN_AD_HEIGHT)
          .transition(TransitionEffect.OPACITY.animation({ duration: 400 }))
      }
      if (!this.ad?.isFullScreen) {
        // Half-screen ads leave the bottom strip to the app's own icon and name.
        Column({ space: 6 }) {
          Image($r('app.media.foreground')).width(40).height(40).objectFit(ImageFit.Contain)
          Text($r('app.string.app_name')).fontSize(16).fontColor(TEXT)
        }
        .width('100%').height(FOOTER_HEIGHT).justifyContent(FlexAlign.Center)
      }
    }.width('100%').height('100%')
    // Immersive: the ad reaches under the status bar and the navigation indicator.
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

// Ask for the cross-app ad identifier; ads still load without it when the player declines.
async function requestOaid(context: common.UIAbilityContext): Promise<string | undefined> {
  try {
    const manager = abilityAccessCtrl.createAtManager();
    const result: PermissionRequestResult =
      await manager.requestPermissionsFromUser(context, ['ohos.permission.APP_TRACKING_CONSENT']);
    if (result.authResults[0] !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) return undefined;
    return await identifier.getOAID();
  } catch (_) {
    console.warn('OAID unavailable');
    return undefined;
  }
}
