# One step for one ticket of a run on the devices of a Repair Café, started by n8n over SSH, see
# docs/adr/0091-laeufe-am-satz-aus-n8n-per-ssh-starten.adoc. n8n picks the tickets of the tag and calls the steps
# per ticket in this order: details, web search, web, details, type, problem. Called by manuel-set-run on unseven with
# rails runner, STEP and TICKET (the id) come from there:
#   STEP=details  asks the agent for brand, model, age and power source
#   STEP=type     asks the agent for the device type
#   STEP=problem  asks the agent for the problem found, ADR 88
#   STEP=web      reads the result of the web search of n8n as JSON from stdin and writes it as user n8n, ADR 87.
#                 manuel-set-run takes it from web-<TICKET>.json in the evaluations folder of n8n. It has query,
#                 model, hits with title and url, and answer as from Gufo.
# In this run the agents may overwrite as the agents of ADR 89: a value replaces the old one, an empty answer keeps it,
# invalid values are dropped, see zammad/agent_guard.rb. The web search fills only empty fields and fixes the spelling
# of the brand. Each changed field gets its own checklist item. Only tickets in Repairs, triggers, time based triggers
# and notifications stay off, and the title must not change. The last line is "MANUEL_JSON " and the result.
require 'json'

STEPS = { 'details' => 'MANUEL: Device details', 'type' => 'MANUEL: Device type', 'problem' => 'MANUEL: Problem' }.freeze
FIELDS = %w[device_type brand device_model power_supply year_of_manufacture product_age product_age_qualifier
            problem].freeze
# Checklist templates whose pattern gives one item per changed field, see zammad/texts/checklist.de.txt
FIELDS_TEMPLATE = ['MANUEL Felder geprüft', 'MANUEL fields reviewed'].freeze
PROBLEM_TEMPLATE = ['MANUEL Befund geprüft', 'MANUEL problem reviewed'].freeze
OFF = { disable: %w[Transaction::Trigger Transaction::TimeBasedTrigger Transaction::Notification],
        disable_notification: true }.freeze

def finish(result, code = 0)
  puts "MANUEL_JSON #{result.to_json}"
  exit code
end

step = ENV.fetch('STEP')
finish({ error: "Unbekannter Schritt #{step}" }, 2) if !(STEPS.keys + ['web']).include?(step)
ticket = Ticket.find_by(id: ENV.fetch('TICKET').to_i)
finish({ error: "Kein Ticket #{ENV.fetch('TICKET')} in Repairs" }, 2) if !ticket&.group&.name.to_s.start_with?('Repairs')

UserInfo.current_user_id = 1
TransactionDispatcher.request_options = -> { OFF }
title = ticket.title
before = FIELDS.index_with { |field| ticket[field] }

def template_id(names)
  ChecklistTemplate.find_by(name: names, active: true)&.id&.to_s
end

# The agent may overwrite in this run, as the agents of ADR 89
def ask(agent, ticket, step)
  run = Service::AI::Agent::Run.new(ai_agent: agent, ticket: ticket)
  run.define_singleton_method(:manuel_review?) { true }
  attempts = 0
  begin
    attempts += 1
    template = Service::AI::Agent::Run::Perform::Agent.new(ai_agent: agent, ai_result: run.send(:fetch_ai_agent_result)) # rubocop:disable Zammad/ForbidCallingServiceDirectly
    raise Service::AI::Agent::Run::TemporaryError, 'structure' if !template.result_structure_matches_content?
  # also when the model put text around the JSON, the next answer is usually clean
  rescue Service::AI::Agent::Run::TemporaryError, Service::AI::Agent::Run::PermanentError => e
    retry if attempts < 3
    return e.message
  end
  changes = template.perform
  changes.delete('checklist.add_from_template')
  id = template_id(step == 'problem' ? PROBLEM_TEMPLATE : FIELDS_TEMPLATE)
  changes['checklist.add_from_template'] = { 'checklist_template_id' => id } if id
  run.send(:apply_perform_changes, template)
  nil
rescue => e
  "#{e.class} #{e.message}"
end

