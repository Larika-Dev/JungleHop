class_name PhoneTexts
extends RefCounted
## Text templates for NPC messages, calls and social posts. {name} = the NPC's first name,
## {place} = a place, {time} = a time, {me} = the player's name.

const GREETINGS := {
	"warm": ["Heyyy {me}! What are you up to?", "Hey you :) how's your day going?", "Thinking about you, how's it going?", "Hiii, long time no talk!"],
	"plain": ["Hey, what's up?", "Hey {me}.", "Yo, how's it going?", "Sup"],
	"wild": ["DUDE. You will not believe my day", "ok who's going out tonight", "I need excitement in my life rn", "bored. entertain me"],
}

const NEWS := {
	"work": ["Work is dragging today. Send help.", "My manager just called a 'quick meeting'. It's been an hour.", "Got through a double shift, I'm dead."],
	"school": ["This lecture is putting me to sleep", "Got my midterm back... it's fine. It's fine.", "Library till close again."],
	"home": ["Just woke up from the best nap", "Cooked something actually edible tonight", "Watching trash TV, no regrets."],
	"out": ["At the quad, weather is perfect", "Found a new spot downtown, so good", "Ran into half of my class at the cafe lol"],
}

## Replies the player can send to a casual NPC text: [label, friendship, romance, social, needs_tier]
const REPLIES := [
	["Ha, same. Doing alright, you?", 3.0, 0.0, 6.0, ""],
	["Busy, talk later?", -1.0, 0.0, 1.0, ""],
	["You should come hang out with me", 4.0, 0.0, 8.0, ""],
	["You've been on my mind too ;)", 2.0, 4.0, 8.0, "crush"],
]

## Things the player can text first: [id, label, requirement]
const OPENERS := [
	["chat", "Hey, how's it going?", ""],
	["hangout", "Want to hang out?", ""],
	["date", "Want to go on a date?", "crush"],
	["flirt", "Can't stop thinking about you", "crush"],
	["apologize", "Hey... sorry about earlier.", "negative"],
	["favor", "Could you spot me $40? I'll pay you back", "close_friend"],
	["share_news", "Guess what happened today", ""],
]

const CHAT_REPLY := {
	"good": ["Pretty good! Just {activity}.", "Not bad at all, been {activity}.", "Living the dream lol. {activity_cap} right now."],
	"bad": ["k", "busy", "Can't talk."],
}

const HANGOUT_YES := ["Yes!! See you at {place} at {time}", "I'm in. {place}, {time}?", "Sure, {place} at {time} works", "Omg yes, {time} at {place}"]
const HANGOUT_NO := ["Can't today, sorry!", "Ugh I'm swamped, rain check?", "Maybe another time.", "Not really feeling it today."]
const DATE_YES := ["I'd love that. {place} at {time}? ❤", "Finally you ask! {time} at {place}.", "It's a date. {place}, {time}."]
const DATE_NO := ["Aw, I think we're better as friends.", "I'm flattered but no.", "Not right now, sorry."]
const FLIRT_YES := ["Stop it, you're making me blush", "Same here honestly", "You're sweet ❤"]
const FLIRT_NO := ["Haha... ok", "Uh, that's a bit much", "lol what"]
const APOLOGY_YES := ["It's okay. Thanks for saying it.", "Water under the bridge.", "Appreciate it. We're good."]
const APOLOGY_NO := ["Whatever.", "I don't want to talk right now.", "Too little too late."]
const FAVOR_YES := ["Sure, sending it now. Pay me back!", "Got you. Sent.", "Ok but you owe me pizza"]
const FAVOR_NO := ["I'm broke too lol", "Can't right now, sorry", "Ask someone else"]
const NEWS_REPLY := ["No way! Tell me everything", "Wait what?? Call me", "That's amazing!", "lol of course that happened to you"]

const STOOD_UP := ["Hey, I waited at {place} for an hour. Where were you?", "So you just didn't show up? Cool.", "I was at {place}... guess you forgot."]
const NO_SHOW := ["I'm so sorry, something came up and I couldn't make it!", "Ugh I fell asleep, I'm the worst. Rain check?", "Sorry!! My shift ran late."]
const THANKS := ["That was fun! Let's do it again", "Had a great time today :)", "Thanks for hanging out!", "Best afternoon in a while"]
const DATE_THANKS := ["I had a really nice time tonight ❤", "Can't stop smiling. Thank you for tonight.", "When can I see you again?"]
const IGNORED := ["Guess you're busy...", "Hello??", "Ok, ignore me then."]

const MOM := ["Hi sweetie, are you eating enough?", "Call your mother sometime!", "Dad says hi. Are classes going well?", "Saw a story about Cathedral Mount on the news. Stay safe!", "Proud of you. Love, Mom"]
const MOM_REPLIES := [["Love you too, Mom", 10.0], ["I'm fine, Mom", 4.0], ["Busy, talk later", 1.0]]

const POSTS := {
	"generic": ["Nothing beats a sunset over the Carillon", "Who else is pulling an all-nighter", "Coffee number three. Send help.", "Hamilton St is packed tonight",
		"Lost my umbrella AGAIN", "The quad is gorgeous today", "Earl University could never", "Late Night Lo Mein at 2 AM hits different",
		"Anybody selling a used bike?", "Somebody parked in my spot again", "Best tacos in town, don't @ me", "Missed the bus by 4 seconds"],
	"work": ["Another shift down", "Customers today were wild", "Got a shout-out from my manager!", "Clocking out never felt so good"],
	"school": ["This midterm is going to end me", "Study group at the stacks, who's in", "Finally submitted that paper"],
	"wild": ["Who's out tonight??", "Last night was a blur", "Party at my place Saturday, bring snacks"],
}

## The player's own post choices: [label, text, social, fun]
const MY_POSTS := [
	["Share a photo of downtown", "Golden hour on Hamilton St", 5.0, 3.0],
	["Brag about your week", "Crushing it this week", 4.0, 4.0],
	["Ask for recommendations", "Best coffee in Cathedral Mount? Go.", 6.0, 2.0],
	["Post a meme", "me pretending to understand the syllabus", 4.0, 6.0],
]

const ACTIVITY_WORDS := {
	"sleep": "sleeping", "work": "at work", "school": "in class", "class": "in class", "home": "chilling at home", "eat": "grabbing food",
	"shop": "running errands", "walk": "out for a walk", "park": "at the park", "gym": "at the gym", "bar": "out with friends", "commute": "on my way somewhere",
}


static func pick(list: Array, rng: RandomNumberGenerator) -> String:
	return str(list[rng.randi() % list.size()]) if not list.is_empty() else ""


static func fill(text: String, vars: Dictionary) -> String:
	for k in vars:
		text = text.replace("{%s}" % k, str(vars[k]))
	return text


static func activity_word(activity: String) -> String:
	var a := activity.to_lower()
	for k in ACTIVITY_WORDS:
		if a.contains(k):
			return ACTIVITY_WORDS[k]
	return "hanging around" if a == "" else a
