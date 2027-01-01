#!/bin/bash
# Runs the app with sample data and takes pictures of one page: run.sh hub|account|openalias|wallet <work folder> <app command...>
# The pictures, the log and the result end up in <work folder>/out
set -u
page=$1 dir=$2; shift 2
out=$dir/out log=$dir/out/app.log
mkdir -p "$out" "$dir/images" "$dir/wallets"
exec > >(tee "$out/result.txt") 2>&1
grep -m1 'model name' /proc/cpuinfo
if [ -z "${DISPLAY:-}" ]; then
    export DISPLAY=:77
    Xvfb $DISPLAY -screen 0 $([ "$page" = hub ] || [ "$page" = wallet ] && echo 1600x1000 || echo 1024x720)x24 > /dev/null 2>&1 & display=$! # it must not keep the output of this step open
    sleep 2
fi
i=0; for color in '#6c8f4e' '#4b6fa5' '#d8a53b' '#a58b6f' '#8d7bb5' '#7a5a3a'; do
    convert -size 400x400 "xc:$color" "$dir/images/$i.png"; i=$((i + 1))
done
convert -size 256x256 gradient:'#6b5b95'-'#c1b2f1' "$dir/images/avatar.png"

export QT_QPA_PLATFORM=xcb LIBGL_ALWAYS_SOFTWARE=1 QT_LOGGING_TO_CONSOLE=1 QT_FORCE_STDERR_LOGGING=1
command=("$@")
start() { "${command[@]}" >> "$log" 2>&1 & app=$!; }
: > "$log"; start
trap 'kill $app ${display:-} ${socks:-} 2>/dev/null' EXIT

failed=0
stop() { [ ! -e "$dir/stopped" ] || exit 1; touch "$dir/stopped"; echo "FAILED: $1" >&2; import -window root "$out/failed.png"; tail -n 40 "$log" >&2; exit 1; }
count() { grep -ac "TEST $1" "$log"; }
# wait_more <text> <old count> <seconds>
wait_more() {
    local n=$(($3 * 5))
    until [ "$(count "$1")" -gt "$2" ]; do
        kill -0 $app 2>/dev/null || { wait $app; stop "the app ended with code $? while waiting for $1"; }
        grep -aq 'TEST FAILED' "$log" && stop "$(grep -a 'TEST FAILED' "$log")"
        n=$((n - 1)); [ $n -gt 0 ] || stop "timeout: $1"
        sleep 0.2
    done
}
press() { xdotool mousemove "$1" "$2"; sleep 0.2; xdotool click 1; sleep 0.3; }
top=80 # height of the header, which the login page does not have
ask() { local n; n=$(count "$1"); press 4 $(($2 - 80 + top)); wait_more "$1" "$n" 30; }
next_theme() { ask THEME 84; }
report() { ask REPORTED 100; }
reopen() { press 4 116; sleep 2; }
shot() { xdotool mousemove 5 400; sleep 1.5; import -window root -crop "${size:-1024x720}+0+0" +repage "$out/$page-$1.png"; echo "picture: $page-$1"; }
facts() { report; grep -a 'TEST FACTS' "$log" | tail -n 1 | sed 's/.*TEST FACTS //; s/^\([^}]*}\).*/\1/'; }
expect() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "WRONG: $1: expected $2, got $3"; failed=1; fi; }

