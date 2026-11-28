# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe VSouthVintageStory::Client do
  subject(:client) { described_class.new }

  let(:login_url) { "https://auth3.vintagestory.at/v2/gamelogin" }
  let(:version_url) { "https://api.vintagestory.at/latestunstable.txt" }

  before { stub_request(:get, version_url).to_return(body: "1.22.7\n") }

  it "sends form encoded credentials and caches the official game version" do
    login =
      stub_request(:post, login_url).with(
        body: {
          email: "player@example.com",
          password: "a+b&c=中文",
          totpcode: "123456",
          prelogintoken: "challenge",
          gameloginversion: "1.22.7",
        },
      ).to_return(body: { valid: 1, uid: "game-uid", playername: "Player" }.to_json)

    2.times do
      result =
        client.login(
          email: "player@example.com",
          password: "a+b&c=中文",
          totpcode: "123456",
          prelogintoken: "challenge",
        )
      expect(result["uid"]).to eq("game-uid")
    end
    expect(login).to have_been_requested.twice
    expect(a_request(:get, version_url)).to have_been_made.once
  end

  it "uses the configured fallback when the version service times out" do
    stub_request(:get, version_url).to_timeout
    login =
      stub_request(:post, login_url).with(
        body: hash_including(gameloginversion: "1.22.7"),
      ).to_return(body: { valid: 0 }.to_json)

    expect(client.login(email: "player@example.com", password: "secret")["valid"]).to eq(0)
    expect(login).to have_been_requested
  end

  it "rejects a success-shaped response with an HTTP failure status" do
    stub_request(:post, login_url).to_return(status: 500, body: { valid: 1, uid: "bad" }.to_json)
    expect { client.login(email: "player@example.com", password: "secret") }.to raise_error(
      described_class::Unavailable,
    )
  end

  ["<html>error</html>", "[]", "null", "x" * 32_769].each do |body|
    it "rejects invalid or excessive responses (#{body.bytesize} bytes)" do
      stub_request(:post, login_url).to_return(body: body)
      expect { client.login(email: "player@example.com", password: "secret") }.to raise_error(
        described_class::Unavailable,
      )
    end
  end
end
