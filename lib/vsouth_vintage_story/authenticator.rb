# frozen_string_literal: true

module VSouthVintageStory
  class Authenticator < Auth::ManagedAuthenticator
    def name
      PROVIDER_NAME
    end

    def display_name
      VSouthVintageStory.display_name
    end

    def provider_url
      "https://account.vintagestory.at"
    end

    def enabled?
      SiteSetting.vsouth_vintage_story_enabled
    end

    def match_by_email
      false
    end

    def after_authenticate(auth_token, existing_account: nil)
      uid = auth_token[:uid].to_s
      raise Discourse::InvalidAccess if uid.empty? || uid.bytesize > 255

      UserAssociatedAccount.transaction do
        # Hold the row lock until the surrounding connect transaction commits.
        # A competing first bind is rejected by the unique provider/UID index.
        association = UserAssociatedAccount.lock.find_by(provider_name: name, provider_uid: uid)

        if existing_account && association&.user_id && association.user_id != existing_account.id
          raise Discourse::InvalidAccess.new(
                  nil,
                  nil,
                  custom_message: "vsouth_vintage_story.account_in_use",
                  custom_message_params: {
                    provider: display_name,
                  },
                )
        end

        if !existing_account && (!association&.user || association.user.staged?)
          result = Auth::Result.new
          result.failed = true
          result.failed_reason = VSouthVintageStory.translate("bind_required")
          return result
        end

        # Only keep the verified identifier and player name. Game credentials,
        # email, session keys, signatures and raw responses must never persist.
        association ||= UserAssociatedAccount.new(provider_name: name, provider_uid: uid)
        association.user = existing_account if existing_account
        association.info = auth_token[:info].slice(:name, :nickname)
        association.credentials = {}
        association.extra = {}
        association.last_used = Time.zone.now
        association.save!

        result = Auth::Result.new
        result.user = association.user
        result.name = association.info["name"]
        result.username = association.info["nickname"]
        result.extra_data = { provider: name, uid: uid }
        result
      end
    rescue ActiveRecord::RecordNotUnique
      raise Discourse::InvalidAccess.new(
              nil,
              nil,
              custom_message: "vsouth_vintage_story.account_in_use",
              custom_message_params: {
                provider: display_name,
              },
            )
    end

    def after_create_account(_user, _auth)
      raise Discourse::InvalidAccess.new(
              nil,
              nil,
              custom_message: "vsouth_vintage_story.bind_required",
              custom_message_params: {
                provider: display_name,
              },
            )
    end

    def register_middleware(omniauth)
      omniauth.provider VSouthVintageStory::OmniAuthStrategy
    end
  end
end
