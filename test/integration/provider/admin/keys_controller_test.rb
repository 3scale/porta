require 'test_helper'

class Provider::Admin::KeysControllerTest < ActionDispatch::IntegrationTest
  def setup
    provider = FactoryBot.create(:provider_account)
    @admin = provider.admins.first
    service = provider.default_service

    plan = FactoryBot.create(
      :application_plan,
      issuer: service
    )

    @application = FactoryBot.create(:cinstance, plan: plan)

    FactoryBot.create_list(:application_key, 2, application: @application)

    @key = @application.reload.application_keys.first!

    @member_user = FactoryBot.create(
      :member,
      account: provider
    )
    @member_user.activate!

    @member_user_with_app_access = FactoryBot.create(
      :member,
      account: provider,
      admin_sections: ['partners']
    )
    @member_user_with_app_access.activate!
  end

  test 'GET new' do
    verb = :get
    path = new_provider_admin_application_key_path(
      application_id: @application.id
    )
    format = { format: :html }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'GET edit' do
    verb = :get
    path = edit_provider_admin_application_key_path(
      application_id: @application.id,
      id: @key.id
    )
    format = { format: :html }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'PATCH update' do
    verb = :patch
    path = provider_admin_application_key_path(
      application_id: @application.id,
      id: @key.id,
      'cinstance[user_key]': @key.value
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'POST create' do
    verb = :post
    path = provider_admin_application_keys_path(
      application_id: @application.id
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'DELETE destroy' do
    verb = :delete
    path = provider_admin_application_key_path(
      application_id: @application.id,
      id: @key.value
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'PUT regenerate' do
    verb = :put
    path = regenerate_provider_admin_application_key_path(
      application_id: @application.id,
      id: @key
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'GET edit_redirect_url' do
    verb = :get
    path = provider_admin_application_edit_redirect_url_path(
      application_id: @application.id
    )
    format = { format: :html }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'PATCH update_redirect_url' do
    verb = :patch
    path = provider_admin_application_update_redirect_url_path(
      application_id: @application.id,
      'cinstance[redirect_url]': 'https://example.org/callback'
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'PUT change_user_key' do
    verb = :put
    path = provider_admin_application_change_user_key_path(
      application_id: @application.id
    )
    format = { format: :js }

    assert_only_qualified_members_have_access(verb, path, format)
  end

  test 'GET edit is not_found for a member restricted to a different service' do
    other_service = FactoryBot.create(:service, account: @application.service.account)
    member = FactoryBot.create(:member, account: @application.service.account,
                                        admin_sections: ['partners'],
                                        member_permission_service_ids: [other_service.id])
    member.activate!
    login! member.account, user: member

    get edit_provider_admin_application_key_path(application_id: @application.id, id: @key.id)

    assert_response :not_found
  end

  test 'GET edit succeeds for a member restricted to the application own service' do
    member = FactoryBot.create(:member, account: @application.service.account,
                                        admin_sections: ['partners'],
                                        member_permission_service_ids: [@application.service.id])
    member.activate!
    login! member.account, user: member

    get edit_provider_admin_application_key_path(application_id: @application.id, id: @key.id)

    assert_response :success
  end

  test 'PATCH update saves the new user_key even when the application has a pre-existing invalid redirect_url' do
    login! @admin.account, user: @admin
    @application.update_column(:redirect_url, '/pre-existing-wrong-value')

    patch provider_admin_application_key_path(application_id: @application.id, id: @key.id, 'cinstance[user_key]': 'new-valid-key'),
          params: { format: :js }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_equal 'new-valid-key', @application.reload.user_key
  end

  test 'GET any action asks master admin for sudo password' do
    provider = FactoryBot.create(:provider_account)
    login! master_account

    get new_provider_admin_application_key_path(application_id: provider.bought_cinstance.id)

    assert_response :success
    assert_template 'provider/admin/sudo/show'
  end

  test 'any JS action asks master admin for sudo password' do
    provider = FactoryBot.create(:provider_account)
    login! master_account

    put provider_admin_application_change_user_key_path(application_id: provider.bought_cinstance.id),
        params: { format: :js }

    assert_response :success
    assert_template 'provider/admin/sudo/ask'
  end

  test 'show edit form for updating user_key with a dot' do
    login! @admin.account, user: @admin
    @application.user_key = 'abc.123'
    @application.save

    get edit_provider_admin_application_key_path(@application, @application.user_key)

    assert_response :success
  end

  test 'delete application key with a dot' do
    login! @admin.account, user: @admin
    key = 'abc.123'
    @application.application_keys.add(key)

    delete provider_admin_application_key_path(@application, key, params:  { format: :js })

    assert_response :success
  end

  test 'update sets a custom user key' do
    login! @admin.account, user: @admin

    patch provider_admin_application_key_path(@application, @application.user_key, format: :js),
          params: { cinstance: { user_key: 'custom-key' } }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_equal 'custom-key', @application.reload.user_key
  end

  test 'update renders the error inline when the user key is blank' do
    login! @admin.account, user: @admin
    old_key = @application.user_key

    patch provider_admin_application_key_path(@application, @application.user_key, format: :js),
          params: { cinstance: { user_key: '' } }

    assert_response :success
    assert_equal old_key, @application.reload.user_key
    assert_match(/blank/, assigns(:error))
  end

  test 'create adds the given custom key' do
    login! @admin.account, user: @admin

    post provider_admin_application_keys_path(@application), params: { key: 'my-custom-key-1', format: :js }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_includes @application.reload.application_keys.pluck(:value), 'my-custom-key-1'
  end

  test 'create renders the error inline when the custom key is invalid' do
    login! @admin.account, user: @admin

    post provider_admin_application_keys_path(@application), params: { key: 'x', format: :js }

    assert_response :success
    assert_match(/short/, assigns(:error))
  end

  test 'change_user_key regenerates the user key' do
    login! @admin.account, user: @admin
    old_key = @application.user_key

    put provider_admin_application_change_user_key_path(@application, format: :js)

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_not_equal old_key, @application.reload.user_key
  end

  test 'create persists a new key and refreshes the widget' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application
    oauth_app.application_keys.clear

    post provider_admin_application_keys_path(oauth_app), params: { format: :js }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert assigns(:key).persisted?
    assert_equal 1, oauth_app.reload.application_keys.count
  end

  test 'regenerate replaces the secret and refreshes the widget' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application
    old_secret = oauth_app.keys.first

    put regenerate_provider_admin_application_key_path(oauth_app, old_secret, format: :js)

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_not_equal old_secret, oauth_app.reload.keys.first
  end

  test 'destroy removes the key and refreshes the widget' do
    login! @admin.account, user: @admin

    delete provider_admin_application_key_path(@application, @key.value), params: { format: :js }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_not_includes @application.reload.application_keys.pluck(:value), @key.value
  end

  test 'destroy removes the last key when the product does not mandate one' do
    login! @admin.account, user: @admin
    @application.application_keys.destroy_all
    only_key = @application.application_keys.add

    delete provider_admin_application_key_path(@application, only_key.value), params: { format: :js }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_equal 0, @application.reload.application_keys.count
  end

  test 'destroy renders the error template when the key is mandatory and last' do
    login! @admin.account, user: @admin
    @application.service.update!(mandatory_app_key: true)
    @application.application_keys.destroy_all
    only_key = @application.application_keys.add

    delete provider_admin_application_key_path(@application, only_key.value), params: { format: :js }

    assert_response :success
    assert_template 'error'
    assert_equal 'Application key could not be deleted, at least one required.', flash[:danger]
    assert_equal 1, @application.reload.application_keys.count
  end

  test 'edit_redirect_url renders the modal form without layout' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application

    get provider_admin_application_edit_redirect_url_path(oauth_app)

    assert_response :success
    assert_no_match(/<html/, response.body)
    page = Nokogiri::HTML4::DocumentFragment.parse(response.body)
    form = page.at_css('form[data-remote="true"]')
    expected_action = provider_admin_application_update_redirect_url_path(oauth_app)
    assert_equal expected_action, form['action']
    assert form.at_css('input#cinstance_redirect_url')
  end

  test 'update_redirect_url updates the redirect URL and refreshes the widget' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application

    patch provider_admin_application_update_redirect_url_path(oauth_app, format: :js),
          params: { cinstance: { redirect_url: ' https://example.org/callback ' } }

    assert_response :success
    assert_template partial: 'provider/admin/keys/_refresh_widget'
    assert_equal 'https://example.org/callback', oauth_app.reload.redirect_url
  end

  test 'update_redirect_url renders the error inline when invalid' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application

    patch provider_admin_application_update_redirect_url_path(oauth_app, format: :js),
          params: { cinstance: { redirect_url: "https://example.org/#{'a' * 65_536}" } }

    assert_response :success
    assert_nil oauth_app.reload.redirect_url
    assert_match(/too long/, assigns(:error))
    assert_match(/cinstance_redirect_url/, response.body)
  end

  test 'update_redirect_url renders the error inline when the format is invalid' do
    login! @admin.account, user: @admin
    oauth_app = create_oauth_application

    patch provider_admin_application_update_redirect_url_path(oauth_app, format: :js),
          params: { cinstance: { redirect_url: '/relative/callback' } }

    assert_response :success
    assert_nil oauth_app.reload.redirect_url
    assert_match(/Invalid URL format/, assigns(:error))
  end

  private

  def create_oauth_application
    oauth_service = FactoryBot.create(:service, account: @admin.account, backend_version: 'oauth')
    oauth_plan = FactoryBot.create(:application_plan, issuer: oauth_service)
    FactoryBot.create(:cinstance, plan: oauth_plan)
  end

  def assert_only_qualified_members_have_access(verb, path, format)
    login! @member_user.account, user: @member_user
    public_send(verb, path, params: format)
    assert_response(
      :forbidden,
      "#{verb} #{path} should be forbidden for regular members"
    )

    login! @member_user_with_app_access.account, user: @member_user_with_app_access
    public_send(verb, path, params: format)
    assert_response(
      :success,
      "#{verb} #{path} should be authorized for members with permission"
    )
  end
end
