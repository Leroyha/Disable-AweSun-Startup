# AweSun Startup Guard

Lightweight Windows startup guard for `AweSun.exe`. It lets you use AweSun
manually while preventing it from silently re-enabling itself in Windows startup
apps.

[中文](#中文说明) | [English](#english)

## 中文说明

### 这个工具做什么

`AweSun Startup Guard` 会在用户登录后短时间运行，检查 Windows 启动项中是否
存在已启用的 `AweSun.exe` 自启动入口。如果发现它被启用，工具会把对应启动入口
改为禁用，然后自动退出。

它不会阻止你手动打开向日葵，也不会结束正在运行的 `AweSun.exe` 进程。

### 适用场景

- 你希望需要时手动打开向日葵。
- 你不希望 `AweSun.exe` 自动加入或恢复开机自启动。
- 你希望守卫工具低功耗、短时间运行，而不是长期常驻后台。

### 工作方式

默认安装后：

- 每次用户登录时启动一次。
- 每 30 秒检查一次。
- 最多运行 20 分钟。
- 如果发现已启用的 `AweSun.exe` 启动项，会禁用它并退出。
- 如果 20 分钟内没有发现异常，也会自动退出。

检查范围：

- Current user registry `Run` startup entries
- Local machine registry `Run` startup entries
- Current user and common Startup folder shortcuts
- Scheduled tasks that point to `AweSun.exe` when running elevated

### 安装

在本项目目录打开 PowerShell：

```powershell
.\install.ps1
```

安装脚本会提示你输入本机 `AweSun.exe` 的完整路径，例如：

```text
C:\Program Files\AweSun\AweSun.exe
```

也可以直接用参数传入：

```powershell
.\install.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe"
```

如果启动入口位于系统级注册表或计划任务中，请用管理员 PowerShell 安装：

```powershell
.\install.ps1 -RunElevated
```

或者：

```powershell
.\install.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe" -RunElevated
```

### 自定义监控时间

```powershell
.\install.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe" -MonitorMinutes 20 -IntervalSeconds 30
```

### 手动运行一次检查

```powershell
.\Disable-AweSunStartup.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe" -MonitorMinutes 1 -IntervalSeconds 5
```

### 卸载

```powershell
.\uninstall.ps1
```

### 日志

运行日志写入：

```text
AweSunStartupGuard.log
```

该日志是本机运行产物，已在 `.gitignore` 中忽略，不建议提交到 GitHub。

## English

### What It Does

`AweSun Startup Guard` is a short-lived Windows logon guard. It checks whether
`AweSun.exe` has an enabled startup entry. If it finds one, it disables that
startup entry and exits.

It does not block manual use of AweSun, and it does not kill a running
`AweSun.exe` process.

### Use Case

Use this project when you want to:

- Open AweSun manually only when needed.
- Prevent `AweSun.exe` from re-enabling itself in Windows startup apps.
- Avoid a permanent background service.

### Default Behavior

After installation:

- Runs once at user logon.
- Checks every 30 seconds.
- Stops after 20 minutes.
- Disables enabled `AweSun.exe` startup entries if found.
- Exits automatically when done or when the timeout is reached.

### Install

Open PowerShell in the project directory:

```powershell
.\install.ps1
```

The installer will ask for the full path to `AweSun.exe`.

You can also pass it explicitly:

```powershell
.\install.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe"
```

For machine-level registry entries or scheduled tasks, use an Administrator
PowerShell session:

```powershell
.\install.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe" -RunElevated
```

### Uninstall

```powershell
.\uninstall.ps1
```

### Manual Check

```powershell
.\Disable-AweSunStartup.ps1 -TargetPath "C:\Program Files\AweSun\AweSun.exe" -MonitorMinutes 1 -IntervalSeconds 5
```

## Project Structure

```text
.
├── Disable-AweSunStartup.ps1  # Core guard
├── install.ps1                # Registers the logon scheduled task
├── uninstall.ps1              # Removes the scheduled task
├── README.md                  # Documentation
└── .gitignore                 # Local runtime files ignored by Git
```

## Safety Notes

- This project changes startup configuration only.
- It does not remove AweSun.
- It does not stop the running AweSun process.
- It prefers disabling startup entries over deleting application files.
- Scheduled task scanning requires elevated installation.