def web_apply(ticket, item)
  n8n = User.find_by!(login: 'n8n')
  answer = item['answer'] || {}
  sources = answer['sources'] || {}
  html = ->(text) { CGI.escapeHTML(text.to_s) }
  squash = ->(text) { text.to_s.downcase.gsub(%r{[^a-z0-9]}, '') }
  year = Time.zone.today.year
  changes = {}

  web_power = answer['power_supply'].to_s
  power_options = ObjectManager::Attribute.get(object: 'Ticket', name: 'power_supply').data_option[:options].keys
  changes['power_supply'] = web_power if ticket.power_supply.blank? && power_options.include?(web_power)

  launch = answer['launch_year'].to_s[%r{\A\d{4}\z}]&.to_i
  if launch&.between?(1900, year) && ticket.product_age.blank? && ticket.year_of_manufacture.blank?
    changes['product_age'] = year - launch
    changes['product_age_qualifier'] = 'at_least'
  end

  web_brand = answer['brand'].to_s.strip
  if web_brand.present? && web_brand != ticket.brand.to_s && squash.(web_brand) == squash.(ticket.brand)
    changes['brand'] = web_brand
  end

  rows = [['Marke', ticket.brand, web_brand, sources['brand']],
          ['Bezeichnung', ticket.device_model, item['model'], nil],
          ['Art', ticket.device_type, answer['device_kind'], sources['device_kind']],
          ['Stromversorgung', ticket.power_supply, web_power, sources['power_supply']],
          ['Markteinführung', ticket.year_of_manufacture, launch, sources['launch_year']]]
  body = "<p>Websuche nach „#{html.(item['query'])}“ in SearXNG, ausgewertet von Gufo, nach ADR 87. Bitte prüfen.</p>" \
         '<table><tr><th>Feld</th><th>im Ticket</th><th>aus dem Netz</th><th>Quelle</th></tr>' +
         rows.map do |label, now, web, source|
           link = source.present? ? "<a href=\"#{html.(source)}\">#{html.(source)}</a>" : ''
           "<tr><td>#{label}</td><td>#{html.(now)}</td><td>#{html.(web)}</td><td>#{link}</td></tr>"
         end.join + '</table>'
  body += "<p>Eingetragen: #{html.(changes.map { |k, v| "#{k} = #{v}" }.join(', '))}</p>" if changes.any?
  hits = Array(item['hits']).map { |h| "<a href=\"#{html.(h['url'])}\">#{html.(h['title'])}</a>" }
  body += "<p>Treffer: #{hits.join(', ')}</p>" if hits.any?

  old = changes.keys.index_with { |field| ticket[field] }
  UserInfo.current_user_id = n8n.id
  Transaction.execute(OFF) do
    ticket.update!(changes.merge(updated_by_id: n8n.id)) if changes.any?
    Ticket::Article.create!(ticket_id: ticket.id, type: Ticket::Article::Type.lookup(name: 'note'),
                            sender: Ticket::Article::Sender.lookup(name: 'Agent'), internal: true,
                            content_type: 'text/html', subject: 'Websuche zu Marke und Bezeichnung', body: body,
                            created_by_id: n8n.id, updated_by_id: n8n.id)
  end
  UserInfo.current_user_id = 1
  return if changes.empty? || !(id = template_id(FIELDS_TEMPLATE))

  guard = Object.new.extend(ManuelAgentGuard)
  guard.define_singleton_method(:ticket) { ticket }
  guard.send(:manuel_review_items, id, old)
end

error = nil
if step == 'web'
  web_apply(ticket, JSON.parse($stdin.read))
else
  error = ask(AI::Agent.find_by!(name: STEPS[step]), ticket, step)
end

ticket.reload
if ticket.title != title
  Transaction.execute(OFF) { ticket.update!(title: title, updated_by_id: 1) }
  finish({ id: ticket.id, number: ticket.number, error: 'Titel hatte sich geändert und wurde zurückgesetzt' }, 1)
end
changes = FIELDS.reject { |field| ticket[field] == before[field] }.index_with { |field| ticket[field] }
finish({ id: ticket.id, number: ticket.number, step: step, changes: changes, error: error }.compact)
