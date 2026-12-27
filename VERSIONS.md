# ECS Expense System - Version History

## v4.22.0 / Cloud v4.8.0 (2026-12-27) - 品牌 Logo 与专业财务界面升级

### 改动范围
- 使用用户提供的 E-Create Expense Reimbursement System Logo，裁切透明留白并生成内嵌 WebP，接入登录页、桌面导航栏和移动端顶栏；更新品牌色 favicon。
- NAS 与 Cloud 前端统一为暖灰蓝财务工作台：登录页改为品牌陈述与单一登录任务的双栏布局，主导航改为浅色开敞式侧栏，KPI 合并为单卡分隔条。
- 统一页面标题、筛选器、表格、状态标签、图表、弹窗与 Toast 的字体层级、间距、边框、控件高度和焦点态；移除渐变、紫色通用模板、重阴影及界面表情符号。
- NAS 与 Cloud 图表改为铜色主数据色与中性辅助色；移动端图表使用缩写刻度、隔月标签和换行图例，消除 390px 下的刻度与图例重叠。
- NAS 发票列表在 640px 以下转为网格信息卡，完整保留选择、提交人、发票号、日期、商家、金额、类目、状态与操作；金额、日期和发票号在各断点右对齐并使用等宽数字。
- NAS 移动端导航改为 64px 顶栏 Logo + 可开合抽屉，支持遮罩、Esc 和路由切换自动关闭；修复原侧栏内重复的 `noCompanyPage` 节点。

### 兼容性与范围
- 不修改 Supabase / PostgREST / Storage 接口、数据库 Schema、权限、审批流、上传、OCR、导出或报表计算口径。
- 不新增运行时依赖，不修改 Nginx、Docker Compose 或容器配置；Logo 内嵌以避免 NAS 仅挂载 `index.html` 时出现额外静态资源 404。
- NAS 版本递增为 `v4.22.0`；Cloud 版本递增为 `v4.8.0`。本次无生产数据导入或数据修正。

### 验证
- 本机改版前全量文件备份：`/private/tmp/ecs-expense-ui-backup-20261227-204513/ecs-expanse-system-before-ui.tar.gz`。
- 设计检查 `lint.mjs --app`：NAS 与 Cloud 均 0 FAIL（仅保留既有日期补零和浮层阴影提示）。
- 真实 Chrome 检查 `inspect.mjs --app`：NAS/Cloud 登录页、登录后仪表盘、NAS 发票列表在 1440×768/768×1024/390×844 均 0 FAIL；最终登录页与仪表盘 0 WARN。
- 全量 `node --test nas/tests/*.test.js`：**40 passed / 0 failed**；NAS 与 Cloud 内联 JavaScript 语法检查通过。
- NAS 生产部署：已同步 `/volume1/docker/ecs-expense/index.html` 并重启 `ecs-gateway` 重新挂载单文件；宿主与容器内版本均为 `v4.22.0`，SHA256 `1495802f34e78f8b51020c12637e54acc0d5ab9a763151ae5467616791ea6689` 与本地一致。
- NAS 生产回滚基线：`/volume1/CodexBackup/ecs-expense/pre-v4.22.0-20261227-205603`，含 `index.html`、`nginx.conf`、`docker-compose.yml`、`postgres.dump` 与 `SHA256SUMS`；其中 PostgreSQL 快照 640,925 字节。
- 生产 Chrome 实测入口 `https://expense.bsctradingpty.top:9443/`：页面首行 `v4.22.0`，1440/768/390 三断点 0 FAIL、0 WARN；`ecs-gateway` 运行中且本次重启后 `RestartCount=0`。
- Chrome 390px 移动交互实测：点击顶栏菜单按钮后 `mobile-open=true`、遮罩可见、`aria-expanded=true`；点击遮罩后抽屉关闭、状态恢复为 `aria-expanded=false`。
- Cloud `v4.8.0` 仅完成本地代码与 Chrome 验证；当前目录无 Git 仓库/远端，Cloud 版本**未上线**。
- Git 状态：已接入 `Samkkgz/ecs-expense-system` 的远端 `main` 历史，并将当前代码、测试与文档纳入 Git 备份提交。

## v4.21.0 (2026-12-26) - 原生菜单栏上传器与最小文件权限

### 根因与方案
- 旧实现由 AppleScript 包装器启动 shell 和 Python，监听目录位于 Synology Drive 的
  `~/Library/CloudStorage/`。macOS 的文件 provider 保护使该链路依赖“完全磁盘访问权限”。
- 新增完全原生的 AppKit 菜单栏 App。App Sandbox 仅开放
  `files.user-selected.read-write`、`files.bookmarks.app-scope` 和 `network.client`；
  用户通过系统文件夹选择器授权发票目录，App 用安全范围书签在后续启动恢复访问。
- 监听、稳定性检测、SHA-256 查重、NAS 多地址容灾、Storage 上传、RPC 插入、
  `_imported/` 归档、`_failed/` 重试、本地去重库和菜单栏状态全部在 Swift App 内完成；
  不再启动 AppleScript、shell 或外部 Python，也不申请完全磁盘访问、自动化或辅助功能。
- 使用 `SMAppService.mainApp` 管理登录启动；使用进程锁避免重复实例。
- 服务凭据改存 macOS 钥匙串，App 创建并信任自己的最终二进制；旧 Python 自动上传脚本
  不再内嵌明文 `service_role` JWT。NAS 容器的既有服务配置保持不动。

### 迁移与防回归
- `nas/scripts/control.sh` 识别原生 App 后转为管理原生 App；旧版 `auto-on` 和
  `install-login-item.sh` 不能重新安装依赖完全磁盘访问的 AppleScript 上传器。
- 安装时归档旧 App、脚本、去重库和 LaunchAgent 到
  `~/Library/Application Support/ECS-AutoUpload-backups/`，再清理旧式 ECS 登录项。
- 安装器定向重置旧 bundle `com.ecs.auto-upload-bootstrap` 的隐私授权，并确认 BTM
  只保留 `com.ecsomni.auto-upload` 的 `app + sandboxed + enabled/allowed/notified` 条目。
