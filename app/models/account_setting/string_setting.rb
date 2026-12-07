# frozen_string_literal: true

class AccountSetting::StringSetting < AccountSetting
  # The limit gives form inputs their maxlength. On Oracle the value column is a CLOB, but a declared :string type is
  # bound as VARCHAR2, which stores '' as NULL, so saving a blank string setting fails the NOT NULL column (ORA-01400).
  # Nothing writes one today: tracker_code, favicon and sso_login_url have no writer, cas_server_url is a checkbox
  # ('on'/'0'), sso_key is generated, and the rest validate presence or inclusion.
  # Text and header settings keep the column's CLOB type and can store ''.
  attribute :value, :string, limit: 255

  validates :value, length: { maximum: 255 }
end
