# frozen_string_literal: true

module VSouthVintageStory
  class LoginController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    layout "no_ember"
    prepend_view_path File.expand_path("../../views", __dir__)

    skip_before_action :preload_json,
                       :check_xhr,
                       :redirect_to_login_if_required,
                       :redirect_to_profile_if_required

    # No public route: only OmniAuth dispatches here after its initial CSRF
    # check or our callback's single-use, browser-bound state verification.
    skip_before_action :verify_authenticity_token, only: :show
    skip_after_action :conditionally_allow_site_embedding

    def show
      form = request.env.fetch(FORM_ENV)
      response.headers["Cache-Control"] = "no-store"
      response.headers["Pragma"] = "no-cache"
      response.headers["Referrer-Policy"] = "no-referrer"
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["X-Frame-Options"] = "DENY"
      # Keep Discourse's script/CDN/theme policy, with an additional policy that
      # forbids framing and restricts credential submissions to this origin.
      response.headers[
        "Content-Security-Policy"
      ] = "#{ContentSecurityPolicy.policy(@theme_id, path_info: request.path)}, " \
        "form-action 'self'; frame-ancestors 'none'"

      render template: "vsouth_vintage_story/login/show",
             formats: [:html],
             status: form.fetch(:status),
             locals: form.slice(:state, :callback_path, :error).merge(hide_auth_buttons: true)
    end
  end
end
