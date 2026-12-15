# 更新日志

格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。
发布时 Release 工作流会把对应版本这一节作为发布说明。

## [Unreleased]

## [1.0.0] - 2026-12-15

### 新增
- 菜单栏工具：熄屏不睡眠（IOPMAssertion）、合盖不睡眠（`pmset disablesleep`）、立即熄屏。
- 原生 SwiftUI 主窗口，四个页面：概览、电源设置、防睡眠进程、电池。
- 电源设置页对照显示电池 / 电源两套 `pmset` 配置，并附中文说明。
- 防睡眠进程页列出所有电源断言及其进程。
- 电池页显示健康度、循环次数、电压、电流与实时功率。
- 低电量保护：使用电池且电量低于阈值时自动恢复正常睡眠。
- 一键配置 / 移除免密授权（`/etc/sudoers.d/awakelid`，只放行 `pmset -a disablesleep 0/1`）。
- 修改显示器熄灭时间、登录时启动。
- 退出时提醒“合盖不睡眠”仍处于开启状态。
- Apple 芯片与 Intel 通用二进制，最低 macOS 14。

[Unreleased]: https://github.com/aiShuiJiaoDeXioShou/AwakeLid/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases/tag/v1.0.0
