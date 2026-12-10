import { EnvironmentBackgroundType, Node, Scene } from '@kit.ArkGraphics3D';
import { axisAngle } from '../core/PuzzleMath';
import { turntableYaw } from '../core/TurntableMotion';

@Component
export struct TurntableStage {
  @Prop model: Resource = $rawfile('exhibit_001.glb');
  @State private scene: Scene | null = null;
  @State private failed: boolean = false;
  private pivot: Node | null = null;
  private generation: number = 0;
  @State private yaw: number = 0;
  private dragStart: number = 0;
  @State private zoom: number = 1;
  private pinchStart: number = 1;
  private viewWidth: number = 1;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.generation++;
    const scene = this.scene;
    this.scene = null;
    this.pivot = null;
    scene?.destroy();
  }

  private async load(): Promise<void> {
    const generation = ++this.generation;
    this.failed = false;
    let scene: Scene | null = null;
    try {
      scene = await Scene.load(this.model);
      if (generation !== this.generation) return;
      const pivot = scene.getNodeByPath('rootNode_/exhibit_turntable') ||
        scene.root?.getNodeByPath('exhibit_turntable') ||
        scene.root?.children.get(0)?.getNodeByPath('exhibit_turntable');
      if (!pivot) throw new Error('Missing exhibit turntable');
      const factory = scene.getResourceFactory();
      const camera = await factory.createCamera({ name: 'TurntableCamera' });
      if (generation !== this.generation) return;
      const environment = await factory.createEnvironment({ name: 'TurntableEnvironment' });
      if (generation !== this.generation) return;
      environment.backgroundType = EnvironmentBackgroundType.BACKGROUND_NONE;
      scene.environment = environment;
      const elevation = .06;
      const distance = 5.6;
      camera.position = { x: 0, y: .56 + Math.sin(elevation) * distance, z: Math.cos(elevation) * distance };
      camera.rotation = axisAngle(1, 0, 0, -elevation);
      camera.fov = .59;
      camera.clearColor = { r: 0, g: 0, b: 0, a: 0 };
      camera.enabled = true;
      this.pivot = pivot;
      this.scene = scene;
      scene = null;
    } catch (_) {
      if (generation === this.generation) this.failed = true;
    } finally {
      scene?.destroy();
    }
  }

  private updateYaw(offset: number): void {
    const pivot = this.pivot;
    if (!pivot) return;
    this.yaw = turntableYaw(this.dragStart, offset, this.viewWidth);
    pivot.rotation = axisAngle(0, 1, 0, this.yaw);
  }

  private resize(scale: number): void {
    if (!this.pivot) return;
    this.zoom = Math.max(.8, Math.min(1.10, this.pinchStart * scale));
    this.pivot.scale = { x: this.zoom, y: this.zoom, z: this.zoom };
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack() {
        Image($r('app.media.platform')).width('100%').height('100%')
          .objectFit(ImageFit.Contain).accessibilityLevel('no')
        if (this.scene) {
          Image($r('app.media.platform_halo')).width('28%').aspectRatio(2)
            .objectFit(ImageFit.Contain)
            .position({ x: `${36 + Math.sin(this.yaw) * 35}%`,
              y: `${56 + Math.cos(this.yaw) * 13}%` })
            .opacity(.18 + Math.max(0, Math.cos(this.yaw)) * .20)
            .accessibilityLevel('no')
        }
      }.width('90%').aspectRatio(2).position({ x: '5%', y: '43.5%' })
        .scale({ x: this.zoom, y: this.zoom, centerX: '50%', centerY: '50%' })
      if (this.scene) {
        Component3D({ scene: this.scene, modelType: ModelType.TEXTURE })
          .width('100%').height('100%').backgroundColor(Color.Transparent)
      } else if (this.failed) {
        Button('重试加载藏品').align(Alignment.Center).onClick(() => this.load())
      } else {
        LoadingProgress().width(36).height(36).offset({ y: '-47%' })
      }
    }.width('100%').aspectRatio(1)
      .onAreaChange((_, area) => this.viewWidth = Math.max(1, Number(area.width)))
      .priorityGesture(
        GestureGroup(GestureMode.Parallel,
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent) => {
              this.dragStart = this.yaw;
              this.updateYaw(event.offsetX);
            })
            .onActionUpdate((event: GestureEvent) => this.updateYaw(event.offsetX)),
          PinchGesture({ fingers: 2 })
            .onActionStart(() => this.pinchStart = this.zoom)
            .onActionUpdate((event: GestureEvent) => this.resize(event.scale))
        )
      )
      .accessibilityText('藏品与展台，可横向拖动旋转，双指缩放')
  }
}
