# One step for one ticket of a run on the devices of a Repair Café, started by n8n over SSH, see
# docs/adr/0091-laeufe-am-satz-aus-n8n-per-ssh-starten.adoc. n8n picks the tickets of the tag and calls the steps
# per ticket in this order: details, web, details, type, problem. Called by manuel-set-run on unseven with rails
# runner, STEP and TICKET (the id) come from there:
#   STEP=details  asks the agent for brand, model, age and power source
#   STEP=type     asks the agent for the device type
#   STEP=problem  asks the agent for the problem found, ADR 88
#   STEP=review   asks the agent "MANUEL: Review fields", which sees the current values, to check device type and
#                 details again after the rules of ADR 96 and change only what the ticket contradicts, only when an
#                 AI agent, System or n8n wrote one of these fields at some point
#   STEP=rewrite  asks the agent "MANUEL: Review problem", which sees the current finding, to write it again after the
#                 rules of ADR 96, only when an AI agent, System or n8n wrote the finding at some point. A finding a
#                 person corrected keeps its facts. The result also says whether more than the mark of ADR 93
#                 changed (reworded)
#   review and rewrite are started by n8n/workflows/rewrite_problems.json and also give all values before and after.
#   With SINCE (an ISO time, the start of the run) a ticket whose finding the AI wrote since then counts as done and
#   asks no model, and values_before holds each value before its first change since then. So a run that was cut
#   off, and the trial run, still give one row per ticket with the original values, and n8n needs no history
#   STEP=web      searches brand and model in SearXNG on MANUEL, lets Gufo read the hits and writes the result as
#                 user n8n, ADR 87. Without a model it searches brand and the name of the device type from the
#                 catalog and only fixes the spelling of the brand. Without brand it does nothing, and also when
#                 a note of a search for the same words is already on the ticket. Only brand, model and the
#                 name of the device type leave the house, ADR 48.
# In this run the agents may overwrite as the agents of ADR 89: a value replaces the old one, an empty answer keeps it,
# invalid values are dropped, see zammad/agent_guard.rb. The web search fills only empty fields and fixes the spelling
# of the brand. Each changed field gets its own checklist item. Only tickets in Repairs, triggers, time based triggers
# and notifications stay off, and the title must not change. The last line is "MANUEL_JSON " and the result.
require 'json'
require 'net/http'
require 'uri'

STEPS = { 'details' => 'MANUEL: Device details', 'type' => 'MANUEL: Device type', 'problem' => 'MANUEL: Problem',
          'review' => 'MANUEL: Review fields', 'rewrite' => 'MANUEL: Review problem' }.freeze
FIELDS = %w[device_type brand device_model power_supply year_of_manufacture product_age product_age_qualifier
            problem].freeze
# Checklist templates whose pattern gives one item per changed field, see zammad/texts/checklist.de.txt
FIELDS_TEMPLATE = ['MANUEL Felder geprüft', 'MANUEL fields reviewed'].freeze
PROBLEM_TEMPLATE = ['MANUEL Befund geprüft', 'MANUEL problem reviewed'].freeze
OFF = { disable: %w[Transaction::Trigger Transaction::TimeBasedTrigger Transaction::Notification],
        disable_notification: true }.freeze
# Reached from the containers of Zammad on unseven over Tailscale, as the agents reach Gufo
SEARXNG = 'http://manuel:8888/search'.freeze
GUFO = URI('http://manuel:8080/v1/chat/completions')
WEB_PROMPT = <<~TEXT.freeze
  You read web search results about one device and answer with JSON only, no other text.
  Device: brand "%<brand>s", model "%<model>s", kind "%<kind>s".
  Keys:
  - brand: the manufacturer in its official spelling, for example MEDION or PARI, or "" if the results do not show
    it. A product line or sub-brand gives its manufacturer, for example Philips for Senseo or AVM for FRITZ!. The
    brand in the ticket may be misspelled or misheard, for example WMS for WMF or Chivo for Tchibo. Give the
    brand the results show for such a device
  - launch_year: the year the model first came on the market as a number, or null if no result names it. Evidence is
    a test or article about this model with a date, "erhältlich seit", "gelistet seit", "released" or the year of a
    manual. When results name several years, take the earliest. A shop page without a date is no evidence
  - power_supply: one of %<power>s, or "" if unclear. mains means a plug for 230 V, adapter an external power supply
  - device_kind: what kind of device it is in a few English words, or ""
  - sources: an object with the URL of the result for each of brand, launch_year, power_supply and device_kind that
    you filled, taken from the results below
  Use only the results below. Do not guess.

  Results:
  %<results>s
TEXT

# Sometimes the model writes its reasons before the JSON, then Zammad cannot read the answer, also not on the third
# try. Only in this run the last complete JSON object of the answer is taken, ADR 96
module ManuelJsonAround
  private

  def transform_json_response(result)
    cleaned = super
    JSON.parse(cleaned)
    cleaned
  rescue JSON::ParserError
    text = result.to_s
    stop = text.rindex('}')
    return cleaned if !stop

    starts = (0...stop).select { |i| text[i] == '{' }.reverse
    found = starts.lazy.map { |i| text[i..stop] }.find do |part|
      JSON.parse(part).is_a?(Hash)
    rescue JSON::ParserError
      false
    end
    found || cleaned
  end
