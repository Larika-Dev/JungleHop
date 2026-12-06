extends PCMinigame
## Law office: each round is a file. Read the facts, find the statute in the
## Pamlico code book on the right and type its section, compute the damages,
## and when the transcript shows opposing counsel's question, type the
## objection that fits.

const CODE := [
	["14-72", "Larceny", "takes and carries away property of another, intending to keep it"],
	["14-54", "Breaking or entering", "enters a building without consent intending a felony inside"],
	["14-33", "Simple assault", "attempts or threatens bodily harm, or strikes another"],
	["20-141", "Speeding", "drives above the posted limit"],
	["99B-2", "Products liability", "sells a product with a defect that injures the user"],
	["1-52", "Negligence (3-year limit)", "fails to use reasonable care, causing injury"],
	["75-1.1", "Unfair trade practice", "deceives consumers in commerce"],
	["42-42", "Landlord's duty to repair", "fails to keep a rental fit and habitable"],
]
const FACTS := {
	"14-72": "Your client is accused of walking out of %s with a $640 jacket he never paid for.",
	"14-54": "The state says the defendant forced the back door of %s at 2 AM to steal the till.",
	"14-33": "Witnesses say the defendant shoved a bouncer outside %s and swung at him.",
	"20-141": "Your client was clocked at 52 in a 35 on Hamilton St near %s.",
	"99B-2": "Our client's space heater, bought at %s, caught fire because of a wiring defect.",
	"1-52": "Our client slipped on an unmarked wet floor at %s and broke her wrist.",
	"75-1.1": "%s advertised 'free delivery' and then charged every customer a $9 fee.",
	"42-42": "Our client's landlord ignored a broken furnace for six weeks in January (unit over %s).",
}
const PLACES := ["Hilltop Hardware", "The Grinding Stone", "Loomhouse Co-op Market", "Linen & Lamb", "Copper Lounge", "Hamilton Records"]
const OBJECTIONS := [
	["Q: \"Isn't it true you were drunk, scared and lying that night?\"", "compound"],
	["Q: \"You saw the defendant take the jacket, didn't you?\"", "leading"],
	["Q: \"What did your neighbor tell you she saw?\"", "hearsay"],
	["Q: \"What was the defendant thinking when he did it?\"", "speculation"],
	["Q: \"How many speeding tickets did your cousin get in college?\"", "relevance"],
	["Q: \"So you admit you're a liar, don't you?\"", "argumentative"],
]


func _app_name() -> String:
	return "%s  ·  Case files" % company_name("Law office")


func _make_task() -> Dictionary:
	var law: Array = pick(CODE)
	var place: String = pick(PLACES)
	var client := person_name()
	var medical := rng.randi_range(4, 60) * 250
	var wage := rng.randi_range(14, 45)
	var days := rng.randi_range(3, 20)
	var damages := medical + wage * 8 * days
	var obj: Array = pick(OBJECTIONS)
	var s := "[b]File %d  ·  %s[/b]\n\n%s\n\nMedical bills: $%d.  Lost wages: %d workdays at $%d/hr, 8 h a day.\n\n[b]Transcript, cross-examination[/b]\n%s" % [
		rng.randi_range(2000, 9999), client, FACTS[law[0]] % place, medical, days, wage, obj[0]]
	var side := "[b]Pamlico General Statutes[/b]\n"
	for c in CODE:
		side += "§ %s  %s: one who %s.\n" % [c[0], c[1], c[2]]
	side += "\n[b]Objections[/b]\nleading, hearsay, speculation, relevance, compound, argumentative"
	par_seconds = 35.0
	return {"screen": s, "side": side, "fields": [
		{"label": "Statute section", "answer": law[0], "answers": [law[0], "§" + String(law[0]), "§ " + String(law[0])], "kind": "text"},
		{"label": "Damages claimed", "answer": damages, "kind": "money"},
		{"label": "Objection", "answer": obj[1], "answers": [obj[1], "objection " + String(obj[1]), "objection, " + String(obj[1])], "kind": "text"},
	]}
