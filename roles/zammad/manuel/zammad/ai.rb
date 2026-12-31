# AI provider and Ticket Categorizer of MANUEL, loaded by zammad/setup.rb before agents.rb.
#
# Provider: with MANUEL_OLLAMA_URL, for example http://manuel:11434, a connection to Ollama serves chat with
# MANUEL_OLLAMA_MODEL (default qwen3.6:35b-a3b, ADR 23) and embeddings with MANUEL_OLLAMA_EMBEDDING_MODEL
# (default bge-m3, ADR 21), and the setting ai_provider is switched on. Without the variable nothing changes,
# a connection set by hand stays.
#
# Categorizer: fills the device type of new tickets in Repairs::Requests and Repairs, see
# docs/adr/0040-mit-dem-ticket-categorizer-von-zammad-beginnen.adoc. It offers the A and B entries of
# MANUEL_CATEGORIZER_CLASSES (default eval/categorizer/abc.tsv, also in the image and the
# container) and every entry of the catalog that a ticket already has as device type, see
# docs/adr/0084-auswahl-des-categorizer-um-genutzte-eintraege-erweitern.adoc. The agent Review fields gets the
# same list. Zammad sends the key of a tree option as its
# label, so every description starts with the German name, see
# docs/adr/0059-art-des-geraets-als-durchsuchbares-baum-feld.adoc. d3:9b checks the result afterwards,
# see zammad/category_check.rb. Zammad merges the definition of the agent over the one of its type, so the agent
# also sees brand and model and gets the instruction in zammad/prompts/categorizer.instruction.md: the device, not
# the broken part, and the most specific entry.
#
# Problem as reported: a custom agent writes the defect as the guest describes it, with the prompt in
# zammad/prompts/problem_reported.*, measured with eval/enrich.
#
# Device details: a custom agent takes over brand, model, age and power source from the messages, transcripts and
# notes, the web search note included, with the prompt in zammad/prompts/device_details.*. It sees the device type and
# its own fields, so a run keeps what the web search or people entered. The title is only a hint, see
# docs/adr/0075-geraet-und-defekt-auf-klick-erkennen.adoc. zammad/catalog_defaults.rb suggests power source, hazards
# and safety test from the device type.
#
# Problem found: a custom agent writes what was found and done into the field problem, from request and notes, with
# the prompt in zammad/prompts/problem.*, see docs/adr/0088-defekt-und-loesung-im-feld-befund-zusammenfassen.adoc.
#
# One macro starts these agents. The trigger does the same for new tickets, it is off until the team switches it
# on, and a later run never changes active. zammad/agent_guard.rb keeps them from overwriting filled fields,
# see docs/adr/0075-geraet-und-defekt-auf-klick-erkennen.adoc. Their order by n8n follows ADR 90.
#
# Review fields and Review problem may overwrite and empty, each only by its macro or a run on a set with
# zammad/review.rb, see docs/adr/0089-felder-mit-einem-zweiten-agenten-berichtigen.adoc.

require 'csv'

CATEGORIZER_AGENT = 'MANUEL: Device type'.freeze
PROBLEM_AGENT = 'MANUEL: Problem as reported'.freeze
DETAILS_AGENT = 'MANUEL: Device details'.freeze
FINDING_AGENT = 'MANUEL: Problem'.freeze
REVIEW_FIELDS_AGENT = 'MANUEL: Review fields'.freeze
REVIEW_PROBLEM_AGENT = 'MANUEL: Review problem'.freeze

ollama_url = ENV['MANUEL_OLLAMA_URL'].presence
if ollama_url
  connection = AI::ProviderConnection.find_or_initialize_by(name: 'MANUEL Ollama')
  connection.assign_attributes(
    provider:          'ollama',
    config:            { 'url'             => ollama_url.chomp('/'),
                         'model'           => ENV.fetch('MANUEL_OLLAMA_MODEL', 'qwen3.6:35b-a3b'),
                         'embedding_model' => ENV.fetch('MANUEL_OLLAMA_EMBEDDING_MODEL', 'bge-m3') },
    default_chat:      true,
    default_embedding: true,
  )
  connection.save! if connection.new_record? || connection.changed?
  Setting.set('ai_provider', true) if !Setting.get('ai_provider')
  puts "KI-Anbieter #{connection.name} mit #{connection.config['model']} und #{connection.config['embedding_model']}"
end

# The agents that macro and trigger start together
recognise = []

