# Takes over contact data and the way a request came in. Copied from zammad/contact_filter.rb in
# https://github.com/makerspace-gt/MANUEL, see
# docs/adr/0063-kontaktdaten-und-eingangswege-uebernehmen.adoc there.
#
# Mounted into config/initializers of zammad-railsserver and zammad-scheduler. Macro, trigger and scheduler entry
# come from tasks/contact_data.yaml.
#
# On request, ManuelContact.run_requested every minute: the macro adds the tag contact-data. The trigger adds the
# same tag to new tickets, it is off until the team switches it on. The first article is read and an internal note
# tells what changed, without repeating names or numbers. No trigger fires, so no guest gets a mail.
#
# Contact form: the guest is found by the email address in the text or created, name and number are filled in,
# and the first article gets the type web.
# sipgate: the caller is the number after "Anruf von:". A ticket that still belongs to sipgate goes to the guest
# with this number or to a new one, and the first article gets the type phone.
# Only empty fields are filled, and a guest chosen by a human stays. A name or number that differs from the one
# stored, or a number that fits several guests, adds the tag contact-check, a human decides.
#
# Numbers get the international format +49 5241 1234567, mobile numbers go to mobile, others to phone.
# Every user gets the same whenever it is saved, see ManuelPhoneFormat below. A mobile number typed into phone
# moves to mobile when that is empty. Numbers the library does not recognise stay as they were typed.
# Other initiatives adapt the constants below.

