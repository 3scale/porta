# frozen_string_literal: true

# Migrates data from the legacy `settings` table (backed by the Settings AR model)
# into the new `account_settings` STI table (backed by AccountSetting subclasses).
#
# The `settings` table is intentionally left intact so the migration can be safely
# rolled back and so existing data is preserved for auditing purposes.
class MigrateSettingsToAccountSettings < ActiveRecord::Migration[7.2]
  # Each statement commits on its own on every database; a failed run leaves a partial copy that a re-run completes
  disable_ddl_transaction! if System::Database.postgres?

  BATCH_SIZE = 5_000

  def up
    # Timestamps are copied from the legacy row, so later changes to it can be detected; the fallback is for NULLs
    now = Time.current.utc.to_fs(:db)
    each_page do |batch|
      safety_assured { execute copy_statement(batch, now) }
      sleep(0.1)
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

  # Yields the condition selecting each page of settings rows. Pages over existing ids, so sparse ids do not produce
  # empty pages. There is no upper bound: the last page is open-ended, so rows appended while running are copied too.
  # It stops after the first page with fewer than BATCH_SIZE rows: a concurrent writer would have to add BATCH_SIZE
  # legacy rows during every page to keep it going.
  def each_page
    from = 0
    while (to = page_end(from))
      yield "s.id BETWEEN #{from} AND #{to}"
      from = to + 1
    end
    yield "s.id >= #{from}"
  end

  # Id of the BATCH_SIZE-th existing settings row from `from`, nil when fewer rows are left
  def page_end(from)
    settings = Arel::Table.new(:settings)
    query = settings.project(settings[:id]).where(settings[:id].gteq(from))
                    .order(settings[:id].asc).skip(BATCH_SIZE - 1).take(1)
    # Called on the connection: Migration#method_missing would turn the Arel query into a string, silently returning nil on MySQL
    connection.select_value(query)&.to_i
  end

  # One statement copying a page: each settings row is read once and joined with one (type, value) row per setting
  # type, where the value is NULL when the type is not migrated for that settings row. Existing rows are kept.
  def copy_statement(batch, now)
    if System::Database.mysql?
      mysql_statement(batch, now)
    elsif System::Database.oracle?
      oracle_statement(batch, now)
    else
      postgres_statement(batch, now)
    end
  end

  def mysql_statement(batch, now)
    values = copied_values(true_value: 'TRUE', present: ->(col) { "s.#{col} <> ''" })
    rows = values.map { |type, value| "ROW('#{type}', #{value})" }.join(', ')

    <<~SQL.squish
      INSERT INTO account_settings (account_id, type, value, tenant_id, created_at, updated_at)
      SELECT s.account_id, t.type, t.value, s.tenant_id,
             COALESCE(s.created_at, TIMESTAMP '#{now}'), COALESCE(s.updated_at, TIMESTAMP '#{now}')
      FROM settings s JOIN accounts a ON a.id = s.account_id
      CROSS JOIN LATERAL (VALUES #{rows}) AS t (type, value)
      WHERE #{batch} AND t.value IS NOT NULL
      ON DUPLICATE KEY UPDATE account_settings.updated_at = account_settings.updated_at
    SQL
  end

  def postgres_statement(batch, now)
    values = copied_values(true_value: 'TRUE', present: ->(col) { "s.#{col} <> ''" })
    rows = values.map { |type, value| "('#{type}', #{value})" }.join(', ')

    <<~SQL.squish
      INSERT INTO account_settings (account_id, type, value, tenant_id, created_at, updated_at)
      SELECT s.account_id, t.type, t.value, s.tenant_id,
             COALESCE(s.created_at, TIMESTAMP '#{now}'), COALESCE(s.updated_at, TIMESTAMP '#{now}')
      FROM settings s JOIN accounts a ON a.id = s.account_id
      CROSS JOIN LATERAL (VALUES #{rows}) AS t (type, value)
      WHERE #{batch} AND t.value IS NOT NULL
      ON CONFLICT (account_id, type) DO NOTHING
    SQL
  end

  # MERGE because NEXTVAL, the source of ids (there is no id column default), is not allowed in a SELECT with a
  # UNION or a subquery. MERGE evaluates NEXTVAL for every source row, also matched ones, so a re-run leaves id gaps
  # (harmless). Oracle stores '' as NULL in VARCHAR2 columns, but an empty CLOB (the text columns) is not
  # NULL. UNION branches must share a type, hence TO_CLOB.
  def oracle_statement(batch, now)
    present = ->(col) { col.in?(text_settings) ? "DBMS_LOB.GETLENGTH(s.#{col}) > 0" : "s.#{col} IS NOT NULL" }
    values = copied_values(true_value: '1', present: present)
    rows = values.map { |type, value| "SELECT '#{type}' AS type, TO_CLOB(#{value}) AS value FROM dual" }.join(' UNION ALL ')

    <<~SQL.squish
      MERGE INTO account_settings e
      USING (
        SELECT s.account_id, t.type, t.value, s.tenant_id,
               COALESCE(s.created_at, TIMESTAMP '#{now}') AS created_at,
               COALESCE(s.updated_at, TIMESTAMP '#{now}') AS updated_at
        FROM settings s JOIN accounts a ON a.id = s.account_id
        CROSS JOIN LATERAL (#{rows}) t
        WHERE #{batch} AND t.value IS NOT NULL
      ) c
      ON (e.account_id = c.account_id AND e.type = c.type)
      WHEN NOT MATCHED THEN
        INSERT (id, account_id, type, value, tenant_id, created_at, updated_at)
        VALUES (#{AccountSetting.sequence_name}.NEXTVAL, c.account_id, c.type, c.value, c.tenant_id, c.created_at, c.updated_at)
    SQL
  end

  # Value of each migrated setting type for a settings row `s` of account `a`, NULL when it is not migrated.
  # `true_value` is the database's boolean literal, `present` the condition that a non-boolean column has a value.
  def copied_values(true_value:, present:)
    # Providers and master; everything else is a buyer. Rows without an account are skipped by the join.
    provider = "(a.provider = #{true_value} OR a.master = #{true_value})"

    all_columns.to_h do |col|
      if col.in?(boolean_settings)
        # NULL → '0' (false)
        value = "CASE WHEN s.#{col} = #{true_value} THEN '1' ELSE '0' END"
        # Buyers only use the monthly billing settings, migrated only when they differ from the default
        default = resolve_class(col).default_value ? '1' : '0'
        condition = col.in?(buyer_settings) ? "(#{provider} OR #{value} <> '#{default}')" : provider
      else
        # Strings, texts, and switches: skip NULLs and empty strings
        value = "s.#{col}"
        condition = "#{provider} AND #{present.call(col)}"
      end
      [resolve_sti_name(col), "CASE WHEN #{condition} THEN #{value} END"]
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