- 新增原生测试：本地回环模拟 ECS 服务验证连接探测、20 位发票号查重、文件稳定、
  Storage 上传、RPC 插入、归档和重复件不再上传；静态测试锁定 entitlements、
  安全范围书签、无全盘权限和旧入口防回归。

### 验证
- `bash macos/auto-upload/run-tests.sh`：通过，输出 `native auto-upload tests passed`。
- `node --test nas/tests/*.test.js`：完整回归通过（含新增原生权限与迁移测试）。
- 已安装 App 的代码签名有效；entitlements 仅含 App Sandbox、用户选择目录读写、
  应用范围书签和网络客户端。
- 本机迁移后仅保留 1 个 `ECSAutoUpload` 进程，旧 Python/监管进程为 0，
  `/tmp` 之外的旧 LaunchAgent 已移除；状态心跳为 `phase=idle`，监听目录为
  `SynologyDrive-ECSOmni/Finance/Expenses/ECS  Expenses`。
- macOS 登录项列表与 BTM 均只显示 1 条沙盒版 `ECS Auto Upload`。
- 本次为 Mac 端 helper 迁移，不修改 NAS 前端、数据库 Schema、容器或生产版本；
  NAS 页面仍为 v4.20.2。

## v4.20.6 (2026-11-14) - 重启后自动上传恢复

### 复发与根因
- 2026-11-14 12:25 Mac 重启后，`com.ecs.auto-upload` 与 `com.ecs.auto-upload-watchdog` 均未进入当前用户的 launchd 域，上传进程、心跳、扫描心跳和日志全部缺失。
- plist 文件存在、`plutil -lint` 通过，`launchctl print-disabled` 也显示 enabled；但 macOS Background Task Management 记录两个任务为 `legacy agent`，Disposition 为 `enabled, disallowed, notified`，启动解释器是 `/usr/bin/python3`。
- 进一步验证发现，即使手动加载，launchd 启动的 CLI Python 仍无法读取 `Library/CloudStorage` 下的监听目录，TCC 日志持续报 `System Policy: Python ... deny(1) file-read-data`。手动启动只能临时生效，无法满足重启后的持续运行。

### 防复发机制
- 停用被系统拦截的 Python 型 LaunchAgent，改用隐藏的 `ECS Auto Upload.app` 登录项。该 App 在 macOS 中为 `Type: app`，BTM 状态为 `enabled + allowed + notified`。
- `ECS Auto Upload.app` 已加入“完全磁盘访问权限”，由 App 作为 TCC 责任进程直接托管上传进程；实测 App → `supervise-auto-upload.sh` → `Python.app` 进程树可正常读取 Synology CloudStorage 发票目录。
- 监管脚本持续检查上传进程、进程心跳和扫描心跳；子进程异常退出后 30 秒内自动重启，心跳超过 300 秒或扫描超过 600 秒时主动终止并重建上传进程。
- `auto-on` 将主脚本、监管脚本和去重库安装到 `~/Library/Application Support/ECS-AutoUpload/`，全部移出 Synology Drive 同步目录。
- 主脚本支持 `ECS_UPLOAD_DB_PATH`；首次安装时复制原 `_upload_log.db` 到稳定运行目录，后续仓库脚本与 App 共用该库，避免路径切换造成重复上传。
- `auto-on` 会清理旧的 `com.ecs.auto-upload`/`com.ecs.auto-upload-watchdog` LaunchAgent，避免旧任务与 App 监管实例并存。
- 新增启动与监管回归测试，锁定 App 登录项、Full Disk Access Python 路径、双心跳自愈、非同步代码目录和旧 LaunchAgent 清理。

### 验证
- `node --test nas/tests/*.test.js`：**31 passed / 0 failed**；`bash -n`、`py_compile`、`plutil -lint`、`git diff --check` 均通过。
- 完整停止 App、监管进程和上传进程后，仅通过登录项 App 重新启动成功：上传 PID `25111`、监管 PID `25108`，扫描心跳在 3 秒内恢复。
- 手动终止上传子进程后，监管进程自动拉起新进程，PID 由 `25111` 变为 `25325`，扫描心跳持续更新。
- TCC 验证：最近的监听目录访问无 `System Policy: Python ... deny`；旧 LaunchAgent 已从当前 GUI 域移除。
- 登录项与 BTM 验证：系统设置登录项包含 `ECS Auto Upload`；BTM 记录 `Type: app / enabled, allowed, notified`。
- 生产库核对：`ID 315`，`storage_path=1/2026/11/1794641412772.pdf`，`file_size=96118`，`invoice_date=2026-11-01`，`status=draft`，`company_id=1`。
- 真实 Chrome 生产实测：页面 `v4.20.2`，发票管理筛选“待提交”显示本次记录（Sam.Lu / 2026-11-01 / ¥0.00 / 未分类 / 待提交），Console 0 error、0 warning。
- 本地文件已移入 `_imported/Nov 2026/`，`_failed/` 与待处理目录均为空。

### 生产数据变更登记
- 数据来源：`Finance/Expenses/ECS  Expenses/Nov 2026/【飞猪】广州-新加坡 新加坡-墨尔本 墨尔本-新加坡 新加坡-广州   ??100771364291 20-机票款凭证 报销凭证.pdf`（96,118 字节）。
- 影响范围：`public.invoices` 新增 `ID 315` 1 行；`storage_path=1/2026/11/1794641412772.pdf`，`status=draft`，`company_id=1`，归属账号 `sam.lu@ecsomni.com`。
- 验证状态：Storage 上传成功、生产库记录存在、本地文件已归档、Chrome 页面可见、Console 无错误。
- 回滚基线：Git `8e12941bd39fc28a242154e62a044daeab4ef541`；修改前备份位于 `/private/tmp/ecs-auto-upload-backup-20261114-153107/`。
- 本次只更新本机自动上传 helper，NAS 前端和数据库 Schema 未部署变更，生产页面仍为 `v4.20.2`。

## v4.20.5 (2026-11-09) - 自动上传扫描停滞自愈与看门狗可靠性修复

