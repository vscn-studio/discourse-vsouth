# frozen_string_literal: true

module VSouthVintageStory
  PLUGIN_NAME = "discourse-vsouth"
  # This key is persisted in existing account associations and must remain stable.
  PROVIDER_NAME = "vintage_story"
  FORM_ENV = "vsouth_vintage_story.form"

  def self.display_name
    SiteSetting.vsouth_vintage_story_name.presence || I18n.t("vsouth_vintage_story.name")
  end

  def self.login_title
    SiteSetting.vsouth_vintage_story_login_title.presence || translate("title")
  end

  def self.translate(key)
    I18n.t("vsouth_vintage_story.#{key}", provider: display_name)
  end
end
