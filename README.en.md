# discourse-vsouth

[简体中文](README.md) | **English**

Adds Vintage Story game account linking and login to Discourse. Players register a community account and link their game account first, then select **Vintage Story** on the community login page.

## Features

- Integrates with Discourse's native login entry and Associated accounts interface for linking, unlinking, and replacing a linked account.
- Uses the official game UID for a one-to-one association, so changing a player name does not break login.
- Supports game account TOTP two-step verification, with Chinese and English authentication pages and messages.
- Provides configurable display names and login button titles. The authentication page uses Discourse's native layout, forms, and buttons, inheriting the community theme, colors, and site logo.
- Unlinked game accounts cannot create community accounts, and matching email addresses do not trigger automatic account merging.
- Successful game authentication continues through Discourse's native login flow. Community activation, approval, suspension, and two-factor authentication requirements still apply.

## Installation

The plugin uses Discourse's existing OmniAuth, database, and Redis services. It requires no additional database tables, runtime gems, or OAuth application credentials.

### Official Docker deployment

In your Discourse deployment directory, merge the following installation step into the existing `hooks.after_code` configuration in `containers/app.yml`, keeping any other plugin installation steps:

```yaml
hooks:
  after_code:
    - exec:
        cd: /var/www/discourse/plugins
        cmd:
          - git clone https://github.com/vscn-studio/discourse-vsouth.git
```

Rebuild from the deployment directory:

```sh
./launcher rebuild app
```

### Local development

Run the following from the Discourse source root, then restart Discourse:

```sh
git clone https://github.com/vscn-studio/discourse-vsouth.git plugins/discourse-vsouth
```

Alternatively, place this project in `plugins/discourse-vsouth`, with `plugin.rb` directly inside that directory.

## Configuration

Search for `vsouth_vintage_story` in the admin site settings:

| Setting | Default | Purpose |
| --- | --- | --- |
| `vsouth_vintage_story_enabled` | `false` | Enable Vintage Story login and account linking |
| `vsouth_vintage_story_name` | Empty | Provider name in associated accounts and authentication messages; defaults to the current language's translation |
| `vsouth_vintage_story_login_title` | Empty | Login button and authentication page title; defaults to the current language's translation |
| `vsouth_vintage_story_game_version` | `1.22.7` | Fallback game version when the official version service is unavailable |

Configure the display name and button title separately, for example “Vintage Story account” and “Log in with your Vintage Story account”. The default name is “复古物语” in Chinese and “Vintage Story” in English. Other messages can be edited in Discourse's **Customize → Text**; search for `vsouth_vintage_story` or `login.vintage_story`. The authentication page follows Discourse's rules for user, anonymous visitor, and default site languages.

`discourse-vsouth` remains the plugin's installation identifier, and `vintage_story` remains the internal provider key stored with account associations. Changing the display name preserves existing links and requires no account migration.

Enable `vsouth_vintage_story_enabled` to activate the plugin. Keep the community's existing registration and login methods available. If using local accounts, keep `enable_local_logins` enabled for initial registration, linking, and account recovery. Production deployments should use HTTPS, and the community server must be able to reach these official services:

| Service | URL |
| --- | --- |
| Game authentication | `https://auth3.vintagestory.at/v2/gamelogin` |
| Game version | `https://api.vintagestory.at/latestunstable.txt` |

The authentication endpoint is fixed to the official HTTPS URL. The game login version is normally fetched from the official version service and cached for one hour. If that service is unavailable, the plugin uses the fallback version; maintain that value as the official API requirements change.

## Player workflow

1. Register and log in to a community account.
2. Open **Preferences → Account → Associated accounts** and connect **Vintage Story** (or the name configured by your administrator).
3. Enter the game account email and password. If two-step verification is enabled, enter the six-digit code from the authenticator app.
4. Follow Discourse's prompts to confirm the association. After logging out, select **Vintage Story** to log in again.

Unlink or replace a game account through Associated accounts as well. If the game account is already linked to another community account, the plugin reports a conflict and preserves the current account's previous association. Unlink the game account from its original community account first.

## Authentication and data

The plugin performs a server-side credential exchange: players enter their game email, password, and verification code on an authentication page hosted by the community. The community server sends these credentials to the official game authentication service over HTTPS. The community server handles the credentials during that request, as explained on the authentication page.