### 复发与根因
- 2026-11-09 00:29:11 起，主进程 PID `52418` 仍存活且心跳正常，但每轮扫描均报 `[Errno 1] Operation not permitted: '.../ECS  Expenses'`，发票 `Nov 2026/1478229793.pdf` 滞留。
- macOS TCC 日志显示同一时刻 `kTCCServiceSystemPolicyAllFiles` 授权为 `0`（拒绝），`kTCCServiceSystemPolicyDocumentsFolder` 为 `1`；长驻 Python 进程缓存了这次拒绝。00:38:24 对 LaunchAgent 执行 `kickstart -k` 后，新进程立即恢复扫描并在 5 秒内完成上传，证明重启可刷新授权。
- 同一时刻 Synology Drive 日志出现 `FileAddEvent 1478229793.pdf`、`Failed to read file ... Operation timed out` 及 `UnlockAllLocksLocallyForPath ... /Business Related/`。监听目录和项目脚本都位于 Synology Drive 同步根目录 `~/Documents/Business Related/` 内，同步锁会瞬时阻断目录/脚本读取。
- 看门狗确有两个设计缺陷：① 扫描心跳超时后，若监听目录当前不可读就只告警、永不重启，正好无法从本次缓存拒绝中恢复；② `watchdog.py` 位于同步目录内，00:29:23 launchd 读取脚本时报 `Operation not permitted`，看门狗静默漏跑；00:34 虽运行，但扫描心跳仅 317 秒（小于 600 秒阈值），仍未触发。

### 防复发机制
- 看门狗扫描停滞时无条件执行受控重启，不再因目录不可读而跳过；重启可刷新长驻进程缓存的 TCC 授权。
- 看门狗增加 30 分钟最多 5 次的重启节流，超限只发本机通知，避免权限长期异常时反复重启。
- 看门狗重启只使用 `launchctl kickstart`（失败再 `bootstrap`），不再回退到 `control.sh restart` 另起手工后台进程，避免双实例。
- 看门狗安装到 `~/Library/Application Support/ECS-AutoUpload/watchdog.py`，移出 Synology Drive 同步目录，避免同步锁导致 launchd 无法读取脚本；`control.sh enable-auto` 每次安装时自动复制并校验。
- 主进程新增连续扫描失败自愈：目录级扫描连续失败 12 次（约 60 秒）后主动 `exit 75`，由 launchd 以新进程身份重启；15 分钟冷却避免重启风暴，并发送本机通知。
- 扫描时单文件 `stat` 失败只跳过该文件并下轮重试，不再因同步软件瞬时锁文件中断整轮；上传各阶段持续推进进程心跳，避免大文件被误判假死。
- `control.sh status` 新增扫描心跳年龄、本次启动以来的扫描错误、看门狗运行次数与最近退出码，便于直接判断看门狗是否有效。

### 生产数据变更登记
- 数据来源：`Finance/Expenses/ECS  Expenses/Nov 2026/1478229793.pdf`（64,727 字节）。
- 影响范围：`public.invoices` 新增 `ID 314` 1 行；`storage_path=1/2026/11/1794155908139.pdf`，`file_size=64727`，`invoice_date=2026-11-08`（OCR 识别后更新），`status=approved`，`company_id=1`，`uploaded_by=9467e38b-dc1e-4e89-9d06-c298550a16e5`。
- 本地文件已移入 `_imported/Nov 2026/1478229793.pdf`；`_failed/` 无待重试发票，监听目录当前无待处理发票。
- 回滚基线：Git `e267adb`；修改前备份位于 `/private/tmp/ecs-auto-upload-backup-20261109-004513/`。

### 验证
- `node --test nas/tests/*.test.js`：**27 passed / 0 failed**；`py_compile`、`bash -n`、`plutil -lint`、`git diff --check` 均通过。
- 真实故障注入：将扫描心跳改旧至 700 秒后执行新版看门狗，日志记录“扫描心跳超时，判定扫描停滞，已执行重启”，主进程 PID 由 `79775` 变为 `80031`，扫描心跳随即恢复；全程仅 1 个上传进程。
- 生产库核对 `ID 314` 与 Storage 路径、大小一致；看门狗已安装至 Application Support，安装文件与仓库 SHA256 一致。
- 真实 Chrome 生产实测：页面 `v4.20.2`，发票管理首行为本次记录（Sam.Lu / 2026-11-08 / 中国电信股份有限公司广州分公司 / ¥384.00 / 通讯费 / 已通过），Console 0 error、0 warning。
- 本次仅更新本机自动上传 helper；NAS 前端与数据库 Schema 未部署变更，生产页面继续保持 `v4.20.2`。

## v4.20.4 (2026-11-05) - 自动上传扫描假死检测

### 复发与根因
- 2026-11-05 21:43 用户将 `dzfp_26447000002182383320_广州逸创网络有限公司_20261105022725.pdf` 放入 `Nov 2026/`；主进程 PID `13406` 存活，进程心跳和日志持续正常，但扫描始终返回 0 个文件，发票滞留约 19 分钟。
- 用同一份代码、同一去重库手工执行 `scan_directory` 可以立即发现该文件；重启主进程后 22:02:36 立即完成上传并归档，证明 NAS 和文件本身正常。
- 根因定位为长驻进程目录扫描静默失效：`os.walk` 默认 `onerror=None` 会吞掉权限/IO 错误，原心跳只证明循环还活着，不能证明监听目录实际可读；休眠/长时间运行后 macOS 文件访问状态变化是本次最可能的直接诱因（当前 launchd 测试任务可正常读取目录，重启后恢复）。

### 防复发机制
- 主进程新增扫描心跳 `/tmp/auto_upload_invoices.scan`，只有目录扫描成功时才更新。
- `scan_directory` 先显式 `listdir` 校验监听根目录；`os.walk` 增加 `onerror` 记录，任何目录读取失败都会写错误日志并停止推进扫描心跳。
- 看门狗新增扫描心跳检查：扫描心跳缺失或超过 600 秒未更新时重启主进程；若监听目录本身不可读，则只告警不重启，避免权限全局限入时反复重启。
- 新增 `nas/tests/auto-upload-scan-health.test.js`，覆盖扫描成功、目录不可读、扫描停滞重启、权限缺失保护和启动宽限。