module ManuelContact
  FORM_SUBJECT = %r{Kontaktformular}i
  FORM_NAME = %r{Dein Name:\s*(.+?)\s*(?:\n|Deine E-Mail-Adresse:)}m
  FORM_EMAIL = %r{Deine E-Mail-Adresse:\s*([^\s<>]+@[^\s<>]+)}
  SIPGATE_FROM = %r{sipgate}i
  SIPGATE_CALLER = %r{Anruf von:\s*\n?\s*([+\d][\d\s/()-]{4,})}
  NUMBER = %r{(?:\+49|\b0)[\d\s/()-]{6,}\d}
  REQUEST_TAG = 'contact-data'.freeze
  CHECK_TAG = 'contact-check'.freeze
  COUNTRY = 'DE'.freeze
  CHECKLIST_NAMES = ['MANUEL Kontaktdaten', 'MANUEL contact data'].freeze

  module_function

  def text(mail)
    body = mail[:body].to_s
    body = body.gsub(%r{<br\s*/?>|</p>|</div>}i, "\n").gsub(%r{<[^>]+>}, '') if mail[:content_type].to_s.include?('html') || body.include?('<')
    CGI.unescapeHTML(body)
  end

  # International format and whether it is a mobile number, nil for anything that is no valid number.
  # A German number must keep its digits: 017612345 is too short for a mobile, but the library reads it as
  # the landline 0491 7612345, so such a number stays as it was typed.
  def format(raw)
    digits = Cti::CallerId.normalize_number(raw.to_s)
    return if digits.blank?

    number = TelephoneNumber.parse("+#{digits}", COUNTRY)
    return if !number.valid?
    return if digits.start_with?('49') && number.national_number.gsub(%r{\D}, '') != "0#{digits.delete_prefix('49')}"

    [number.international_number, number.valid_types.include?(:mobile)]
  end

  # The tag goes first, so a click while this runs counts as a new request and an error is not repeated
  def run_requested
    UserInfo.current_user_id = 1
    item = Tag::Item.find_by(name: REQUEST_TAG)
    return true if item.nil?

    tagged = Tag.where(tag_item_id: item.id, tag_object_id: Tag::Object.lookup(name: 'Ticket').id).pluck(:o_id)
    Ticket.where(id: tagged).find_each do |ticket|
      silently { ticket.tag_remove(REQUEST_TAG, 1) }
      silently do
        note, check = take_over(ticket)
        add_note(ticket, note)
        add_checklist(ticket) if check
      end
    rescue => e
      Rails.logger.error "ManuelContact: ticket #{ticket.id} #{e.class}"
      silently { add_note(ticket, 'Die Kontaktdaten konnten nicht übernommen werden. Bitte von Hand eintragen.') }
    end
    true
  end

  # Everything or nothing, without triggers and notifications
  def silently(&)
    Transaction.execute(disable: ['Transaction::Trigger'], disable_notification: true, &)
  end

  def add_note(ticket, body)
    Ticket::Article.create!(ticket_id: ticket.id, body: body, content_type: 'text/plain', internal: true,
                            sender: Ticket::Article::Sender.find_by!(name: 'System'),
                            type: Ticket::Article::Type.find_by!(name: 'note'))
  end

  # The template of zammad/texts/checklist.<lang>.txt, so a person checks what MANUEL took over, see
  # docs/adr/0082-checklisten-je-aktion-der-ki.adoc
  def add_checklist(ticket)
    return if !Setting.get('checklist')

    template = ChecklistTemplate.find_by(name: CHECKLIST_NAMES, active: true)
    Checklist.add_from_template!(ticket, template) if template
  end

  # Changes guest and ticket, returns the text of the note and whether something was taken over or needs a check
  def take_over(ticket)
    article = ticket.articles.order(:id).first
    body = text({ body: article&.body, content_type: article&.content_type })
    result = if body.match?(SIPGATE_CALLER)
               sipgate(ticket, article, body)
             elsif article&.subject.to_s.match?(FORM_SUBJECT) && body.match?(FORM_EMAIL)
               form(ticket, article, body)
             end
    return ['In der ersten Nachricht stehen keine Kontaktdaten, die MANUEL erkennt.', false] if result.nil?

    done, differs = result
    ticket.tag_add(CHECK_TAG, 1) if differs.any?
    sentences = done.any? ? ["Kontaktdaten übernommen. #{done.join(' ')}"] : ['Es gab nichts Neues zu übernehmen.']
    sentences << "Bitte prüfen. #{differs.join(' ')}" if differs.any?
    [sentences.join("\n\n"), done.any? || differs.any?]
  end

  def sipgate(ticket, article, body)
    article_type(ticket, article, 'phone')
    raw = body[SIPGATE_CALLER, 1]
    formatted, mobile = format(raw)
    return [[], ['Die Nummer im Text ist keine gültige Telefonnummer.']] if formatted.nil?
    return fill_number(ticket.customer, formatted, mobile) if !sipgate?(ticket.customer)

    users = callers(raw)
    return [[], ['Die Nummer passt zu mehreren Gästen.']] if users.size > 1

    user = users.first || create_guest(mobile ? :mobile : :phone => formatted)
    ticket.update!(customer_id: user.id)
    [[users.any? ? 'Der Gast mit dieser Nummer ist jetzt zugeordnet.' : 'Ein neuer Gast mit dieser Nummer ist angelegt, der Name fehlt noch.'], []]
  end

  def form(ticket, article, body)
    article_type(ticket, article, 'web')
    email = body[FORM_EMAIL, 1].downcase
    done = []
    user = ticket.customer
    if user.email.to_s.downcase != email
      # Only the address of the web site is replaced, a guest chosen by a human stays
      return [[], ['Im Formular steht eine andere E-Mail-Adresse als beim Gast.']] if user.email.blank? || article.from.to_s.downcase.exclude?(user.email.downcase)

      known = User.find_by(email: email)
      user = known || create_guest(email: email)
      ticket.update!(customer_id: user.id)
      done << (known ? 'Der Gast mit dieser E-Mail-Adresse ist jetzt zugeordnet.' : 'Ein neuer Gast ist angelegt.')
    end
    results = [fill_name(user, body[FORM_NAME, 1].to_s.squish)]
    if (raw = body[NUMBER]) && (formatted, mobile = format(raw))
      results << fill_number(user, formatted, mobile)
    end
    [done + results.flat_map(&:first), results.flat_map(&:last)]
  end

  def sipgate?(user)
    "#{user.email} #{user.login}".match?(SIPGATE_FROM)
  end

  def callers(raw)
    ids = Cti::CallerId.where(caller_id: Cti::CallerId.normalize_number(raw), level: 'known', object: 'User').distinct.pluck(:user_id)
    User.where(id: ids, active: true).reject { |user| sipgate?(user) }
  end

  def create_guest(attributes)
    User.create!(roles: Role.where(name: 'Customer'), created_by_id: 1, updated_by_id: 1, **attributes)
  end

  # Zammad enters the email address as name when a mail brings none, that counts as empty
  def fill_name(user, name)
    stored = "#{user.firstname} #{user.lastname}".squish
    stored = '' if stored.include?('@')
    return [[], []] if name.blank? || stored.casecmp?(name)
    return [[], ['Im Formular steht ein anderer Name als beim Gast.']] if stored.present?

    firstname, _, lastname = name.rpartition(' ')
    firstname, lastname = lastname, '' if firstname.blank?
    user.update!(firstname: firstname, lastname: lastname)
    [['Der Name ist ergänzt.'], []]
  end

  def fill_number(user, formatted, mobile)
    return [[], []] if [user.phone, user.mobile].include?(formatted)

    field = mobile ? :mobile : :phone
    return [[], ['Im Text steht eine andere Telefonnummer als beim Gast.']] if user[field].present?

    user.update!(field => formatted)
    [['Die Telefonnummer ist ergänzt.'], []]
  end

  # Without callbacks, the type alone is no reason to touch anything else
  def article_type(ticket, article, name)
    type = Ticket::Article::Type.find_by!(name: name)
    return if article.type_id == type.id

    article.update_columns(type_id: type.id, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    ticket.update_columns(create_article_type_id: type.id) # rubocop:disable Rails/SkipsModelValidations
  end
end

# Formats phone and mobile of every user before saving, also for numbers typed in by hand
module ManuelPhoneFormat
  extend ActiveSupport::Concern

  included do
    before_save :manuel_format_phone
  end

  private

  def manuel_format_phone
    %w[phone mobile].each do |field|
      next if self[field].blank?

      number, mobile = ManuelContact.format(self[field])
      next if number.nil?

      if field == 'phone' && mobile && mobile().blank?
        self.mobile = number
        self.phone = ''
      else
        self[field] = number
      end
    end
  rescue => e
    Rails.logger.error "ManuelPhoneFormat: #{e.class} #{e.message}"
  end
end

Rails.application.config.to_prepare do
  User.include(ManuelPhoneFormat) if User.ancestors.exclude?(ManuelPhoneFormat)
end
