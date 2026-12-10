import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then((mainWindow: window.Window) => mainWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: '#F0F4FF',
      navigationBarContentColor: '#F0F4FF'
    })).catch(() => console.warn('Unable to apply system bar colors'));
    windowStage.loadContent('pages/Index');
  }
}