### 生产数据变更登记
- 数据来源：`Nov 2026/dzfp_26447000002182383320_广州逸创网络有限公司_20261105022725.pdf`。
- 影响范围：`public.invoices` 新增 `ID 311` 1 行；`storage_path=1/2026/11/1793887355328.pdf`，`file_size=69793`，`invoice_date=2026-11-01`，`status=draft`，`company_id=1`。
- 本地文件已移入 `_imported/Nov 2026/`；`_failed/` 无待重试发票，监听目录当前无待处理发票。
- 回滚基线：Git `7851bd0`；修改前备份位于 `/private/tmp/ecs-auto-upload-backup-20261105-2205/`。

### 验证
- `node --test nas/tests/*.test.js`、`bash -n nas/scripts/control.sh`、`python3 -m py_compile nas/scripts/auto_upload_invoices.py nas/scripts/watchdog.py` 通过。
- 重启后扫描心跳持续更新，主进程与 watchdog 正常运行，生产库 `ID 311` 与页面记录一致。
- 本次仅更新本机自动上传 helper；NAS 前端与数据库 Schema 未部署变更，生产页面继续保持 `v4.20.2`。

## v4.20.3 (2026-11-04) - 自动上传守护复发修复

### 复发与根因
- 2026-11-04 自动上传再次停止：`com.ecs.auto-upload` 与 `com.ecs.auto-upload-watchdog` 均未加载到当前用户的 launchd 域，上传进程、PID、心跳和日志均不存在。
- 两个 plist 文件仍存在且 `plutil -lint` 通过；本地 SQLite 最后一条成功记录为 2026-11-02 09:43，`Nov 2026` 目录中的 1 张发票从 11 月 2 日起未扫描。
- `control.sh enable-auto` 原先使用旧式 `launchctl load` 且吞掉错误，没有校验服务是否真正加载；同时 watchdog 缺少启动宽限期，实测会在新进程启动 3 秒、心跳尚未生成时将主进程杀掉。

### 防复发机制
- watchdog 新增 120 秒启动宽限期，并忽略上一实例遗留的旧心跳，避免开机或重载时误杀正在启动的主进程。
- `auto-on` 改为 `launchctl enable/bootstrap/kickstart`，主监听先启动并等待 PID 建立后再启动 watchdog，最后校验两个 LaunchAgent 均已加载。
- `status` 同时显示监听进程、主 LaunchAgent、watchdog LaunchAgent 状态，不再只检查 PID。
- 新增 `nas/tests/auto-upload-watchdog.test.js`，覆盖启动宽限、旧心跳、超时恢复和 control.sh 加载校验。

### 恢复与生产数据变更登记
- 数据来源：`Nov 2026/dzfp_26952000004695499186_?? 市雅壳科技有限 ??_2026 1103190216.pdf`。
- 影响范围：`public.invoices` 新增 `ID 309` 1 行；Storage 路径 `1/2026/11/1793790958497.pdf`，`status=draft`，`invoice_date=2026-11-01`，`file_size=274001`，归属 `sam.lu@ecsomni.com`（公司 1）。
- 本地文件已移入 `_imported/Nov 2026/`；`_failed/` 无待重试发票，监听目录无待处理发票。
- 回滚基线：Git `77ecd1a9bf4ba4d4d8fa84f7b54e80093dce8aaa`；修改前文件备份位于 `/private/tmp/ecs-auto-upload-backup-20261104-1920/`。

### 验证
- Node 全量回归：`16 passed / 0 failed`；`bash -n nas/scripts/control.sh` 通过。
- 重传测试已改为静默日志，复核生产库 `ID >= 309` 仅有真实补传记录 `ID 309`，无测试数据残留。
- LaunchAgent 与 watchdog 均加载成功；主监听 PID `13406` 运行中，watchdog 实测记录“检查正常”。
- 真实 Chrome 生产实测：页面 `v4.20.2`，发票管理首行显示本次补传记录（Sam.Lu / 2026-11-01 / ¥0.00 / 未分类 / 待提交），Console 0 error、0 warning。
- 本次仅更新本机自动上传 helper；NAS 前端与数据库 Schema 未部署变更，生产页面继续保持 `v4.20.2`。

## v4.20.2 (2026-11-02)

### 发票上传与 OCR 一致性修复
- 自动上传在上传链路中增加公网入口 `https://expense.bsctradingpty.top:9443`，局域网和 Tailscale 都不可达时自动切换，避免 3 张发票滞留本地。
- 修复本地去重记录在 NAS 数据被删除后仍提前跳过的问题；文件会真正重新上传，而不是只记录“应重传”。
- 修复监听进程退出时误删新实例 PID 文件的问题，避免看门狗启动阶段误判并反复重启。
- 已审批发票不再显示 OCR 操作，前后端同时禁止重新识别，避免 `service_role` 绕过审批锁定。
- OCR 服务已直接保存识别结果时，前端不再重复提交一次；消除“后端已保存但页面报错”的假失败。
- 新增回归测试，覆盖公网容灾、审批锁定和 OCR 重复保存。

### 生产数据变更登记
- 数据来源：`Oct 2026` 文件夹中用户重新放入的 3 张 PDF 发票。
- 影响范围：`public.invoices` 新增 `ID 298-300` 共 3 行，对应 3 个 Storage 对象；均归属 `sam.lu@ecsomni.com`。
- 发票核对：
  - `ID 298`：`26337000000901426389`，2026-10-26，阿里云计算有限公司，¥95.00，草稿
  - `ID 299`：`26442000012340132411`，2026-10-27，广州市炳胜餐饮有限公司，¥696.00，草稿
  - `ID 300`：`26442000012421861291`，2026-10-29，广州阅盈餐饮管理有限责任公司天河第二分公司，¥284.00，草稿
