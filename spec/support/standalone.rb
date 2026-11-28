# frozen_string_literal: true

# Run the plugin contract tests against the supplied Discourse auth classes
# without booting the full Rails app, PostgreSQL, Redis or the Discourse frontend.
return unless ENV["DISCOURSE_SOURCE"]

gem "activerecord", "~> 7.2.0"
require "active_record"
require "active_support/all"
require "omniauth"
require "rack/mock"
require "rspec"
require "ostruct"
require "action_controller"

Time.zone = "UTC"
I18n.load_path += Dir[File.expand_path("../../config/locales/*.yml", __dir__)]
I18n.available_locales = %i[en zh_CN]
I18n.locale = :en

module Discourse
  class InvalidAccess < StandardError
    attr_reader :custom_message, :custom_message_params

    def initialize(message = nil, _object = nil, options = {})
      super(message)
      @custom_message = options[:custom_message]
      @custom_message_params = options[:custom_message_params]
    end
  end

  class << self
    attr_accessor :base_prefix

    def cache
      @cache ||= ActiveSupport::Cache::MemoryStore.new
    end

    def redis
      @redis ||= RedisDouble.new
    end

    def base_path(default = "")
      base_prefix.presence || default
    end
  end

  class RedisDouble
    def initialize
      @store = ActiveSupport::Cache::MemoryStore.new
    end

    def get(key)
      @store.read(key)
    end

    def getdel(key)
      value = get(key)
      del(key)
      value
    end

    def setex(key, seconds, value)
      @store.write(key, value, expires_in: seconds)
    end

    def del(key)
      @store.delete(key)
    end

    def clear
      @store.clear
    end
  end
end

class RateLimiter
  class LimitExceeded < StandardError
  end

  def initialize(*args)
  end

  def performed!
    true
  end
end

SiteSetting = OpenStruct.new
module Auth
end

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table(:users) do |table|
    table.string :email
    table.boolean :staged, default: false
  end
  create_table(:user_associated_accounts) do |table|
    table.string :provider_name, null: false
    table.string :provider_uid, null: false
    table.integer :user_id
    table.json :info, default: {}
    table.json :credentials, default: {}
    table.json :extra, default: {}
    table.datetime :last_used
    table.timestamps
  end
  add_index :user_associated_accounts, %i[provider_name provider_uid], unique: true
  add_index :user_associated_accounts, %i[provider_name user_id], unique: true
end

class User < ActiveRecord::Base
end

def Fabricate(_name, **attributes)
  User.create!(attributes)
end

source = ENV.fetch("DISCOURSE_SOURCE")
require File.join(source, "lib/auth/authenticator")
require File.join(source, "lib/auth/result")
require File.join(source, "lib/auth/managed_authenticator")
require File.join(source, "app/models/user_associated_account")

require_relative "../../lib/vsouth_vintage_story"
require_relative "standalone_controller"
require_relative "../../app/controllers/vsouth_vintage_story/login_controller"
require_relative "../../lib/vsouth_vintage_story/client"
require_relative "../../lib/vsouth_vintage_story/omniauth_strategy"
require_relative "../../lib/vsouth_vintage_story/authenticator"
require_relative "../../lib/vsouth_vintage_story/connection_guard"

RSpec.configure do |config|
  config.before do
    UserAssociatedAccount.delete_all
    User.delete_all
    Discourse.cache.clear
    Discourse.redis.clear
    Discourse.base_prefix = nil
  end
end
