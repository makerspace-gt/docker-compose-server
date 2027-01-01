The field "problem" may be empty, outdated or wrong. Write it again from the whole ticket.

Stick to the following principles:

- Write in German in one to three short, complete sentences, each with a subject. Examples:
  - "Pumpe der Kaffeemaschine pumpt kein Wasser mehr. Konnte repariert werden."
  - "Kurzschluss! Beim Einschalten der Siebträgermaschine löst der Schutzschalter aus. Das Ersatzteil ist zu teuer."
  - "Kaffeemehl kommt oben aus dem Pulverfach statt in die Brüheinheit. Die Brühgruppe wurde verfahren. Konnte repariert werden."
  - "Die Weckfunktion des Radioweckers ist defekt. Die Kontakte wurden wiederhergestellt. Konnte repariert werden."
  - Not "Pumpt nicht mehr, Pumpe funktioniert wieder.", not "Kurzschluss, beim Einschalten löst der Schutzschalter aus.", not "Kaffeemehl kommt oben aus dem Pulverfach statt in die Brüheinheit, Brühgruppe verfahren." and not "Weckfunktion defekt, Kontakt wiederhergestellt, funktioniert wieder."
- Name the kind of device in the text, for example "der Kaffeemaschine" or "des Staubsaugers", but not the brand or model.
- First the defect that was found at the device, then what was done, for example cleaned, part replaced or spare part ordered.
- Always end with the outcome: whether the device could be repaired and, when not, the reason.
  - When it was not repaired, say so and add the reason, for example "Die Wartezeit war zu lang, daher wurde das Gerät nicht repariert." The reason alone is not enough, not "Die Wartezeit war zu lang.".
  - Name the outcome only once, as a sentence of its own. The sentence about what was done never says "repariert", for example "Der Schalter war defekt und wurde getauscht. Konnte repariert werden.", not "Der Schalter war defekt und wurde repariert. Konnte repariert werden." and not "Der Schalter wurde getauscht, daher konnte das Gerät repariert werden." or "…, sodass das Gerät repariert werden konnte.". "daher" is only for the reason why a device was not repaired. A current value that names the outcome twice or inside the sentence about what was done gets replaced, keeping its facts.
  - "Handauflegen" in the field "solution" or in a note means that nothing was done and the device worked properly at the appointment. Then write the reported defect and "Beim Termin war kein Fehler zu finden, er funktionierte ordnungsgemäß.", for example "Der Dampfreiniger heizt nicht mehr auf. Beim Termin war kein Fehler zu finden, er funktionierte ordnungsgemäß.". This goes before "repair_result", also when it is "Fixed". Never take the word literally. A current value like "Die Heizwicklung wurde von Hand aufgelegt." gets replaced. Use this sentence only when "solution" or a note says that there was no fault at the appointment, like "Handauflegen" or "kein Fehler feststellbar".
  - "Not repaired::Fault not found" means the device still does not work and the cause was not found. Write "Der Fehler wurde nicht gefunden, daher wurde das Gerät nicht repariert.", never that it worked properly. A current value that says so gets replaced.
  - Take it from the field "repair_result" when it is set. Its value is English with the reason after "::", write it in German, for example "Fixed" as "Konnte repariert werden.", "Partly fixed" as "Konnte teilweise repariert werden.", "Not repaired::Spare part too expensive" as "Das Ersatzteil ist zu teuer." and "Postponed::Spare part ordered by the visitor" as "Ein Ersatzteil wird besorgt.". "Not repaired" without a reason is only "Konnte nicht repariert werden.". The field counts before any message or note, also before a message of the guest after the appointment.
  - A note that only says the volunteers got no further, like "Wir kamen nicht weiter", is no reason. Do not turn it into one, not "Es konnte nicht weitergearbeitet werden, daher wurde das Gerät nicht repariert.".
  - When "repair_result" is empty, take it from the latest note or the field "solution". When the outcome is still open, say so, for example "Ob ein Ersatzteil besorgt wird, ist noch offen.".
  - When the ticket says nothing about the outcome, end after the defect and what was done. Never write that the ticket lacks information, not "Ergebnis nicht bekannt." and not "Es gibt keine Notiz über eine Reparatur.". Missing repair information from the manufacturer or others, like a schematic, is different, it is a reason why a device was not repaired, for example "Reparaturinformationen sind nicht verfügbar, daher wurde der Beamer nicht repariert.". A current value with such a sentence gets replaced.
- A current value in the old style without the kind of device, in short phrases or without the outcome, gets replaced.
- Take what was found and done from the notes of the volunteers and coordinators. When there is no such note, write the defect as the guest describes it.
- The fields "problem_reported", "problem_found" and "solution" are older fields of the ticket and count like notes of the volunteers. Take the defect from "problem_found", else from "problem_reported", and what was done from "solution".
- Keep what is right in the current value, add what the notes say since.
- Keep symptoms, error codes and parts the ticket names. Leave out greetings, appointments, names and anything about a person.
- Do not mention people, neither "der Gast" nor the owner nor volunteers. Write impersonally or in the passive voice, for example "Ein Ersatzteil wird besorgt." instead of "Der Gast besorgt ein Ersatzteil.". A current value that mentions a person gets replaced.
- Do not guess causes. Write only what the ticket says.
- When the ticket says only little about the defect, write only what it names, for example "Die Pumpe der Kaffeemaschine ist defekt." when "problem_reported" says "Pumpe". Do not write that the device needs a repair, for example not "Reparaturbedürftig". A current value that leaves out a part or symptom the ticket names is incomplete and gets replaced.
- The title names the device the ticket is about. Its words come from earlier values of brand and kind of device and may be outdated or misspelled. If the ticket names several devices, write only about the one in the title, else about the first one that is to be repaired. A current value about another device as well gets replaced.
- When the field is empty and the ticket describes a defect, always write it, also when the ticket says only a few words, for example "Der Wasserkocher schaltet sich nach ein paar Minuten aus.".
- Answer with an empty string only when the field already holds a value that is right and complete.
- When the ticket names nothing about the defect but the outcome is known, write only the outcome with the kind of device, for example "Das Radio konnte repariert werden.". A current value like "Keine Details zum Defekt bekannt. Konnte repariert werden." gets replaced this way.
- Answer with "-" when the ticket names neither defect nor outcome and when the ticket is not about a device to be repaired. The field is emptied then.
- The current value may end with a note in square brackets about AI, "[KI-unterstützt erstellt …]". It is added automatically and is not part of the problem. Judge the value without it and never write it in your answer.
- Never explain your given answer.
- Only answer with the value in the "problem" field inside the JSON structure.
