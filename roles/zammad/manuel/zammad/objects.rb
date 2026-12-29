# Ticket and guest fields MANUEL needs, loaded by zammad/setup.rb, see PLAN.md, section "Stammdaten für die
# Felder im Ticket", and docs/adr/0052-erfasste-daten-festlegen.adoc.
#
# Names follow the Open Repair Data Standard where it has a field, for example brand and
# year_of_manufacture. Values are English and stay in the ticket, the labels are translated by Zammad.
# The values follow the form on reparatur-initiativen.org and the result tree of our Zammad as exported
# on 13.11.2026, see eval/ora/result_mapping.tsv for the old German values.
# The catalog is read from MANUEL_CATALOG or katalog/kategorien.tsv next to this folder. Without it the
# field for the kind of device is left out.

require 'csv'

AGENT_SCREENS = {
  create_middle: { 'ticket.agent' => { shown: true, required: false, item_class: 'column' } },
  edit:          { 'ticket.agent' => { shown: true, required: false } },
}.freeze

# Guest fields as in our Zammad of 15.11.2026, shown when agents create, view or edit a user
USER_SCREENS = {
  create: { 'ticket.agent' => { shown: true, required: false }, 'admin.user' => { shown: true, required: false } },
  view:   { 'ticket.agent' => { shown: true }, 'admin.user' => { shown: true } },
  edit:   { 'ticket.agent' => { shown: true, required: false }, 'admin.user' => { shown: true, required: false } },
}.freeze

def field(name, display, data_type, data_option, position, object: 'Ticket')
  ObjectManager::Attribute.add(
    object:        object,
    name:          name,
    display:       display,
    data_type:     data_type,
    data_option:   { null: true, **data_option },
    active:        true,
    screens:       object == 'User' ? USER_SCREENS : AGENT_SCREENS,
    position:      position,
    created_by_id: 1,
    updated_by_id: 1,
  )
end

# Options as { value => [English label, German label] }
def choice(options, **extra)
  labels = options.to_h { |value, (english, german)| [value, tr(english, german)] }
  { options: labels, default: '', nulloption: true, multiple: false, translate: true, maxlength: 255, **extra }
end

def text(rows: 3, maxlength: 1000)
  { type: 'textarea', maxlength: maxlength, rows: rows, default: '' }
end

load File.join(__dir__, 'result_tree.rb') unless defined?(RESULT_TREE)

def result_tree
  RESULT_TREE.map do |(english, german), children|
    node = { 'name' => tr(english, german), 'value' => english }
    if children.any?
      node['children'] = children.map do |child, child_german|
        { 'name' => tr(child, child_german), 'value' => "#{english}::#{child}" }
      end
    end
    node
  end
end

# Catalog key as value and English name as label, so the key stays in the ticket when a name changes,
# see ADR 13. Entries without an English name show the German one. A flat tree_select instead of a
# select, because only a tree can be searched in every interface of Zammad, see
# docs/adr/0059-art-des-geraets-als-durchsuchbares-baum-feld.adoc. Sorted by the German name.
catalog_path = ENV.fetch('MANUEL_CATALOG', File.expand_path('../katalog/kategorien.tsv', __dir__))
if File.exist?(catalog_path)
  rows = CSV.read(catalog_path, col_sep: "\t", headers: true, liberal_parsing: true, quote_char: "\x00")
  items = rows.sort_by { |row| row['name'].downcase }.map do |row|
    { 'name' => tr(row['name_en'].presence || row['name'], row['name']), 'value' => row['key'] }
  end
  field('device_type', tr('Device type', 'Art des Geräts'), 'tree_select',
        { options: items, default: '', nulloption: true, multiple: false, translate: true, maxlength: 255 }, 1100)
else
  puts "Kein Katalog unter #{catalog_path}, Feld device_type ausgelassen"
end

# Generic for items without a brand, as the Open Repair Data Standard calls them, see docs/adr/0052
field('brand', tr('Brand', 'Marke'), 'input', { type: 'text', maxlength: 120, default: '' }, 1110)
field('device_model', tr('Model or type', 'Bezeichnung'), 'input', { type: 'text', maxlength: 120, default: '' }, 1120)
field('year_of_manufacture', tr('Year of manufacture', 'Baujahr'), 'integer',
      { min: 1900, max: 2100, default: nil }, 1210)
# The uncertainty goes into product_age_qualifier, for example at_least for "at least 12 years"
field('product_age', tr('Age in years', 'Alter in Jahren'), 'integer', { min: 0, max: 200, default: nil }, 1212)
field('product_age_qualifier', tr('Age given as', 'Angabe zum Alter'), 'select',
      choice({ 'exact' => %w[Exact genau], 'about' => %w[About etwa], 'at_least' => ['At least', 'mindestens'],
               'at_most' => ['At most', 'höchstens'] }),
      1214)