# Where the item was in the last report
place() { LC_ALL=C awk -v text="TEST AT $1=" '/TEST REPORTED/ {last = now; now = ""; next}
    !now && (i = index($0, text)) {rest = substr($0, i + length(text)); if (match(rest, /^-?[0-9]+ -?[0-9]+/)) now = substr(rest, 1, RLENGTH)} END {print last}' "$log"; }
# Scrolls until the item is in the window
click() {
    local at tries=0
    while :; do
        report
        at=$(place "$1")
        tries=$((tries + 1)); [ $tries -lt 25 ] || stop "out of the window: $1"
        if [ -z "$at" ]; then # lines of the daemon may be mixed into it
            [ $tries -lt 6 ] || stop "nothing to click: $1"; sleep 0.5
        elif [ "${at#* }" -gt 660 ]; then xdotool mousemove 512 400 click 5; sleep 0.4
        elif [ "${at#* }" -lt $((top + 5)) ]; then xdotool mousemove 512 400 click 4; sleep 0.4
        else break; fi
    done
    # shellcheck disable=SC2086
    press $at
}
scroll() { xdotool mousemove 512 400 click --repeat 25 --delay 40 "$1"; sleep 1; }
# expect_soon <name> <facts>: some of them need answers from the daemon
# and how often the files after that are there
expect_soon() {
    local n=0 now file name=$1 want=$2; shift 2
    while :; do
        now=$(facts); [ ! -e "$dir/stopped" ] || exit 1; for file in "$@"; do now="$now $(stored "$file")"; done
        n=$((n + 1)); [ "$now" != "$want" ] && [ $n -lt 25 ] || break; sleep 1
    done
    expect "$name" "$want" "$now"
}
# The old daemon needs a while to end. An app that is started before that would wait for it forever
wait_for_daemon() { local n=0; while pgrep -x neroshopd > /dev/null; do n=$((n + 1)); [ $n -lt 90 ] || stop "the daemon is still running"; sleep 1; done; }
restart() { local n; n=$(count READY); kill $app; wait $app 2>/dev/null; wait_for_daemon; start; top=80; wait_more READY "$n" 120; sleep 2; echo "started again"; }

wait_more READY 0 600
if [ "$page" = hub ]; then
    # hub <sales> <completed> <sold out> <period> <statistics> <best sellers> <status> <rows>
    hub() { echo "{\"fits\":true,\"loaded\":true,\"orders\":4,\"sales\":$1,\"completed\":$2,\"soldOut\":$3,\"reputation\":\"66%\",\"period\":$4,\"stats\":[$5],\"best\":[$6],\"status\":[$7],\"rows\":$8,\"reviews\":5,\"dated\":5}"; }
    best='"Beeswax Candle:7","Sencha Green Tea, 100 g:5","Lavender Soap Bar:4","Ceramic Mug, Blue:1"' new=
    # Direct orders show what the wallet knows, or New while it knows nothing. All four are in the same state here
    statuses() { facts | sed 's/.*"status":\[\([^]]*\)\].*/\1/'; }
    was= tries=0; until new=$(statuses); [ -n "$was" ] && [ "$new" = "$was" ]; do was=$new; tries=$((tries + 1)); [ $tries -lt 12 ] || stop "the status keeps changing"; sleep 8; done
    first=$(echo "$new" | cut -d'"' -f2); echo "status of an unpaid order: $first"
    [ "$first" = New ] || [ "$first" = "Awaiting payment" ] || { echo "WRONG: status of an unpaid order: $first"; failed=1; }
    expect "the same status four times" "\"$first\",\"$first\",\"$first\",\"$first\"" "$new"
    # An open list closes with a click elsewhere. The driver reports by itself then
    set_status() { # set_status <status>: for the first order that is still new
        local at; click "${4:-$first}  ▾"; sleep 0.5; wait_more REPORTED "$(($(count REPORTED) + 1))" 10; [ -z "${3:-}" ] || shot "$3"
        at=$(place "$1"); [ -n "$at" ] || stop "nothing to choose: $1"
        # shellcheck disable=SC2086
        press $at; sleep 0.7
    }
    expect_soon "orders, statistics, best sellers and reviews" "$(hub 4 0 0 1 '4,17,3,"0.29",30,4' "$best" "$new" 0)"
    for theme in dark light purple; do
        next_theme; click Overview; scroll 4; shot "overview-$theme"; scroll 5; shot "overview-below-$theme"
        click Customers; shot "customers-$theme"
    done
    click Overview; scroll 4; click "7 days"; expect_soon "7 days" "$(hub 4 0 0 0 '4,17,3,"0.29",7,4' "$best" "$new" 0)"; shot 7-days
    click "12 months"; expect_soon "12 months" "$(hub 4 0 0 2 '4,17,3,"0.29",12,4' "$best" "$new" 0)"; shot 12-months
    click "30 days"; click Refresh; sleep 1; expect_soon "after Refresh" "$(hub 4 0 0 1 '4,17,3,"0.29",30,4' "$best" "$new" 0)"
    click "View all"; expect_soon "View all opens Customers" "$(hub 4 0 0 1 '4,17,3,"0.29",30,4' "$best" "$new" 4)"

    ask DELIVERY 196; shot delivery
    expect "status of every kind of order" "New/open, Awaiting payment/open, Partly paid/open, Payment pending/open, Paid/open, Needs attention/open, Shipped/open, Shipped/open, Completed/completed, Refunded/cancelled, Paid/open, Ready to ship/open, Shipped/open, Shipped/open, Dispute/open" "$(grep -a 'TEST CASES' "$log" | tail -n 1 | sed 's/.*TEST CASES //; s/\..*//')"
    click "Shipped  ▾"; sleep 1; shot delivery-choices; xdotool key Escape; sleep 0.5
    click Refresh; sleep 1; expect_soon "the real status is back" "$(hub 4 0 0 1 '4,17,3,"0.29",30,4' "$best" "$new" 4)"

    set_status Shipped "" choose-status; set_status Completed; set_status Refunded; set_status Cancelled
    best='"Beeswax Candle:6","Lavender Soap Bar:4","Sencha Green Tea, 100 g:3"' set='"Shipped","Completed","Refunded","Cancelled"' stats='2,13,2,"0.196",30,2'
    expect_soon "status of four orders, refunded and cancelled ones are no sales" "$(hub 2 1 0 1 "$stats" "$best" "$set" 4)"; shot status
    for group in "Open (1)=1" "Completed (1)=1" "Cancelled (2)=2" "All (4)=4"; do
        click "${group%=*}"; expect_soon "$group" "$(hub 2 1 0 1 "$stats" "$best" "$set" "${group#*=}")"; [ "$group" != "Cancelled (2)=2" ] || shot cancelled
    done
    click Refresh; sleep 1; expect_soon "Refresh keeps the status" "$(hub 2 1 0 1 "$stats" "$best" "$set" 4)"
    click river_oak; sleep 2; expect_soon "customer link" '{"page":"ProfilePage","name":"river_oak"}'; shot customer-profile; press 4 132; sleep 1
    click "Manage orders"; sleep 2; expect_soon "Manage orders" '{"page":"OrdersPage","name":""}'; shot manage-orders; press 4 132; sleep 1
    click Overview; click "Beeswax Candle"; sleep 2; expect_soon "product link" '{"page":"ProductPage","name":"Beeswax Candle"}'; shot product; press 4 132; sleep 1
    click Inventory; shot inventory
    ask "SOLD OUT" 180; click Overview; scroll 4; expect_soon "a product runs out of stock" "$(hub 2 1 1 1 "$stats" "$best" "$set" 0)"; shot sold-out
    ask RESIZED 164; size=1600x1000; sleep 1; shot overview-wide; click Inventory; shot inventory-wide; click Customers; shot customers-wide
    expect_soon "wide window" "$(hub 2 1 1 1 "$stats" "$best" "$set" 4)"
    ask RESIZED 164; size=1024x600; sleep 1; shot customers-small; expect_soon "small window" "$(hub 2 1 1 1 "$stats" "$best" "$set" 4)"
    click Inventory; shot inventory-small; click Overview; shot overview-small
    ask RESIZED 164; size=1024x720; sleep 1
    restart; expect_soon "after a restart" "$(hub 2 1 1 1 "$stats" "$best" "$set" 0)"; click Customers; shot restarted
    ask "EMPTY STORE" 148
    expect_soon "empty store" '{"fits":true,"loaded":true,"orders":0,"sales":0,"completed":0,"soldOut":0,"reputation":"-","period":1,"stats":[0,0,0,"0",30,0],"best":[],"status":[],"rows":0,"reviews":0,"dated":0}'
    for theme in dark light purple; do next_theme; click Overview; scroll 4; shot "empty-$theme"; scroll 5; shot "empty-below-$theme"; click Customers; shot "empty-customers-$theme"; done
elif [ "$page" = wallet ]; then
    # The app has no network, so the wallet never syncs: no history, no new address, nothing can be sent
    seen() { echo "{\"transfers\":0,\"addresses\":$1,\"message\":\"${2:-}\"}"; }
    for theme in dark light purple; do
        next_theme
        click Transactions; shot "transactions-$theme"
        click Send; shot "send-$theme"
        click Receive; shot "receive-$theme"
    done
    expect_soon "the primary address is listed" "$(seen 1)"
    click "New address"; expect_soon "no new address before the sync" "$(seen 1 "The wallet must be fully synced with the daemon")"; shot new-address-refused; click Close
    click Send; click "Receiver address"; xdotool type --delay 15 abc; click Amount; xdotool type --delay 15 1.5
    click Transfer; expect_soon "no transfer before the sync" "$(seen 1 "wallet must be fully synced with daemon")"; shot transfer-refused; click Close
    ask RESIZED 164; size=1600x1000; sleep 1; click Receive; shot receive-wide; click Transactions; shot transactions-wide
    ask RESIZED 164; size=1024x600; sleep 1; shot transactions-small; click Receive; shot receive-small; click Send; shot send-small
elif [ "$page" = openalias ]; then
    seller=$(grep -a 'TEST SELLER' "$log" | sed 's/.*SELLER //; s/[^0-9A-Za-z].*//') other=$(grep -a 'TEST OTHER' "$log" | sed 's/.*OTHER //; s/[^0-9A-Za-z].*//')
    echo "$seller $other" > "$dir/addresses"
    use_proxy() { local n; n=$(count PROXY); press 4 "$1"; wait_more PROXY "$n" 30; sleep 0.5; }
    enter() { click "$1"; xdotool key ctrl+a; xdotool type --delay 15 "$2"; sleep 0.3; }
    asked() { wc -l < "$dir/asked"; }
    settle() { local n=0; until facts | grep -q '"busy":false'; do n=$((n + 1)); [ $n -lt 80 ] || stop "still busy"; sleep 0.5; done; sleep 0.3; }
    resolve() { enter "Receiver address" "$1"; click Resolve; settle; }
    state() { echo "{\"to\":[$1],\"amount\":\"1.5\",\"busy\":false,\"prompt\":\"$2\",\"message\":\"$3\"}"; }
    prompt() { echo "$1 has this Monero address: | $2 | Name in the record: $3 | Compare the full address with the one from the recipient if you can."; }
    failed_lookup="The lookup failed. The connection may be down, or the name's DNSSEC signature may be wrong."
    click Send; enter Amount 1.5

    resolve shop@example.org
    expect "nothing chosen while Tor starts: refused" "$(state '"shop@example.org"' "" "shop@example.org | Tor isn't ready yet. Try again in a moment, or choose the proxy \\\"None\\\" in the privacy settings to look up names without Tor.")" "$(facts)"
    expect "nothing was asked" 0 "$(asked)"
    shot tor-starting; click Close

    use_proxy 132
    for theme in dark light purple; do
        next_theme; resolve shop@example.org
        expect "address and name ($theme)" "$(state '"shop@example.org"' "$(prompt shop@example.org "$seller" "Green Shop")" "")" "$(facts)"
        shot "confirm-$theme"; click Cancel
        expect "Cancel changes nothing" "$(state '"shop@example.org"' "" "")" "$(facts)"
    done
    expect "what was asked" "shop.example.org TXT application/dns-json" "$(sort -u "$dir/asked")"
    resolve markup.example.org
    expect "a name with markup stays text on one line" "$(state '"markup.example.org"' "$(prompt markup.example.org "$seller" "<b>Bold</b> name next line")" "")" "$(facts)"
    shot markup; click "Use this address"
    expect "the address is used, the amount stays" "$(state "\"$seller\"" "" "")" "$(facts)"
    shot used

    while IFS='|' read -r name text; do
        before=$(asked); resolve "$name"
        expect "$name" "$(state "\"$name\"" "" "$name | $text") asked 1" "$(facts) asked $(($(asked) - before))"
        [ "$name" != unsigned.example.org ] || shot unsigned
        click Close
    done <<TABLE
