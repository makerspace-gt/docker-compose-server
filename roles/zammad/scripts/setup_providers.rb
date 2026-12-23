# Sets the AI provider of MANUEL, reached through the container zammad-tailscale.
#
# Since 2026-12-23 MANUEL serves Qwen4 35B-A3B with Gufo over an OpenAI compatible API, see
# docs/adr/0081-sprachmodell-mit-gufo-und-qwen4-betreiben.adoc in the MANUEL repo. The connection
# "MANUEL Gufo" becomes the default for chat. Gufo serves no embedding model, so no connection is the
# default for embeddings. The former connections to Ollama are removed, their feature assignments go
# with them and those features fall back to the default.
#
# The setting ai_provider stays as it is. While it is off, Zammad sends nothing to any provider.
# Runs again without duplicates. Without MANUEL_MIGRATE=apply everything is rolled back.

APPLY = ENV['MANUEL_MIGRATE'] == 'apply'
URL = ENV.fetch('MANUEL_GUFO_URL', 'http://manuel:8080/v1')
MODEL = ENV.fetch('MANUEL_GUFO_MODEL', 'qwen4')
FORMER = ['MANUEL qwen3.6', 'MANUEL qwen4'].freeze

UserInfo.current_user_id = 1

ActiveRecord::Base.transaction do
  connection = AI::ProviderConnection.find_or_initialize_by(name: 'MANUEL Gufo')
  state = connection.new_record? ? 'neu' : 'vorhanden'
  connection.provider = 'custom_open_ai'
  connection.config = connection.config.to_h.merge('url' => URL, 'model' => MODEL)
  connection.default_chat = true
  connection.default_embedding = false
  connection.save! if connection.new_record? || connection.changed?

  # Zammad makes the very first provider the default for text recognition in images as well
  connection.reload
  connection.update!(default_ocr: false) if connection.default_ocr
  puts "MANUEL Gufo #{state}, #{URL}, Modell #{MODEL}"

  AI::ProviderConnection.where(name: FORMER).find_each do |former|
    features = former.feature_providers.count
    former.destroy!
    puts "#{former.name} entfernt, mit #{features} Zuordnungen zu Funktionen"
  end

  AI::ProviderConnection.find_each do |c|
    puts "Verbindung #{c.name}, #{c.provider}, Chat #{c.default_chat}, " \
         "Embedding #{c.default_embedding}, OCR #{c.default_ocr}"
  end

  raise ActiveRecord::Rollback if !APPLY
end

puts "KI eingeschaltet #{Setting.get('ai_provider')}"
puts APPLY ? 'Gespeichert' : 'Probelauf, nichts gespeichert'
