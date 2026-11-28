# frozen_string_literal: true

# name: discourse-vsouth
# about: Adds Vintage Story account login and account association to Discourse.
# version: 0.2
# authors: HansJack
# url: https://github.com/vscn-studio/discourse-vsouth

enabled_site_setting :vsouth_vintage_story_enabled

# Register before Rails compiles its parameter filters during initialization.
Rails.application.config.filter_parameters += %i[vsouth_game_email totpcode prelogintoken]

require_relative "lib/vsouth_vintage_story"
require_relative "lib/vsouth_vintage_story/client"
require_relative "lib/vsouth_vintage_story/omniauth_strategy"
require_relative "lib/vsouth_vintage_story/authenticator"
require_relative "lib/vsouth_vintage_story/connection_guard"

register_svg_icon "gamepad"
register_asset "stylesheets/common/vsouth-login.scss"

auth_provider authenticator: VSouthVintageStory::Authenticator.new,
              pretty_name_setting: "vsouth_vintage_story_name",
              title_setting: "vsouth_vintage_story_login_title",
              icon: "gamepad"

after_initialize do
  require_relative "app/controllers/vsouth_vintage_story/login_controller"

  reloadable_patch do
    ::Users::AssociateAccountsController.prepend VSouthVintageStory::ConnectionGuard
  end
end
