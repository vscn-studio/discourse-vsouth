# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe VSouthVintageStory::OmniAuthStrategy do
  let(:browser_session) { {} }
  let(:downstream) do
    ->(env) { [200, { "content-type" => "application/json" }, [env["omniauth.auth"].to_json]] }
  end
  let(:strategy) { described_class.new(downstream) }
  let(:login_url) { "https://auth3.vintagestory.at/v2/gamelogin" }

  before do
    SiteSetting.default_locale = "en"
    allow(downstream).to receive(:call).and_call_original
    @old_config =
      %i[
        test_mode
        before_request_phase
        before_callback_phase
        request_validation_phase
        on_failure
        allowed_request_methods
      ].to_h { |key| [key, OmniAuth.config.public_send(key)] }
    OmniAuth.config.test_mode = false
    OmniAuth.config.before_request_phase = nil
    OmniAuth.config.before_callback_phase = nil
    OmniAuth.config.request_validation_phase = nil
    OmniAuth.config.allowed_request_methods = [:post]
    OmniAuth.config.on_failure = ->(env) { [403, {}, [env["omniauth.error.type"].to_s]] }
    stub_request(:get, "https://api.vintagestory.at/latestunstable.txt").to_return(body: "1.22.7")
  end

  after { @old_config.each { |key, value| OmniAuth.config.public_send("#{key}=", value) } }

  def call_strategy(path, params = {}, prefix: "", method: "POST", session: browser_session)
    env =
      Rack::MockRequest.env_for("http://community.example#{path}", method: method, params: params)
    env["rack.session"] = session
    env["SCRIPT_NAME"] = prefix
    env["REMOTE_ADDR"] = "127.0.0.1"
    status, headers, body = strategy.call(env)
    chunks = []
    body.each { |chunk| chunks << chunk }
    [status, headers, chunks]
  ensure
    body.close if body.respond_to?(:close)
  end

  def start_flow(prefix: "", origin: nil)
    response = call_strategy("/auth/vintage_story", { "origin" => origin }.compact, prefix: prefix)
    expect(response[0]).to eq(200)
    response[2].join[/name="state" value="([a-f0-9]+)"/, 1]
  end

  def submit(state, **params)
    call_strategy(
      "/auth/vintage_story/callback",
      {
        "state" => state,
        "vsouth_game_email" => "player@example.com",
        "password" => "secret",
      }.merge(params.stringify_keys),
    )
  end

  it "returns only the verified game identity to the native callback and preserves reconnect" do
    browser_session[:auth_reconnect] = true
    state = start_flow(origin: "/t/example/42")
    stub_request(:post, login_url).to_return(
      body: {
        valid: 1,
        uid: "game-uid",
        playername: "Player",
        sessionkey: "secret-session",
      }.to_json,
    )

    response = submit(state)
    auth = JSON.parse(response[2].join)
    expect(auth["uid"]).to eq("game-uid")
    expect(auth["info"]["nickname"]).to eq("Player")
    expect(response[2].join).not_to include("secret-session")
    expect(browser_session[:auth_reconnect]).to eq(true)
    expect(submit(state)[0]).to eq(403)
  end

  it "keeps the two-step challenge on the server and preserves the origin through a retry" do
    state = start_flow(origin: "/t/example/42")
    stub_request(:post, login_url).to_return(
      body: { valid: 0, reason: "requiretotpcode", prelogintoken: "challenge-secret" }.to_json,
    )
    response = submit(state)
    html = response[2].join
    expect(html).to include("authenticator app")
    expect(html).not_to include("challenge-secret")
    expect(html).not_to include('value="secret"', 'value="player@example.com"')
    retry_state = html[/name="state" value="([a-f0-9]+)"/, 1]
    login =
      stub_request(:post, login_url).with(
        body: hash_including("totpcode" => "123456", "prelogintoken" => "challenge-secret"),
      ).to_return(body: { valid: 1, uid: "game-uid", playername: "Player" }.to_json)

    expect(submit(retry_state, totpcode: "123456")[2].join).to include("game-uid")
    expect(downstream).to have_received(:call).with(
      hash_including("omniauth.origin" => "/t/example/42"),
    )
    expect(login).to have_been_requested
  end

  it "rejects callbacks without the browser state before contacting the auth service" do
    expect(submit("forged")[0]).to eq(403)
    expect(a_request(:post, login_url)).not_to have_been_made
  end

  it "rejects expired forms" do
    state = start_flow
    Discourse.redis.del("vsouth_vintage_story/flow/#{state}")
    expect(submit(state)[0]).to eq(403)
    expect(a_request(:post, login_url)).not_to have_been_made
  end

  it "rejects a valid flow token submitted by another browser" do
    state = start_flow
    response = call_strategy("/auth/vintage_story/callback", { "state" => state }, session: {})
    expect(response[0]).to eq(403)
    expect(a_request(:post, login_url)).not_to have_been_made
  end

  it "rejects GET callbacks even with the right browser state" do
    state = start_flow
    response = call_strategy("/auth/vintage_story/callback", { "state" => state }, method: "GET")
    expect(response[0]).to eq(403)
    expect(a_request(:post, login_url)).not_to have_been_made
  end

  [
    { valid: 0, reason: "wrongpassword" },
    { valid: 1, uid: "", playername: "Player" },
    { valid: 1, uid: "game-uid", playername: nil },
  ].each do |payload|
    it "does not authenticate an unsuccessful or incomplete identity: #{payload.inspect}" do
      state = start_flow
      stub_request(:post, login_url).to_return(body: payload.to_json)
      response = submit(state)
      expect(downstream).not_to have_received(:call)
      expect(response[2].join).to include("Login failed")
      expect(response[2].join).to include('name="state"')
    end
  end

  it "renders a retry form without authenticating when the official service times out" do
    state = start_flow
    stub_request(:post, login_url).to_timeout
    expect(submit(state)[2].join).to include("temporarily unavailable")
    expect(downstream).not_to have_received(:call)
  end

  it "renders the form in the community's default language without changing the thread locale" do
    SiteSetting.default_locale = "zh_CN"
    response = call_strategy("/auth/vintage_story")
    expect(response[2].join).to include("使用复古物语登录", 'lang="zh-CN"')
    expect(I18n.locale).to eq(:en)
  end

  it "renders the callback URL correctly when Discourse is installed in a subfolder" do
    allow(Discourse).to receive(:base_path).and_return("/forum")
    response = call_strategy("/auth/vintage_story", {}, prefix: "/forum")
    expect(response[2].join).to include('action="/forum/auth/vintage_story/callback"')
    expect(response[2].join).to include('href="/forum" class="btn btn-flat"')
    expect(response[1]["cache-control"]).to eq("no-store")
  end

  it "renders the native community layout and keeps credential form protections" do
    SiteSetting.title = "Example Community"
    response = call_strategy("/auth/vintage_story")
    html = Nokogiri.HTML5(response[2].join)

    expect(html.at_css("header.d-header").text).to include("Example Community")
    expect(html.at_css("#main-outlet .vsouth-login .btn-primary").text).to eq("Continue")
    expect(html.css('link[rel="stylesheet"]')).not_to be_empty
    expect(html.at_css(".vsouth-login input[name=vsouth_game_email]")["value"]).to be_nil
    expect(response[1]["referrer-policy"]).to eq("no-referrer")
    expect(response[1]["x-frame-options"]).to eq("DENY")
    expect(response[1]["content-security-policy"]).to include(
      "script-src",
      ", form-action 'self'; frame-ancestors 'none'",
    )
  end

  it "escapes custom names and titles while keeping the authentication URL stable" do
    SiteSetting.vsouth_vintage_story_name = '<img src=x onerror="alert(1)">'
    SiteSetting.vsouth_vintage_story_login_title = "<script>alert(2)</script>"
    response = call_strategy("/auth/vintage_story")
    html = Nokogiri.HTML5(response[2].join)

    expect(html.at_css("title").text).to eq(SiteSetting.vsouth_vintage_story_login_title)
    expect(html.at_css(".vsouth-login h1").text).to eq(SiteSetting.vsouth_vintage_story_login_title)
    expect(html.at_css(".vsouth-login__description").text).to include(
      SiteSetting.vsouth_vintage_story_name,
    )
    expect(html.css(".vsouth-login script, .vsouth-login img")).to be_empty
    expect(html.at_css("form")["action"]).to eq("/auth/vintage_story/callback")
  end

  it "stops before making an official login request when the rate limit is exceeded" do
    state = start_flow
    allow_any_instance_of(RateLimiter).to receive(:performed!).and_raise(RateLimiter::LimitExceeded)
    expect(submit(state)[0]).to eq(429)
    expect(a_request(:post, login_url)).not_to have_been_made
  end
end
