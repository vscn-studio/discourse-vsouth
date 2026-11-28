# frozen_string_literal: true

return unless ENV["DISCOURSE_SOURCE"]

# Exercise the real ActionController/ActionView render path and Discourse's
# no_ember layout. Host-only callbacks and asset helpers are test doubles;
# theme resolution and compiled assets still need a full Discourse test run.
class ApplicationController < ActionController::Base
  append_view_path File.join(ENV.fetch("DISCOURSE_SOURCE"), "app/views")

  %i[
    preload_json
    check_xhr
    redirect_to_login_if_required
    redirect_to_profile_if_required
    verify_authenticity_token
  ].each do |callback|
    define_method(callback) {}
    before_action callback
  end

  def conditionally_allow_site_embedding
  end
  after_action :conditionally_allow_site_embedding

  around_action { |_, action| I18n.with_locale(SiteSetting.default_locale) { action.call } }

  def self.requires_plugin(_name)
  end

  helper do
    def html_lang
      I18n.locale.to_s.tr("_", "-")
    end

    def customization_disabled?
      true
    end

    def allow_plugins?
      false
    end
    alias_method :allow_third_party_plugins?, :allow_plugins?
    alias_method :mobile_view?, :allow_plugins?
    alias_method :rtl?, :allow_plugins?
    alias_method :staff?, :allow_plugins?
    alias_method :admin?, :allow_plugins?
    alias_method :current_user, :allow_plugins?

    def theme_id
      nil
    end

    def application_logo_url
      nil
    end

    def path(value)
      "#{Discourse.base_path}#{value}"
    end

    def replace_plugin_html(_key, &block)
      capture(&block)
    end

    def discourse_stylesheet_link_tag(name, **_options)
      tag.link(rel: "stylesheet", href: "/stylesheets/#{name}.css")
    end

    %i[
      discourse_csrf_tags
      discourse_theme_color_meta_tags
      discourse_color_scheme_meta_tag
      discourse_color_scheme_stylesheets
      canonical_link_tag
      render_sitelinks_search_tag
      discourse_pageview_tracking_meta_tags
      preload_script
    ].each { |name| define_method(name) { |*_args| nil } }
  end
end

module Discourse
  module VERSION
    STRING = "test"
  end

  def self.git_version
    "test"
  end

  def self.base_url
    "http://community.example#{base_path}"
  end

  def self.find_plugin_css_assets(**_options)
    []
  end
end

class ContentSecurityPolicy
  def self.policy(_theme_id, **_options)
    "script-src 'self'; frame-ancestors 'self'"
  end
end