- 备份路径：`/volume1/CodexBackup/ecs-expense/pre-v4.20.2-20261102-145738/postgres-20261102-145738.dump`
- 备份 SHA256：`ae94ae5ef1900b09d862bd0002fd4e4d81fc430e5cf0b5b539a820f706d1f4c4`

### 验证
- Node 回归：**12 passed / 0 failed**。
- NAS 部署文件与本机 MD5 一致；公网兜底连接实测成功。
- 3 个 Storage 原件查询均返回 `HTTP 200`；OCR 后发票号、日期、商家、金额、地点均正确。
- 自动上传监听与看门狗均运行中，心跳正常，`Oct 2026` 待处理目录已清空并归档到 `_imported/Oct 2026`。
- 真实 Chrome 生产实测：版本 `v4.20.2`，发票管理页最上方显示上述 3 条“待提交/未分类”记录；已审批记录不显示 OCR 按钮；Console 无 error。

## v4.20.1 (2026-10-28)

### 公网首屏与缓存优化
- Supabase 浏览器包移出 `<head>`，避免阻塞首屏 HTML 解析。
- 移除未使用的 Tesseract；PDF.js、JSZip、XLSX 改为在 OCR/导出操作触发时按需加载，首屏不下载这些重型依赖。
- Nginx 启用 GZip，首页增加 `no-cache, must-revalidate`，继续使用 ETag/Last-Modified 条件请求。
- 新增 Node 结构回归测试，锁定版本标记、重型依赖加载方式和 Nginx 缓存配置。

### 验证
- Node 回归：**8 passed / 0 failed**。
- NAS 已部署 `v4.20.1`；真实 Chrome 冷加载 FCP 约 **0.34s**，Tesseract/PDF/JSZip/XLSX 均未在首屏下载，Console 0 错误、0 警告。

## v4.20.0 (2026-09-10)
**改动**：用户管理新增超级管理员修改用户登录密码功能

### 关键变更
- 用户管理表格对 `super_admin` 显示“🔑 修改密码”按钮，管理员和其他角色不可见
- 新增数据库 RPC `admin_reset_user_password`：仅允许超级管理员调用，密码长度 6 位至 72 字节，使用 bcrypt 哈希后写入 `auth.users`
- 新增存量数据库迁移 `nas/sql/migration-v4.20.0-admin-reset-user-password.sql`，并同步更新 `nas/sql/init.sql`
- 前端不记录明文密码；修改后既有登录会话保持至 JWT 过期，下次登录使用新密码

### 生产部署与验证 (2026-09-11)
- NAS 已部署 `v4.20.0`：执行 `migration-v4.20.0-admin-reset-user-password.sql`、替换 `index.html`、刷新 PostgREST schema 缓存并重启 `ecs-gateway`
- 生产接口实测：超级管理员调用 RPC 返回 `204`，测试账号使用新密码登录返回 `200`；普通成员调用被拒绝，原密码哈希测试后已恢复且测试密码失效
- Chrome 生产实测：页面版本 `v4.20.0`，超级管理员可进入用户管理，显示 2 个“🔑 修改密码”按钮，密码弹窗正常打开和关闭
- CI：GitHub Actions `NAS regression tests` 通过

### 生产数据变更登记
- 数据来源：本次功能验收，无业务导入数据
- 影响范围：`auth.users` 中测试账号 `sam.lu@bsctradingltd.top` 的 `encrypted_password` / `updated_at` 临时变更 1 次，测试后已恢复至原值
- 备份路径：`/volume1/CodexBackup/ecs-expense/pre-v4.20.0-20260911-001551/postgres-20260911-001551.dump`
- 验证状态：恢复后哈希比对 `true`，测试密码登录失败，无残留数据变更

### 生产数据修正：恢复用户名称 (2026-09-11)
- 数据来源：用户指定恢复 `sam.lu@bsctradingltd.top` 的用户名称为“魏丽萍”，无外部导入文件
- 影响范围：`public.profiles` 1 行，`name` 由空值修正为“魏丽萍”；`auth.users.raw_user_meta_data.name` 原本已是“魏丽萍”，未修改
- 备份路径：`/volume1/CodexBackup/ecs-expense/name-restore-20260911-012033/postgres-20260911-012033.dump`
- 原始值记录：`/volume1/CodexBackup/ecs-expense/name-restore-20260911-012033/profile-before.tsv`
- 验证状态：SQL `UPDATE 1`；Chrome 生产实测用户管理名称为“魏丽萍”

### 相关文件
- `nas/index.html`
- `nas/sql/init.sql`
- `nas/sql/migration-v4.20.0-admin-reset-user-password.sql`
- `nas/tests/admin-reset-password.test.js`
- `.github/workflows/nas-tests.yml`

---

## v4.19.6 (2026-09-27)
**改动**：自动上传 NAS 断连恢复探测优化

### 背景与根因
- 2026-09-27 Mac 网络栈/VPN 路由发生两次切换，局域网与 Tailscale 地址同时不可达；NAS 本体、容器和 18000 端口全程正常
- 14:55:30 至 15:51:42 链路中断期间，脚本持续退避重试并发送通知，无待上传文件丢失；链路恢复后最大探测间隔为 10 分钟，恢复续传存在不必要的延迟

### 关键变更
- NAS 探测指数退避上限由 600 秒缩短为 120 秒，网络链路恢复后最迟 2 分钟自动探测并继续上传
- 新增自动上传退避回归测试，验证 30 秒起步、指数增长及 120 秒上限

### 验证
- 脚本运行中复测：局域网和 Tailscale 探测均返回成功
- Chrome 实测 NAS 生产页正常加载，版本 `v4.20.0`，控制台无 error/warning
- 监听进程已重启并恢复到正常监听状态，无待处理文件、`_failed/` 为空

### 相关文件
- `nas/scripts/auto_upload_invoices.py`
- `nas/tests/auto-upload-backoff.test.js`
- `VERSIONS.md`

---

## v4.19.5 (2026-08-16)
**改动**：自动上传 NAS 地址多链路容灾（局域网直连 + Tailscale 自动切换）+ 长时间断连本地通知

