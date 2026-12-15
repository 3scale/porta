# frozen_string_literal: true

# Migrates data from the legacy `settings` table (backed by the Settings AR model)
# into the new `account_settings` STI table (backed by AccountSetting subclasses).
#
# The `settings` table is intentionally left intact so the migration can be safely
# rolled back and so existing data is preserved for auditing purposes.
class MigrateSettingsToAccountSettings < ActiveRecord::Migration[7.2]
  # Each statement commits on its own on every database; a failed run leaves a partial copy that a re-run completes
  disable_ddl_transaction! if System::Database.postgres?

  BATCH_SIZE = 10_000

  def up
    # Timestamps are copied from the legacy row, so later changes to it can be detected; the fallback is for NULLs
    now = Time.current.utc.to_fs(:db)
    min_id, max_id = select_rows("SELECT MIN(id), MAX(id) FROM settings").first
    return unless min_id

    # Pages over existing ids up to the bound captured above, so sparse ids do not produce empty batches
    from = min_id.to_i
    max_id = max_id.to_i
    while from <= max_id
      to = page_end(from, max_id)
      batch = "s.id BETWEEN #{from} AND #{to}"

      # Booleans: NULL → '0' (false), handled by CASE.
      # Buyers only use the monthly billing settings, migrated only when they differ from the default.
      boolean_settings.each do |col|
        bool_value = "CASE WHEN s.#{col} = #{true_value} THEN '1' ELSE '0' END"
        where = provider_condition
        where = "(#{where} OR #{bool_value} <> '#{resolve_class(col).default_value ? 1 : 0}')" if col.in?(buyer_settings)
        upsert_setting(col, bool_value, now, where: "#{batch} AND #{where}")
      end

      # Strings, texts, and switches: skip NULLs and empty strings.
      (string_settings + text_settings + switch_settings).each do |col|
        upsert_setting(col, "s.#{col}", now, where: "#{batch} AND #{provider_condition} AND #{non_empty_condition(col)}")
      end

      sleep(0.1)
      from = to + 1
    end
  end

  def down
    # Deletes every row of the migrated setting types for all accounts, including values written after cutover
    # and rows of accounts that have no legacy settings row: those changes are lost. The old code reads the
    # stale `settings` table and lazily creates default rows (switches denied, a new sso_key for providers) for
    # accounts created after cutover. Header rows (HTTP/CSP/Permissions-Policy, types that predate this migration)
    # are kept. Since `up` skips existing rows, deleting lets a re-run copy the legacy table cleanly.
    migrated_types = all_columns.map { |col| resolve_sti_name(col) }
    AccountSetting.where(type: migrated_types).delete_all
  end

  private

  # Id of the BATCH_SIZE-th existing settings row from `from`, or `max_id` for the last page
  def page_end(from, max_id)
    settings = Arel::Table.new(:settings)
    query = settings.project(settings[:id]).where(settings[:id].between(from..max_id))
                    .order(settings[:id].asc).skip(BATCH_SIZE - 1).take(1)
    # Called on the connection: Migration#method_missing would turn the Arel query into a string, silently returning nil on MySQL
    (connection.select_value(query) || max_id).to_i
  end

  def upsert_setting(col, value_expr, now, where:)
    type_name = resolve_sti_name(col)

    conflict_clause = if System::Database.mysql?
                        "ON DUPLICATE KEY UPDATE account_settings.updated_at = account_settings.updated_at"
                      elsif System::Database.oracle?
                        "AND NOT EXISTS (SELECT 1 FROM account_settings a WHERE a.account_id = s.account_id AND a.type = '#{type_name}')"
                      else
                        "ON CONFLICT (account_id, type) DO NOTHING"
                      end

    # Oracle has no id column default, ActiveRecord takes ids from the table's sequence
    id_column, id_value = System::Database.oracle? ? ['id, ', "#{AccountSetting.sequence_name}.NEXTVAL, "] : []

    safety_assured do
      execute <<~SQL.squish
        INSERT INTO account_settings (#{id_column}account_id, type, value, tenant_id, created_at, updated_at)
        SELECT #{id_value}s.account_id, '#{type_name}', #{value_expr}, s.tenant_id,
               COALESCE(s.created_at, TIMESTAMP '#{now}'), COALESCE(s.updated_at, TIMESTAMP '#{now}')
        FROM settings s JOIN accounts a ON a.id = s.account_id WHERE #{where}
        #{conflict_clause}
      SQL
    end
  end

  def true_value
    System::Database.oracle? ? '1' : 'TRUE'
  end

  # Settings rows of providers and master; everything else is a buyer. Rows without an account are skipped by the join.
  def provider_condition
    "(a.provider = #{true_value} OR a.master = #{true_value})"
  end

  # Oracle stores '' as NULL in VARCHAR2 columns, so IS NOT NULL covers both there; an empty CLOB (the text columns) is not NULL.
  def non_empty_condition(col)
    if System::Database.oracle?
      col.in?(text_settings) ? "s.#{col} IS NOT NULL AND DBMS_LOB.GETLENGTH(s.#{col}) > 0" : "s.#{col} IS NOT NULL"
    else
      "s.#{col} IS NOT NULL AND s.#{col} != ''"
    end
  end

  def resolve_class(col)
    "AccountSetting::#{col.to_s.camelize}".constantize
  end

  def resolve_sti_name(col)
    resolve_class(col).sti_name
  end

  def all_columns
    boolean_settings + string_settings + text_settings + switch_settings
  end

  # Deliberately not migrated: heroku_id, heroku_name and unused settings (app_gallery_enabled, documentation_enabled,
  # documentation_public, strong_passwords_enabled, can_create_service, setup_fee_enabled, *_colour, link_label,
  # link_url, token_api, cms_token, janrain_api_key, janrain_relying_party, product, welcome_text).
  def buyer_settings
    %i[monthly_billing_enabled monthly_charging_enabled]
  end

  def boolean_settings
    %i[
      forum_enabled anonymous_posts_enabled signups_enabled useraccountarea_enabled forum_public
      hide_service monthly_charging_enabled monthly_billing_enabled public_search
      account_plans_ui_visible service_plans_ui_visible
      cms_escape_draft_html cms_escape_published_html enforce_sso
    ]
  end

  def string_settings
    %i[
      favicon cc_terms_path cc_privacy_path cc_refunds_path
      change_account_plan_permission change_service_plan_permission
      authentication_strategy cas_server_url sso_key sso_login_url
      spam_protection_level admin_bot_protection_level tracker_code
    ]
  end

  def text_settings
    %i[refund_policy privacy_policy]
  end

  def switch_settings
    %i[
      account_plans_switch service_plans_switch finance_switch
      require_cc_on_signup_switch multiple_services_switch multiple_applications_switch
      multiple_users_switch skip_email_engagement_footer_switch groups_switch
      branding_switch web_hooks_switch iam_tools_switch
    ]
  end
end
