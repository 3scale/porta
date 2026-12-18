# frozen_string_literal: true

require 'test_helper'
require Rails.root.join('db/migrate/20260620000000_migrate_settings_to_account_settings')

class MigrateSettingsToAccountSettingsTest < ActiveSupport::TestCase
  class TestSettingsModel < ApplicationRecord
    self.table_name = 'settings'
    belongs_to :account

    DEFAULT_NOT_NULL_SETTINGS = {
      multiple_applications_switch: 'hidden',
      multiple_users_switch: 'hidden',
      finance_switch: 'hidden',
      multiple_services_switch: 'hidden',
      groups_switch: 'hidden',
      account_plans_switch: 'hidden',
      service_plans_switch: 'hidden',
      branding_switch: 'hidden'
    }.freeze

    def self.create_legacy!(account:, **attrs)
      create!(
        {
          account_id: account.id,
          tenant_id: account.tenant_id
        }.merge(DEFAULT_NOT_NULL_SETTINGS).merge(attrs)
      )
    end
  end

  ALL_SETTINGS = {
    # Intentionally not migrated (dead columns):
    # heroku_id: 'heroku-id',
    # heroku_name: 'heroku-name',

    # Intentionally not migrated (unused settings, see PR #4375):
    # app_gallery_enabled: false,
    # documentation_enabled: true,
    # documentation_public: true,
    # strong_passwords_enabled: true,
    # can_create_service: true,
    # setup_fee_enabled: true,
    # bg_colour: '#112233',
    # link_colour: '#445566',
    # text_colour: '#778899',
    # menu_bg_colour: '#aabbcc',
    # menu_link_colour: '#ddeeff',
    # content_bg_colour: '#001122',
    # plans_tab_bg_colour: '#334455',
    # plans_bg_colour: '#667788',
    # content_border_colour: '#99aabb',
    # link_label: 'Docs',
    # link_url: 'https://example.com/docs',
    # token_api: 'token_api_val',
    # cms_token: 'cms_token_val',
    # janrain_api_key: 'janrain_key_val',
    # janrain_relying_party: 'janrain_rp_val',
    # product: 'connect',
    # welcome_text: 'Welcome developer!',

    # Booleans
    forum_enabled: true,
    anonymous_posts_enabled: true,
    signups_enabled: false,
    useraccountarea_enabled: false,
    forum_public: false,
    hide_service: true,
    monthly_charging_enabled: false,
    monthly_billing_enabled: true,
    public_search: true,
    account_plans_ui_visible: true,
    service_plans_ui_visible: true,
    cms_escape_draft_html: false,
    cms_escape_published_html: false,
    enforce_sso: true,
    # Strings
    favicon: 'https://example.com/favicon.ico',
    cc_terms_path: '/legal/terms',
    cc_privacy_path: '/legal/privacy',
    cc_refunds_path: '/legal/refunds',
    change_account_plan_permission: 'request',
    change_service_plan_permission: 'direct',
    authentication_strategy: 'cas',
    cas_server_url: 'https://cas.example.com',
    sso_key: 'sso_key_val',
    sso_login_url: 'https://sso.example.com/login',
    spam_protection_level: 'captcha',
    admin_bot_protection_level: 'none',
    tracker_code: 'UA-123456-7',
    # Texts
    refund_policy: 'Full refund within 30 days',
    privacy_policy: 'We protect your data',
    # Switches
    account_plans_switch: 'visible',
    service_plans_switch: 'hidden',
    finance_switch: 'visible',
    require_cc_on_signup_switch: 'denied',
    multiple_services_switch: 'visible',
    multiple_applications_switch: 'visible',
    multiple_users_switch: 'hidden',
    skip_email_engagement_footer_switch: 'visible',
    groups_switch: 'denied',
    branding_switch: 'visible',
    web_hooks_switch: 'visible',
    iam_tools_switch: 'denied'
  }.freeze

  def setup
    @provider = FactoryBot.create(:provider_account)
    @provider.account_settings.delete_all
    @migration = MigrateSettingsToAccountSettings.new
    TestSettingsModel.where(account_id: @provider.id).delete_all
    ActiveRecord::Migration.verbose = false
  end

  def teardown
    TestSettingsModel.delete_all
    ActiveRecord::Migration.verbose = true
  end

  test 'migrates boolean settings: true, false, and NULL' do
    legacy = TestSettingsModel.create_legacy!(
      account: @provider,
      forum_enabled: true,
      public_search: false,
      hide_service: nil
    )
    legacy.reload

    assert_equal true, legacy.forum_enabled
    assert_equal false, legacy.public_search
    assert_nil legacy.hide_service

    @migration.up

    records = @provider.account_settings.reload.index_by(&:class)

    assert_equal true, records[AccountSetting::ForumEnabled]&.value
    assert_equal false, records[AccountSetting::PublicSearch]&.value
    assert_equal false, records[AccountSetting::HideService]&.value, 'NULL boolean should be migrated as false'
    assert_equal @provider.tenant_id, records[AccountSetting::ForumEnabled].tenant_id
  end

  test 'migrates non-boolean settings, skipping empty strings and nil' do
    # Oracle stores '' as NULL in VARCHAR2 columns, which the NOT NULL switch columns reject; an empty CLOB stays empty
    empty_switch = System::Database.oracle? ? {} : { branding_switch: '' }
    legacy = TestSettingsModel.create_legacy!(
      account: @provider,
      tracker_code: 'UA-abcdef',
      favicon: '',
      refund_policy: nil,
      privacy_policy: '',
      finance_switch: 'visible',
      **empty_switch
    )
    legacy.reload

    assert_equal 'UA-abcdef', legacy.tracker_code
    assert_equal (System::Database.oracle? ? nil : ''), legacy.favicon
    assert_nil legacy.refund_policy
    assert_equal '', legacy.privacy_policy
    assert_equal 'visible', legacy.finance_switch
    assert_equal '', legacy.branding_switch unless System::Database.oracle?

    @migration.up

    records = @provider.account_settings.reload.index_by(&:class)

    assert_equal 'UA-abcdef', records[AccountSetting::TrackerCode]&.value
    assert_nil records[AccountSetting::Favicon], 'empty string should not be migrated'
    assert_nil records[AccountSetting::RefundPolicy], 'nil text should not be migrated'
    assert_nil records[AccountSetting::PrivacyPolicy], 'empty text should not be migrated'
    assert_equal 'visible', records[AccountSetting::FinanceSwitch]&.value
    assert_nil records[AccountSetting::BrandingSwitch], 'empty switch should not be migrated' unless System::Database.oracle?
  end

  test 'handles multiple accounts independently' do
    provider2 = FactoryBot.create(:provider_account)
    TestSettingsModel.where(account_id: provider2.id).delete_all

    TestSettingsModel.create_legacy!(account: @provider, tracker_code: 'UA-111111')
    TestSettingsModel.create_legacy!(account: provider2, tracker_code: 'UA-222222')

    @migration.up

    setting1 = @provider.account_settings.reload.find_by(type: 'TrackerCode')
    setting2 = provider2.account_settings.reload.find_by(type: 'TrackerCode')

    assert_equal 'UA-111111', setting1&.value
    assert_equal 'UA-222222', setting2&.value
  end

  test 'copies every row when the settings span several batches' do
    providers = [@provider, *FactoryBot.create_list(:provider_account, 2)]
    providers.each { TestSettingsModel.create_legacy!(account: _1, tracker_code: "UA-#{_1.id}") }

    MigrateSettingsToAccountSettings.stub_const(:BATCH_SIZE, 1) { @migration.up }

    providers.each do |provider|
      assert_equal "UA-#{provider.id}", provider.account_settings.reload.find_by(type: 'TrackerCode')&.value
    end
  end

  test 'pages over existing ids, not over the id span' do
    providers = [@provider, *FactoryBot.create_list(:provider_account, 2)]
    legacy = providers.map { TestSettingsModel.create_legacy!(account: _1, tracker_code: "UA-#{_1.id}") }
    # An id gap: the old loop ran a batch for every 2 ids of the span, paging over existing ids needs 2 pages
    legacy.last.update_columns(id: legacy.second.id + 10)
    assert_equal [legacy.first.id, legacy.second.id, legacy.second.id + 10], TestSettingsModel.order(:id).ids

    inserts = 0
    count_inserts = ->(*, payload) { inserts += 1 if payload[:sql].match?(/\A(INSERT|MERGE) INTO account_settings/i) }
    ActiveSupport::Notifications.subscribed(count_inserts, 'sql.active_record') do
      MigrateSettingsToAccountSettings.stub_const(:BATCH_SIZE, 2) { @migration.up }
    end

    assert_equal 2, inserts, 'one statement per page'
    providers.each do |provider|
      assert_equal "UA-#{provider.id}", provider.account_settings.reload.find_by(type: 'TrackerCode')&.value
    end
  end

  test 'copies rows appended while paging' do
    # A full first page, so the late row is appended before the open-ended last page
    TestSettingsModel.create_legacy!(account: @provider, tracker_code: 'UA-first')
    provider2 = FactoryBot.create(:provider_account)
    late = nil
    append_late_row = ->(_) { late ||= TestSettingsModel.create_legacy!(account: provider2, tracker_code: 'UA-late') }

    @migration.stub(:sleep, append_late_row) do
      MigrateSettingsToAccountSettings.stub_const(:BATCH_SIZE, 1) { @migration.up }
    end

    assert_equal 'UA-late', provider2.account_settings.find_by(type: 'TrackerCode')&.value
  end

  test 'migrates all 41 legacy setting columns' do
    TestSettingsModel.create_legacy!(account: @provider, **ALL_SETTINGS)

    @migration.up

    records = @provider.account_settings.reload.index_by { _1.class.setting_name.to_sym }

    assert_equal ALL_SETTINGS.size, records.size

    ALL_SETTINGS.each do |field, expected|
      record = records.fetch(field) { flunk "missing AccountSetting for #{field}" }
      expected_str = case expected
                     when true then '1'
                     when false then '0'
                     else expected.to_s
                     end
      assert_equal expected_str, record.value_before_type_cast, "mismatch for #{field}"
    end
  end

  test 'migrates only non-default monthly billing settings of buyers' do
    buyer = FactoryBot.create(:buyer_account)
    assert_empty buyer.account_settings
    TestSettingsModel.create_legacy!(
      account: buyer,
      monthly_billing_enabled: true,
      monthly_charging_enabled: nil,
      signups_enabled: false,
      tracker_code: 'UA-buyer',
      refund_policy: 'Buyer refund policy'
    )

    billing_disabled_buyer = FactoryBot.create(:buyer_account)
    assert_empty billing_disabled_buyer.account_settings
    TestSettingsModel.create_legacy!(account: billing_disabled_buyer, monthly_billing_enabled: false, monthly_charging_enabled: true)

    @migration.up

    records = buyer.account_settings.reload
    assert_equal [AccountSetting::MonthlyChargingEnabled], records.map(&:class)
    assert_equal false, records.first.value, 'NULL boolean should be migrated as false'
    assert_equal([[AccountSetting::MonthlyBillingEnabled, false]],
                 billing_disabled_buyer.account_settings.reload.map { [_1.class, _1.value] })
  end

  test 'skips legacy rows without an account' do
    missing_id = Account.maximum(:id) + 1
    TestSettingsModel.create!(account_id: missing_id, monthly_billing_enabled: false, tracker_code: 'UA-orphan',
                              **TestSettingsModel::DEFAULT_NOT_NULL_SETTINGS)
    TestSettingsModel.create_legacy!(account: @provider, tracker_code: 'UA-kept')

    @migration.up

    assert_not AccountSetting.exists?(account_id: missing_id)
    assert_equal 'UA-kept', @provider.account_settings.find_by(type: 'TrackerCode')&.value
  end

  test 'migrates all settings of master, which is not flagged as provider' do
    master = master_account
    assert_not master[:provider]
    master.account_settings.delete_all
    TestSettingsModel.where(account_id: master.id).delete_all
    TestSettingsModel.create_legacy!(account: master, monthly_billing_enabled: true, tracker_code: 'UA-master')

    @migration.up

    records = master.account_settings.reload.index_by(&:class)
    assert_equal true, records[AccountSetting::MonthlyBillingEnabled]&.value
    assert_equal 'UA-master', records[AccountSetting::TrackerCode]&.value
  end

  test 'copies timestamps from the legacy row, falling back to the migration time for NULLs' do
    legacy = TestSettingsModel.create_legacy!(account: @provider, tracker_code: 'UA-time', forum_enabled: true)
    legacy.update_columns(created_at: Time.utc(2020, 1, 2, 3, 4, 5), updated_at: Time.utc(2021, 6, 7, 8, 9, 10))
    provider2 = FactoryBot.create(:provider_account)
    TestSettingsModel.create_legacy!(account: provider2, tracker_code: 'UA-null').update_columns(created_at: nil, updated_at: nil)

    freeze_time do
      @migration.up

      @provider.account_settings.reload.each do |record|
        assert_equal Time.utc(2020, 1, 2, 3, 4, 5), record.created_at, record.type
        assert_equal Time.utc(2021, 6, 7, 8, 9, 10), record.updated_at, record.type
      end
      record = provider2.account_settings.reload.find_by!(type: 'TrackerCode')
      assert_equal Time.current.change(usec: 0), record.created_at
      assert_equal Time.current.change(usec: 0), record.updated_at
    end
  end

  test 'is idempotent' do
    TestSettingsModel.create_legacy!(
      account: @provider,
      tracker_code: 'UA-ffffff',
      forum_enabled: true
    )

    @migration.up

    assert_no_changes -> { @provider.account_settings.reload.order(:id).map(&:attributes) } do
      @migration.up
    end
  end

  test 'keeps an existing setting with a different value and copies the other settings' do
    existing = AccountSetting::TrackerCode.create!(account: @provider, value: 'keep', tenant_id: @provider.tenant_id)
    # A past time, as an overwrite would copy the legacy row's updated_at, which is now
    existing.update_columns(updated_at: Time.utc(2021, 6, 7, 8, 9, 10))
    TestSettingsModel.create_legacy!(account: @provider, tracker_code: 'UA-new', forum_enabled: true)

    @migration.up

    existing.reload
    assert_equal 'keep', existing.value
    assert_equal Time.utc(2021, 6, 7, 8, 9, 10), existing.updated_at
    assert_equal true, @provider.account_settings.find_by(type: 'ForumEnabled')&.value
  end

  test 'down removes migrated settings but preserves other account_settings' do
    TestSettingsModel.create_legacy!(account: @provider, **ALL_SETTINGS)
    @migration.up

    custom_setting = AccountSetting::CspHeaderAdmin.create!(
      account: @provider,
      value: "default-src 'self'",
      tenant_id: @provider.tenant_id
    )

    assert_equal ALL_SETTINGS.size + 1, @provider.account_settings.reload.count

    @migration.down

    assert_equal [custom_setting.id], @provider.account_settings.reload.ids,
                 'down must remove every migrated type and preserve non-migrated account_settings records'
  end
end
