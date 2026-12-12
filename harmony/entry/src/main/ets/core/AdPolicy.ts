// Master switch for ads. Off until Huawei grants an ad slot. To turn ads on: set this to true,
// restore the tracking permission in module.json5, fill RELEASE_SPLASH_AD_ID, and put the ad
// clauses back into the privacy policy and user terms. tests/ad-policy.test.mjs checks they agree.
export const ADS_ENABLED: boolean = false;
// Ads Kit splash ad type.
export const SPLASH_AD_TYPE: number = 1;
// Give up on the ad and enter the app when none arrives within this time.
export const SPLASH_TIMEOUT_MS: number = 3000;
// Huawei test slot for half-screen image splash ads; debugging only, never for monetization.
export const TEST_SPLASH_AD_ID: string = 'g3tl51sqih';
// Fill in the production slot created on the Huawei ads publisher platform before release.
const RELEASE_SPLASH_AD_ID: string = '';

export function splashAdId(debug: boolean, enabled: boolean = ADS_ENABLED): string {
  if (!enabled) return '';
  return debug ? TEST_SPLASH_AD_ID : RELEASE_SPLASH_AD_ID;
}

// Ads are requested only after the player accepted the privacy agreement, and only with a slot id.
export function shouldShowSplash(consentSaved: boolean, adId: string): boolean {
  return consentSaved && adId.length > 0;
}
