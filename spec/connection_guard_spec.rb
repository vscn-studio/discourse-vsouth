# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe VSouthVintageStory::ConnectionGuard do
  let(:user) { Fabricate(:user) }
  let(:owner) { Fabricate(:user) }
  let(:authenticator) { VSouthVintageStory::Authenticator.new }

  it "rolls back core's previous-binding deletion when a new binding conflicts" do
    old_identity =
      OmniAuth::AuthHash.new(provider: "vintage_story", uid: "old", info: { nickname: "Old" })
    taken_identity =
      OmniAuth::AuthHash.new(provider: "vintage_story", uid: "taken", info: { nickname: "Taken" })
    authenticator.after_authenticate(old_identity, existing_account: user)
    authenticator.after_authenticate(taken_identity, existing_account: owner)

    core_controller =
      Class.new do
        attr_accessor :authenticator, :current_user, :identity

        def connect
          authenticator.revoke(current_user)
          authenticator.after_authenticate(identity, existing_account: current_user)
        end
      end
    guarded_controller = Class.new(core_controller) { prepend VSouthVintageStory::ConnectionGuard }
    controller = guarded_controller.new
    controller.authenticator = authenticator
    controller.current_user = user
    controller.identity = taken_identity

    expect { controller.connect }.to raise_error(Discourse::InvalidAccess)
    expect(authenticator.after_authenticate(old_identity).user).to eq(user)
    expect(authenticator.after_authenticate(taken_identity).user).to eq(owner)
  end
end
