# Small checklist templates instead of one for the whole repair, loaded by zammad/setup.rb before the AI agents, see
# docs/adr/0082-checklisten-je-aktion-der-ki.adoc. The templates and their items come from
# zammad/texts/checklist.<lang>.txt, read by checklist_sections in zammad/setup.rb.
# Intake and repair are added by a macro each. The templates of MANUEL are added by the AI agent or the script that
# wrote something, so a person checks each entry of the AI, see zammad/ai.rb, zammad/agents.rb and
# zammad/contact_filter.rb. Zammad appends the items again when a ticket already has a checklist, so a second click
# or a second run gives them twice.
# The template "Repairs" of ADR 75, or "Repair Café" of an older Zammad, becomes the intake template and keeps its id.

LEGACY_CHECKLISTS = ['Repairs', 'Repair Café'].freeze

sections = checklist_sections
# The item on rating a suggestion only with the macros for indicator 3 of ADR 32, see zammad/macros.rb
sections['solution'][:items].reject! { |item| item.match?(%r{hilfreich|helpful}i) } if !Macro.exists?(name: 'Suggestion helpful')

templates = sections.to_h do |key, section|
  template = ChecklistTemplate.find_by(name: section[:name])
  if template.nil? && key == 'intake'
    template = ChecklistTemplate.find_by(name: LEGACY_CHECKLISTS)&.tap { |legacy| legacy.update!(name: section[:name], updated_by_id: 1) }
  end
  template ||= ChecklistTemplate.create!(name: section[:name], active: true, created_by_id: 1, updated_by_id: 1)
  current = template.sorted_item_ids.filter_map { |id| template.items.find_by(id: id)&.text }
  template.replace_items!(section[:items]) if current != section[:items]
  puts "Checkliste #{template.name}: #{template.items.count} Punkte, aktiv #{template.active}"
  [key, template]
end

{ 'intake' => ['Add checklist', tr('Add intake checklist', 'Checkliste Aufnahme')],
  'repair' => [nil, tr('Add repair checklist', 'Checkliste Reparatur')] }.each do |key, (legacy, name)|
  macro = Macro.find_by(name: name) || (legacy && Macro.find_by(name: legacy)) || Macro.new
  macro.assign_attributes(name: name, ux_flow_next_up: 'none', note: "Adds the checklist #{templates[key].name}, ADR 82",
                          perform: { 'checklist.add_from_template' => { 'checklist_template_id' => templates[key].id.to_s } })
  agent_save(macro, true)
  puts "Makro #{macro.name}, aktiv #{macro.active}"
end
