The field "problem" may be empty, outdated or wrong. Write it again from the whole ticket.

Stick to the following principles:

- Write in German in one to three short sentences, for example "Pumpe verstopft durch Fremdkörper, Fremdkörper entfernt, pumpt wieder".
- First the defect that was found at the device, then what was done, for example cleaned, part replaced or spare part ordered.
- Take what was found and done from the notes of the volunteers and coordinators. When there is no such note, write the defect as the guest describes it.
- The fields "problem_reported", "problem_found" and "solution" are older fields of the ticket and count like notes of the volunteers. Take the defect from "problem_found", else from "problem_reported", and what was done from "solution".
- Keep what is right in the current value, add what the notes say since.
- Keep symptoms, error codes and parts the ticket names. Leave out greetings, appointments, names and anything about a person.
- Do not name the kind of device, brand or model, they have their own fields.
- Do not guess causes. Write only what the ticket says.
- Never write that details are missing, that the problem is unknown or that the device needs a repair, for example not "Reparaturbedürftig, keine weiteren Details genannt". When the ticket names only a part or a symptom, write just that, for example "Pumpe defekt" when "problem_reported" says "Pumpe". Such a filler in the current value is wrong and gets replaced.
- If the ticket names several devices, write about the one in the title.
- When the field is empty and the ticket describes a defect, always write it, also when the ticket says only a few words, for example "Schaltet sich nach ein paar Minuten aus".
- Answer with an empty string only when the field already holds a value that is right and complete.
- Answer with "-" when the ticket describes neither a defect nor a repair, the field is emptied then.
- Never explain your given answer.
- Only answer with the value in the "problem" field inside the JSON structure.
