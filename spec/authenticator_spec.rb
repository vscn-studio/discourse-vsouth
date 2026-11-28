# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe VSouthVintageStory::Authenticator do
  subject(:authenticator) { described_class.new }

  let(:user) { Fabricate(:user) }
  let(:other_user) { Fabricate(:user) }
  let(:identity) do
    OmniAuth::AuthHash.new(
      provider: "vintage_story",
      uid: "game-uid",
      info: {
        name: "Player",
        nickname: "Player",
        email: "untrusted@example.com",
      },
      credentials: {
        token: "game-session-secret",
      },
      extra: {
        sessionkey: "game-session-secret",
        password: "secret",
      },
    )
  end

  it "requires registration and binding without creating an orphan association" do
    expect do
      result = authenticator.after_authenticate(identity)
      expect(result.failed?).to eq(true)
      expect(result.failed_reason).to include("connect Vintage Story")
    end.not_to change(UserAssociatedAccount, :count)
  end

  it "binds an existing community user and only persists the UID and player name" do
    result = authenticator.after_authenticate(identity, existing_account: user)
    association =
      UserAssociatedAccount.find_by!(provider_name: "vintage_story", provider_uid: "game-uid")

    expect(result.user).to eq(user)
    expect(association.info).to eq("name" => "Player", "nickname" => "Player")
    expect(association.credentials).to eq({})
    expect(association.extra).to eq({})
    expect(result.email).to be_nil
  end

  it "logs in by UID even after the player changes their name" do
    authenticator.after_authenticate(identity, existing_account: user)
    identity.info.name = "Renamed"
    identity.info.nickname = "Renamed"
    expect(authenticator.after_authenticate(identity).user).to eq(user)
    expect(authenticator.description_for_user(user)).to eq("Renamed")
  end

  it "preserves existing associations when the provider's display name changes" do
    authenticator.after_authenticate(identity, existing_account: user)
    SiteSetting.vsouth_vintage_story_name = "Custom Game Login"

    expect(authenticator.display_name).to eq("Custom Game Login")
    expect(authenticator.name).to eq("vintage_story")
    expect(authenticator.after_authenticate(identity).user).to eq(user)
    expect(
      authenticator.after_authenticate(identity.merge(uid: "unlinked")).failed_reason,
    ).to include("connect Custom Game Login")
    expect {
      authenticator.after_authenticate(identity, existing_account: other_user)
    }.to raise_error(Discourse::InvalidAccess) { |error|
      expect(error.custom_message_params).to eq(provider: "Custom Game Login")
    }
  end

  it "uses the current locale for the default provider name" do
    I18n.with_locale(:zh_CN) do
      expect(authenticator.display_name).to eq("复古物语")
      expect(authenticator.after_authenticate(identity).failed_reason).to include("绑定复古物语")
    end
  end

  it "rejects transferring another user's game identity" do
    authenticator.after_authenticate(identity, existing_account: user)
    expect {
      authenticator.after_authenticate(identity, existing_account: other_user)
    }.to raise_error(Discourse::InvalidAccess) { |error|
      expect(error.custom_message).to eq("vsouth_vintage_story.account_in_use")
    }
    expect(authenticator.after_authenticate(identity).user).to eq(user)
  end

  it "cannot log in after the native association is revoked" do
    authenticator.after_authenticate(identity, existing_account: user)
    authenticator.revoke(user)
    expect(authenticator.after_authenticate(identity).failed?).to eq(true)
  end

  it "never matches another community account by email" do
    Fabricate(:user, email: "untrusted@example.com")
    expect(authenticator.after_authenticate(identity).failed?).to eq(true)
    expect(authenticator.match_by_email).to eq(false)
  end

  it "does not allow a staged account to log in" do
    user.update!(staged: true)
    authenticator.after_authenticate(identity, existing_account: user)
    expect(authenticator.after_authenticate(identity).failed?).to eq(true)
  end

  it "blocks social signup even if after_create_account is called directly" do
    expect { authenticator.after_create_account(user, {}) }.to raise_error(Discourse::InvalidAccess)
  end
end
