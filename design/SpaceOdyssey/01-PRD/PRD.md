> V1.0 历史文件。现行业务规则见 [DESIGN_BASELINE.md](../DESIGN_BASELINE.md)。

# 产品需求文档 V1.0
## 定位与范围
空间迷踪 / Fragment Odyssey；HarmonyOS 原生休闲解谜。深空琉璃，所有关卡自由选择。首版不包含付费、排行榜、云同步、独立碎片拼接。示例六关不代表正式内容数量。
## 功能与业务规则
|ID|功能|规则与验收|
|---|---|---|
|F01|启动|检查协议版本及会话；有效则直达主页，否则进入对应步骤|
|F02|协议|默认不勾选；可分别阅读；拒绝不得登录或采集非必要数据；更新重新确认|
|F03|登录|仅官方 Account Kit 授权；取消、失败可重试；不得收集密码|
|F04|收藏馆|左上头像昵称，右上设置；双列正方形；未完成仅编号，不锁定；已完成图片及名称|
|F05|搜索排序|编号或已收藏名称搜索；默认编号升序，可降序或已完成优先；不泄露未完成名称|
|F06|关卡|未完成直接开始或继续；已完成进入详情；重玩不清除收藏|
|F07|旋转|单指整体旋转，双指缩放/滚转；禁止单独拖动碎片；重置回初始姿态，提示可选|
|F08|判定|目标四元数与当前四元数角距 2acos(abs(dot))；连续 400ms 小于等于关卡阈值才成功；吸附到目标姿态|
|F09|归藏|首次成功先事务提交，再返回列表定位目标卡片并播放 2.6s 螺旋动画；重复成功不播放；中断恢复已收藏状态|
|F10|详情|完整物品、名称、简介、重新解谜、返回；支持缩放和欣赏|
|F11|设置|音乐、音效独立开关及音量；随机循环原创或授权氛围音乐；后台暂停；减少动态效果；协议、退出登录|
|F12|恢复|退出关卡保存姿态；异常重启恢复；按账号隔离进度；退出登录不删除收藏|
## 数据模型
Level{id, title, description, modelUri, thumbnailUri, targetQuaternion, initialQuaternion, toleranceDeg, assetVersion}; Progress{accountKey,levelId, quaternion, completedAt, animationPending, updatedAt}; Settings{musicEnabled,sfxEnabled,musicVolume,sfxVolume,reducedMotion}; Consent{version,acceptedAt}。Progress 主键 accountKey+levelId；首次完成原子写入，幂等。
## 接口映射（候选能力，非已验证 API 签名）
|业务接口|平台候选|失败处理|
|---|---|---|
|Auth.authorize/signOut|Account Kit|取消不进入主页，错误可重试|
|Consent.load/save|Preferences|写入失败阻止登录|
|Progress.load/save/complete|RelationalStore|事务回滚，提示重试|
|Scene.load/rotate/dispose|ArkGraphics 3D，GLB|加载失败可重试，释放资源|
|Audio.play/pause|AVPlayer / SoundPool|静音降级，不阻断游戏|
|Settings.load/save|Preferences|默认值及错误提示|
## 非功能
竖屏优先，安全区适配，触控目标至少48vp；目标60fps，低端设备降级30fps；无网络时已缓存关卡可玩（会话策略需验证）；不得记录账号令牌或完整个人信息日志。SDK 版本、隐私合规、模型许可、音乐许可需上线前验证。
