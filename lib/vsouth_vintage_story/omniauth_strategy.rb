# frozen_string_literal: true

require "digest"
require "securerandom"
require "omniauth"

module VSouthVintageStory
  class OmniAuthStrategy
    include OmniAuth::Strategy

    SESSION_KEY = "vsouth_vintage_story_state"
    FLOW_TTL = 10.minutes

    option :name, PROVIDER_NAME

    def request_phase
      render_form
    end

    def callback_phase
      # The game login is a credential exchange. Bind the local form to the
      # browser that started it before accepting any game credentials.
      state = request.params["state"].to_s
      expected = session.delete(SESSION_KEY).to_s
      if !request.post? || state.empty? || expected.empty? ||
           !Rack::Utils.secure_compare(state, expected)
        return fail!(:csrf_detected)
      end

      flow = consume_flow(state)
      return fail!(:csrf_detected) unless flow

      email = request.params["vsouth_game_email"].to_s.strip
      password = request.params["password"].to_s
      totpcode = request.params["totpcode"].to_s.strip
      if email.empty? || email.bytesize > 254 || password.empty? || password.bytesize > 1024 ||
           !totpcode.match?(/\A(?:\d{6})?\z/)
        return render_form(error: "invalid_input", prelogintoken: flow["prelogintoken"])
      end

      rate_limit!(email)
      payload =
        Client.new.login(
          email: email,
          password: password,
          totpcode: totpcode,
          prelogintoken: flow["prelogintoken"].to_s,
        )

      if payload["valid"] == 1 && valid_identity?(payload)
        @identity = payload.slice("uid", "playername")
        super
      elsif %w[requiretotpcode wrongtotpcode].include?(payload["reason"])
        token = payload["prelogintoken"] || flow["prelogintoken"]
        token = nil unless token.is_a?(String) && token.bytesize <= 4096
        render_form(error: payload["reason"], prelogintoken: token)
      else
        render_form(error: "authentication_failed")
      end
    rescue Client::Unavailable
      render_form(error: "unavailable")
    rescue RateLimiter::LimitExceeded
      render_form(error: "rate_limited", status: 429)
    end

    uid { @identity.fetch("uid") }
    info { { name: @identity["playername"], nickname: @identity["playername"] } }

    private

    def valid_identity?(payload)
      payload["uid"].is_a?(String) && payload["uid"].bytesize.between?(1, 255) &&
        payload["playername"].is_a?(String) && payload["playername"].bytesize.between?(1, 255)
    end

    def rate_limit!(email)
      ip = ActionDispatch::Request.new(env).remote_ip
      email_hash = Digest::SHA256.hexdigest(email.downcase)
      RateLimiter.new(nil, "vsouth_vintage_story/ip/#{ip}", 20, 10.minutes).performed!
      RateLimiter.new(nil, "vsouth_vintage_story/email/#{email_hash}", 10, 10.minutes).performed!
    end

    def render_form(error: nil, prelogintoken: nil, status: 200)
      session["omniauth.origin"] = env["omniauth.origin"] if env["omniauth.origin"].present?
      old_state = session[SESSION_KEY]
      Discourse.redis.del(flow_key(old_state)) if old_state

      state = SecureRandom.hex(32)
      session[SESSION_KEY] = state
      Discourse.redis.setex(flow_key(state), FLOW_TTL, { prelogintoken: prelogintoken }.to_json)
      # Dispatch with the original request so Discourse resolves the current
      # user's locale, theme, color scheme and asset URLs as on native pages.
      env[FORM_ENV] = { state: state, callback_path: callback_path, error: error, status: status }
      LoginController.action(:show).call(env)
    ensure
      env.delete(FORM_ENV)
    end

    def consume_flow(state)
      # Atomically consume the flow, including across different app workers.
      raw = Discourse.redis.getdel(flow_key(state))
      JSON.parse(raw) if raw
    end

    def flow_key(state)
      "vsouth_vintage_story/flow/#{state}"
    end
  end
end
