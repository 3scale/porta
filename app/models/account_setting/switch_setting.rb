# frozen_string_literal: true

class AccountSetting::SwitchSetting < AccountSetting
  attribute :value, default: 'denied'
  class_attribute :provider_visible, instance_writer: false, default: false

  def state
    return 'denied' if globally_denied? || !value

    value
  end

  def state=(new_state)
    self.value = new_state
  end

  # A switch getter builds a record even for a plain read. A new record still at the default means the same as a
  # missing row, so don't insert it. As a side effect, changes reverted in memory before saving (allow then deny)
  # are not persisted either; nothing depends on that.
  def changed_for_autosave?
    return false if new_record? && value == default_value

    super
  end

  # Switches State Machine
  #
  #
  #  +--------------+                          +--------------+
  #  |              |                          |              |
  #  | Visible      |                          |   DENIED     |
  #  |              |       deny               |              |
  #  |              o------------------------->+              |
  #  +------+-------+                          +----+--o------+
  #         |                                       ^  |
  #         | hide/show                             |  |
  #         |                                       |  |
  #  +------+------+          deny                  |  |
  #  |             o---------------------------------  |
  #  |  Hidden     |          allow                    |
  #  |             +<-----------------------------------
  #  |             |
  #  +-------------+
  #
  # The machine runs on the derived state, not on the value column: globally_denied? must make the switch read as
  # denied, and doing that via value would mean overriding its getter so it no longer matches the stored data.
  # initialize: false because the value attribute default already provides the initial state, and initializing would
  # overwrite a value passed to new.
  state_machine :state, initial: 'denied', initialize: false do
    before_transition do |record|
      throw :halt if record.globally_denied?
      unless record.account.provider?
        raise Account::ProviderOnlyMethodCalledError, "cannot change state of #{record.type}"
      end
    end

    state 'denied', 'hidden', 'visible'

    event :allow do
      transition 'denied' => 'hidden'
    end

    event :show do
      transition 'hidden' => 'visible'
    end

    event :hide do
      transition 'visible' => 'hidden'
    end

    event :deny do
      transition ['hidden', 'visible'] => 'denied'
    end
  end

  # state_machines always defines with_/without_state scopes on the attribute name, but there is no state column
  # (the state is stored in value, and missing rows or globally denied switches can't be queried that way)
  singleton_class.class_eval do
    %i[with_state with_states without_state without_states].each { undef_method _1 }
  end

  def allowed?
    !denied?
  end

  def hideable?
    !globally_denied? && Settings.basic_hidden_switches.exclude?(switch_name.to_sym)
  end

  def globally_denied?
    false
  end

  def self.switch_name
    setting_name.delete_suffix('_switch')
  end

  delegate :switch_name, to: :class
end