classes_path = ENV.fetch('MANUEL_CATEGORIZER_CLASSES', File.expand_path('../eval/categorizer/abc.tsv', __dir__))
catalog_path = ENV.fetch('MANUEL_CATALOG', File.expand_path('../katalog/kategorien.tsv', __dir__))

if File.exist?(classes_path) && File.exist?(catalog_path) && ObjectManager::Attribute.get(object: 'Ticket', name: 'device_type')
  catalog = CSV.read(catalog_path, col_sep: "\t", headers: true, quote_char: "\x00").to_h { |row| [row['key'], row] }
  # A and B, and every entry people already chose for a ticket, ADR 84
  used = Ticket.where.not(device_type: [nil, '']).distinct.pluck(:device_type).map(&:to_s)
  chosen = CSV.read(classes_path, col_sep: "\t", headers: true, quote_char: "\x00")
              .select { |row| %w[A B].include?(row['class']) }.map { |row| row['key'] }
  keys = (chosen | used).select { |key| catalog.key?(key) }
  descriptions = keys.to_h do |key|
    entry = catalog[key]
    [key, [entry['name'], entry['description']].compact_blank.map { |text| text.strip.chomp('.') }.join('. ')]
  end

  agent = AI::Agent.find_or_initialize_by(name: CATEGORIZER_AGENT)
  agent.assign_attributes(
    agent_type:           'TicketCategorizer',
    type_enrichment_data: { 'category' => 'device_type', 'multiple' => false },
    definition:           {
      'instruction_context' => { 'object_attributes' => { 'placeholder.category' => descriptions } },
      'instruction'         => File.read(File.join(__dir__, 'prompts', 'categorizer.instruction.md'), encoding: 'utf-8').strip,
      'entity_context'      => { 'object_attributes' => ['title'] + %w[brand device_model].select { |name| ObjectManager::Attribute.get(object: 'Ticket', name: name) },
                                 'articles' => 'all' },
    },
    # Zammad merges the mapping of the type below, which writes the device type, see execution_action_definition
    action_definition:    checklist_mapping('device_type').then { |mapping| mapping.any? ? { 'mapping' => mapping } : {} },
    note:                 'Device type of new tickets from the A and B entries of the catalog, ADR 40, checklist ADR 82',
  )
  agent_save(agent, true)

  recognise << agent
  puts "Agent #{agent.name} mit #{descriptions.size} Einträgen, aktiv #{agent.active}"
else
  puts 'Categorizer übersprungen, Liste der Klassen, Katalog oder Feld device_type fehlt'
end

if ObjectManager::Attribute.get(object: 'Ticket', name: 'problem_reported')
  prompt = ->(part) { File.read(File.join(__dir__, 'prompts', "problem_reported.#{part}.md"), encoding: 'utf-8').strip }
  agent = AI::Agent.find_or_initialize_by(name: PROBLEM_AGENT)
  agent.assign_attributes(
    agent_type:        'CustomAIAgent',
    definition:        {
      'role_description' => prompt.('role'),
      'instruction'      => prompt.('instruction'),
      'entity_context'   => { 'object_attributes' => ['title'], 'articles' => 'all' },
      'result_structure' => { 'problem_reported' => 'string' },
    },
    action_definition: {
      'mapping'           => { 'ticket.problem_reported' => { 'value' => '#{ai_agent_result.problem_reported}' } } # rubocop:disable Lint/InterpolationCheck
                               .merge(checklist_mapping('problem')),
      'skip_blank_values' => true,
    },
    note:              'Defect as the guest describes it, ADR 75, checklist ADR 82',
  )
  agent_save(agent, true)
  recognise << agent
  puts "Agent #{agent.name}, aktiv #{agent.active}"
end

DETAILS = %w[brand device_model year_of_manufacture product_age product_age_qualifier power_supply].freeze
if DETAILS.all? { |name| ObjectManager::Attribute.get(object: 'Ticket', name: name) }
  prompt = ->(part) { File.read(File.join(__dir__, 'prompts', "device_details.#{part}.md"), encoding: 'utf-8').strip }
  options = lambda do |name|
    ObjectManager::Attribute.get(object: 'Ticket', name: name).data_option[:options].keys.compact_blank.index_with { '' }
  end
  agent = AI::Agent.find_or_initialize_by(name: DETAILS_AGENT)
  agent.assign_attributes(
    agent_type:        'CustomAIAgent',
    definition:        {
      'role_description'    => prompt.('role'),
      'instruction'         => prompt.('instruction'),
      'instruction_context' => { 'object_attributes' => %w[product_age_qualifier power_supply].index_with { |name| options.(name) } },
      'entity_context'      => { 'object_attributes' => ['title'] + (%w[device_type] + DETAILS).select { |name| ObjectManager::Attribute.get(object: 'Ticket', name: name) },
                                 'articles' => 'all' },
      'result_structure'    => DETAILS.index_with { 'string' },
    },
    action_definition: {
      'mapping'           => DETAILS.to_h { |name| ["ticket.#{name}", { 'value' => "\#{ai_agent_result.#{name}}" }] }
                                    .merge(checklist_mapping('details')),
      'skip_blank_values' => true,
    },
    note:              'Brand, model, age and power source from messages and notes, ADR 75 and 96, checklist ADR 82',
  )
  agent_save(agent, true)
  recognise << agent
  puts "Agent #{agent.name}, aktiv #{agent.active}"
