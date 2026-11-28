# discourse-vsouth

**简体中文** | [English](README.en.md)

为 Discourse 增加 Vintage Story（复古物语）游戏账号绑定与登录功能。玩家先注册社区账号，再绑定游戏账号；此后可在社区登录页选择 **复古物语** 登录。

## 功能

- 接入 Discourse 原生登录入口和“关联账号”界面，支持绑定、解绑和更换绑定。
- 使用官方游戏 UID 建立一对一关联，玩家更改游戏名后仍可登录。
- 支持游戏账号的 TOTP 两步验证，以及中文、英文认证页面和提示。
- 显示名称和登录按钮标题可在后台配置；认证页使用 Discourse 原生布局、表单和按钮，继承社区主题、配色与站点标志。
- 未绑定的游戏账号不能直接注册社区账号，也不会根据相同邮箱自动合并账号。
- 游戏认证成功后继续经过 Discourse 原生登录流程，社区的激活、审核、封禁和两步验证要求仍然生效。

## 安装

插件使用 Discourse 已有的 OmniAuth、数据库和 Redis，无需新增数据库表、安装额外运行时 gem 或配置 OAuth 应用密钥。

### 官方 Docker 部署

在 Discourse 部署目录的 `containers/app.yml` 中，将以下安装步骤合并到已有的 `hooks.after_code` 配置，保留其他插件安装步骤：

```yaml
hooks:
  after_code:
    - exec:
        cd: /var/www/discourse/plugins
        cmd:
          - git clone https://github.com/vscn-studio/discourse-vsouth.git
```

在部署目录执行重建：

```sh
./launcher rebuild app
```

### 本地开发环境

在 Discourse 源码根目录执行，然后重启 Discourse：

```sh
git clone https://github.com/vscn-studio/discourse-vsouth.git plugins/discourse-vsouth
```

也可直接将本项目放入 `plugins/discourse-vsouth`，确保目录下直接包含 `plugin.rb`。

## 配置

在管理后台的站点设置中搜索 `vsouth_vintage_story`：

| 设置 | 默认值 | 用途 |
| --- | --- | --- |
| `vsouth_vintage_story_enabled` | `false` | 启用 Vintage Story 登录及账号绑定 |
| `vsouth_vintage_story_name` | 空 | 关联账号及认证提示的显示名称，留空使用当前语言的翻译 |
| `vsouth_vintage_story_login_title` | 空 | 登录按钮及认证页标题，留空使用当前语言的翻译 |
| `vsouth_vintage_story_game_version` | `1.22.7` | 官方版本服务不可用时提交的备用游戏版本号 |

显示名称与按钮标题分别配置；例如名称设为“复古物语账号”，标题设为“使用复古物语账号登录”。默认中文名称为“复古物语”，英文为“Vintage Story”。其他文案可通过 Discourse 的“自定义 → 文本”修改，搜索 `vsouth_vintage_story` 或 `login.vintage_story`。认证页沿用 Discourse 的用户语言、匿名访客语言和站点默认语言规则。

`discourse-vsouth` 是插件安装标识，`vintage_story` 是账号关联使用的内部认证标识，均保持固定。调整显示名称不影响已有绑定，无需迁移账号数据。

启用 `vsouth_vintage_story_enabled` 后即可使用。保留社区原有注册和登录方式；使用本地账号时保持 `enable_local_logins` 开启，便于首次注册、绑定和账号恢复。生产环境应使用 HTTPS，并允许社区服务器访问以下官方服务：

| 服务 | 地址 |
| --- | --- |
| 游戏认证 | `https://auth3.vintagestory.at/v2/gamelogin` |
| 游戏版本 | `https://api.vintagestory.at/latestunstable.txt` |

认证地址固定为官方 HTTPS 地址。游戏登录版本通常从官方版本服务获取并缓存一小时；服务不可用时使用备用版本，该值需随官方接口要求维护。

## 玩家使用流程

1. 注册并登录社区账号。
2. 打开“个人设置 → 账号 → 关联账号”，选择连接 **复古物语**（或管理员配置的名称）。
3. 输入游戏账号邮箱和密码；若开启了两步验证，填写验证器生成的六位验证码。
4. 根据 Discourse 的提示确认关联。以后退出社区后，可选择 **复古物语** 登录。

解绑和更换绑定也在“关联账号”中操作。游戏账号已被其他社区账号绑定时，会提示冲突，并保留当前账号原有的绑定；需要先在原社区账号中解除关联。

## 认证方式与数据

