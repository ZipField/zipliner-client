# Zipliner Client {{VERSION}}

## 蹭缝记录

- 新增「蹭缝」页，手动开始、结束和打点。目标高度可选，填写后显示剩余高度和预计时间。
- 记录中可切换高度曲线与最近 1 分钟均速曲线。记录结束后保留曲线，并显示全程统计与分段记录。
- 停留达到 5 秒后暂停计时。桌面悬浮窗可查看有效时长、剩余高度和均速。

## 坐标与弱网

- 调整位置同步的断线恢复，补充坐标复制、目标坐标输入和区域配置交互。
- 弱网可提前接管，收到有效坐标后才执行自动弱网。坐标失效时解除当前的自动弱网。
- 移除容易导致游戏持续断网的「连接游戏」按钮。已在游戏中时，可回到登录界面重新登录，或断开电脑网络后再重新连接。

## 下载

| 平台 | 文件 |
| --- | --- |
| Windows x64 | `zipliner-client-{{VERSION}}-windows-x64.zip` |
| Android | `zipliner-client-{{VERSION}}-android.apk` |
| Linux x64 | `zipliner-client-{{VERSION}}-linux-x64.tar.gz` |

`SHA256SUMS.txt` 提供各下载文件的校验值。Android 更新请使用同一签名的 APK 覆盖安装；Windows 和 Linux 更新前请先退出旧版本。
