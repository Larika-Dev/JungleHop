# Dates and hangouts

A date or hangout is played out in person, in rounds, instead of being one menu pick.

**How you get one**
- Text someone on the phone and make plans (place + time). Be there within 30 m on time and they show up.
- In a conversation with a friend (or partner), pick *"Want to grab something with me right now?"* (or *"Let's go out. Right now, just us."*). They may say yes (less likely at work, in class or asleep; once a day each). It happens at the nearest café / bar / diner within 120 m, or as a walk around town.

**What happens** (`outing_session.gd`, pure logic; `outing_director.gd`, world + Life; `outing_panel.gd`, UI)
- Their body walks up and stands in front of you. Each round you pick from 4+ options: bring up a topic, ask what they're into, do the thing the venue is for (order coffee, a round of drinks, share a pizza, watch the movie, take a walk), tell a joke, compliment / flirt (dates) or talk about something real (hangouts), or wrap it up.
- Everyone has real likes (their NPC interests) and 1-2 things they can't stand (`OutingSession.dislikes_for`, stable per NPC; politics, religion, partying and sports come up most). A topic they love: big lift. A topic they hate: a drop. Repeats give less. Politics and religion are touchy for anyone who doesn't love them.
- What you learn is kept on the relationship (`Life.relationships.known_topics / learn_topic`, saved), shown on the date screen, in People (R), and marked "(they love this)" next time; known dislikes aren't offered again.
- A chemistry meter (0..100) starts from friendship, romance, your attractiveness and whether they like the place. Dates run 6 rounds, hangouts 5 (a movie takes 2). Time passes and the venue's bill is paid as you go.
- Endings: dates offer a kiss, a hug, *"Can I see you again?"* or goodnight; hangouts a hug, *"We should do this again"*, walking them partway home or bye. A kiss on a good night (65+) lands; on a bad one it backfires. Asking again after a good one books the next plan on the phone. A good date with enough romance makes it official (dating flag).
- Afterwards: friendship / romance change with chemistry, social and fun needs, charm XP, NPC memory and CityLife memory, then they walk off.

Topic lines (18 topics, prompts + love / meh / hate replies): `data/topics.json`.

Tests: `godot --headless --path godot -s res://social/tests/run_tests.gd`. Screens in the city: `xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot res://tests/outing_shots.tscn -- <outdir>`.
