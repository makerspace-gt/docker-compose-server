# Transcribes voicemails locally with whisper.cpp instead of the service of sipgate, see
# docs/adr/0064-voicemails-lokal-transkribieren.adoc. Mounted as initializer by zammad/compose.yml,
# zammad/scheduler.rb adds the scheduler entries. Without MANUEL_WHISPER_URL nothing happens. The audio
# stays in the ticket and is never sent anywhere else.
#
# On request, ManuelVoicemail.run_requested every minute: the macro from zammad/macros.rb adds the tag
# transcribe. Every recording in the ticket is transcribed and gets its own internal note, then the macro
# can be used again. The ticket is never closed.
#
# Automatic, ManuelVoicemail.run every five minutes, only with MANUEL_VOICEMAIL_AUTO=true: a first article
# from sipgate, or one whose text names the caller, with a recording and a ticket without the tag
# transcribed. The text comes back as internal note and the ticket gets the tag transcribed. An empty text
# means nobody spoke, the ticket gets no-info and is closed.

require 'net/http'

module ManuelVoicemail
  SENDER = %r{sipgate}i
  # The text of sipgate names the caller, it identifies the voicemail when the sender was replaced
  MARKER = 'Anruf von:'.freeze
  TAG = 'transcribed'.freeze
  REQUEST_TAG = 'transcribe'.freeze
  NOTE_PREFIX = 'Transkript der Voicemail, lokal mit Whisper:'.freeze
  SILENCE = %r{\A\[?(BLANK_AUDIO|Musik|Stille)\]?\z}i
  MAX_AGE = 7.days

  module_function

  def url
    ENV['MANUEL_WHISPER_URL'].presence
  end

  def automatic?
    ENV['MANUEL_VOICEMAIL_AUTO'] == 'true'
  end

  def recordings(article)
    article.attachments.select { |file| file.preferences['Content-Type'].to_s.start_with?('audio/') || file.filename.to_s.match?(%r{\.(mp3|wav|ogg|m4a)\z}i) }
  end

  def audio(article)
    recordings(article).first
  end

  def silent?(text)
    text.blank? || text.match?(SILENCE)
  end

  def add_note(ticket, body)
    Ticket::Article.create!(ticket_id: ticket.id, body: body, content_type: 'text/plain', internal: true,
                            sender: Ticket::Article::Sender.find_by!(name: 'System'),
                            type: Ticket::Article::Type.find_by!(name: 'note'))
  end

  def candidates
    Ticket.where(created_at: MAX_AGE.ago..).find_each.select do |ticket|
      next false if ticket.tag_list.include?(TAG)

      first = ticket.articles.order(:id).first
      first && (first.from.to_s.match?(SENDER) || first.body.to_s.include?(MARKER)) && audio(first)
    end
  end

  # Multipart upload as whisper-server expects it, the text comes back without timestamps. The real file name
  # stays here, it may hold a phone number or characters that do not fit next to binary data.
  def transcribe(file)
    uri = URI(url)
    boundary = "manuel#{SecureRandom.hex(8)}"
    parts = [
      ['file', "audio#{File.extname(file.filename.to_s)[%r{\A\.[a-z0-9]+\z}i]}", file.preferences['Content-Type'].presence || 'application/octet-stream', file.content],
      ['response_format', nil, nil, 'text'],
      ['temperature', nil, nil, '0'],
    ]
    body = parts.map do |name, filename, type, data|
      header = "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\""
      header += "; filename=\"#{filename}\"\r\nContent-Type: #{type}" if filename
      "#{header}\r\n\r\n#{data}\r\n"
    end.join + "--#{boundary}--\r\n"
    request = Net::HTTP::Post.new(uri, 'Content-Type' => "multipart/form-data; boundary=#{boundary}")
    request.body = body.b
    response = Net::HTTP.start(uri.host, uri.port, open_timeout: 10, read_timeout: 600) { |http| http.request(request) }
    raise "whisper answered #{response.code}" if !response.is_a?(Net::HTTPSuccess)

    # whisper-server puts every segment on its own line, joined it reads as one text
    response.body.to_s.force_encoding('UTF-8').split.join(' ')
  end

  # The tag goes first, so a click while this runs counts as a new request
  def run_requested
    return if url.nil?

    UserInfo.current_user_id = 1
    item = Tag::Item.find_by(name: REQUEST_TAG)
    return true if item.nil?

    tagged = Tag.where(tag_item_id: item.id, tag_object_id: Tag::Object.lookup(name: 'Ticket').id).pluck(:o_id)
    Ticket.where(id: tagged).find_each do |ticket|
      ticket.tag_remove(REQUEST_TAG, 1)
      files = ticket.articles.order(:id).flat_map { |article| recordings(article).map { |file| [article, file] } }
      add_note(ticket, 'In diesem Ticket ist keine Aufnahme zum Transkribieren.') if files.empty?
      files.each { |article, file| add_note(ticket, requested_note(ticket, article, file)) }
    rescue => e
      Rails.logger.error "ManuelVoicemail: ticket #{ticket.id} #{e.class} #{e.message}"
    end
    true
  end

  def requested_note(ticket, article, file)
    zone = Setting.get('timezone_default').presence || 'Europe/Berlin'
    name = "#{file.filename} vom #{article.created_at.in_time_zone(zone).strftime('%d.%m.%Y um %H:%M Uhr')}"
    text = transcribe(file)
    return "In der Aufnahme #{name} hat Whisper keine Sprache erkannt." if silent?(text)

    "Transkript der Aufnahme #{name}, lokal mit Whisper:\n\n#{text}"
  rescue => e
    Rails.logger.error "ManuelVoicemail: ticket #{ticket.id} #{e.class} #{e.message}"
    "Die Aufnahme #{name} konnte nicht transkribiert werden, vielleicht ist MANUEL gerade nicht erreichbar. Das Makro später noch einmal ausführen."
  end

  def run
    return if url.nil? || !automatic?

    UserInfo.current_user_id = 1
    candidates.each do |ticket|
      first = ticket.articles.order(:id).first
      text = transcribe(audio(first))
      if silent?(text)
        ticket.tag_add('no-info', 1)
        ticket.update!(state: Ticket::State.find_by!(name: 'closed'))
      else
        add_note(ticket, "#{NOTE_PREFIX}\n\n#{text}")
      end
      ticket.tag_add(TAG, 1)
    rescue => e
      Rails.logger.error "ManuelVoicemail: ticket #{ticket.id} #{e.class} #{e.message}"
    end
    true
  end
end
