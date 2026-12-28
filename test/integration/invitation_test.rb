require 'test_helper'
require 'integration_tests_helper'

class InvitationTest < ActionDispatch::IntegrationTest
  def teardown
    Capybara.reset_sessions!
  end

  def send_invitation(url = new_user_invitation_path, &block)
    visit url

    fill_in 'user_email', with: 'user@test.com'
    yield if block_given?
    click_button 'Send an invitation'
  end

  def set_password(options = {}, &block)
    unless options[:visit] == false
      visit accept_user_invitation_path(invitation_token: options[:invitation_token])
    end

    fill_in 'user_password', with: '987654321'
    fill_in 'user_password_confirmation', with: '987654321'
    yield if block_given?
    click_button options[:button] || 'Set my password'
  end

  test 'not authenticated user should be able to send a free invitation' do
    send_invitation new_free_invitation_path
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
  end

  test 'not authenticated user should not be able to send an invitation' do
    get new_user_invitation_path
    assert_redirected_to new_user_session_path
  end

  test 'authenticated user should be able to send an invitation' do
    sign_in_as_user

    send_invitation
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
  end

  test 'authenticated user with existing email should receive an error message' do
    user = create_full_user
    sign_in_as_user(user)
    send_invitation do
      fill_in 'user_email', with: user.email
    end

    assert_equal user_invitation_path, current_path
    assert page.has_css?("input[type=text][value='#{user.email}']")
    assert page.has_css?('#error_explanation li', text: 'Email has already been taken')
  end

  test 'authenticated user should not be able to visit edit invitation page' do
    sign_in_as_user

    visit accept_user_invitation_path

    assert_equal root_path, current_path
  end

  test 'invited user without password should not be able to sign in' do
    user = User.invite!(email: 'valid@email.com')
    user.password = 'test'
    sign_in_as_user user

    assert_equal new_user_session_path, current_path
    assert page.has_css?('p#alert', text: 'You have a pending invitation, accept it to finish creating your account.')
  end

  test 'invited user with password should not be able to sign in' do
    user = User.invite!(email: 'valid@email.com')
    user.password = '987654321'
    user.save
    sign_in_as_user user

    assert_equal new_user_session_path, current_path
    assert page.has_css?('p#alert', text: 'You have a pending invitation, accept it to finish creating your account.')
  end

  test 'not authenticated user with invalid invitation token should not be able to set his password' do
    user = User.invite!(email: 'valid@email.com')
    user.accept_invitation!
    visit accept_user_invitation_path(invitation_token: 'invalid_token')

    assert_equal root_path, current_path
    assert page.has_css?('p#alert', text: 'The invitation token provided is not valid!')
  end

  test 'not authenticated user with valid invitation token but invalid password should not be able to set his password' do
    user = User.invite!(email: 'valid@email.com')
    set_password invitation_token: Thread.current[:token] do
      fill_in 'Password confirmation', with: 'other_password'
    end
    assert_equal user_invitation_path, current_path
    assert page.has_css?('#error_explanation li', text: /Password .*doesn['’]t match/)
    assert !user.confirmed?
  end

  test 'not authenticated user with valid data should be able to change his password' do
    user = User.invite!(email: 'valid@email.com')
    set_password invitation_token: Thread.current[:token]

    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'Your password was set successfully. You are now signed in.')
    assert user.reload.valid_password?('987654321')
    assert user.confirmed?
  end

  test 'after entering invalid data user should still be able to set his password' do
    user = User.invite!(email: 'valid@email.com')
    set_password invitation_token: Thread.current[:token] do
      fill_in 'Password confirmation', with: 'other_password'
    end
    assert_equal user_invitation_path, current_path
    assert page.has_css?('#error_explanation')

    set_password visit: false
    assert page.has_css?('p#notice', text: 'Your password was set successfully. You are now signed in.')
    assert user.reload.valid_password?('987654321')
  end

  test 'sign in user automatically after setting it\'s password if config.allow_insecure_sign_in_after_accept is true' do
    original_option_value = Devise.allow_insecure_sign_in_after_accept
    Devise.allow_insecure_sign_in_after_accept = true

    User.invite!(email: 'valid@email.com')
    set_password invitation_token: Thread.current[:token]

    assert_equal root_path, current_path
    Devise.allow_insecure_sign_in_after_accept = original_option_value
  end

  test 'does not sign in user automatically after setting it\'s password if config.allow_insecure_sign_in_after_accept is false' do
    original_option_value = Devise.allow_insecure_sign_in_after_accept
    Devise.allow_insecure_sign_in_after_accept = false

    User.invite!(email: 'valid@email.com')
    set_password invitation_token: Thread.current[:token]

    assert_equal new_user_session_path, current_path
    Devise.allow_insecure_sign_in_after_accept = original_option_value
  end

  test 'does not sign in an already provisioned user when accepting another invitation' do
    original_create_resource = User.create_resource_on_invitation
    original_supersede = User.supersede_other_invitations_on_accept
    User.create_resource_on_invitation = false
    User.supersede_other_invitations_on_accept = false

    first_invited = User.invite!(email: 'valid@email.com')
    first_token = first_invited.raw_invitation_token
    second_invited = User.invite!(email: 'valid@email.com')
    second_token = second_invited.raw_invitation_token
    user = User.accept_invitation!(
      invitation_token: first_token,
      password: '123456789',
      password_confirmation: '123456789'
    )

    set_password invitation_token: second_token

    assert_equal new_user_session_path, current_path
    assert user.reload.valid_password?('123456789')
    refute user.valid_password?('987654321')
  ensure
    User.create_resource_on_invitation = original_create_resource
    User.supersede_other_invitations_on_accept = original_supersede
  end

  test 'clear token and set invitation_accepted_at after recover password instead of accept_invitation' do
    user = User.invite!(email: 'valid@email.com')

    visit new_user_password_path
    fill_in 'user_email', with: 'valid@email.com'
    find('input[type="submit"]').click

    visit edit_user_password_path(reset_password_token: Thread.current[:token])
    set_password visit: false, button: 'Change my password'

    user.reload
    assert_nil user.invitation_token
    assert user.invitation_accepted_at
  end

  test 'an old invitation cannot restore a confirmed email change over HTTP' do
    original_create_resource = User.create_resource_on_invitation
    original_supersede = User.supersede_other_invitations_on_accept
    User.create_resource_on_invitation = false
    User.supersede_other_invitations_on_accept = false

    first_token = User.invite!(email: 'old@example.com').raw_invitation_token
    second_token = User.invite!(email: 'old@example.com').raw_invitation_token
    user = User.accept_invitation!(
      invitation_token: first_token,
      password: '123456789',
      password_confirmation: '123456789'
    )
    user = User.find(user.id)
    user.bio = 'Registered user'
    user.update!(email: 'new@example.com')
    assert user.confirm
    assert_equal 'new@example.com', user.reload.email

    get accept_user_invitation_path, params: {invitation_token: second_token}

    assert_redirected_to root_path
    assert_equal 'The invitation token provided is not valid!', flash[:alert]

    put user_invitation_path, params: {user: {invitation_token: second_token}}

    assert_select '#error_explanation', text: /Invitation token is invalid/
    assert_equal 'new@example.com', user.reload.email
    assert user.valid_password?('123456789')
    assert_no_difference('ActionMailer::Base.deliveries.size') do
      User.send_reset_password_instructions(email: 'old@example.com')
    end
  ensure
    User.create_resource_on_invitation = original_create_resource
    User.supersede_other_invitations_on_accept = original_supersede
  end

  test 'user with invites left should be able to send an invitation' do
    User.stubs(:invitation_limit).returns(1)

    user = create_full_user
    user.invitation_limit = 1
    user.save!
    sign_in_as_user(user)

    assert_difference 'User.count' do
      send_invitation
    end
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
    user = User.find(user.id)
    assert !user.has_invitations_left?
  end

  test 'user with no invites left should not be able to send an invitation' do
    User.stubs(:invitation_limit).returns(1)

    user = create_full_user
    user.invitation_limit = 0
    user.save!
    sign_in_as_user(user)

    assert_no_difference 'User.count' do
      send_invitation
    end
    assert_equal user_invitation_path, current_path
    assert page.has_css?('p#alert', text: 'No invitations remaining')
  end

  test 'user with nil invitation_limit should default to User.invitation_limit' do
    User.stubs(:invitation_limit).returns(3)

    user = create_full_user
    assert_nil user[:invitation_limit]
    assert_equal 3, user.invitation_limit
    sign_in_as_user(user)

    send_invitation
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
    user = User.find(user.id)
    assert_equal 2, user.invitation_limit
  end

  test 'should decrement invitation limit for each invitation record' do
    User.stubs(:invitation_limit).returns(3)

    user = create_full_user
    assert_nil user[:invitation_limit]
    assert_equal 3, user.invitation_limit
    sign_in_as_user(user)

    send_invitation
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
    user = User.find(user.id)
    assert_equal 2, user.invitation_limit

    send_invitation
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
    user = User.find(user.id)
    assert_equal 1, user.invitation_limit
  end

  test 'invited_by should be set when user invites someone' do
    user = create_full_user
    sign_in_as_user(user)
    send_invitation

    invited_user = User.where(email: 'user@test.com').first
    assert invited_user
    assert_equal user, invited_user.invited_by
  end

  test 'authenticated user should not be able to send an admin invitation' do
    sign_in_as_user

    get new_admin_path
    assert_redirected_to new_admin_session_path
  end

  test 'custom inviter authentication can redirect without rendering twice' do
    sign_in_as_user

    get new_restricted_invitation_path

    assert_redirected_to root_path
    assert_equal 'You are not authorized to access this page', flash[:alert]
  end

  test 'boolean inviter authentication uses the signed in resource as inviter' do
    inviter = User.create!(
      email: 'boolean-inviter@example.com',
      password: '123456',
      password_confirmation: '123456'
    )

    post boolean_inviter_invitation_path, params: { user: { email: 'boolean-invitee@example.com' } }

    assert_equal inviter, User.find_by!(email: 'boolean-invitee@example.com').invited_by
  end

  test 'authenticated admin should be able to send an admin invitation' do
    admin = Admin.create(email: 'admin@test.com', password: '123456', password_confirmation: '123456')
    sign_in_as_user admin

    send_invitation new_admin_path
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
  end

  test 'authenticated admin should be redirected to own page after send a free invitation' do
    admin = Admin.create(email: 'admin@test.com', password: '123456', password_confirmation: '123456')
    sign_in_as_user admin

    send_invitation new_free_invitation_path
    assert_equal root_path, current_path
    assert page.has_css?('p#notice', text: 'An invitation email has been sent to user@test.com.')
  end
end