本插件采用服务端凭据交换：玩家在社区域名的认证页面输入游戏邮箱、密码和验证码，由社区服务器通过 HTTPS 提交给官方游戏认证服务。社区服务器会在本次请求中处理这些凭据，认证页面会明确说明这一点。

- 关联记录仅保存官方 UID、玩家名，以及 Discourse 所需的提供方、社区用户关联和时间字段。
- 游戏邮箱、密码、验证码、游戏会话密钥、签名及完整官方响应不会写入关联记录。
- 游戏邮箱和验证码参数加入 Rails 日志过滤；密码使用 Discourse 已有的过滤规则。插件不主动记录认证请求或响应。
- 两步验证的临时 `prelogintoken` 仅保存在 Redis，最长十分钟，不发送到浏览器。
- 表单使用绑定浏览器会话的一次性状态，十分钟过期，并通过 POST 提交回调；认证尝试按 IP 和游戏邮箱分别限流。
- 账号绑定使用数据库行锁、唯一约束和事务保护；更换绑定失败时回滚旧关联的删除。

此实现参考 MVL 的游戏登录方式。`vsmoddb` 通过官方域名的 `vs_websessionkey` Cookie 调用 `/webprofile`，普通社区域名无法读取该 Cookie；本插件因此使用游戏登录接口，不依赖 OAuth 跳转。

## 开发与测试

### 目录结构

```text
plugin.rb                       # 插件入口及认证提供方注册
config/
  settings.yml                  # 站点设置
  locales/                      # 中英文文案
lib/vsouth_vintage_story.rb      # 稳定标识、显示名称及翻译
lib/vsouth_vintage_story/        # 官方接口、认证策略和关联保护
app/controllers/                # 认证页渲染，继承 Discourse 控制器
app/views/                      # 使用原生 no_ember 布局的认证表单
assets/stylesheets/             # 经 Discourse 资源管线加载的局部样式
spec/                           # 认证与关联测试
```

`.editorconfig` 和 `.gitattributes` 统一使用 UTF-8 与 LF 换行。`.gitignore` 排除本地凭据、依赖、缓存和构建产物；可提交的环境变量示例使用 `.env.example` 或 `.env.sample`。

### 测试命令

在已安装本插件且具备测试环境的 Discourse 根目录运行：

```sh
LOAD_PLUGINS=1 bin/rspec plugins/discourse-vsouth/spec
```

也可在本插件根目录运行独立契约测试。此模式加载实际 Discourse 源码中的认证基类、关联模型及 `no_ember` 布局，使用 ActionController / ActionView 渲染表单，以 SQLite 和内存替身替代完整应用、PostgreSQL 和 Redis 环境。宿主的控制器回调和资源辅助方法使用替身。以下命令适用于 Linux / WSL 的 Ruby 3.2 环境；依赖仅用于独立测试：

```sh
gem install --user-install activerecord -v '~> 7.2.0'
gem install --user-install actionpack -v '~> 7.2.0'
gem install --user-install sqlite3 -v '~> 1.7'
gem install --user-install omniauth -v '~> 2.1'
gem install --user-install rspec webmock
DISCOURSE_SOURCE=/path/to/discourse ruby -S rspec spec
```

在插件根目录运行格式与静态检查：

```sh
gem install --user-install syntax_tree rubocop-discourse
ruby -S stree check plugin.rb 'lib/**/*.rb' 'app/**/*.rb' 'spec/**/*.rb'
ruby -S rubocop
```

### 验证范围与限制

独立契约测试覆盖绑定、登录、解绑、冲突回滚、凭据不入库、TOTP 重试、防重放、错误响应和限流错误处理，也验证默认翻译、自定义名称的 HTML 转义、原生布局渲染及改名后已有绑定仍可登录。官方请求均由 WebMock 模拟。

目前已在 WSL Ruby 3.2 环境通过独立契约测试与静态检查，尚未完成完整 Discourse Rails / 浏览器端到端测试、主题及移动端视觉验证、PostgreSQL 并发测试或真实游戏账号联调；独立测试不能替代这些验证。完整测试环境的 Ruby、Rails 等版本要求以所使用的 Discourse 版本为准。

## 参考

- 项目仓库：<https://github.com/vscn-studio/discourse-vsouth>
- [MVL](https://github.com/scgm0/MVL)：`MVL/Src/UI/Window/LoginWindow.cs`
- [vsmoddb](https://github.com/anegostudios/vsmoddb)：`login.php`、`lib/user.php`

MVL 和 vsmoddb 均采用 MIT License。两者的原始版权声明、许可全文及免责声明保留在 [第三方版权声明](THIRD_PARTY_NOTICES.md)，随本项目一同分发。