### 背景与根因
- 2026-08-16 10:28 下载的 3 张发票未自动上传：10:27 起脚本固定使用的 Tailscale 地址 100.105.75.56 因本机 VPN 路由冲突不可达（局域网 192.168.3.150 全程正常），脚本判定 NAS 离线后进入退避等待并跳过扫描，3 张发票滞留监听目录 17 分钟
- 同类故障前科：v4.19.2（进程假死不扫描）。本次为「进程存活但 NAS 地址单点依赖」导致的不扫描，属于第二类静默堆积，需机制化防复发

### 关键变更
- 多地址自动容灾：默认按 局域网(192.168.3.150) → Tailscale(100.105.75.56) 顺序探测，当前地址不可达自动切换，恢复后优先回切局域网；显式设置 `ECS_NAS_HOST` 时仍只走指定地址（兼容旧行为）
- 健康检查改用 PostgREST 根路径 `/rest/v1/`，避免把局域网内其他设备的 Web 服务误判为 ECS 网关
- 修复指数退避实现缺陷：原逻辑退避到期后每个扫描周期重复探测并刷日志，现仅在退避时间到期时实际探测一次
- 全部地址不可达持续 10 分钟后发送 macOS 本地通知（断连期间文件不丢失，恢复后自动补传），恢复连接时通知
- 已补传 2026-08-16 下载的 3 张发票（ID 233-235，状态 draft）

### 相关文件
- `nas/scripts/auto_upload_invoices.py`
- `VERSIONS.md`、`AGENTS.md`

---

## v4.19.4 (2026-08-11)
**改动**：修复报表缓存刷新函数 `refresh_expense_report` SQL 错误

### 背景与根因
- 函数三处（月/季/年）写 `JSONB_OBJECT_AGG(c.name, sub.amt)`，引用子查询外部不存在的表别名 `c`（正确应为 `sub`），一调用即报 `missing FROM-clause entry for table c`
- 影响：NAS 无调用方、缓存表空 → 无用户可见影响；云版 Edge Function 调用但吞错 → 缓存永不刷新。属于埋雷问题

### 关键变更
- 修复为 `JSONB_OBJECT_AGG(sub.name, sub.amt)`（NAS `init.sql` + 云版 `schema.sql` 同步）
- NAS 生产库已应用并实测：月/季/年报表缓存正常生成，数值与前端实时统计一致（2026 年度 ¥27,839.02/96 张、2026-08 ¥7,811.85/31 张）

### 相关文件
- `nas/sql/migration-v4.19.4-refresh-expense-report-fix.sql`（新增）
- `nas/sql/init.sql`、`cloud/schema.sql`

---

## v4.19.3 (2026-08-11)
**改动**：修复重复发票清理不掉 + 上传时按发票号过滤重复（照片/PDF 双通道重复）

### 背景与根因
- 生产库出现 3 组同发票号重复（如 `26117000001150356644` 有 2 条：照片 `IMG_9182.JPG` 与自动下载的 PDF `:26117000001150356644_小米官方旗舰店.pdf`），另一组各有 3 条
- 所有查重逻辑（前端上传、自动上传脚本、insert_invoice RPC、清理按钮、数据库唯一索引）都只按 `original_filename + file_size (+ company)` 判重
- 同一张发票的照片和 PDF 文件名不同、大小不同 → 全部查重路径失效；"清理重复"按钮按同样键值分组，自然清不掉
- NAS OCR 服务此前完全没有发票号级去重；云版 Edge Function 只有百度 OCR 路径有（PDF 文字提取路径缺失），且依赖手动触发

### 关键变更
- **上传时过滤**：前端（NAS+云版）与自动上传脚本在文件名含 20 位发票号码时，先查同号记录，已存在则跳过；OCR 识别后同号也合并
- **OCR 去重**：NAS OCR 服务新增发票号级去重，识别出同号已存在时，合并 OCR 数据到旧记录并删除当前记录；云版 Edge Function 文字提取路径补齐同样逻辑
- **清理按钮修复**：清理重复按钮/脚本优先按发票号分组（无号码时退回文件名+大小），照片+PDF 组合现在能被正确识别清理
- **数据库兜底**：新增 `uq_invoices_invoice_number` 部分唯一索引（发票号非空即全局唯一），任何路径都无法再插入同号发票
- **数据清理**：备份后清理 NAS 生产库 3 组重复，每组保留最新一条（存储文件保留）

### 相关文件
- `nas/index.html`、`cloud/index.html`
- `nas/ocr-service/app.py`
- `nas/scripts/auto_upload_invoices.py`
- `nas/sql/migration-v4.19.3-unique-invoice-number.sql`（新增）
- `cloud/schema.sql`、`cloud/supabase/functions/process-invoice/index.ts`

---

## v4.19.2 (2026-08-03) - 当前版本 ✅
**改动**：修复自动上传监听进程「假死」导致新下载发票不自动上传，新增心跳看门狗防复发

### 背景与根因
- 2026-08-03 复发：15:43 上传完上一批发票后，监听进程在 `time.sleep` 中不再唤醒，进程存活、CPU 零增长、无任何日志/网络活动，18:41 新下载的 2 张发票未被扫描上传
- KeepAlive 只能检测「进程崩溃退出」，无法检测「进程存活但不工作」的假死
- 主循环 `count` 只在有文件待处理时才递增，空闲时心跳日志和 `_failed/` 30 分钟重试永不触发，故障时完全无观测信号

### 关键变更
- 监听进程新增心跳：每个扫描周期写入 `/tmp/auto_upload_invoices.heartbeat`，每 5 分钟输出一条心跳日志（修复 count 计数 bug，空闲期也递增）
- 新增 `nas/scripts/watchdog.py` 看门狗：检测进程未运行或心跳超 300 秒（假死）时，`launchctl kickstart -k` 自动重启监听
- 新增 launchd 定时任务 `com.ecs.auto-upload-watchdog`（每 5 分钟运行一次），`enable-auto` / `disable-auto` 同步管理
- 扫描循环增加兜底异常捕获，单次扫描异常只记录日志，不再让整个进程静默退出
- 已补传 2026-08-03 下载的 2 张发票（`26447000001524264216.pdf`、`26447000001520628669.pdf`）

