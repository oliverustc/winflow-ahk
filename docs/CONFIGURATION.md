# 分层配置与个人扩展

## 目标

仓库只维护一份通用功能代码。公开默认值、个人配置和纯个人功能按加载顺序分层，避免维护 public/private 两个长期分支，也避免把个人路径提交进 Git。

## 加载顺序

```text
config/defaults.ahk
        ↓
config/user_config.local.ahk（可选，覆盖默认值）
        ↓
公开 features 和 lib
        ↓
local/local_features.ahk（可选，追加个人功能）
```

`config/user_config.ahk` 是固定加载入口，不保存配置值。AHK 的 `#Include *i` 会在本地文件不存在时继续加载，因此干净克隆也能编译和启动。

## 文件职责

| 文件 | Git | 用途 |
| --- | --- | --- |
| `config/defaults.ahk` | 跟踪 | 完整 schema、安全默认值、所有必需键 |
| `config/user_config.example.ahk` | 跟踪 | 最小覆盖示例 |
| `config/user_config.local.ahk` | 忽略 | 个人路径、快捷键和选项覆盖 |
| `local/local_features.example.ahk` | 跟踪 | 个人功能示例和说明 |
| `local/local_features.ahk` | 忽略 | 私人项目、内部系统或机器专属热键 |

## 首次初始化

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\initialize.ps1
```

初始化脚本只复制缺失文件，已有本地配置一律跳过，不会覆盖。

## 覆盖规则

只覆盖差异，不复制整个 Map：

```ahk
USER_APP_PATHS["terminal"] := EnvGet("LOCALAPPDATA")
    . "\Microsoft\WindowsApps\wt.exe"
USER_HOTKEYS["debian"] := ""
GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 10
```

默认配置以后增加新键时，本地文件会自动继承。检查器会拒绝未知 Map 键和未知标量覆盖，避免拼写错误静默失效。

## 添加功能时放在哪里

- 对所有使用者有价值：放入 `features/` 或 `lib/` 并正常提交。
- 功能通用但参数个人化：功能提交，参数写入本地覆盖。
- 只适合个人环境：写入 `local/local_features.ahk`。

因此添加通用功能只维护一份代码，不需要同步另一个仓库或长期分支。

## 多台个人电脑

如需同步个人覆盖，可以建立一个很小的私人 dotfiles 仓库，只保存两个 ignored 文件，再通过符号链接或安装脚本放入本仓库。私人仓库不复制公共功能代码，因此不存在双向同步。

## 公开前检查

- 在没有两个本地文件的干净副本中编译并运行检查。
- 确认 `git ls-files` 不包含个人覆盖。
- 检查 Git 历史中的旧路径和旧配置；当前工作树忽略文件并不会自动清除历史。
- 清理文档中的个人软件偏好。
- 最后决定 LICENSE、版本和贡献策略。