end

# Problem found: what was found and done, from request and notes, see
# docs/adr/0088-defekt-und-loesung-im-feld-befund-zusammenfassen.adoc. Only into an empty field.
# Both agents for the problem found also read the older fields, the solution above all, as long as they exist, and
# the result of the repair, which the problem found always ends with
OLD_PROBLEM_FIELDS = %w[problem_reported problem_found solution repair_result].select do |name|
  ObjectManager::Attribute.get(object: 'Ticket', name: name)
end.freeze

if ObjectManager::Attribute.get(object: 'Ticket', name: 'problem')
  prompt = ->(part) { File.read(File.join(__dir__, 'prompts', "problem.#{part}.md"), encoding: 'utf-8').strip }
  agent = AI::Agent.find_or_initialize_by(name: FINDING_AGENT)
  agent.assign_attributes(
    agent_type:        'CustomAIAgent',
    definition:        {
      'role_description' => prompt.('role'),
      'instruction'      => prompt.('instruction'),
      'entity_context'   => { 'object_attributes' => ['title'] + OLD_PROBLEM_FIELDS, 'articles' => 'all' },
      'result_structure' => { 'problem' => 'string' },
    },
    action_definition: {
      'mapping'           => { 'ticket.problem' => { 'value' => '#{ai_agent_result.problem}' } } # rubocop:disable Lint/InterpolationCheck
                               .merge(checklist_mapping('finding')),
      'skip_blank_values' => true,
    },
    note:              'Problem found and what was done, from request and notes, ADR 88, checklist ADR 82',
  )
  agent_save(agent, true)
  recognise << agent
  puts "Agent #{agent.name}, aktiv #{agent.active}"
end

# Agents that may overwrite and empty fields, only by macro or a run on a set, never by trigger, see
# docs/adr/0089-felder-mit-einem-zweiten-agenten-berichtigen.adoc. "-" empties a field, zammad/agent_guard.rb
# keeps only real changes and adds the checklist only then.
REVIEW_FIELDS = (['device_type'] + DETAILS).freeze
if descriptions.present? && REVIEW_FIELDS.all? { |name| ObjectManager::Attribute.get(object: 'Ticket', name: name) }
  prompt = ->(part) { File.read(File.join(__dir__, 'prompts', "review_fields.#{part}.md"), encoding: 'utf-8').strip }
  options = lambda do |name|
    ObjectManager::Attribute.get(object: 'Ticket', name: name).data_option[:options].keys.compact_blank.index_with { '' }
  end
  agent = AI::Agent.find_or_initialize_by(name: REVIEW_FIELDS_AGENT)
  agent.assign_attributes(
    agent_type:        'CustomAIAgent',
    definition:        {
      'role_description'    => prompt.('role'),
      'instruction'         => prompt.('instruction'),
      'instruction_context' => { 'object_attributes' => { 'device_type' => descriptions }
                                   .merge(%w[product_age_qualifier power_supply].index_with { |name| options.(name) }) },
      # The older fields show the device of the appointment, ADR 96
      'entity_context'      => { 'object_attributes' => ['title'] + REVIEW_FIELDS + OLD_PROBLEM_FIELDS, 'articles' => 'all' },
      'result_structure'    => REVIEW_FIELDS.index_with { 'string' },
    },
    action_definition: {
      'mapping'           => REVIEW_FIELDS.to_h { |name| ["ticket.#{name}", { 'value' => "\#{ai_agent_result.#{name}}" }] }
                                          .merge(checklist_mapping('review')),
      'skip_blank_values' => false,
    },
    note:              'Corrects or empties device type and details, only by macro, ADR 89, checklist ADR 82',
  )
  agent_save(agent, true)
  macro = Macro.find_or_initialize_by(name: tr('Review fields', 'Felder prüfen'))
  macro.assign_attributes(perform: { 'ai.ai_agent' => { 'ai_agent_id' => [agent.id] } }, ux_flow_next_up: 'none',
                          note: 'Corrects device type and details, also filled ones, ADR 89')
  agent_save(macro, true)
  puts "Agent #{agent.name}, aktiv #{agent.active}, Makro #{macro.name}"
