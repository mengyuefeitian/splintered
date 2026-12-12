import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';

const entry = new URL('../harmony/entry/src/main/', import.meta.url);
const page = readFileSync(new URL('ets/pages/Index.ets', entry), 'utf8');
const stage = () => readFileSync(new URL('ets/components/ArtifactStage.ets', entry), 'utf8');

test('native stages use the supplied independent raster artwork', () => {
  assert.doesNotMatch(page, /drawArtifactStage|PuzzleSky|puzzle_sky/);
  assert.match(page, /ArtifactStage\(\{ model: levelModel\(this\.activeLevelId\), placement:/);
  assert.match(stage(), /ModelType\.TEXTURE/);
  for (const asset of ['platform', 'success_glow', 'success_title']) {
    const path = new URL(`resources/base/media/${asset}.png`, entry);
    assert.ok(readFileSync(path).length > 1024);
    assert.match(page + stage(), new RegExp(`app\\.media\\.${asset}['"]`));
  }
});

test('success is presented in the puzzle scene instead of loading a second one', () => {
  assert.doesNotMatch(page, /ArtifactStage\(\{[^}]*success: true/);
  assert.doesNotMatch(page, /this\.screen === 'success'/);
  const present = page.slice(page.indexOf('private async presentSolved()'), page.indexOf('private leaveSolved()'));
  assert.match(present, /display\.visible = true/);
  assert.match(present, /shards\.visible = false/);
  assert.match(present, /node\.position = \{ x: 0, y: lift \* progress, z: 0 \}/);
  assert.doesNotMatch(present, /Scene\.load|destroy\(/);
  // The 3D area must not change size when the result panel appears.
  const puzzle = page.slice(page.indexOf('private puzzleView()'), page.indexOf('private solvedPanel()'));
  assert.match(puzzle, /\.opacity\(1 - this\.solvedProgress\)\.enabled\(!this\.solved\)/);
  assert.match(puzzle, /if \(this\.solved\) \{\s*Image\(\$r\('app\.media\.success_title'\)\)/);
});

test('collection breaks the solved picture into its shards and rebuilds it inside the card', () => {
  assert.doesNotMatch(stage(), /app\.media\.success_ring/);
  assert.match(page, /this\.screen = successExitRoute\(first\)/);
  // Starts from the exact rectangle of the solved picture, ends in the card picture rectangle.
  assert.match(page, /this\.collectSource = animate \? solvedImageRect\(/);
  assert.match(page, /this\.collectCardRect = containRect\(/);
  assert.match(page, /shardPose\(t, index, triangle, source, card\)/);
  assert.match(page, /puzzleTriangles\(this\.currentLevel\(\)\.grid\)/);
  assert.match(page, /ctx\.clip\(\)/);
  assert.match(page, /ctx\.drawImage\(texture, -centroid\[0\] \* source\.width/);
  // The card picture is laid out (but hidden) during the flight so its real rectangle is known.
  assert.match(page, /\.onAreaChange\(\(_, area\) => this\.recordCollectCard\(level\.id, area\)\)/);
  assert.match(page, /if \(elapsed >= COLLECT_LANDING_MS\) \{\s*this\.collectRevealed = true/);
  assert.doesNotMatch(page, /design_collect_laurel|drawCollectImpact|drawCollectRing/);
});

test('leaving the solved picture is safe while it glides, when backgrounded, and on small screens', () => {
  // Taps are ignored until the reveal glide has finished, so the collect source rect is the final one.
  assert.match(page, /if \(!this\.solved \|\| this\.solvedProgress < 1 \|\| this\.screen !== 'puzzle'\) return;/);
  // Backgrounding releases the 3D scene and skips the collection animation.
  const hide = page.slice(page.indexOf('onPageHide(): void'), page.indexOf('aboutToDisappear'));
  assert.match(hide, /if \(this\.solved && this\.screen === 'puzzle'\) \{[\s\S]*this\.destroyPuzzleScene\(\);/);
  // The result panel is a plain column (a Scroll without a height collapses to nothing) and
  // always carries the artifact description; the gold platform is shown under the artifact.
  const panel = page.slice(page.indexOf('private solvedPanel()'), page.indexOf('private artifactMetadata()'));
  assert.doesNotMatch(panel, /Scroll\(/);
  assert.match(panel, /Text\(this\.currentLevel\(\)\.description\)/);
  assert.doesNotMatch(panel, /if \(this\.firstCompletion\) \{\s*Column/);
  const puzzleBody = page.slice(page.indexOf('private puzzleView()'), page.indexOf('private solvedPanel()'));
  assert.match(puzzleBody, /Image\(\$r\('app\.media\.platform_success'\)\)/);
  // The held picture is redrawn whenever the canvas initialises before the timer runs.
  assert.match(page, /if \(this\.collectTimer < 0 && !this\.collectStarting\) this\.drawCollect\(0\);/);
});

test('retired turntable, firework and guest code stays removed', () => {
  const root = new URL('../harmony/', import.meta.url);
  const gone = ['entry/src/main/ets/components/TurntableStage.ets', 'entry/src/main/ets/core/TurntableMotion.ts',
    'entry/src/main/ets/core/ExhibitAssets.ets', 'entry/src/main/ets/core/FireworkMath.ts',
    'tools/build_exhibit_turntables.py', 'tools/ring_pommel_model.py', 'tools/triceratops_model.py',
    'entry/src/main/resources/rawfile/exhibit_001.glb', 'entry/src/main/resources/rawfile/exhibit_058.glb'];
  for (const path of gone) assert.equal(existsSync(new URL(path, root)), false, path);
  assert.doesNotMatch(page, /guest_active|GUEST_ACCOUNT_KEY/);
  // The cached profile is only shown for the current sign-in and is erased on sign-out.
  assert.match(page, /if \(epoch !== this\.authEpoch \|\| openID !== this\.accountKey\) return;/);
  assert.match(page, /if \(leaving\) await this\.clearCachedProfile\(leaving\);/);
  const stage = readFileSync(new URL('entry/src/main/ets/components/ArtifactStage.ets', root), 'utf8');
  assert.doesNotMatch(stage, /success/, 'the artifact stage no longer has a success look');
});

test('the puzzle view fits its zoom automatically and offers no manual zoom', () => {
  assert.match(page, /this\.scaleValue = fitZoom\(this\.puzzleWidth \/ this\.puzzleHeight\)/);
  assert.doesNotMatch(page, /this\.scaleValue\s*\*\s*distance/);
  assert.doesNotMatch(page, /Math\.max\(\.7,\s*Math\.min\(1\.5/);
  const present = page.slice(page.indexOf('private async presentSolved()'), page.indexOf('private leaveSolved()'));
  assert.doesNotMatch(present, /scaleValue =/, 'the zoom is kept while the artifact is presented');
});

test('gallery follows the fixed catalog and shows collection progress', () => {
  assert.doesNotMatch(page, /TextInput\(|sortMode|visibleLevels/);
  assert.match(page, /ForEach\(LEVELS,/);
  assert.match(page, /Progress\(\{ value: this\.completedIds\.length, total: LEVELS\.length/);
});

test('gallery, controls, and collection use the reference artwork', () => {
  for (const asset of ['design_avatar', 'design_settings', 'design_card', 'design_card_completed',
    'design_reset_button']) {
    assert.ok(readFileSync(new URL(`resources/base/media/${asset}.png`, entry)).length > 0);
    assert.match(page, new RegExp(`app\\.media\\.${asset}['"]`));
  }
  assert.match(page, /Text\('华为账号'\)/);
});

test('startup and settings follow the confirmed design entry points', () => {
  assert.match(page, /screen === 'welcome'/);
  assert.match(page, /LoginWithHuaweiIDButton\(\{/);
  assert.doesNotMatch(page, /暂时以本机访客体验|private loginView/);
  assert.match(page, /ToggleType\.Switch/);
  assert.match(page, /关于空间迷踪/);
});

test('vibration is connected to the native controls', () => {
  assert.match(page, /Text\('振动反馈'\)/);
  assert.match(page, /vibrator\.startVibration/);
});

test('the window is immersive and every back control is the system navigation back button', () => {
  const ability = readFileSync(new URL('entryability/EntryAbility.ets', new URL('ets/', entry)), 'utf8');
  assert.match(ability, /setWindowLayoutFullScreen\(true\)/);
  assert.match(ability, /topInsetPx/);
  assert.match(page, /NavDestination\(\)/);
  assert.match(page, /\.onBackPressed\(/);
  const destination = page.slice(page.indexOf('private destinations('), page.indexOf('  build() {'));
  assert.match(destination, /\.padding\(\{ top: this\.topInset\(\) \}\)/, 'the title bar clears the status bar');
  assert.doesNotMatch(page, /app\.media\.design_back|app\.media\.design_exit_button/);
  assert.doesNotMatch(page, /Button\('返回/);
});

test('detail uses the fixed original-texture stage without rotation gestures', () => {
  const detail = page.slice(page.indexOf('private detailView()'), page.indexOf("Text('藏品简介')"));
  assert.match(detail, /ArtifactStage\(\{ model: levelModel\(this\.activeLevelId\), placement:/);
  assert.doesNotMatch(page, /TurntableStage|exhibitModel/);
  assert.doesNotMatch(stage(), /PanGesture|PinchGesture/);
  assert.match(stage(), /root\.scale = \{ x: frame\.size, y: frame\.size, z: \.001 \}/);
});