missing.example.org|This name doesn't exist.
unsigned.example.org|This name isn't protected by DNSSEC, so its address can't be trusted. Ask the recipient for the address.
noflag.example.org|This name isn't protected by DNSSEC, so its address can't be trusted. Ask the recipient for the address.
servfail.example.org|$failed_lookup
btc.example.org|This name has no Monero address.
two.example.org|This name has several different Monero addresses. Ask the recipient which one is right.
broken.example.org|The Monero address of this name is damaged or isn't valid in this wallet.
mainnet.example.org|The Monero address of this name is damaged or isn't valid in this wallet.
payid.example.org|This name needs a payment ID, which can't be sent from here.
error.example.org|$failed_lookup
moved.example.org|$failed_lookup
big.example.org|$failed_lookup
TABLE
    touch "$dir/use-unknown"; resolve shop.example.org; rm "$dir/use-unknown"
    expect "unknown certificate" "$(state '"shop.example.org"' "" "shop.example.org | $failed_lookup")" "$(facts)"; click Close

    enter "Receiver address" slow.example.org; click Resolve; shot resolving
    click "Receiver address"; xdotool key End; xdotool type x; sleep 8
    expect "a late answer is ignored" "$(state '"slow.example.orgx"' "" "")" "$(facts)"

    click "+ Add Recipient"; enter "Receiver address" slow.example.org; click Resolve
    enter "Receiver address#2" other.example.org; click Resolve; sleep 8
    expect "a second answer doesn't replace the shown one" "$(state '"slow.example.org","other.example.org"' "$(prompt other.example.org "$other" "Other Shop")" "")" "$(facts)"
    shot two-recipients; click "Use this address"
    expect "only the right field changes" "$(state "\"slow.example.org\",\"$other\"" "" "")" "$(facts)"
    reopen; click Send; enter Amount 1.5

    pkill -x tor; sleep 1; before=$(asked)
    use_proxy 148; resolve shop.example.org
    expect "Tor chosen but not reachable: fails" "$(state '"shop.example.org"' "" "shop.example.org | $failed_lookup") asked 0" "$(facts) asked $(($(asked) - before))"; click Close
    python3 "$(dirname "$0")/socks.py" "$dir" 9052 > /dev/null 2>&1 & socks=$!
    sleep 1; resolve shop.example.org
    expect "through the proxy" "$(state '"shop.example.org"' "$(prompt shop.example.org "$seller" "Green Shop")" "") 1.1.1.1 443" "$(facts) $(sort -u "$dir/proxied" | grep "1.1.1.1")"; click Cancel
