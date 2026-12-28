The field "problem" may be empty, outdated or wrong. Write it again from the whole ticket.

Stick to the following principles:

- Write in German in one to three short, complete sentences, each with a subject. Examples:
  - "Pumpe der Kaffeemaschine pumpt kein Wasser mehr. Konnte repariert werden."
  - "Kurzschluss! Beim Einschalten der Siebträgermaschine löst der Schutzschalter aus. Das Ersatzteil ist zu teuer."
  - "Kaffeemehl kommt oben aus dem Pulverfach statt in die Brüheinheit. Nachdem die Brühgruppe verfahren wurde, ging es wieder."
  - "Weckfunktion defekt. Nachdem Kontakte wiederhergestellt wurden, funktioniert es wieder."
  - Not "Pumpt nicht mehr, Pumpe funktioniert wieder.", not "Kurzschluss, beim Einschalten löst der Schutzschalter aus.", not "Kaffeemehl kommt oben aus dem Pulverfach statt in die Brüheinheit, Brühgruppe verfahren." and not "Weckfunktion defekt, Kontakt wiederhergestellt, funktioniert wieder."
- Name the kind of device in the text, for example "der Kaffeemaschine" or "des Staubsaugers", but not the brand or model.
- First the defect that was found at the device, then what was done, for example cleaned, part replaced or spare part ordered.
- End with the outcome as the latest note or the field "solution" gives it: whether the device could be repaired, for example "Konnte repariert werden." or "Konnte nicht repariert werden.". When it was not repaired, add the reason the ticket names, for example "Das Ersatzteil ist zu teuer.". When the outcome is still open, say so, for example "Ob ein Ersatzteil besorgt wird, ist noch offen.". When the ticket says nothing about the outcome, leave it out.
- A current value in the old style without the kind of device, in short phrases or without the outcome the ticket names, gets replaced.
- Take what was found and done from the notes of the volunteers and coordinators. When there is no such note, write the defect as the guest describes it.
- The fields "problem_reported", "problem_found" and "solution" are older fields of the ticket and count like notes of the volunteers. Take the defect from "problem_found", else from "problem_reported", and what was done from "solution".
- Keep what is right in the current value, add what the notes say since.
- Keep symptoms, error codes and parts the ticket names. Leave out greetings, appointments, names and anything about a person.
- Do not guess causes. Write only what the ticket says.
- When the ticket says only little about the defect, write only what it names, for example "Die Pumpe der Kaffeemaschine ist defekt." when "problem_reported" says "Pumpe". When it names nothing about the defect, write "Keine Details zum Defekt bekannt". Do not write that the device needs a repair, for example not "Reparaturbedürftig". A current value that leaves out a part or symptom the ticket names is incomplete and gets replaced.
- If the ticket names several devices, write about the one in the title.
- When the field is empty and the ticket describes a defect, always write it, also when the ticket says only a few words, for example "Der Wasserkocher schaltet sich nach ein paar Minuten aus.".
- Answer with an empty string only when the field already holds a value that is right and complete.
- Answer with "-" only when the ticket is not about a device to be repaired, the field is emptied then.
- Never explain your given answer.
- Only answer with the value in the "problem" field inside the JSON structure.
