require "test_helper"

class AuthenticationPagesTest < ActionDispatch::IntegrationTest
  test "sign-in shows labeled credentials and recovery without app navigation" do
    get new_session_path

    assert_response :success
    assert_select "title", "Sign in · Open Budget"
    assert_select "main nav", count: 0
    assert_select "[data-controller~='sidebar']", count: 0
    assert_select "label[for='email_address']", "Email address"
    assert_select "label[for='password']", "Password"
    assert_select "input#email_address[autocomplete='username'][autofocus]"
    assert_select "input#password[autocomplete='current-password'][maxlength='72']"
    assert_select "button[aria-controls='password'][type='button'][aria-label='Show password'][aria-pressed='false']"
    assert_select "a[href=?]", new_password_path, "Forgot password?"
    assert_select "a[href=?]", new_registration_path, "Sign up"
  end

  test "a failed sign-in keeps the email for one retry and clears the password" do
    email = users(:one).email_address

    assert_no_difference("Session.count") do
      post session_path, params: { email_address: email, password: "incorrect" }
    end

    assert_redirected_to new_session_path
    follow_redirect!
    assert_select "main #alert", text: I18n.t("sessions.invalid_credentials")
    assert_select "input#email_address[value=?]", email
    assert_select "input#password[value]", count: 0

    get new_session_path
    assert_select "input#email_address[value=?]", email, count: 0
  end

  test "a successful retry still returns to the requested page" do
    user = users(:one)
    get finance_root_path
    assert_redirected_to new_session_path
    post session_path, params: { email_address: user.email_address, password: "incorrect" }
    follow_redirect!

    assert_difference("Session.count") do
      post session_path, params: { email_address: user.email_address, password: "password" }
    end
    assert_redirected_to finance_root_url
  end

  test "password recovery offers a direct return to sign-in" do
    get new_password_path

    assert_response :success
    assert_select "[data-controller~='sidebar']", count: 0
    assert_select "label[for='email_address']", "Email address"
    assert_select "main a[href=?]", new_session_path, "Back to sign in"
  end
end