field('power_supply', tr('Power source', 'Stromversorgung'), 'select',
      choice({ 'adapter'      => ['Power adapter', 'mit Netzteil'],
               'mains'        => ['230 V', '230 V'],
               'battery'      => ['Disposable battery', 'Batterie'],
               'rechargeable' => ['Rechargeable battery', 'Akku'],
               'none'         => ['No cable (mechanical)', 'ohne Kabel (Mechanik)'] }), 1140)
# The defect reported or suspected before the event, the defect found during the repair and the solution
field('problem_reported', tr('Problem as reported', 'Defekt laut Anmeldung'), 'textarea', text, 1130)
# What was found and done, written by an AI agent from request and notes and sent as problem to the Open Repair
# Alliance. It replaces the three fields around it once their contents are moved, see
# docs/adr/0088-defekt-und-loesung-im-feld-befund-zusammenfassen.adoc
field('problem', tr('Problem', 'Befund'), 'textarea', text, 1135)
field('problem_found', tr('Problem found', 'Festgestellter Defekt'), 'textarea', text, 1200)
field('solution', tr('Solution', 'Lösung'), 'textarea', text, 1205)
field('repair_result', tr('Result', 'Ergebnis'), 'tree_select',
      { options: result_tree, default: '', nulloption: true, multiple: false, translate: true, maxlength: 255 }, 1180)
# Who repaired is the owner of the ticket, the agent Gast from groups.rb when the guest repaired alone.
# The appointment is the pending time with date and time, kept by keep_pending_time.rb. Neither needs
# a field, see docs/adr/0032-kennzahlen-der-erprobung-erheben.adoc and
# docs/adr/0053-termin-in-der-wartezeit-behalten.adoc.
# Hazards of the repair, proposed from the column hazards of the catalog and editable in the ticket, see
# docs/adr/0056-gefahren-am-geraet-festhalten.adoc
field('hazards', tr('Hazards', 'Gefahren'), 'multiselect',
      choice({ 'high_voltage'        => ['High voltage', 'Hochspannung'],
               'radiation'           => %w[Radiation Strahlung],
               'battery'             => ['Large battery', 'Großer Akku'],
               'gas'                 => %w[Gas Gas],
               'hazardous_substance' => ['Hazardous substance', 'Gefahrstoff'],
               'life_critical'       => ['Life-critical if faulty', 'Lebensgefahr bei Fehlfunktion'] }, multiple: true), 1160)
# Empty means not decided yet, recommended means a check is due, see case-study chapter 7
field('safety_test', tr('Safety test VDE 0701/0702', 'VDE 0701/0702 geprüft'), 'select',
      choice({ 'recommended' => %w[Recommended empfohlen], 'yes' => %w[Yes Ja], 'no' => %w[No Nein] }), 1150)
# Only filled in the statistics ticket of each date, see PLAN.md, phase 0
field('donations', tr('Donations in euros', 'Spenden in Euro'), 'integer', { min: 0, max: 100_000, default: nil }, 1220)
field('needs', tr('Needs of the repair group', 'Bedarf der Initiative'), 'textarea', text(maxlength: 2000), 1225)
# Fields of Zammad itself between the fields of the repair, so the sidebar follows the counter of the Repair Café
{ 'owner_id' => 1170, 'state_id' => 1190, 'pending_time' => 1195, 'group_id' => 1240 }.each do |name, position|
  attribute = ObjectManager::Attribute.get(object: 'Ticket', name: name)
  attribute.update!(position: position, updated_by_id: 1) if attribute && attribute.position != position
end

# Guest fields, see docs/adr/0058-felder-des-bestehenden-zammad-uebernehmen.adoc. Agents set them, the AI
# agents never do. zammad/migrate_guest_fields.rb takes over the values of the older German fields.
def yes_no
  { options: { true => tr('yes', 'ja'), false => tr('no', 'nein') }, default: false, translate: true }
end

field('house_rules_consent', tr('House rules consent', 'Einverständnis Hausordnung'), 'boolean', yes_no, 810, object: 'User')
field('supporting_member', tr('Supporting member', 'Fördermitgliedschaft'), 'boolean', yes_no, 820, object: 'User')
field('newsletter_repair_events', tr('Newsletter repair events', 'Newsletter Repair Café'), 'boolean', yes_no, 855, object: 'User')
field('newsletter_processed', tr('Newsletter processed', 'Newsletter bearbeitet'), 'boolean', yes_no, 857, object: 'User')
