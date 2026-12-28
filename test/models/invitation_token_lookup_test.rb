# frozen_string_literal: true

require 'test_helper'

class InvitationTokenLookupTest < ActiveSupport::TestCase
  setup do
    @create_resource_on_invitation = User.create_resource_on_invitation
    @supersede_other_invitations_on_accept = User.supersede_other_invitations_on_accept
    User.supersede_other_invitations_on_accept = false
  end

  teardown do
    User.create_resource_on_invitation = @create_resource_on_invitation
    User.supersede_other_invitations_on_accept = @supersede_other_invitations_on_accept
  end

  [false, true].each do |create_resource|
    test "an old independent invitation cannot restore an email after acceptance with create_resource_on_invitation=#{create_resource}" do
      User.create_resource_on_invitation = create_resource
      first_token = User.invite!(email: 'old@example.com').raw_invitation_token
      second_token = User.invite!(email: 'old@example.com').raw_invitation_token
      user = User.accept_invitation!(
        invitation_token: first_token,
        password: '123456789',
        password_confirmation: '123456789'
      )
      assert_empty user.errors
      invitation = User.find_by_invitation_token(second_token, true).current_invitation

      change_email(user)

      assert_rejected_invitation(user, invitation, second_token)
    end
  end

  %i[encrypted legacy].each do |format|
    test "an old #{format} invitation to an existing account cannot restore its email" do
      user = User.create!(email: 'old@example.com', password: '123456789', confirmed_at: Time.now.utc)
      invitation, token = invite_existing_user(user, format)

      change_email(user)

      assert_rejected_invitation(user, invitation, token)
    end

    test "a matching #{format} invitation does not assign invite keys to an existing account" do
      user = User.create!(email: 'old@example.com', password: '123456789', confirmed_at: Time.now.utc)
      invitation, token = invite_existing_user(user, format)
      User.any_instance.expects(:email=).never

      found = User.find_by_invitation_token(token, true)
      assert_equal user, found
      refute_predicate found, :changed?

      accepted = User.accept_invitation!(invitation_token: token)

      assert_empty accepted.errors
      refute_predicate invitation.reload, :pending?
      assert_equal 'old@example.com', accepted.reload.email
      assert accepted.valid_password?('123456789')
    end
  end

  test 'all configured invite keys must still match an existing account' do
    User.stubs(:invite_key).returns(email: Devise.email_regexp, username: /\A.+\z/)
    user = User.create!(email: 'old@example.com', username: 'old-name', password: '123456789', confirmed_at: Time.now.utc)
    invitation, token = invite_existing_user(user, :encrypted)
    user.update!(username: 'new-name')

    assert_rejected_invitation(user, invitation, token)
    assert_equal 'new-name', user.reload.username
  end

  private

  def invite_existing_user(user, format)
    if format == :legacy
      raw, encrypted = Devise.token_generator.generate(DeviseInvitable::Invitation, :invitation_token)
      invitation = DeviseInvitable::Invitation.create!(
        invitable: user,
        invitation_token: encrypted,
        invitation_created_at: Time.now.utc,
        invitation_sent_at: Time.now.utc,
        invite_key: {email: ' Old@Example.COM '}
      )
      [invitation, raw]
    else
      user.invite!
      [user.current_invitation, user.raw_invitation_token]
    end
  end

  def change_email(user)
    user = User.find(user.id)
    user.bio = 'Registered user'
    user.update!(email: 'new@example.com')
    assert user.confirm
    assert_equal 'new@example.com', user.reload.email
  end

  def assert_rejected_invitation(user, invitation, token)
    original_attributes = user.reload.attributes
    assert_nil User.find_by_invitation_token(token, true)

    rejected = User.accept_invitation!(invitation_token: token)

    assert_equal [{error: :invalid}], rejected.errors.details[:invitation_token]
    assert_equal original_attributes, user.reload.attributes
    assert_predicate invitation.reload, :pending?
    refute_nil invitation.invitation_token
    refute rejected.after_invitation_accepted_callback_works
  end
end