### 相关文件
- `nas/scripts/auto_upload_invoices.py`
- `nas/scripts/watchdog.py`（新增）
- `nas/scripts/com.ecs.auto-upload-watchdog.plist`（新增）
- `nas/scripts/control.sh`
- `VERSIONS.md`

---

## v4.19.1 (2026-08-01) - 当前版本 ✅
**改动**：修复自动上传守护进程死后不自启 + 日志重复 + 双实例问题

### 关键变更
- launchd 改为前台直接管理（去掉 `--daemon`），KeepAlive=true 真正生效，进程退出/崩溃 30 秒内自动重启
- 新增单实例互斥：PID 文件对应进程仍存活时，新实例直接退出，杜绝双进程同时写日志/抢上传
- 日志去重：logging 只保留 FileHandler，不再与 stdout 重定向双写
- 自动上传发票归属到 sam.lu@ecsomni.com 超级管理员名下
- 管理员（super_admin）可在编辑弹窗提交草稿发票审批（draft/rejected → pending），触发器 `prevent_member_status_change` 同步更新
- 上传 `Aug 2026/` 目录 2 张新发票（26442000008836984291、发票金额58元）

### 相关文件
- `nas/scripts/auto_upload_invoices.py`
- `nas/scripts/com.ecs.auto-upload.plist`
- `nas/scripts/control.sh`

---

## v4.19.0 (2026-08-01)
**改动**：审批中心增加用户筛选

### 关键变更
- 审批中心筛选栏新增「全部用户」下拉，可按上传人筛选发票
- 公司、用户、状态筛选选择后自动刷新审批列表，不再需要手动点击刷新

---

## v4.18.1 (2026-08-01) - 当前版本 ✅
**改动**：修复管理员费用统计口径与统计报表用户筛选

### 关键变更
- 管理员面板费用统计不再按当前选中公司过滤，统计名下全部公司的团队费用（含自己）
- 统计报表的「全部用户」筛选现在会真正参与统计与导出，切换用户后报表数据同步变化
- 数据修正：历史无上传人的逸创网络已通过发票（46 张）归属到 `sam.lu@ecsomni.com`，并将其显示名称设置为 `Sam.Lu`

---

## v4.18.0 (2026-08-01) - 当前版本 ✅
**改动**：发票管理增加用户列与用户筛选，方便管理员区分自己和下属的发票

### 关键变更
- 管理员/超级管理员发票列表新增「用户」列，展示发票上传人姓名或邮箱
- 筛选栏新增「全部用户」下拉，可按上传人过滤发票；普通用户不显示该筛选项
- 导出当前筛选结果时同样应用用户筛选

---

## v4.17.0 (2026-07-31) - 当前版本 ✅
**改动**：超级管理员可修改用户所属公司；一次性迁移 `sam.lu@bsctradingltd.top` 及其名下发票到逸创网络

### 关键变更
- 管理员面板新增「修改所属公司」按钮（仅超级管理员可见），复用 `admin_assign_user_companies` RPC
- 修改公司后：新发票归属新公司；已提交/已审批的历史发票仍归属原公司（`invoices.company_id` 在创建时写入，不做自动迁移）
- 一次性数据修正：`sam.lu@bsctradingltd.top` 名下 18 张待审批发票从逸创奥(2)迁至逸创网络(1)，并补上该公司归属
- 数据修正脚本：`nas/sql/migration-v4.17-sam-lu-company-fix.sql`

---

## v4.16.2 (2026-07-31) - 当前版本 ✅
**改动**：成员可删除/批量删除自己的待提交、待审批、已驳回发票

### 关键变更
- 成员删除范围从 draft/rejected 扩展到 draft/rejected/pending（已通过仍锁定）
- 发票列表“删除选中”对成员开放，仅可删除自己名下可删除状态的发票
- 迁移脚本：`nas/sql/migration-v4.16.2-member-delete-pending.sql`

---

## v4.16.1 (2026-07-31)
**改动**：发票自动上传归属调整

### 关键变更
- 发票自动上传默认归属改为超级管理员 `sam.lu@ecsomni.com`，公司「逸创网络」(company_id=1)
- 其他自动上传监听（日常追踪/财务报表）不受影响

---

## v4.16 (2026-07-31) - 当前版本 ✅
**改动**：修复 OCR 识别后自动提交导致无法修改、识别率感知下降；成员可删除自己的草稿/驳回件；自动上传带归属

### 关键变更
- OCR 服务识别后只保存字段，不再把状态改为 pending；数据库同时禁止服务角色自动提交审批
- 前端 OCR 成功后同步用 SDK 保存字段；保存发票后弹窗确认「是否提交审批」
- 成员可删除自己的待提交/已驳回发票及其文件；已提交/已审批仍锁定
- 自动上传脚本：指定上传人账号/公司、按草稿入库、存储路径带公司前缀，保证成员可见可识别
- 迁移脚本：`nas/sql/migration-v4.16-ocr-draft-delete.sql`

---

## v4.15 (2026-07-31) - 当前版本 ✅
**改动**：新增独立「审批中心」，管理员仅本公司、超管全部公司

### 关键变更
- 新增审批中心页面：仅管理员/超管可见，展示待审批报销、申请人信息、公司、金额
- 支持勾选批量通过/批量驳回，实时汇总总金额与选中金额
- 数据权限：admin 仅可见/审批自己公司的发票、报表与文件；super_admin 可见全部公司；成员仍仅本人
- 迁移脚本：`nas/sql/migration-v4.15-approval-center.sql`

---

## v4.14 (2026-07-31) - 当前版本 ✅
**改动**：权限模型改为「成员仅见本人发票 + 提交审批 + 审批后锁定」

