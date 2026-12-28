# Keeps AI agents of MANUEL from overwriting what people entered and from writing invalid values, see
# docs/adr/0075-geraet-und-defekt-auf-klick-erkennen.adoc. Mounted as initializer by zammad/compose.yml.
#
# For agents whose name starts with "MANUEL: " every ticket field counts on its own. Filled fields stay, the
# others are written. Only a power source that is just the suggestion of the catalog may be replaced, see
# zammad/catalog_defaults.rb. When all fields are filled, the model is not asked at all. It is checked again
# before the answer is written, because someone may fill a field in between. Emptying a field allows a new run.
# Options that do not exist, keys missing in a tree and numbers out of range are dropped.
#
# Agents whose name starts with "MANUEL: Review " may overwrite and empty fields, see
# docs/adr/0089-felder-mit-einem-zweiten-agenten-berichtigen.adoc. They run also when all fields are filled. An empty
# answer keeps the value, "-" empties the field, the same value as before is dropped. The checklist and other
# actions come along only when a field changes.
#
# Agents that write notes and agents of others are not affected.

module ManuelAgentGuard
  PREFIX = 'MANUEL: '.freeze
  REVIEW_PREFIX = 'MANUEL: Review '.freeze
  CLEAR = '-'.freeze
  FIELD = %r{\Aticket\.(\w+)\z}

  private

  def execution_blocked_by_preconditions?
    return true if super
    return false if !ai_agent.name.start_with?(PREFIX) || manuel_review?

    keys = action_definition['mapping'].to_h.keys
    keys.any? && keys.all? { |key| manuel_filled?(key) }
  end

  def apply_perform_changes(template)
    return super if !ai_agent.name.start_with?(PREFIX)

    ticket.reload
    changes = template.perform
    if manuel_review?
      manuel_review_changes!(changes)
      super if changes.keys.any? { |key| key.match?(FIELD) }
    else
      changes.delete_if { |key, change| manuel_filled?(key) || manuel_invalid?(key, change) }
      super if changes.any?
    end
  end

  def manuel_review?
    ai_agent.name.start_with?(REVIEW_PREFIX)
  end

  # Keeps only the fields the answer really changes, "-" becomes an empty value
  def manuel_review_changes!(changes)
    changes.delete_if do |key, change|
      field = key[FIELD, 1]
      next false if field.nil?
      next true if !change.is_a?(Hash) || !ticket.has_attribute?(field)

      value = change['value'].to_s.strip
      if value == CLEAR
        change['value'] = ''
        next ticket[field].blank?
      end
      value.empty? || value == ticket[field].to_s.strip || manuel_invalid?(key, change)
    end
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
    when 'tree_select'
      options[:options].is_a?(Array) && manuel_tree_values(options[:options]).exclude?(value.to_s)
    else
      false
    end
  end

  def manuel_tree_values(nodes)
    nodes.flat_map do |node|
      node = node.to_h.stringify_keys
      [node['value'].to_s, *manuel_tree_values(Array(node['children']))]
    end
  end
end

Rails.application.config.to_prepare do
  run = Service::AI::Agent::Run
  run.prepend(ManuelAgentGuard) if run.ancestors.exclude?(ManuelAgentGuard)
end
