import { ConfigurationConstant, UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  onCreate(): void {
    // The game is dark-themed: render system components (back button, title bar) for dark mode.
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (_) {
      console.warn('Unable to set the dark color mode');
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then(async (mainWindow: window.Window) => {
      // Immersive layout: content may extend under the status bar and navigation indicator.
      await mainWindow.setWindowLayoutFullScreen(true);
      await mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: '#F0F4FF',
        navigationBarContentColor: '#F0F4FF'
      });
      // Pages pad their own content by these heights (px) because nothing avoids the bars now.
      const publishInsets = (): void => {
        const system = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const indicator = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        AppStorage.setOrCreate('topInsetPx', system.topRect.top + system.topRect.height);
        AppStorage.setOrCreate('bottomInsetPx', Math.max(system.bottomRect.height, indicator.bottomRect.height));
      };
      publishInsets();
      mainWindow.on('avoidAreaChange', publishInsets);
    }).catch(() => console.warn('Unable to apply immersive window settings'));
    windowStage.loadContent('pages/Index');
  }
}
