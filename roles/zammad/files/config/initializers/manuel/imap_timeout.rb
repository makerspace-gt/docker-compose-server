# Zammad allows 4 minutes to load one mail over IMAP. Mails with several photos
# need longer on a slow connection and would then never be fetched.
Rails.application.config.to_prepare do
  Channel::Driver::Imap.send(:remove_const, :FETCH_MSG_TIMEOUT)
  Channel::Driver::Imap.const_set(:FETCH_MSG_TIMEOUT, 15.minutes)
end
