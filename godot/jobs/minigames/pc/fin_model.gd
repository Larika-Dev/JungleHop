extends PCMinigame
## Financial analyst desk: read the company's numbers off its statement,
## type the net margin and the P/E ratio, and make the call by the desk's
## rules (shown on the side).

const COMPANIES := ["Pamlico Mills Inc.", "Piedmont Freight", "Billram Foods", "Steer City Steel", "Carrburg Bioworks", "Old North Power",
	"Ridgeline Outdoor", "Summit Software", "Tobacco Road Pharma", "Blue Ridge Rail", "Quarry Holdings", "Tarheel Telecom"]


func _app_name() -> String:
	return "%s  ·  Research terminal" % company_name("Desk")


func _make_task() -> Dictionary:
	var name: String = pick(COMPANIES)
	var revenue := rng.randi_range(40, 900) * 1.0          # $ millions
	var margin_target := rng.randf_range(-0.02, 0.22)
	var cogs := snappedf(revenue * rng.randf_range(0.4, 0.65), 0.1)
	var net := snappedf(revenue * margin_target, 0.1)
	var opex := snappedf(revenue - cogs - net, 0.1)
	var shares := rng.randi_range(10, 120) * 1.0           # millions
	var eps := net / shares
	var pe_target := rng.randf_range(8.0, 40.0)
	var price := snappedf(maxf(1.0, absf(eps) * pe_target), 0.01)
	if eps <= 0.0:
		price = snappedf(rng.randf_range(5.0, 60.0), 0.01)
	var margin := snappedf(net / revenue * 100.0, 0.1)
	var pe := snappedf(price / eps, 0.1) if eps > 0.0 else 0.0
	var call := "HOLD"
	if eps <= 0.0 or margin < 3.0 or pe > 30.0:
		call = "SELL"
	elif pe < 15.0 and margin > 10.0:
		call = "BUY"
	var s := "[b]%s[/b]  ·  FY2026 (in $ millions)\n\n[code]Revenue            %9.1f\nCost of goods      %9.1f\nOperating expenses %9.1f\nNet income         %9.1f\n\nShares outstanding %9.1f M\nShare price        %9.2f[/code]" % [
		name, revenue, cogs, opex, net, shares, price]
	var side := "[b]Desk rules[/b]\nNet margin = net income / revenue, as a % to 1 decimal.\nEPS = net income / shares.\nP/E = price / EPS, 1 decimal (type 0 if EPS ≤ 0).\n\nSELL if EPS ≤ 0, margin < 3% or P/E > 30.\nBUY if P/E < 15 and margin > 10%.\nOtherwise HOLD."
	par_seconds = 40.0
	return {"screen": s, "side": side, "fields": [
		{"label": "Net margin %", "answer": margin, "kind": "percent", "tolerance": 0.1},
		{"label": "P/E ratio", "answer": pe, "kind": "percent", "tolerance": 0.15},
		{"label": "Call (BUY/HOLD/SELL)", "answer": call, "kind": "text"},
	]}
