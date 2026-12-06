extends PCMinigame
## Software developer: each round is a ticket. Either a unit test fails and
## you type the fixed line (spacing doesn't matter, everything else does), or
## a code review asks what a function returns and you trace it by hand.

func _app_name() -> String:
	return "%s  ·  Code review" % company_name("Dev")


func _make_task() -> Dictionary:
	var dev := person_name()
	match rng.randi_range(0, 4):
		0:
			var a := rng.randi_range(2, 9)
			var b := rng.randi_range(2, 9)
			return _fix("add(%d, %d) == %d" % [a, b, a + b], "func add(a, b):\n    return a - b", "return a - b",
				["return a + b", "return b + a"], dev)
		1:
			var n := rng.randi_range(3, 8)
			return _fix("count_to(%d) == %s" % [n, str(range(1, n + 1))], "func count_to(n):\n    var out = []\n    for i in range(1, n):\n        out.append(i)\n    return out",
				"for i in range(1, n):", ["for i in range(1, n + 1):", "for i in range(1, n+1):", "for i in range(1,n+1):"], dev)
		2:
			return _fix("is_adult(18) == true", "func is_adult(age):\n    return age > 18", "return age > 18",
				["return age >= 18", "return 18 <= age"], dev)
		3:
			var n := rng.randi_range(3, 6 + int(difficulty * 4))
			var total := 0
			for i in range(n):
				if i % 2 == 0:
					total += i * 2
				else:
					total -= 1
			par_seconds = 25.0
			return {"screen": "[b]Review request from %s[/b]\n\n[code]func mystery(n):\n    var total = 0\n    for i in range(n):\n        if i %% 2 == 0:\n            total += i * 2\n        else:\n            total -= 1\n    return total[/code]\n\nWhat does [code]mystery(%d)[/code] return?" % [dev, n],
				"side": "[b]Trace it[/b]\nrange(n) is 0 .. n-1.", "fields": [{"label": "mystery(%d)" % n, "answer": total, "kind": "number"}]}
		_:
			var words := ["billram", "carillon", "quarry", "rosemary", "pamlico", "hamilton"]
			var w: String = pick(words)
			var k := rng.randi_range(1, 3)
			var exp := w.substr(k, 3)
			par_seconds = 20.0
			return {"screen": "[b]Review request from %s[/b]\n\n[code]var s = \"%s\"\nprint(s.substr(%d, 3))[/code]\n\nWhat prints? (substr(start, length), start counts from 0)" % [dev, w, k],
				"side": "[b]Strings[/b]\nIndexes start at 0.", "fields": [{"label": "Output", "answer": exp, "kind": "exact"}]}


func _fix(test: String, code: String, bad_line: String, answers: Array, dev: String) -> Dictionary:
	par_seconds = 30.0
	return {"screen": "[b]CI failed on %s's branch[/b]\n\n[code]%s[/code]\n\n[color=#f26b5b]FAIL[/color]  assert %s\n\nThe broken line is:\n[code]%s[/code]" % [dev, code, test, bad_line],
		"side": "[b]Fix it[/b]\nType the corrected line. Indentation and spaces don't matter.",
		"fields": [{"label": "Fixed line", "answer": answers[0], "answers": answers, "kind": "code"}]}
