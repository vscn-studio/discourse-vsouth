# frozen_string_literal: true

module VSouthVintageStory
  module ConnectionGuard
    def connect
      return super unless authenticator.name == PROVIDER_NAME

      # Core revokes the previous association before calling after_authenticate.
      # Roll that deletion back if the new identity belongs to someone else.
      current_user.with_lock { super }
    end
  end
end
