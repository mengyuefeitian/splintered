# 空间迷踪 HarmonyOS 原生工程

调试证书从申请到验签的完整顺序，以及本次第一份 Profile 选错证书后的返工记录，见 [调试签名证书配置流程](docs/调试签名证书配置流程.md)。

在 DevEco Studio 中打开本目录。包名 `com.splintered.xiaoan`。本应用 APP ID 与“OAuth 2.0客户端ID（凭据）”的 Client ID 均为 `6917623484716882458`，`module.json5` 的 `client_id` 已填此值；另一个“客户端ID”`2097474440022495040` 不用于当前 Account Kit 登录。调试签名现使用 `splintered.p12`、`splintered.cer` 和 `splintered2Debug.p7b`。2026-12-04 构建的 `entry-default-signed.hap` 已通过 `verify-app`，其内嵌 Profile 的包名和 APP ID 均正确。华为账号登录仍须在已登记的真机上验证；`entry-default-unsigned.hap` 不能部署到真机。

当前提供 58 个关卡，覆盖古代钱币、古代兵器、恐龙、秦代文物和洛阳博物馆系列。关卡来源和固定编号见 [LEVEL_MANIFEST.json](../design/SpaceOdyssey/LEVEL_MANIFEST.json)。关卡沿用第 004 关的三角切分与双轴深度分布，默认使用 5×5 网格，部分细长或较小的藏品使用更密的切分，正面拼合时可任意绕画面中心转动。执行 `python3 tools/build_level_catalog.py` 可按清单重新生成全部解谜模型和代码映射，以及 007–058 的缩略图。新增关卡按固定编号继续追加。

素材来自单视角图片。原生 GLB 使用已有三角网格和深度散布流程，详情和成功页根据有效轮廓以及已标注的脚点调整展台构图。正式发布前需核验素材使用权和文案。

应用使用官方 Account Kit 和按账号保存的收藏进度。旧本机访客入口已移除。首次完成在实际收藏馆卡片播放归藏动画。装饰背景覆盖系统安全区，按钮和触摸区域保留系统避让。

在有正常 DevEco 缓存权限的终端执行：

```sh
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk \
  /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  assembleHap --mode module -p product=default --no-daemon
```

纯逻辑与资源结构检查：

```sh
node ../tests/native-math.test.mjs
node ../tests/session-policy.test.mjs
node ../tests/level-catalog.test.mjs
node ../tests/collect-motion.test.mjs
node ../tests/audio-policy.test.mjs
node ../tests/auth-policy.test.mjs
node ../tests/solved-layout.test.mjs
node ../tests/visual-stage.test.mjs
python3 ../tests/fragment-layout.test.py
python3 ../tests/signing_profile.test.py
python3 ../tests/glb.test.py
```

## 藏品摆台

藏品详情使用原图纹理的固定角度展示，并根据藏品轮廓和接地点居中于台面。解谜成功后不再切换页面：碎片场景原地换成同一张平面成品图，脚点落在金色摆台上，并在下方显示藏品简介。转台资源及生成脚本已移除。
