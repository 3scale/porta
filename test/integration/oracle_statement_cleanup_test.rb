# frozen_string_literal: true

require 'test_helper'

class OracleStatementCleanupTest < ActiveSupport::TestCase
  # Transactional fixtures pin the connection, making pool.checkin a no-op.
  # This test only reads data and needs real check-in callbacks to run.
  self.use_transactional_tests = false

  setup do
    skip 'Only run on Oracle database' unless System::Database.oracle?
  end

  test 'returning an Oracle connection to the pool clears its prepared statements' do
    pool = ActiveRecord::Base.connection_pool
    connection = pool.checkout
    bind = ActiveRecord::Relation::QueryAttribute.new('value', 42, ActiveRecord::Type::Integer.new)
    query = 'SELECT :1 FROM dual'

    begin
      # Execute a query with a bind parameter so the Oracle adapter caches its cursor.
      assert_equal 42, connection.exec_query(query, 'prepared statement', [bind], prepare: true).rows.first.first
      statements = connection.instance_variable_get(:@statements)
      assert statements.key?(query), 'Expected the query to have a cached cursor'

      # Returning this connection runs Porta's OracleStatementCleanup callback.
      pool.checkin(connection)
      assert_equal 0, statements.length
    ensure
      pool.checkin(connection) if connection&.in_use?
    end
  end
end
