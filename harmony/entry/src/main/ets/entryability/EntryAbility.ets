import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then(async (mainWindow: window.Window) => {
      // Immersive layout: content may extend under the status bar and navigation indicator.
      // Without it expandSafeArea has no system area to grow into.
      await mainWindow.setWindowLayoutFullScreen(true);
      await mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: '#F0F4FF',
        navigationBarContentColor: '#F0F4FF'
      });
    }).catch(() => console.warn('Unable to apply immersive window settings'));
    windowStage.loadContent('pages/Index');
  }
}
