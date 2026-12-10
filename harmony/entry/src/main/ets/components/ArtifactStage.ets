import { Camera, EnvironmentBackgroundType, Node, Scene } from '@kit.ArkGraphics3D';
import { StagePlacement } from '../core/LevelCatalog';
import { frameArtifact, STAGE_CAMERA_DISTANCE, STAGE_CAMERA_FOV } from '../core/StageFraming';

@Component
export struct ArtifactStage {
  @Prop success: boolean = false;
  @Prop model: Resource = $rawfile('level_001.glb');
  @Prop placement: StagePlacement = { width: 2, height: 2, anchorX: 0, anchorY: -1, depthSpan: 0 };
  @State private scene: Scene | null = null;
  @State private failed: boolean = false;
  private generation: number = 0;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.generation++;
    const scene = this.scene;
    this.scene = null;
    scene?.destroy();
  }

  private async load(): Promise<void> {
    const generation = ++this.generation;
    this.failed = false;
    let scene: Scene | null = null;
    try {
      scene = await Scene.load(this.model);
      if (generation !== this.generation) return;
      const root = (scene.getNodeByPath('rootNode_/puzzle_root') ||
        scene.root?.getNodeByPath('puzzle_root') ||
        scene.root?.children.get(0)?.getNodeByPath('puzzle_root')) as Node | null;
      const originalCamera = (scene.getNodeByPath('rootNode_/Camera') ||
        scene.root?.getNodeByPath('Camera') ||
        scene.root?.children.get(0)?.getNodeByPath('Camera')) as Camera | null;
      if (!root) throw new Error('Missing artifact model');
      const shards = root.getNodeByPath('puzzle_shards');
      if (shards) shards.visible = false;
      const factory = scene.getResourceFactory();
      const camera = await factory.createCamera({ name: 'ArtifactCamera' });
      if (generation !== this.generation) return;
      const environment = await factory.createEnvironment({ name: 'ArtifactEnvironment' });
      if (generation !== this.generation) return;

      environment.backgroundType = EnvironmentBackgroundType.BACKGROUND_NONE;
      scene.environment = environment;
      if (originalCamera) originalCamera.enabled = false;
      const frame = frameArtifact(this.placement, this.success);
      root.scale = { x: frame.size, y: frame.size, z: .001 };
      camera.position = { x: frame.cameraX, y: frame.cameraY, z: STAGE_CAMERA_DISTANCE };
      camera.fov = STAGE_CAMERA_FOV;
      camera.clearColor = { r: 0, g: 0, b: 0, a: 0 };
      camera.enabled = true;
      this.scene = scene;
      scene = null;
    } catch (_) {
      if (generation === this.generation) this.failed = true;
    } finally {
      scene?.destroy();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.success) {
        Image($r('app.media.success_glow')).width('100%').aspectRatio(1)
          .objectFit(ImageFit.Contain).align(Alignment.Center).offset({ y: -28 })
          .accessibilityLevel('no')
      }
      Image(this.success ? $r('app.media.platform_success') : $r('app.media.platform'))
        .width('100%').aspectRatio(2).objectFit(ImageFit.Contain)
        .accessibilityLevel('no')
      if (this.scene) {
        Component3D({ scene: this.scene, modelType: ModelType.TEXTURE })
          .width('82%').height('74%').position({ x: '9%', y: this.success ? '8%' : '4%' })
          .backgroundColor(Color.Transparent)
      } else if (this.failed) {
        Button('重试加载藏品').offset({ y: '-44%' }).onClick(() => this.load())
      } else {
        LoadingProgress().width(36).height(36).offset({ y: '-46%' })
      }
    }.width('90%').aspectRatio(1)
  }
}
