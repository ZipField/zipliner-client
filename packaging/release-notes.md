# Zipliner Client {{VERSION}}

## 本地坐标转发

- 新增「本地坐标转发」，位于坐标页的「坐标显示」分组。开启后，本工具收到森空岛坐标时，会把坐标消息原样转给连接本机地址的其他工具，默认地址 `ws://127.0.0.1:17500`，端口可以修改。森空岛同一时间只允许一个连接，其他工具不必再直接连接森空岛。
- 本工具需要连上森空岛并收到坐标后，该地址才可以用；本工具断开时连接也会断开，其他工具需要自己重新连接。

## 下载

| 平台 | 文件 |
| --- | --- |
| Windows x64 | `zipliner-client-{{VERSION}}-windows-x64.zip` |
| Android | `zipliner-client-{{VERSION}}-android.apk` |
| Linux x64 | `zipliner-client-{{VERSION}}-linux-x64.tar.gz` |

`SHA256SUMS.txt` 提供各下载文件的校验值。Android 更新请使用同一签名的 APK 覆盖安装；Windows 和 Linux 更新前请先退出旧版本。