end

if ObjectManager::Attribute.get(object: 'Ticket', name: 'problem')
  role = File.read(File.join(__dir__, 'prompts', 'problem.role.md'), encoding: 'utf-8').strip
  instruction = File.read(File.join(__dir__, 'prompts', 'review_problem.instruction.md'), encoding: 'utf-8').strip
  agent = AI::Agent.find_or_initialize_by(name: REVIEW_PROBLEM_AGENT)
  agent.assign_attributes(
    agent_type:        'CustomAIAgent',
    definition:        {
      'role_description' => role,
      'instruction'      => instruction,
      'entity_context'   => { 'object_attributes' => %w[title problem] + OLD_PROBLEM_FIELDS, 'articles' => 'all' },
      'result_structure' => { 'problem' => 'string' },
    },
    action_definition: {
      'mapping'           => { 'ticket.problem' => { 'value' => '#{ai_agent_result.problem}' } } # rubocop:disable Lint/InterpolationCheck
                               .merge(checklist_mapping('review_problem')),
      'skip_blank_values' => false,
    },
    note:              'Writes the problem found again, also a filled one, only by macro, ADR 88 and 89, checklist ADR 82',
  )
  agent_save(agent, true)
  macro = Macro.find_or_initialize_by(name: tr('Review problem', 'Befund prüfen'))
  macro.assign_attributes(perform: { 'ai.ai_agent' => { 'ai_agent_id' => [agent.id] } }, ux_flow_next_up: 'none',
                          note: 'Writes the problem found again from request and notes, ADR 88 and 89')
  agent_save(macro, true)
  puts "Agent #{agent.name}, aktiv #{agent.active}, Makro #{macro.name}"
end

if recognise.any?
  perform = { 'ai.ai_agent' => { 'ai_agent_id' => recognise.map(&:id) } }

  macro = Macro.find_or_initialize_by(name: tr('Recognise device and defect', 'Gerät und Defekt erkennen'))
  macro.assign_attributes(perform: perform, ux_flow_next_up: 'none',
                          note: 'Fills the empty fields for device, age, power source and problem as reported, ADR 75')
  agent_save(macro, true)

  # Took only the device type before
  Trigger.find_by(name: 'Repairs: Categorize device type')&.update!(name: 'Repairs: Recognise device and defect', updated_by_id: 1)
  trigger = Trigger.find_or_initialize_by(name: tr('Repairs: Recognise device and defect', 'Repairs: Gerät und Defekt erkennen'))
  trigger.assign_attributes(
    condition:                { 'operator' => 'AND', 'conditions' => [
      { 'name' => 'ticket.action', 'operator' => 'is', 'value' => 'create' },
      { 'name' => 'ticket.group_id', 'operator' => 'is', 'value' => Group.where(name: ['Repairs', 'Repairs::Requests']).order(:id).ids.map(&:to_s) },
      { 'name' => 'ticket.tags', 'operator' => 'contains one not', 'value' => 'spam, no-info, delete, obsolete, EUReCA' },
    ] },
    perform:                  perform,
    activator:                'action',
    execution_condition_mode: 'selective',
    note:                     'Does the same as the macro for every new request, ADR 75',
  )
  agent_save(trigger, false)
  puts "Makro #{macro.name}, aktiv #{macro.active}, Trigger #{trigger.name}, aktiv #{trigger.active}"
end

# Tickets that got their device type before zammad/catalog_defaults.rb was there. Without callbacks, so no
# trigger fires. Only while all three fields are empty.
if defined?(ManuelCatalogDefaults)
  count = Ticket.where.not(device_type: [nil, '']).find_each.count do |ticket|
    next false if %w[power_supply hazards safety_test].any? { |field| ticket[field].present? }

    values = ManuelCatalogDefaults.suggestions(ticket[:device_type], nil).compact_blank
    values.any? && ticket.update_columns(values) # rubocop:disable Rails/SkipsModelValidations
  end
  puts "Vorschläge aus dem Katalog: in #{count} Tickets nachgetragen"
else
  puts 'Vorschläge aus dem Katalog: catalog_defaults.rb nicht geladen'
end
