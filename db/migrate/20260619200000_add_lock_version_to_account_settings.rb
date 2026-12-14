# frozen_string_literal: true

# Ordered before MigrateSettingsToAccountSettings; running it afterwards is harmless, existing rows get the default
class AddLockVersionToAccountSettings < ActiveRecord::Migration[7.2]
  disable_ddl_transaction! if System::Database.postgres?

  def change
    add_column :account_settings, :lock_version, :integer, null: false, default: 0
  end
end
