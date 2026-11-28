# frozen_string_literal: true

if ENV["DISCOURSE_SOURCE"]
  require_relative "support/standalone"
else
  require "rails_helper"
end

require "webmock/rspec"

RSpec.configure do |config|
  config.before do
    SiteSetting.vsouth_vintage_story_enabled = true
    SiteSetting.vsouth_vintage_story_name = ""
    SiteSetting.vsouth_vintage_story_login_title = ""
    SiteSetting.vsouth_vintage_story_game_version = "1.22.7"
  end
end