end
AI::Provider.prepend(ManuelJsonAround) if defined?(AI::Provider) && AI::Provider.private_method_defined?(:transform_json_response)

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
since = ENV['SINCE'].present? ? Time.zone.parse(ENV['SINCE']) : nil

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
  id = template_id(%w[problem rewrite].include?(step) ? PROBLEM_TEMPLATE : FIELDS_TEMPLATE)
  changes['checklist.add_from_template'] = { 'checklist_template_id' => id } if id
  run.send(:apply_perform_changes, template)
  nil
rescue => e
  "#{e.class} #{e.message}"
end

def power_options
  ObjectManager::Attribute.get(object: 'Ticket', name: 'power_supply').data_option[:options].keys.map(&:to_s)
end

def web_search(query)
  uri = URI("#{SEARXNG}?#{URI.encode_www_form(q: query, format: 'json')}")
  found = Net::HTTP.start(uri.host, uri.port, read_timeout: 60) { |http| JSON.parse(http.get(uri.request_uri).body) }
  Array(found['results']).first(5)
end

def web_ask(ticket, hits)
  text = hits.each_with_index.map do |h, i|
    date = h['publishedDate'].present? ? "\nDate: #{h['publishedDate']}" : ''
    "[#{i + 1}] #{h['title']}\nURL: #{h['url']}#{date}\n#{h['content']}"
  end.join("\n\n")
  prompt = format(WEB_PROMPT, brand: ticket.brand, model: ticket.device_model, kind: kind_name(ticket),
                              power: power_options, results: text)
  reply = Net::HTTP.start(GUFO.host, GUFO.port, read_timeout: 600) do |http|
    body = { model: 'qwen4', temperature: 0, messages: [{ role: 'user', content: prompt }] }.to_json
    JSON.parse(http.post(GUFO.path, body, 'Content-Type' => 'application/json').body)
  end
  content = reply.dig('choices', 0, 'message', 'content').to_s
  json = content[content.index('{')..content.rindex('}')] if content.include?('{') && content.include?('}')
  begin
    json ? JSON.parse(json) : {}
  rescue JSON::ParserError
    {}
  end
end

# The German name of the device type from the catalog, "" without one
def kind_name(ticket)
  attribute = ObjectManager::Attribute.get(object: 'Ticket', name: 'device_type')
  ManuelTreeSelectLabel.name(attribute, ticket.device_type, 'de-de').to_s
end

# The words that leave the house: brand and model, without a model brand and the name of the device type
def web_query(ticket)
  return '' if ticket.brand.blank?

  [ticket.brand, ticket.device_model.presence || kind_name(ticket)].compact_blank.join(' ')
end

# Searches only the words of web_query and returns query, model, hits and the answer of Gufo, nil without a brand.
# Shops rarely name a year, tests do, so without a launch year a second search adds "Test". Without a model there
# is no year to find, only the spelling of the brand
def web_lookup(ticket)
  return if ticket.brand.blank?

  query = web_query(ticket)
  hits = web_search(query)
  answer = web_ask(ticket, hits)
  second = nil
  if answer['launch_year'].blank? && ticket.device_model.present?
    second = "#{query} Test"
    hits = (hits + web_search(second)).uniq { |h| h['url'] }.first(10)
    answer = web_ask(ticket, hits)
  end
  { 'query' => query, 'second' => second, 'model' => ticket.device_model, 'answer' => answer,
    'hits' => hits.map { |h| { 'title' => h['title'], 'url' => h['url'] } } }
end

WEB_SUBJECT = 'Websuche zu Marke und Bezeichnung'.freeze

# True when a note of an earlier web search for exactly these words is on the ticket
def web_done?(ticket)
  n8n = User.find_by!(login: 'n8n')
  query = CGI.escapeHTML(web_query(ticket))
  Ticket::Article.where(ticket_id: ticket.id, created_by_id: n8n.id, subject: WEB_SUBJECT)
                 .any? { |article| article.body.include?("Websuche nach „#{query}“") }
end

# The age counts at the event, not today: the year of the last date tag (the last appointment, ADR 86),
# without one the year the ticket was created
def event_year(ticket)
  last = ticket.tag_list.grep(%r{\A\d{4}-\d{2}-\d{2}\z}).max
  last ? last[0, 4].to_i : ticket.created_at.year
end

