# One step of the run on the devices of a Repair Café, started by n8n over SSH, see
# docs/adr/0091-laeufe-am-satz-aus-n8n-per-ssh-starten.adoc. Called by manuel-set-run on unseven with rails runner,
# STEP and TAG come from there:
#   STEP=tickets  lists the devices of TAG as in ADR 86, tickets in Repairs whose last date tag is TAG, no No-show
#   STEP=details  asks the agent for brand, model, age and power source for each of them
#   STEP=type     asks the agent for the device type for each of them
#   STEP=problem  asks the agent for the problem found for each of them, ADR 88
#   STEP=web      reads the results of the web search as JSON from stdin and writes them as user n8n, ADR 87.
#                 manuel-set-run takes them from web-<TAG>.json in the evaluations folder of n8n, only for devices
#                 of TAG. Each item has id, query, model, hits with title and url, and answer as from Gufo.
# Agents write through zammad/agent_guard.rb as the agents of ADR 89: a value replaces the old one, an empty answer
# keeps it, invalid values are dropped, and each changed field gets its own checklist item. Triggers, time based
# triggers and notifications stay off, and the title must not change. The last line of the output is "MANUEL_JSON " and the result.
require 'json'

STEPS = { 'details' => 'MANUEL: Device details', 'type' => 'MANUEL: Device type', 'problem' => 'MANUEL: Problem' }.freeze
FIELDS = %w[device_type brand device_model power_supply year_of_manufacture product_age product_age_qualifier
            problem].freeze
DATE_TAG = %r{\A\d{4}-\d{2}-\d{2}\z}
OFF = { disable: %w[Transaction::Trigger Transaction::TimeBasedTrigger Transaction::Notification],
        disable_notification: true }.freeze

step = ENV.fetch('STEP')
tag = ENV.fetch('TAG')
abort "Unbekannter Schritt #{step}" if !(STEPS.keys + %w[tickets web]).include?(step)
abort "Kein Datum #{tag}" if !tag.match?(DATE_TAG)

UserInfo.current_user_id = 1
TransactionDispatcher.request_options = -> { OFF }

def devices(tag)
  Ticket.joins(:group).where(groups: { name: 'Repairs' }).order(:id).select do |ticket|
    tags = ticket.tag_list
    tags.include?(tag) && tags.grep(DATE_TAG).max == tag && !ticket[:repair_result].to_s.start_with?('No-show')
  end
end

# Puts the title back and stops the run when a step changed it
def keep_title!(ticket, title)
  return if ticket.reload.title == title

  Transaction.execute(OFF) { ticket.update!(title: title, updated_by_id: 1) }
  puts "MANUEL_JSON #{{ error: "Titel von #{ticket.number} hatte sich geändert und wurde zurückgesetzt" }.to_json}"
  exit 1
end

# Checklist templates whose pattern gives one item per changed field, see zammad/texts/checklist.de.txt
REVIEW_TEMPLATES = { 'problem' => ['MANUEL Befund geprüft', 'MANUEL problem reviewed'] }
                   .tap { |h| h.default = ['MANUEL Felder geprüft', 'MANUEL fields reviewed'] }.freeze

# The agent may overwrite filled fields in this run, as the agents of ADR 89: a value replaces, an empty answer keeps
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
  review = ChecklistTemplate.find_by(name: REVIEW_TEMPLATES[step], active: true)
  changes['checklist.add_from_template'] = { 'checklist_template_id' => review.id.to_s } if review
  run.send(:apply_perform_changes, template)
  nil
rescue => e
  "#{e.class} #{e.message}"
end

def web_apply(item, n8n)
  ticket = Ticket.find(item['id'])
  title = ticket.title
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

  UserInfo.current_user_id = n8n.id
  Transaction.execute(OFF) do
    ticket.update!(changes.merge(updated_by_id: n8n.id)) if changes.any?
    Ticket::Article.create!(ticket_id: ticket.id, type: Ticket::Article::Type.lookup(name: 'note'),
                            sender: Ticket::Article::Sender.lookup(name: 'Agent'), internal: true,
                            content_type: 'text/html', subject: 'Websuche zu Marke und Bezeichnung', body: body,
                            created_by_id: n8n.id, updated_by_id: n8n.id)
  end
  UserInfo.current_user_id = 1
  keep_title!(ticket, title)
  { id: ticket.id, number: ticket.number, changes: changes }
end

result =
  case step
  when 'tickets'
    devices(tag).map { |t| { id: t.id, number: t.number, title: t.title, brand: t.brand, device_model: t.device_model } }
  when 'web'
    tickets = devices(tag).map(&:id)
    n8n = User.find_by!(login: 'n8n')
    JSON.parse($stdin.read).select { |item| tickets.include?(item['id'].to_i) }.map { |item| web_apply(item, n8n) }
  else
    agent = AI::Agent.find_by!(name: STEPS[step])
    devices(tag).map do |ticket|
      title = ticket.title
      before = FIELDS.index_with { |field| ticket[field] }
      error = ask(agent, ticket, step)
      keep_title!(ticket, title)
      changed = FIELDS.reject { |field| ticket[field] == before[field] }.index_with { |field| ticket[field] }
      puts "#{ticket.number} #{title.inspect} #{error || changed.inspect}"
      { id: ticket.id, number: ticket.number, changes: changed, error: error }.compact
    end
  end

puts "MANUEL_JSON #{result.to_json}"
