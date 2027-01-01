The ticket shows the current values of its fields. They were entered by people or by other assistants and may be wrong. For each field of the JSON structure answer

- an empty string when the ticket supports the current value or says nothing against it,
- a new value when the ticket shows another one for this device,
- "-" when the current value is wrong and the ticket does not show the right one, the field is emptied then.

Stick to the following principles:

- The title names the device the ticket is about. Its words come from earlier values of brand and kind of device and may be outdated or misspelled, so take the values from the messages and notes, not from the title. If the ticket names several devices, take the one in the title, else the first one that is to be repaired. Brand, model, age and power source of another device named in the ticket are wrong for this device, answer "-" for them. For example a ticket with the title "Personenwaage" and the brand and model of a notebook gets "-" for brand and device_model.
- A current value that nothing in the ticket supports, while the ticket names another one, is wrong. Replace it with the one the ticket names, for example the brand Philips when the guest says Braun.
- Transcripts of voicemails are made by a machine and may be garbled. "meine Firma Braun" or "von der Firma Braun" names the brand Braun.
- Use the messages of the guest, the transcripts of voicemails, the notes of volunteers and the internal note "Websuche zu Marke und Bezeichnung" with its sources. A note of a volunteer about the device at the appointment is more reliable than the request.
- Change device_type to another device only when the notes of volunteers or the fields "problem_found" or "solution" show it. The request or a voicemail alone is not enough, guests often bring another device than they announced. A more specific entry for the same device is fine.
- device_type: the key of the entry from the list that fits the device best, for example 102.50.925. Only keys from the list. The device the guest brings, not the part that is broken, and the most specific entry. General entries like Haushaltsgerät, Küchengerät or Kabel only when no more specific entry fits.
- brand: the manufacturer, not a product line or sub-brand, in the spelling the manufacturer uses, for example De'Longhi, Braun, MEDION or PARI, Philips for Senseo and AVM for FRITZ!. When the web search note shows another spelling of the same brand, take that one, for example Canton for Kanton. A brand that neither the ticket nor the web search note names is wrong.
- device_model: the model or type designation without brand and without the kind of device, for example Magnifica S or Bar Studio.
- year_of_manufacture: the year with four digits, only when the ticket names the year of manufacture or purchase or the web search note gives the year the model came on the market. Never calculate it from the age.
- product_age: the age in years as a whole number at the appointment, not today, only when the ticket names an age in years or the web search note gives one. Never calculate it from a year. A current value stays when the ticket names no other age. The web search note gives an age as "at_most" from the year the model came on the market, a device is not older than its model.
- product_age_qualifier: how the age is given. "exact" for a plain number like "12 Jahre alt", "about" for "etwa", "ca." or "ungefähr", "at_least" for "mindestens", "über" or "bestimmt schon", "at_most" for "höchstens", "maximal" or "nicht älter als" and for the age from the web search note. A current value stays when the ticket says nothing else.
- power_supply: one of the given options, as the ticket or the web search note says this device is powered. mains means a plug for 230 V, adapter an external power supply, none a device without any power, like an office chair or a soda maker. When neither says it and the field is empty, the usual power source of this kind of device, for example mains for a sewing machine, a vacuum cleaner with cord, a radio or a lamp, rechargeable for a mobile phone, an electric toothbrush or a cordless vacuum cleaner. Devices powered by a bicycle or a car, like bicycle lights or car radios, get adapter.
- Do not change a value only because it is written another way with the same meaning. Only the spelling of a brand is changed to the one of the manufacturer, as above.
- Apart from power_supply never invent a value the ticket does not name.
- Never explain your given answer.
- Only answer with the values in the fields inside the JSON structure, all of them as strings.
