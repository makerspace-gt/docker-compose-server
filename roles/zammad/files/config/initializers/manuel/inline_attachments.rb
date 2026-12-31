# Lists images embedded in a message also as attachments, so photos a guest pastes into an email from the phone
# show up in the attachments of the message and in the sidebar "Attachments", see
# docs/adr/0095-eingebettete-bilder-als-anhang-zeigen.adoc. Zammad takes every image that the body refers to with
# cid: out of the attachments in Ticket::Article.insert_urls in app/models/ticket/article.rb. This file keeps them
# in the body and adds images from MIN_SIZE on to the attachments again. Smaller ones, like logos and icons in
# signatures, stay out. The list inline_attachments of the REST API stays as it is.
#
# zammad/compose.yml mounts it into config/initializers of manuel-setup, zammad-railsserver and zammad-scheduler,
# on unseven the role of docker-compose-server mounts config/initializers/manuel. After an update of Zammad check that the method still exists, without it this file has no
# effect, which is logged when Zammad starts.

module ManuelInlineAttachments
  MIN_SIZE = 50 * 1024

  def insert_urls(...)
    body, attachments, inline = super
    shown = inline.select { |file| file.mime_type.start_with?('image/') && file.size.to_i >= MIN_SIZE }
    [body, attachments + shown, inline]
  end
end

Rails.application.config.to_prepare do
  article = Ticket::Article.singleton_class
  if !article.method_defined?(:insert_urls)
    Rails.logger.warn 'ManuelInlineAttachments: Ticket::Article.insert_urls fehlt, eingebettete Bilder bleiben ohne Anhang'
  elsif article.ancestors.exclude?(ManuelInlineAttachments)
    article.prepend(ManuelInlineAttachments)
  end
end
