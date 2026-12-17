# Keeps AI agents of MANUEL from overwriting what people entered and from writing invalid values, see
# docs/adr/0075-geraet-und-defekt-auf-klick-erkennen.adoc. Mounted as initializer by zammad/compose.yml.
#
# For agents whose name starts with "MANUEL: " every ticket field counts on its own. Filled fields stay, the
# others are written. Only a power source that is just the suggestion of the catalog may be replaced, see
# zammad/catalog_defaults.rb. When all fields are filled, the model is not asked at all. It is checked again
# before the answer is written, because someone may fill a field in between. Emptying a field allows a new run.
# Options that do not exist and numbers out of range are dropped.
#
# Agents that write notes and agents of others are not affected.

module ManuelAgentGuard
  PREFIX = 'MANUEL: '.freeze
  FIELD = %r{\Aticket\.(\w+)\z}

  private

  def execution_blocked_by_preconditions?
    return true if super
    return false if !ai_agent.name.start_with?(PREFIX)

    keys = action_definition['mapping'].to_h.keys
    keys.any? && keys.all? { |key| manuel_filled?(key) }
  end

  def apply_perform_changes(template)
    return super if !ai_agent.name.start_with?(PREFIX)

    ticket.reload
    changes = template.perform
    changes.delete_if { |key, change| manuel_filled?(key) || manuel_invalid?(key, change) }
    super if changes.any?
  end

  def manuel_filled?(key)
    field = key[FIELD, 1]
    return false if field.nil? || !ticket.has_attribute?(field) || ticket[field].blank?

    field != 'power_supply' || !defined?(ManuelCatalogDefaults) || !ManuelCatalogDefaults.suggested_power?(ticket)
  end

  # Empty values are fine, Zammad skips them
  def manuel_invalid?(key, change)
    field = key[FIELD, 1]
    value = change['value'] if change.is_a?(Hash)
    attribute = field && value.present? && ObjectManager::Attribute.get(object: 'Ticket', name: field)
    return false if !attribute

    options = attribute.data_option
    case attribute.data_type
    when 'integer'
      !value.to_s.match?(%r{\A\d+\z}) || !value.to_i.between?(options[:min] || 0, options[:max] || 999_999_999)
    when 'select'
      options[:options].is_a?(Hash) && !options[:options].key?(value.to_s)
    else
      false
    end
  end
end

Rails.application.config.to_prepare do
  run = Service::AI::Agent::Run
  run.prepend(ManuelAgentGuard) if run.ancestors.exclude?(ManuelAgentGuard)
end