def web_apply(ticket, item)
  n8n = User.find_by!(login: 'n8n')
  answer = item['answer'] || {}
  sources = answer['sources'] || {}
  html = ->(text) { CGI.escapeHTML(text.to_s) }
  year = event_year(ticket)
  # Without a model the hits are about the brand only, so nothing but its spelling is taken
  model = ticket.device_model.present?
  changes = {}

  web_power = model ? answer['power_supply'].to_s : ''
  changes['power_supply'] = web_power if ticket.power_supply.blank? && power_options.include?(web_power)

  launch = model ? answer['launch_year'].to_s[%r{\A\d{4}\z}]&.to_i : nil
  if launch&.between?(1900, year) && ticket.product_age.blank? && ticket.year_of_manufacture.blank?
    # The launch year goes into the year of manufacture too, the device was built in it at the earliest, so it is
    # at most this old
    changes['year_of_manufacture'] = launch
    changes['product_age'] = year - launch
    changes['product_age_qualifier'] = 'at_most'
  end

  # Gufo decides on the spelling, also for misspelled or misheard brands like WMS for WMF
  web_brand = answer['brand'].to_s.strip
  changes['brand'] = web_brand if web_brand.present? && web_brand != ticket.brand.to_s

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
  body += "<p>Ohne Jahr in den ersten Treffern auch gesucht nach „#{html.(item['second'])}“.</p>" if item['second']
  body += "<p>Treffer: #{hits.join(', ')}</p>" if hits.any?

  old = changes.keys.index_with { |field| ticket[field] }
  UserInfo.current_user_id = n8n.id
  Transaction.execute(OFF) do
    ticket.update!(changes.merge(updated_by_id: n8n.id)) if changes.any?
    Ticket::Article.create!(ticket_id: ticket.id, type: Ticket::Article::Type.lookup(name: 'note'),
                            sender: Ticket::Article::Sender.lookup(name: 'Agent'), internal: true,
                            content_type: 'text/html', subject: WEB_SUBJECT, body: body,
                            created_by_id: n8n.id, updated_by_id: n8n.id)
  end
  UserInfo.current_user_id = 1
  return if changes.empty? || !(id = template_id(FIELDS_TEMPLATE))

  guard = Object.new.extend(ManuelAgentGuard)
  guard.define_singleton_method(:ticket) { ticket }
  guard.send(:manuel_review_items, id, old)
end

def field_history(ticket, names)
  attributes = History::Attribute.where(name: names).to_h { |attribute| [attribute.id, attribute.name] }
  entries = History.where(history_object_id: History::Object.find_by!(name: 'Ticket').id, o_id: ticket.id,
                          history_attribute_id: attributes.keys).order(:id)
  entries.map { |entry| [attributes[entry.history_attribute_id], entry] }
end

# True when an AI agent, System or user n8n changed one of these fields, at some point or since a time, like
# zammad/mark_problems.rb
def by_ai?(ticket, names, since = nil)
  machine = [1, User.find_by(login: 'n8n')&.id].compact
  field_history(ticket, names).any? do |_, entry|
    (entry.sourceable_type == 'AI::Agent' || machine.include?(entry.created_by_id)) &&
      (since.nil? || entry.created_at >= since)
  end
end

# Each value as it was before its first change since the time, Zammad keeps at most 500 characters in the history
def values_at(ticket, current, since)
  return current if since.nil?

  first = field_history(ticket, current.keys).select { |_, entry| entry.created_at >= since }.uniq(&:first)
  current.merge(first.to_h { |name, entry| [name, entry.value_from.to_s] })
end

# The finding without the mark of ADR 93, to see whether more than the mark changed
def unmarked(value)
  ManuelAgentGuard::MARKS.values.reduce(value.to_s) { |text, mark| text.gsub(mark, '') }.strip
end

error = nil
skipped = nil
if %w[review rewrite].include?(step) && since && by_ai?(ticket, ['problem'], since)
  skipped = "Befund seit #{since.iso8601} schon von der KI geschrieben"
elsif step == 'rewrite' && ticket.problem.blank?
  skipped = 'Kein Befund'
elsif step == 'rewrite' && !by_ai?(ticket, ['problem'])
  skipped = 'Befund nie von der KI geschrieben'
elsif step == 'review' && !by_ai?(ticket, FIELDS - ['problem'])
  skipped = 'Felder nie von der KI geschrieben'
elsif step == 'web'
  begin
    if web_done?(ticket)
      skipped = 'Websuche für diese Marke und Bezeichnung schon gemacht'
    else
      item = web_lookup(ticket)
      web_apply(ticket, item) if item
    end
  rescue => e
    error = "Websuche: #{e.class} #{e.message}"
  end
else
  error = ask(AI::Agent.find_by!(name: STEPS[step]), ticket, step)
end

ticket.reload
if ticket.title != title
  Transaction.execute(OFF) { ticket.update!(title: title, updated_by_id: 1) }
  finish({ id: ticket.id, number: ticket.number, error: 'Titel hatte sich geändert und wurde zurückgesetzt' }, 1)
end
changes = FIELDS.reject { |field| ticket[field] == before[field] }.index_with { |field| ticket[field] }
extra = {}
if %w[review rewrite].include?(step)
  original = values_at(ticket, before, since)
  extra = { title: ticket.title, values_before: original, values_after: FIELDS.index_with { |field| ticket[field] } }
  extra[:reworded] = unmarked(ticket.problem) != unmarked(original['problem']) if step == 'rewrite' && !error
end
finish({ id: ticket.id, number: ticket.number, step: step, changes: changes, before: before.slice(*changes.keys),
         skipped: skipped, error: error }.merge(extra).compact)
