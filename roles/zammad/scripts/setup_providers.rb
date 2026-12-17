# Adds one AI provider per model on MANUEL, reached through the container zammad-tailscale.
#
# The setting ai_provider stays as it is. While it is off, Zammad sends nothing to any provider.
# Runs again without duplicates. Without MANUEL_MIGRATE=apply everything is rolled back.

APPLY = ENV['MANUEL_MIGRATE'] == 'apply'
URL = ENV.fetch('MANUEL_OLLAMA_URL', 'http://manuel:11434')

# The first one serves chat and embeddings, the others can be chosen per feature or agent
PROVIDERS = {
  'MANUEL qwen3.6' => 'qwen3.6:35b-a3b',
  'MANUEL qwen4'   => 'qwen4:35b-a3b',
}.freeze

UserInfo.current_user_id = 1

ActiveRecord::Base.transaction do
  PROVIDERS.each_with_index do |(name, model), index|
    connection = AI::ProviderConnection.find_or_initialize_by(name: name)
    state = connection.new_record? ? 'neu' : 'vorhanden'
    connection.provider = 'ollama'
    connection.config = connection.config.to_h.merge('url' => URL, 'model' => model, 'embedding_model' => 'bge-m3')
    connection.default_chat = connection.default_embedding = true if index.zero? && connection.new_record?
    connection.save! if connection.new_record? || connection.changed?

    # Zammad makes the very first provider the default for text recognition in images as well
    connection.reload
    connection.update!(default_ocr: false) if state == 'neu' && connection.default_ocr

    puts "#{name} #{state}, Modell #{model}, Chat #{connection.default_chat}, " \
         "Embedding #{connection.default_embedding}, OCR #{connection.default_ocr}"
  end

  raise ActiveRecord::Rollback if !APPLY
end

puts "KI eingeschaltet #{Setting.get('ai_provider')}"
puts APPLY ? 'Gespeichert' : 'Probelauf, nichts gespeichert'