else
    pick() { # pick <button> <file>: in the file dialog
        local window; click "$1"; sleep 2
        import -window root "$out/$page-file-dialog.png"
        window=$(xdotool search --onlyvisible --name '^(Open|Select|Choose)' | tail -n 1)
        [ -z "$window" ] || xdotool windowfocus "$window"
        sleep 0.3; xdotool key ctrl+a; xdotool type --delay 15 "$2"; xdotool key Return; sleep 1.5
        ! xdotool search --onlyvisible --name '^(Open|Select|Choose)' > /dev/null 2>&1 || stop "the file dialog is still open"
    }
    choose() { pick "Change picture" "$1"; }
    hash_of() { python3 -c 'import hashlib, sys; print(hashlib.sha3_256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
    stored() { find "$HOME" -path '*/users/*' -name "$1" 2>/dev/null | wc -l; }
    account() { echo "{\"page\":\"AccountPage\",\"logged\":true,\"wallet\":true,\"message\":\"${4:-}\",\"name\":\"green_shop\",\"age\":0,\"ratings\":3,\"good\":2,\"bad\":1,\"picture\":\"$1\",\"favorites\":[$2],\"reviews\":[$3]}"; }
    fresh='{"page":"AccountPage","logged":true,"wallet":true,"message":"","name":"fresh","age":0,"ratings":0,"good":0,"bad":0,"picture":"","favorites":[],"reviews":[]}'
    login_page() { echo "{\"page\":\"MainPage\",\"logged\":false,\"wallet\":false,\"message\":\"${1:-}\"}"; }
    other() { echo "{\"page\":\"$1\",\"logged\":true,\"wallet\":true,\"message\":\"\",\"name\":\"$2\"}"; }
    log_out() { click "Log out"; sleep 1; click "Log out#2"; top=0; sleep 3; expect_soon "logged out" "$(login_page)"; expect "wallet file released" free "$(lock_of green_shop)"; expect "the other one too" free "$(lock_of fresh)"; }
    lock_of() { # free: the app has not locked the file of this wallet and does not have it open
        if find "/proc/$app/fd" -lname "*/$1.keys" 2>/dev/null | grep -q .; then echo locked; return; fi
        python3 -c '
import fcntl, sys
try: fcntl.lockf(open(sys.argv[1], "rb+"), fcntl.LOCK_EX | fcntl.LOCK_NB); print("free")
except BlockingIOError: print("locked")' "$dir/wallets/$1.keys"
    } # the app locks the file of an open wallet
    log_in() { # with the mouse and the keyboard, on the login page
        pick Browse "$dir/wallets/$1.keys"
        click "Wallet Password"; xdotool key ctrl+a; xdotool type --delay 15 "$2"
        click Confirm; sleep 3
    }
    enter_page() { top=80; press 4 116; sleep 2; }

    convert -size 300x200 gradient:'#d8a53b'-'#4b6fa5' "$dir/images/new.png"
    convert -size 2500x100 xc:red "$dir/images/wide.png"; echo text > "$dir/images/text.png"
    cat "$dir/images/new.png" > "$dir/images/two.png"; printf x >> "$dir/images/two.png" # the same picture, but another file
    favorites='"Sencha Green Tea, 100 g","Lavender Soap Bar","Pressed Flower Card"'
    seller='"thumb 1: Quick answers to my questions."' card='"stars 5 Pressed Flower Card: Lovely colours, and it arrived flat."' coaster='"stars 2: One corner was broken."'
    first=$(facts | sed 's/.*"picture":"\([^"]*\)".*/\1/'); [ -n "$first" ] || stop "no picture"
    expect_soon "account data" "$(account "$first" "$favorites,\"not found\"" "$coaster,$card,$seller")"
    expect "account age in days" 0,45,291,400 "$(grep -a 'TEST AGES' "$log" | sed 's/.*AGES //; s/[^0-9,]//g')"
    for theme in dark light purple; do next_theme; scroll 4; shot "$theme"; scroll 5; shot "$theme-below"; done
    scroll 4; printf nothing | xclip -selection clipboard > /dev/null 2>&1
    click "Copy user ID"; shot copied
    expect "copied user ID" "$(grep -a 'TEST SELLER' "$log" | sed 's/.*SELLER //; s/[^0-9A-Za-z].*//')" "$(timeout 5 xclip -o -selection clipboard)"

    click "Pressed Flower Card"; sleep 2; expect_soon "product link" "$(other ProductPage "Pressed Flower Card")"; shot product; press 4 132; sleep 2
    click "Seller: maple.leaf"; sleep 2; expect_soon "seller link" "$(other ProfilePage maple.leaf)"; shot seller; press 4 132; sleep 2
    expect_soon "back on the page" "$(account "$first" "$favorites,\"not found\"" "$coaster,$card,$seller")"

    choose "$dir/images/text.png"; expect_soon "not a picture" "$(account "$first" "$favorites,\"not found\"" "$coaster,$card,$seller" "This file is not a picture that can be used")"; click Close
    choose "$dir/images/wide.png"; expect_soon "picture too large" "$(account "$first" "$favorites,\"not found\"" "$coaster,$card,$seller" "Image dimensions must not exceed 1920x1280, 1280x1920, or 1600x1600")"; click Close
    choose "$dir/images/new.png"; scroll 4; shot picture-preview; click Cancel
    expect_soon "Cancel keeps the picture" "$(account "$first" "$favorites,\"not found\"" "$coaster,$card,$seller")"
    new=$(hash_of "$dir/images/new.png").png two=$(hash_of "$dir/images/two.png").png
    choose "$dir/images/new.png"; click "Save picture"; sleep 1; scroll 4; shot picture-saved
    expect_soon "picture saved, the old file is gone" "$(account "$new" "$favorites,\"not found\"" "$coaster,$card,$seller") 1 0" "$new" "$first"
    choose "$dir/images/two.png"; click "Save picture"; sleep 1
    expect_soon "picture changed again" "$(account "$two" "$favorites,\"not found\"" "$coaster,$card,$seller") 1 0" "$two" "$new"

    click "Remove#4"; expect_soon "favorite removed" "$(account "$two" "$favorites" "$coaster,$card,$seller")"

    seller='"thumb 0: Slow answers after all."' new_card='"stars 3 Pressed Flower Card: Good \"card\", but the colours fade."'
    click "Edit#3"; sleep 0.5; shot edit-seller; click Cancel; sleep 0.5
    click "Edit#3"; sleep 0.5; click Bad; press 512 360; xdotool key ctrl+a; xdotool type --delay 15 "Slow answers after all."; click "Save review"; sleep 1
    expect_soon "seller review changed" "$(account "$two" "$favorites" "$seller,$coaster,$card")"
    click "Edit#3"; sleep 0.5; click "3 out of 5 stars"; press 512 360; xdotool key ctrl+a; xdotool type --delay 15 'Good "card", but the colours fade.'; shot edit-product; click "Save review"; sleep 1
    changed=$(account "$two" "$favorites" "$new_card,$seller,$coaster")
    expect_soon "product review changed" "$changed"; shot reviews-changed

    expect "wallet file in use" locked "$(lock_of green_shop)"
    click "Log out"; sleep 1; shot logout; click Cancel; sleep 1; expect_soon "Cancel stays logged in" "$changed"
    log_out; shot logged-out
    log_in fresh wrong; expect_soon "wrong password" "$(login_page "Invalid password")"; click Close
    log_in fresh sample; enter_page; expect_soon "another account has its own data" "$fresh"
    expect "only its wallet file is in use" "locked free" "$(lock_of fresh) $(lock_of green_shop)"
    for theme in dark light purple; do next_theme; shot "empty-$theme"; done
    log_out; log_in green_shop sample; enter_page; expect_soon "logged in again" "$changed"
    restart; expect_soon "after a restart" "$changed"; shot restarted
    click "Remove picture"; scroll 4; shot picture-remove; click "Save without picture"; sleep 1
    changed=$(account "" "$favorites" "$new_card,$seller,$coaster")
    expect_soon "picture removed" "$changed 0" "$two"
    ask "SEED LOGIN" 148; expect_soon "logged in with the seed" "$changed"; log_out
    restart; expect_soon "after the second restart" "$changed"; shot picture-removed
fi
echo "--- QML messages"; grep -aE '(StorePage|AccountPage|WalletPage|SettingsDialog)\.qml.*(Error|Warning|Binding|undefined|loop)|(StorePage|AccountPage|WalletPage|SettingsDialog)\.qml:[0-9]+' "$log" | sort | uniq -c
if grep -aqE '(StorePage|AccountPage|WalletPage|SettingsDialog)\.qml:[0-9]+.*(TypeError|ReferenceError|Error:|loop|Unable|Failed to get image)' "$log"; then echo "WRONG: errors in our page"; failed=1; fi
[ $failed = 0 ] && echo "ALL OK"
exit $failed
