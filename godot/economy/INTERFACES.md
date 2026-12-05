# Economy: `Bank` and `Property` autoloads (godot/economy/)

Owned by the banking/property thread. Both are autoloads in `project.godot`:
`Bank="*res://economy/bank.gd"`, `Property="*res://economy/property.gd"` (after `Home`).
Money balances still live in `Life.money` (`cash` = wallet, `bank` = checking), so older code
that calls `Life.money.add/spend` keeps working; Bank records those changes in its history too.

**Cycle:** every bill, rent, loan payment and savings interest runs on a **7-day cycle**
(a game week = 2.8 real hours at 1 game hour per real minute). Day 1 is a Monday.

## Bank

| Call | Notes |
|---|---|
| `cash()`, `checking()`, `savings`, `has_savings`, `debt_total()`, `net_worth()` | net worth includes home equity and the home safe |
| `charge(amount, memo, category := "other", method := "auto", cash_only := false) -> bool` | method `auto` \| `cash` \| `debit` \| `card` (= debit) \| `checking` (bank draft, no card needed). `auto` follows the player's preference (card first by default). Returns false and charges nothing if it can't be paid that way. |
| `credit(amount, memo, category := "income", to := "checking")` | `to`: `checking` \| `cash` |
| `can_afford(amount, method := "auto") -> bool` | |
| `direct_deposit(amount, payer, memo := "", stub := {})` | payday. Stub keys: job_id, employer, period_start_day, period_end_day, hours, gross, tax, net. Net goes to checking; stub shows in Finances > Pay stubs. Emits `paycheck_received(stub)`. |
| `add_recurring(id, amount, every_days := 7, memo, category, autopay := true, first_due_in := -1)` / `remove_recurring(id)` | becomes a bill with a due day, autopay (checking, then cash), 3-day grace, $25 late fee, credit damage, collections after 21 days. |
| `bills_due() -> Array`, `pay_bill(id) -> bool`, `set_autopay(id, on)`, `weekly_bills_total()` | |
| `transfer(from, to, amount) -> bool` | accounts `cash` \| `checking` \| `savings` |
| `transactions(limit := 50, category := "") -> Array` | newest first: {day, minute, amount, memo, category, method, account, cash, checking, savings} |
| `spending_by_category(days := 7)`, `income_last(days := 7)` | |
| `credit_score` (300–850), `credit_band()`, `change_credit(delta, why)` | |
| `quote_loan(kind, amount, weeks) -> Dictionary` | kind `personal` \| `auto` \| `mortgage`; {ok, apr, weekly, weeks, amount, reason}. Approval: score minimum, income over the last 4 weeks, payments under 45% of weekly income. |
| `request_loan(amount, weeks, memo, kind := "personal", collateral := "", disburse := true) -> Dictionary` | quote + `loan_id`. `disburse=false` deposits nothing (the loan pays a seller: dealerships, mortgages). Weekly payments come out automatically. |
| `loans` (id → {balance, apr, weekly, next_day, missed, collateral...}), `pay_loan(id, amount)` | |
| `card` {status: active\|frozen\|lost, pin, last4}, `freeze_card`, `report_card_lost()`, `replace_card()` | crime systems can call `report_card_lost()` when a wallet is stolen |
| `price_tier(building_id) -> {tier, name, mult, cash_only, type, business}`, `price_at(base, building_id)` | budget 0.8×, standard 1×, upscale 1.3×, luxury 1.7×, by district and business. Life's place actions already use it (Life.price_of / Life.pay). |
| `alert(title, body)` | toast + `Phone.notify("bank", …)` when the Phone autoload exists |
| `make_finances_panel() -> Control`, `open_finances()` | the Finances UI (key **B**) |
| signals | `changed`, `transaction_recorded(e)`, `paycheck_received(stub)`, `bill_issued(b)`, `bill_paid(id, amount)`, `bill_overdue(id, amount, days_late)`, `loan_paid_off(id)`, `credit_score_changed(score)` |

Categories in use: income, housing, utilities, insurance, food, shopping, entertainment, personal care,
education, loan, fees, transfer, fines, crime, and the vehicle thread's vehicle_purchase, fuel,
vehicle_repair, vehicle_insurance, parking.

## Property

Units come from the existing interiors (`rooms.json`): **apartment** (floor-1 flat over shops, rent only),
**condo** (floor 2+, rent or buy, HOA), **house** (whole house building, rent or buy), **luxury** (the largest
houses), **roomshare** (the starter room). pid examples: `HAM_N_012:F2`, `RES_0296:H`, `roomshare:<roomId>`.

| Call | Notes |
|---|---|
| `listings(filter := {}) -> Array` | this week's market. filter: kind, district, for_sale, for_rent, max_rent, max_price. Entries: {id, name, kind, kind_name, building_id, district, bedrooms, baths, area_m2, floors, rent_weekly, price, for_sale, for_rent, tour_position, garage_capacity, hoa_weekly, utilities_weekly, status} |
| `listing(pid)`, `get_unit(pid)`, `is_listed(pid)`, `value_of(pid)`, `rent_of(pid)` | |
| `npc_sale(pid, price) -> bool` | another system (real estate agent job) sold it; it leaves the market this week |
| `sign_lease(pid)`, `lease_check(pid)`, `give_notice(pid)` | deposit 2 weeks + first week; income 2.5× rent or 12 weeks of savings |
| `make_offer(pid, offer)`, `purchase_quote(pid, price)`, `buy(pid, price, "cash"\|"mortgage")` | offers: accepted / countered / rejected, 3 per day |
| `list_for_sale(pid, asking)`, `rent_out(pid, on)`, `buy_parking_permit(pid)` | |
| `holdings` (pid → {tenure: lease\|owned, weekly_rent, deposit, price_paid, loan_id, tenant, for_sale, parking, decor, storage, safe}), `owned() -> Array`, `home_pid`, `home()` | |
| `holding_at(pos)`, `player_holding()`, `entry_position(pid)` | |
| `garages() -> Array` | {id, property_id, name, position: Vector3, yaw, capacity, kind: house\|deck}. Houses get a driveway pad (1–3 cars); flats can buy a deck permit. Signal `garages_changed`. A garage post calls `Vehicles.open_garage(garage_id)` if that method exists. |
| `home_storage_id()` | `"home:<pid>"`, for item storage keyed to the current home |
| `make_properties_panel() -> Control`, `open_properties(pid := "")` | the Homes UI (key **H**) |
| signals | `changed`, `garages_changed`, `moved_in(pid)` |

`Home` (core/home.gd) still owns the bedroom you sleep in; `Property.move_in(pid)` calls `Home.assign`.
All rent runs through Bank bills (Life.money.bills no longer carries rent).

## In the world
ATMs on storefronts in every district (Bluebird Savings free, others $3), the teller window and a
listings board in Bluebird Savings Bank's banking hall (Mon–Fri 9–5, Sat 9–1), FOR RENT / FOR SALE signs
in front of listed places near you, garage pads, and map markers (group `map_markers`,
`get_map_markers()` — any system can add markers this way). At home (Q menu): Decorate, Order furniture
online, Open your safe, Save the game. Sleeping at home autosaves.
