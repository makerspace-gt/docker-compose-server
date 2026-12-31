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
# answer keeps the value, "-" empties the field, the same value as before is dropped. A device type outside the list
# of the agent, a C entry set by a person, stays. Other actions come along
# only when a field changes. Instead of the template they get one checklist item per changed field, built from the
# pattern in the template with old and new value.
#
# The finding (problem) an agent writes ends with the mark of MARKS, so it is marked as made with AI after
# Art. 50 Abs. 2 of the AI Act also outside of Zammad, see docs/adr/0093-ki-befunde-nach-ai-act-kennzeichnen.adoc.
#
# Agents that write notes and agents of others are not affected.

module ManuelAgentGuard
  PREFIX = 'MANUEL: '.freeze
  REVIEW_PREFIX = 'MANUEL: Review '.freeze
  CLEAR = '-'.freeze
  FIELD = %r{\Aticket\.(\w+)\z}
  MARKS = { 'problem' => '[KI-unterstützt erstellt gemäß Art. 50 Abs. 2 KI-VO]' }.freeze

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
      fields = changes.keys.filter_map { |key| key[FIELD, 1] }
      return if fields.empty?

      template_id = changes.delete('checklist.add_from_template')&.dig('checklist_template_id')
      before = fields.index_with { |field| ticket[field] }
      super
      manuel_review_items(template_id, before) if template_id
    else
      manuel_mark!(changes)
      changes.delete_if { |key, change| manuel_filled?(key) || manuel_invalid?(key, change) }
      super if changes.any?
    end
  end

  def manuel_review?
    ai_agent.name.start_with?(REVIEW_PREFIX)
  end

  # Puts the mark once at the end of each field of MARKS, also when the model wrote it itself. Empty answers and "-" stay.
  def manuel_mark!(changes)
    MARKS.each do |field, mark|
      change = changes["ticket.#{field}"]
      next if !change.is_a?(Hash)

      value = change['value'].to_s.gsub(mark, '').strip
      next if value.empty? || value == CLEAR

      change['value'] = "#{value} #{mark}"
    end
  end

  # Keeps only the fields the answer really changes, "-" becomes an empty value
  def manuel_review_changes!(changes)
    manuel_mark!(changes)
    changes.delete_if do |key, change|
      field = key[FIELD, 1]
      next false if field.nil?
      next true if !change.is_a?(Hash) || !ticket.has_attribute?(field)

      next true if manuel_outside_list?(field)

      value = change['value'].to_s.strip
      if value == CLEAR
        change['value'] = ''
        next ticket[field].blank?
      end
      value.empty? || value == ticket[field].to_s.strip || manuel_invalid?(key, change)
    end
  end

  # A device type the agent cannot choose, a C entry of the catalog, was set by a person from the whole catalog.
  # The agent would only replace it with a more general entry from its list, like Stuhl for Bürostuhl, ADR 96
  def manuel_outside_list?(field)
    return false if field != 'device_type' || ticket.device_type.blank?

    list = ai_agent.definition.to_h.dig('instruction_context', 'object_attributes', 'device_type')
    list.is_a?(Hash) && !list.key?(ticket.device_type.to_s)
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

  # One item per changed field from the pattern in the template, locked like Checklist.add_from_template!
  def manuel_review_items(template_id, before)
    template = ChecklistTemplate.find_by(id: template_id, active: true)
    pattern = template&.sorted_items&.first&.text
    return if pattern.blank?

    ticket.reload
    texts = before.filter_map do |field, old|
      # Only the mark of MARKS added is no change to check
      next if manuel_unmarked(field, old) == manuel_unmarked(field, ticket[field])

      values = { 'field' => manuel_label(field), 'before' => manuel_shown(field, old),
                 'after' => manuel_shown(field, ticket[field]) }
      pattern.gsub(%r{%\{(\w+)\}}) { values[Regexp.last_match(1)] }
    end
    return if texts.empty?

    ActiveRecord::Base.transaction(requires_new: true) do
      checklist_id = Ticket.where(id: ticket.id).lock('FOR NO KEY UPDATE').pick(:checklist_id)
      checklist = if checklist_id
                    Checklist.lock('FOR NO KEY UPDATE').find(checklist_id)
                  else
                    Checklist.create!(name: template.name, ticket: ticket)
                  end
      ids = texts.map { |text| checklist.items.create!(text: text, initial_clone: true).id.to_s }
      checklist.update!(sorted_item_ids: Array(checklist.sorted_item_ids).map(&:to_s) + ids)
    end
  end

  def manuel_unmarked(field, value)
    mark = MARKS[field]
    mark ? value.to_s.gsub(mark, '').strip : value.to_s
  end

  def manuel_locale
    Setting.get('locale_default').presence || 'en-us'
  end

  def manuel_label(field)
    display = ObjectManager::Attribute.get(object: 'Ticket', name: field)&.display || field
    Translation.translate(manuel_locale, display)
  end

  def manuel_shown(field, value)
    return manuel_locale.start_with?('de') ? 'leer' : 'empty' if value.blank?

    attribute = ObjectManager::Attribute.get(object: 'Ticket', name: field)
    options = attribute&.data_option.to_h.with_indifferent_access
    shown = case attribute&.data_type
            when 'tree_select' then manuel_tree_name(Array(options[:options]), value.to_s) || value
            when 'select' then options[:options].is_a?(Hash) ? Translation.translate(manuel_locale, options[:options][value.to_s] || value) : value
            else value
            end
    "„#{shown.to_s.squish.truncate(80)}“"
  end

  def manuel_tree_name(nodes, value)
    nodes.each do |node|
      node = node.to_h.stringify_keys
      return node['name'] if node['value'].to_s == value

      found = manuel_tree_name(Array(node['children']), value)
      return found if found
    end
    nil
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
