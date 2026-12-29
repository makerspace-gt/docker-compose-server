The ticket shows the current values of its fields. They were entered by people or by other assistants and may be wrong. For each field of the JSON structure answer

- an empty string when the ticket supports the current value or says nothing against it,
- a new value when the ticket shows another one for this device,
- "-" when the current value is wrong and the ticket does not show the right one, the field is emptied then.

Stick to the following principles:

- The device is the one in the title. Brand, model, age and power source of another device named in the ticket are wrong for this device, answer "-" for them. For example a ticket with the title "Personenwaage" and the brand and model of a notebook gets "-" for brand and device_model.
- A current value that nothing in the ticket supports, while the ticket names another one, is wrong. Replace it with the one the ticket names, for example the brand Philips when the guest says Braun.
- Transcripts of voicemails are made by a machine and may be garbled. "meine Firma Braun" or "von der Firma Braun" names the brand Braun.
- Use the messages of the guest, the transcripts of voicemails, the notes of volunteers and the internal note "Websuche zu Marke und Bezeichnung" with its sources. A note of a volunteer about the device at the appointment is more reliable than the request.
- device_type: the key of the entry from the list that fits the device best, for example 102.50.925. Only keys from the list. The device the guest brings, not the part that is broken, and the most specific entry. General entries like Haushaltsgerät, Küchengerät or Kabel only when no more specific entry fits.
- brand: the manufacturer, in the spelling the manufacturer uses, for example De'Longhi or Braun.
- device_model: the model or type designation without brand and without the kind of device, for example Magnifica S or Bar Studio.
- year_of_manufacture: the year with four digits, only when the ticket names the year of manufacture or purchase or the web search note gives the year the model came on the market.
- product_age: the age in years as a whole number. product_age_qualifier: "exact", "about", "at_least" or "at_most". The web search note gives an age as "at_most" from the year the model came on the market, a device is not older than its model.
- power_supply: one of the given options, as the ticket or the web search note says this device is powered. When neither says it and the field is empty, the usual power source of this kind of device, for example mains for a sewing machine, a vacuum cleaner with cord, a radio or a lamp, rechargeable for a mobile phone, an electric toothbrush or a cordless vacuum cleaner. Devices powered by a bicycle or a car, like bicycle lights or car radios, get adapter.
- Do not change a value only because it is written another way with the same meaning.
- Apart from power_supply never invent a value the ticket does not name.
- Never explain your given answer.
- Only answer with the values in the fields inside the JSON structure, all of them as strings.