### 关键变更
- 成员只能看到自己上传的发票，不再按公司共享；Storage 文件同样只允许本人发票关联文件
- 新增状态流转：draft(待提交) → pending(待审批) → approved/rejected；成员保存后可点击「提交审批」
- 管理员只可审批 pending 发票；已审批发票对所有用户锁定（服务角色可纠错）
- 统计报表仅管理员/超管可见；成员不再看到公司级汇总
- 迁移脚本：`nas/sql/migration-v4.14-own-invoice-approval.sql`

---

## v4.13 (2026-07-31) - 当前版本 ✅
**改动**：修复「删除用户后重建仍无法登录」和「旧发票存储文件预览 400」

### 关键变更
- 删除用户改为 `admin_delete_user` RPC：同时删除 auth.users、auth.identities、profiles、user_companies，避免重建后沿用旧密码
- Storage 读取策略放行存量旧路径：对象文件名命中发票表且发票属于当前用户公司时允许读取，兼容无公司前缀的历史/自动上传文件
- 迁移脚本：`nas/sql/migration-v4.13-delete-storage-fix.sql`

---

## v4.12 (2026-07-31) - 当前版本 ✅
**改动**：修复用户创建不生效、普通用户越权查看全部数据/用户管理、普通用户可审批的问题，系统性收紧权限

### 关键变更
- 用户创建：改用 `admin_invite_user` RPC 直接创建 GoTrue 用户 + profile + 公司归属，返回一次性初始密码；修复 `/auth/v1/invite` 用 anon key 调用失败导致新用户不出现的问题
- 权限隔离：发票/报表/公司/档案/Storage 对象全部按「所属公司 + 管理员」收敛 RLS，普通用户不再能读取全部客户数据
- 角色固化：`handle_new_user` 触发器 + `ensure_my_profile` 只允许新建 member 档案，移除「无 profile 自动升为 super_admin」逻辑
- 审批限制：普通用户只有保存/上传/重新提交（rejected→pending）权限，通过/驳回仅管理员；删除/清理重复/类目管理同样仅管理员
- RPC 加固：`admin_create_profile`、`admin_update_user_status`、`admin_assign_user_companies`、`delete_invoice`、`insert_invoice`、`refresh_expense_report` 全部增加调用者权限/公司归属校验
- 安全修复：移除前端硬编码的 service key，bucket 改由 SQL 保证存在；Storage 对象删除改走管理员用户 token + RLS
- 前端修复：管理员切普通用户后导航残留（管理员入口/角色显示）会正确重置；普通用户公司下拉按所属公司加载；用户列表补回「所属公司」列
- 迁移脚本：`nas/sql/migration-v4.12-permissions.sql`（幂等，需对存量数据库执行）

---

## v4.7 (2026-07-29) - 当前版本 ✅
**改动**：添加财务类目功能，支持类目映射、筛选与汇总

### 关键变更
- schema/seed：`expense_categories` 新增 `financial_category` 列，含 mapping 种子数据
- 类目管理：显示/编辑/新增「财务类目」字段，可选：办公费、差旅费、招待费、福利费、通讯费
- 统计报表：新增「财务类目」筛选器，报表内显示财务类目汇总表
- 导出报表：Excel 含财务类目列 + 财务类目汇总 sheet
- 迁移脚本：`cloud/schema-financial-category.sql` 用于 Supabase 存量数据库迁移

---

## v4.6 (2026-07-29)
**改动**：修复 storage_path 无效值的 400 错误，增加前置校验

### 关键变更
- `loadPreview()` & `ocrInvoice()` in nas/index.html：加 `storage_path` 非空/长度校验，预览失败友好提示
- `editInvoice()` & `ocrInvoice()` in cloud/index.html：加 `hasFile` 条件判断，空路径时显示"暂无文件"而非发送 400 请求
- 统一前端文件预览/OCR/删除/导出等操作对 `storage_path` 的防御性校验

---

## v4.5 (2026-06-14)
**改动**：OCR 纯 stdlib（无 pip 依赖）+ 健康检查 + 错误传播

### 架构
- 5 容器：db / auth(gotrue) / rest(postgrest) / storage / ocr
- 密码登录（无邮件依赖）
- 使用 Docker named volumes（`ecs_pgdata_v17`）
- 无 nginx 网关（架构简化）

### 关键变更
- OCR 服务改用纯 Python stdlib，无需 pip install
- 健康检查增强：pg_isready + schema 确认双重检查
- 错误传播机制改进

---

## v3.4 — GoTrue 迁移修复
- init.sql 新增 `CREATE ROLE IF NOT EXISTS postgres`
- 修复 GoTrue 迁移 `role "postgres" does not exist`
- 6 容器：含 nginx 网关

## v3.3 — bind mount + ALTER ROLE
- 用 bind mount 替代 Docker named volumes
- 用 ALTER ROLE 强制设置所有角色密码

## v3.2 — supabase_admin + 完整 init.sql
- 从 nas-deploy 重建，硬编码密码

## v3.1 — 部署包初版（已废弃）
- init.sql 缺失 auth schema，GoTrue 迁移失败

## v3 — NAS Supabase 自托管（早期）
- 6 容器能跑但 magic link 邮件失败

## v2 — Docker 单容器
- 单容器 Flask 方案

## v1 — Supabase Cloud
- supabase.com 云服务

# v4.8 (2026-07-30)
 - 当前版本 ✅
**改动**：修复自动上传进程崩溃后不自启问题，增强系统稳定性机制

### 关键变更
- 自动上传守护进程崩溃后不自启 → plist 设置 KeepAlive=true，进程崩溃后自动重启
- 上传失败文件永不重试 → 新增 _failed/ 目录定期重试机制（每30分钟扫描一次）
- NAS 断连时无限空转浪费资源 → 新增连通性检查 + 指数退避等待（30s→600s）
- 无信号处理导致 PID 文件残留 → 注册 SIGTERM/SIGINT 信号处理器
- 前置启动检查确保已知状态 → 启动前检查 NAS 连通性，不可达时进入等待模式

### 相关文件
- `nas/scripts/auto_upload_invoices.py` — 主脚本增强
- `nas/scripts/com.ecs.auto-upload.plist` — plist 配置
- `nas/scripts/control.sh` — 控制脚本

---