- Association records contain only the official UID, player name, and the provider, community user reference, and timestamps required by Discourse.
- Game emails, passwords, verification codes, game session keys, signatures, and complete official responses are not written to association records.
- Game email and verification code parameters are added to Rails log filtering; passwords use Discourse's existing filters. The plugin does not explicitly log authentication requests or responses.
- Temporary two-step verification `prelogintoken` values are kept only in Redis for up to ten minutes and are never sent to the browser.
- Forms use a single-use state bound to the browser session, expire after ten minutes, and submit callbacks using POST. Authentication attempts are rate-limited by IP and game email separately.
- Database row locks, unique constraints, and transactions protect account associations. A failed replacement rolls back deletion of the previous association.

This implementation follows MVL's game login approach. `vsmoddb` calls `/webprofile` using a `vs_websessionkey` cookie on the official domain. A community on a different domain cannot read that cookie, so this plugin uses the game login endpoint and does not depend on an OAuth redirect flow.

## Development and testing

### Project layout

```text
plugin.rb                       # Plugin entry point and authentication provider registration
config/
  settings.yml                  # Site settings
  locales/                      # Chinese and English translations
lib/vsouth_vintage_story.rb      # Stable identifiers, display names, and translations
lib/vsouth_vintage_story/        # Official API client, authentication strategy, and association guard
app/controllers/                # Authentication page renderer, inheriting the Discourse controller
app/views/                      # Authentication form using the native no_ember layout
assets/stylesheets/             # Scoped styles loaded through the Discourse asset pipeline
spec/                           # Authentication and association tests
```

`.editorconfig` and `.gitattributes` standardize UTF-8 encoding and LF line endings. `.gitignore` excludes local credentials, dependencies, caches, and build output. Use `.env.example` or `.env.sample` for environment variable examples intended for version control.

### Test commands

From a Discourse root with the plugin installed and its test environment configured:

```sh
LOAD_PLUGINS=1 bin/rspec plugins/discourse-vsouth/spec
```

Alternatively, run the standalone contract tests from this plugin's root. This mode loads authentication base classes, the association model, and the `no_ember` layout from actual Discourse source, renders forms through ActionController / ActionView, and uses SQLite and in-memory doubles in place of the full application, PostgreSQL, and Redis. Host controller callbacks and asset helpers are doubles. The following commands target a Linux / WSL Ruby 3.2 environment; these dependencies are only for standalone testing:

```sh
gem install --user-install activerecord -v '~> 7.2.0'
gem install --user-install actionpack -v '~> 7.2.0'
gem install --user-install sqlite3 -v '~> 1.7'
gem install --user-install omniauth -v '~> 2.1'
gem install --user-install rspec webmock
DISCOURSE_SOURCE=/path/to/discourse ruby -S rspec spec
```

Run formatting and static checks from the plugin root:

```sh
gem install --user-install syntax_tree rubocop-discourse
ruby -S stree check plugin.rb 'lib/**/*.rb' 'app/**/*.rb' 'spec/**/*.rb'
ruby -S rubocop
```

### Validation scope and limitations

Standalone contract tests cover linking, login, unlinking, conflict rollback, exclusion of credentials from stored data, TOTP retries, replay prevention, error responses, and rate-limit error handling. They also verify default translations, HTML escaping of custom names, native layout rendering, and continued login after renaming the provider. All official HTTP requests are mocked with WebMock.

The standalone contract tests and static checks have passed under WSL Ruby 3.2. Full Discourse Rails / browser end-to-end tests, visual checks with themes and mobile layouts, PostgreSQL concurrency tests, and authentication with a real game account have not yet been completed. Standalone tests do not replace these checks. Ruby, Rails, and other requirements for the full test environment depend on the Discourse version in use.

## References

- Repository: <https://github.com/vscn-studio/discourse-vsouth>
- [MVL](https://github.com/scgm0/MVL): `MVL/Src/UI/Window/LoginWindow.cs`
- [vsmoddb](https://github.com/anegostudios/vsmoddb): `login.php`, `lib/user.php`

MVL and vsmoddb are licensed under the MIT License. Their original copyright notices, complete license texts, and warranty disclaimers are preserved in [Third-party notices](THIRD_PARTY_NOTICES.md) and distributed with this project.
