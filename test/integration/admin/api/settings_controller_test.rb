# frozen_string_literal: true

require 'test_helper'

class Admin::Api::SettingsControllerTest < ActionDispatch::IntegrationTest
  def setup
    provider = FactoryBot.create(:provider_account)
    host! provider.external_admin_domain
    @token = FactoryBot.create(:access_token, owner: provider.admin_user, scopes: %w[account_management]).plaintext_value
    @settings = provider.settings
  end

  attr_reader :settings, :token

  test 'show' do
    get admin_api_settings_path(access_token: token, format: :json)
    expected_response = {
      settings: {
        useraccountarea_enabled: true,
        hide_service: false,
        signups_enabled: true,
        account_approval_required: false,
        public_search: false,
        account_plans_ui_visible: true,
        change_account_plan_permission: 'request',
        service_plans_ui_visible: true,
        change_service_plan_permission: 'request',
        enforce_sso: false
      }
    }.as_json
    assert_response :success
    assert_equal expected_response, JSON.parse(response.body)
  end

  test 'show returns 304 for unchanged settings and the new values after a change' do
    get admin_api_settings_path(access_token: token, format: :json)
    assert_equal false, response.parsed_body.dig('settings', 'account_approval_required')
    etag = response.headers['ETag']

    get admin_api_settings_path(access_token: token, format: :json), headers: { 'If-None-Match' => etag }
    assert_response :not_modified

    settings.update!(public_search: true)
    get admin_api_settings_path(access_token: token, format: :json), headers: { 'If-None-Match' => etag }
    assert_response :success
    assert response.parsed_body.dig('settings', 'public_search')
    etag = response.headers['ETag']

    settings.update!(public_search: nil) # back to default, deletes the stored record
    assert_not settings.value_set?(:public_search)
    get admin_api_settings_path(access_token: token, format: :json), headers: { 'If-None-Match' => etag }
    assert_response :success
    assert_not response.parsed_body.dig('settings', 'public_search')
    etag = response.headers['ETag']

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true }
    assert_response :success
    get admin_api_settings_path(access_token: token, format: :json), headers: { 'If-None-Match' => etag }
    assert_response :success
    assert response.parsed_body.dig('settings', 'account_approval_required')
  end

  test 'update' do
    params = { access_token: token, signups_enabled: false, change_account_plan_permission: 'invalid', change_service_plan_permission: 'invalid'}
    assert_equal 'request', settings.change_account_plan_permission
    assert settings.signups_enabled

    put admin_api_settings_path(format: :json), params: params
    assert_response 422

    errors = JSON.parse(response.body)['errors']
    assert_equal ['is not included in the list'], errors['change_account_plan_permission']
    assert_equal ['is not included in the list'], errors['change_service_plan_permission']

    params['change_account_plan_permission'] = 'direct'
    params['change_service_plan_permission'] = 'none'

    put admin_api_settings_path(format: :json), params: params
    assert_response :success

    settings.reload
    assert_equal 'direct', settings.change_account_plan_permission
    assert_equal 'none', settings.change_service_plan_permission
    assert_not settings.signups_enabled
  end

  test 'update enforce_sso' do
    assert_not settings.enforce_sso

    put admin_api_settings_path(format: :json), params: { access_token: token, enforce_sso: true }

    assert_response :unprocessable_entity, "should not be able to enable enforce_sso if there are no published auth providers"
    error = response.parsed_body['errors']['enforce_sso']
    assert_equal ["Password-based authentication could not be disabled. No published authentication providers."], error

    auth_provider = FactoryBot.create(:self_authentication_provider, account: settings.provider, kind: 'base', published: true)

    put admin_api_settings_path(format: :json), params: { access_token: token, enforce_sso: true }

    assert_response :success, "should be able to enable enforce_sso if there are published auth providers"
    assert response.parsed_body['settings']['enforce_sso']
    assert settings.reload.enforce_sso

    auth_provider.update(published: false)

    put admin_api_settings_path(format: :json), params: { access_token: token, enforce_sso: false }

    assert_response :success, "should be able to disable enforce_sso regardless of published auth providers"
    assert_not response.parsed_body['settings']['enforce_sso']
    assert_not settings.reload.enforce_sso
  end

  test 'update account_approval_required applies the value with a single account plan' do
    account = settings.account
    assert_not settings.account_approval_required

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true }

    assert_response :success
    assert JSON.parse(response.body)['settings']['account_approval_required']
    assert account.reload.settings.account_approval_required
  end

  test 'update account_approval_required applies to the only account plan when no default is set' do
    account = settings.account
    plan = account.account_plans.default
    assert_not plan.approval_required
    account.update_column(:default_account_plan_id, nil)

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true }

    assert_response :success
    assert plan.reload.approval_required
  end

  test 'update account_approval_required is saved when the plan is invalid on another attribute' do
    account = settings.account
    plan = account.account_plans.default
    plan.update_column(:name, '')
    assert_not plan.valid?
    assert_not plan.approval_required
    assert settings.signups_enabled

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true, signups_enabled: false }

    assert_response :success
    assert plan.reload.approval_required
    assert_not account.reload.settings.signups_enabled
  end

  test 'update account_approval_required is not reset when omitted from subsequent request' do
    account = settings.account
    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true }
    assert account.reload.settings.account_approval_required

    put admin_api_settings_path(format: :json), params: { access_token: token, public_search: true }
    assert_response :success
    assert account.reload.settings.account_approval_required
  end

  test 'update account_approval_required is ignored with multiple account plans' do
    account = settings.account
    FactoryBot.create(:account_plan, issuer: account)
    assert settings.account_approval_required_facade.locked?

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: true }

    assert_response :success
    assert_not account.reload.settings.account_approval_required
  end

  test 'update with blank account_approval_required is rejected and saves nothing' do
    account = settings.account
    account.account_plans.default.update!(approval_required: true)

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: '', public_search: true }

    assert_response :unprocessable_entity
    assert_equal({ 'account_approval_required' => ['is not included in the list'] }, response.parsed_body['errors'])
    assert account.reload.settings.account_approval_required
    assert_not account.settings.public_search
  end

  test 'update with null account_approval_required is rejected' do
    account = settings.account
    account.account_plans.default.update!(approval_required: true)

    put admin_api_settings_path(format: :json, access_token: token), params: { account_approval_required: nil }, as: :json

    assert_response :unprocessable_entity
    assert account.reload.settings.account_approval_required
  end

  test 'update with blank boolean or enum setting is rejected' do
    { signups_enabled: 'cannot be nil', change_account_plan_permission: 'is not included in the list' }.each do |name, message|
      before = settings.reload.public_send(name)

      put admin_api_settings_path(format: :json), params: { access_token: token, name => '' }

      assert_response :unprocessable_entity
      assert_equal({ name.to_s => [message] }, response.parsed_body['errors'])
      assert_equal before, settings.reload.public_send(name)
    end
  end

  test 'update account_approval_required is ignored when an empty array' do
    account = settings.account
    account.account_plans.default.update!(approval_required: true)

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: [] }

    assert_response :success
    assert account.reload.settings.account_approval_required
  end

  test 'update account_approval_required is ignored when a non-empty array' do
    account = settings.account
    assert_not account.account_plans.default.approval_required

    put admin_api_settings_path(format: :json), params: { access_token: token, account_approval_required: ['true'] }

    assert_response :success
    assert_not account.reload.settings.account_approval_required
  end
end
