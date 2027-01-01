#!/usr/bin/env python3
"""wallet_test.py <work folder> <app command...>

Drives the Wallet page with real clicks and checks the money path on a private regtest chain:
"monerod --regtest --offline", throw-away wallets, no network. Pictures and logs go to <work folder>/out."""
import json, os, signal, subprocess, sys, time, urllib.request
from decimal import Decimal

work, command = sys.argv[1], sys.argv[2:]
out = os.path.join(work, 'out')
os.makedirs(out, exist_ok=True)
os.makedirs(os.path.join(work, 'wallets'), exist_ok=True)
log_path = os.path.join(out, 'app.log')
RPC = 'http://127.0.0.1:38081'
failed = False
processes = []
app = None
pictures = []
seed = []


class Stop(Exception):
    pass


def check(name, want, got):
    global failed
    if want == got:
        print('ok: %s' % name, flush=True)
    else:
        failed = True
        print('WRONG: %s: expected %r, got %r' % (name, want, got), flush=True)


def true(name, condition, detail=''):
    global failed
    if condition:
        print('ok: %s' % name, flush=True)
    else:
        failed = True
        print('WRONG: %s%s' % (name, ': ' + str(detail)[:1500] if detail != '' else ''), flush=True)


# ---------- daemon ----------
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def post(path, body):
    request = urllib.request.Request(RPC + path, json.dumps(body).encode(), {'Content-Type': 'application/json'})
    return json.load(opener.open(request, timeout=300))


def rpc(method, params=None):
    answer = post('/json_rpc', {'jsonrpc': '2.0', 'id': '0', 'method': method, 'params': params or {}})
    if 'error' in answer:
        raise Stop('%s: %s' % (method, answer['error']))
    return answer['result']


def mine(blocks, address):
    rpc('generateblocks', {'amount_of_blocks': blocks, 'wallet_address': address})


def height():
    return rpc('get_block_count')['count']  # the number of blocks, the newest one is at height() - 1


def header(at):
    return rpc('get_block_header_by_height', {'height': at})['block_header']


def pool():
    return post('/get_transaction_pool', {}).get('transactions', [])


def transaction(tx_id):
    tx = post('/get_transactions', {'txs_hashes': [tx_id], 'decode_as_json': True})['txs'][0]
    tx['fee'] = json.loads(tx['as_json'])['rct_signatures']['txnFee']
    return tx


def xmr(piconero):
    return '%d.%012d' % divmod(piconero, 10 ** 12)


def pico(text):
    return int(Decimal(text) * 10 ** 12)


# ---------- the app and the screen ----------
def count(marker):
    with open(log_path, errors='replace') as f:
        return f.read().count('TEST ' + marker)


def value(marker):
    with open(log_path, errors='replace') as f:
        for line in f:
            if 'TEST ' + marker + ' ' in line:
                return line.split('TEST ' + marker + ' ', 1)[1].split()[0].strip('"\x1b')
    raise Stop('the app did not print ' + marker)


def ui():
    """The newest complete report of the driver"""
    with open(log_path, 'rb') as f:
        f.seek(0, os.SEEK_END)
        f.seek(max(0, f.tell() - 2000000))
        lines = f.read().decode(errors='replace').split('\n')
    for line in reversed(lines[:-1]):
        at = line.find('TEST UI {')
        if at >= 0:
            try:
                return json.JSONDecoder().raw_decode(line[at + 8:])[0]
            except ValueError:
                pass  # output of another thread got into the line
    return {'seq': 0, 'items': []}


def fresh():
    """A report that was made after this call"""
    seq = ui()['seq']
    return wait('a new report', lambda: (lambda now: now if now['seq'] > seq + 1 else None)(ui()), 30)


def wait(name, condition, seconds=90):
    end = time.time() + seconds
    while True:
        if app and app.poll() is not None:
            raise Stop('the app ended with code %s while waiting for %s' % (app.returncode, name))
        if count('FAILED'):
            raise Stop('the driver failed while waiting for ' + name)
        result = condition()
        if result:
            return result
        if time.time() > end:
            raise Stop('timeout: ' + name)
        time.sleep(0.3)


def xdo(*args):
    subprocess.run(['xdotool'] + [str(a) for a in args], check=True)


def driver(place):
    """The places of the driver: 0 connect and open the page, 1 dark theme, 2 light theme, 3 open the page without a node"""
    xdo('mousemove', 1020, 4 + 8 * place)
    time.sleep(0.3)
    xdo('click', 1)
    time.sleep(0.5)


def found(state, label):
    """Items with this text or placeholder, the topmost layer first, then from the top of the window"""
    items = [i for i in state['items'] if label in (i[0], i[1])]
    top = max((i[5] for i in items), default=0)
    return sorted((i for i in items if i[5] == top), key=lambda i: (i[3], i[2]))


def texts(state=None):
    return [i[0] for i in (state or fresh())['items'] if i[0]]


def shows(name, *wanted):
    """Every text is on the screen, or part of one that is"""
    state = fresh()
    missing = [w for w in wanted if not any(w in t for t in texts(state))]
    true(name, not missing, 'not on the screen: %s. There is: %s' % (missing, texts(state)))


def click(label, nth=0, repeat=1):
    for attempt in range(30):
        state = fresh()
        items = found(state, label)
        if len(items) > nth:
            x, y = items[nth][2], items[nth][3]
            if 85 < y < 665 or items[nth][5]:
                xdo('mousemove', x, y)
                time.sleep(0.3)
                xdo('click', '--repeat', repeat, '--delay', 60, 1)
                time.sleep(0.5)
                return
            xdo('mousemove', 512, 500, 'click', 5 if y >= 665 else 4)
        time.sleep(0.5)
    raise Stop('nothing to click: %s #%d. There is: %s' % (label, nth, texts()))


def enter(label, text, nth=0):
    """Type into the field with this placeholder and make sure that all of it arrived"""
    for attempt in range(3):
        click(label, nth)
        xdo('key', '--clearmodifiers', 'ctrl+a')
        time.sleep(0.4)
        xdo('type', '--delay', 20, text)
        time.sleep(0.3)
        if 'assword' in label:  # shown as stars
            return
        end = time.time() + 15  # the keys may still be on their way
        while time.time() < end:
            shown = [i[0] for i in found(fresh(), label) if i[1] == label]
            if len(shown) > nth and shown[nth] == text:
                return
        print('typing again: the field has %r' % shown, flush=True)
    raise Stop('could not type into ' + label)


def shot(name):
    xdo('mousemove', 3, 400)
    time.sleep(1.5)
    subprocess.run(['import', '-window', 'root', '-crop', '1024x720+0+0', '+repage', os.path.join(out, 'wallet-%s.png' % name)], check=True)
    print('picture: wallet-' + name, flush=True)


def start():
    global app
    with open(log_path, 'a') as log:
        app = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
    processes.append(app)


def end(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(30)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def synced(name, condition=lambda s: True, seconds=120):
    return wait(name, lambda: (lambda s: s if s.get('synced') and s.get('history') == 'ok' and condition(s) else None)(ui()), seconds)


def synced_not(name, condition):
    """A report of the page that meets the condition, synced or not"""
    return wait(name, lambda: (lambda s: s if 'addresses' in s and condition(s) else None)(ui()), 60)


def sent(state):
    return [t for t in state['transfers'] if not t['is_incoming']]


def field(label, nth=0):
    items = [i for i in fresh()['items'] if i[1] == label]
    return sorted(items, key=lambda i: i[3])[nth][0]


def review():
    """Press Transfer and wait for the fee"""
    click('Transfer')
    state = wait('the confirm step', lambda: (lambda s: s if s.get('step') in ('ready', 'failed') else None)(ui()), 240)
    if state['step'] == 'failed':
        raise Stop('no transaction was created: %s' % texts(state))
    return state


def send_button():
    """The Send button of the dialog"""
    return found(fresh(), 'Send')[-1]


def run():
    global failed, app, seed
    if not os.environ.get('DISPLAY'):
        os.environ['DISPLAY'] = ':77'
        processes.append(subprocess.Popen(['Xvfb', ':77', '-screen', '0', '1024x720x24'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        time.sleep(2)
    os.environ.update(QT_QPA_PLATFORM='xcb', LIBGL_ALWAYS_SOFTWARE='1', QT_LOGGING_TO_CONSOLE='1', QT_FORCE_STDERR_LOGGING='1')
    open(log_path, 'w').close()
    chain = os.path.join(work, 'chain')
    monerod = os.environ.get('MONEROD', './monerod-regtest')
    with open(os.path.join(out, 'monerod.out'), 'w') as f:
        processes.append(subprocess.Popen([monerod, '--regtest', '--offline', '--fixed-difficulty', '1', '--non-interactive', '--no-igd', '--no-zmq',
            '--disable-rpc-ban', '--data-dir', chain, '--rpc-bind-ip', '127.0.0.1', '--rpc-bind-port', '38081',
            '--p2p-bind-ip', '127.0.0.1', '--p2p-bind-port', '38080', '--log-file', os.path.join(out, 'monerod.log')], stdout=f, stderr=subprocess.STDOUT))

    def daemon_up():
        try:
            return height()
        except OSError:
            return 0
    wait('monerod', daemon_up, 120)
    print('monerod is up, %d block(s)' % height(), flush=True)

    start()
    wait('the wallets', lambda: count('CREATED'), 600)
    address, second, order = value('ADDRESS'), value('SECOND'), value('ORDER')
    # ---------- offline: page opens, no crash, sensible text ----------
    driver(3)
    state = wait('the page without a node', lambda: (lambda s: s if s.get('history') == 'offline' else None)(ui()), 120)
    check('offline: page opens, the history is empty', 0, state['count'])
    shows('offline: the history says why it is empty', 'Not connected to a node')
    true('offline: it does not claim there are no transactions', 'No transactions yet' not in texts(), texts())
    shot('offline-empty-dark')
    click('Receive')
    state = synced_not('the addresses without a node', lambda s: len(s['addresses']) == 2)
    shows('offline: the addresses are listed', address, order)
    click('New address')
    shows('offline: a new address is refused in words', 'fully synced')
    click('\uf00d')  # close the message
    click('Send')
    enter('Receiver address', second)
    enter('Amount', '0.1')
    click('Transfer')
    shows('offline: a transfer is refused in words', 'fully synced')
    shot('offline-send-dark')
    click('\uf00d')
    true('offline: the app is still running', app.poll() is None)
    click('Transactions')

    mine(200, address)
    driver(0)
    wait('READY', lambda: count('READY'), 120)
    state = synced('the mined blocks', lambda s: s['count'] == 200, 400)
    true('the wallet is synced and has money', Decimal(state['spendable']) > 0, state['spendable'])

    # ---------- history of the mined blocks ----------
    top = state['transfers'][0]
    check('newest row: block height', str(height() - 1), top['height'])
    block = header(int(top['height']))
    check('newest row: amount is the block reward', xmr(block['reward']), top['amount'])
    check('newest row: time of the block', block['timestamp'], int(top['timestamp']))
    check('newest row: confirmations', height() - int(top['height']), int(top['confirmations']))
    date = time.strftime('%Y-%m-%d %H:%M', time.localtime(block['timestamp']))
    shows('the row shows date, amount and confirmations', date, top['amount'], '1 confirmation', '200 transactions')
    click('Show transaction details')
    shows('the details show height, date, id and address', top['height'], date, top['tx_id'], address)
    shot('history-mined-dark')
    click('Hide transaction details')

    # ---------- receive ----------
    click('Receive')
    state = synced('the addresses', lambda s: len(s['addresses']) == 2)
    check('the order address is marked', [False, True], [a['order'] for a in state['addresses']])
    shows('order address in the list', order, 'For an order')
    click('New address')
    state = synced('the new address', lambda s: len(s['addresses']) == 3)
    new = state['addresses'][2]['address']
    check('the new address is selected and unused', (2, False), (state['selected'], state['addresses'][2]['used']))
    shot('receive-new-dark')
    click('Copy address', [i[2] > 700 for i in found(fresh(), 'Copy address')].index(True))  # the button below the QR code
    end_at = time.time() + 15
    while True:
        copied = subprocess.run(['xclip', '-o', '-selection', 'clipboard'], capture_output=True, text=True, timeout=10).stdout
        if copied == new or time.time() > end_at:
            break
        time.sleep(1)
    check('Copy address copies the new address', new, copied)
    click(order)
    state = fresh()
    row = found(state, order)[0][3]
    copies = [i for i in found(state, 'Copy address') if i[4]]
    check('no copy button next to the order address or below the QR place', [], [i for i in copies if abs(i[3] - row) < 15 or i[2] > 700])
    shows('warning instead of the QR code', 'This address belongs to an order. Do not give it to anyone else.')
    shot('receive-order-dark')

    # ---------- send to two recipients ----------
    click('Send')
    click('+ Add Recipient')
    enter('Receiver address', second)
    enter('Amount', '0.5')
    enter('Receiver address', new, 1)
    enter('Amount', '1.234567890123', 1)
    state = review()
    details = state['details']
    check('confirm: recipients', [(second, '0.500000000000'), (new, '1.234567890123')], [(r['address'], r['amount']) for r in details['recipients']])
    true('confirm: a fee is shown', Decimal(details['fee']) > 0, details)
    check('confirm: total is amount plus fee', pico(details['total']), pico('1.734567890123') + pico(details['fee']))
    shows('confirm: addresses, fee and total on the screen', second, new, details['fee'], details['total'])
    check('nothing in the pool before Send', 0, len(pool()))
    shot('confirm-dark')
    click('Cancel')
    time.sleep(3)
    check('Cancel sends nothing', 0, len(pool()))
    check('Cancel keeps the fields', ['0.5', '1.234567890123'], [field('Amount'), field('Amount', 1)])

    state = review()
    enter('Wallet password', 'wrong')
    click('Send', len(found(fresh(), 'Send')) - 1)
    shows('wrong password message', 'Password is incorrect. Try again')
    time.sleep(3)
    check('a wrong password sends nothing', 0, len(pool()))
    shot('wrong-password-dark')

    details = state['details']
    enter('Wallet password', 'sample')
    click('Send', len(found(fresh(), 'Send')) - 1, repeat=2)
    wait('the transaction in the pool', pool, 120)
    wait('empty fields', lambda: [i[0] for i in ui()['items'] if i[1] in ('Amount', 'Receiver address')] == ['', ''], 60)
    time.sleep(8)
    waiting = pool()
    check('Send clicked twice: exactly one transaction in the pool', 1, len(waiting))
    check('the fee paid is the fee shown', pico(details['fee']), waiting[0]['fee'])
    tx_id = waiting[0]['id_hash']
    click('Transactions')
    state = synced('the pending row', lambda s: any(t['tx_id'] == tx_id for t in sent(s)))
    pending = [t for t in sent(state) if t['tx_id'] == tx_id][0]
    check('before the block: pending, no height', (True, ''), (pending['pending'], pending['height']))
    shows('the pending row on the screen', 'Pending')
    shot('history-pending-dark')

    mine(1, second)
    state = synced('the confirmed row', lambda s: any(t['tx_id'] == tx_id and not t['pending'] for t in sent(s)), 120)
    row = [t for t in sent(state) if t['tx_id'] == tx_id][0]
    tx = transaction(tx_id)
    block = header(tx['block_height'])
    wanted = sorted([(second, '0.500000000000'), (new, '1.234567890123')])
    check('history: destinations', wanted, sorted((d['address'], d['amount']) for d in row['destinations']))
    check('history: amount', '1.734567890123', row['amount'])
    check('history: fee is the fee in the chain', xmr(tx['fee']), row['fee'])
    check('history: block height', str(tx['block_height']), row['height'])
    check('history: time of the block', block['timestamp'], int(row['timestamp']))
    check('history: confirmations', height() - tx['block_height'], int(row['confirmations']))
    click('Sent')
    click('Show transaction details')
    shows('sent details on the screen', second, new, row['fee'], row['height'], tx_id, '0.500000000000', '1.234567890123')
    shot('history-sent-dark')
    click('Hide transaction details')
    click('All')

    click('Receive')
    state = synced('the address turns used', lambda s: s['addresses'][2]['used'])
    true('the new address is used after the payment', state['addresses'][2]['used'])
    click('Used')
    shows('the Used filter has it', new)
    shot('receive-used-dark')
    click('All')

    # ---------- the whole balance ----------
    mine(12, second)  # unlocks the change
    click('Transactions')
    synced('the new blocks', lambda s: any(t['tx_id'] == tx_id and int(t['confirmations']) >= 13 for t in sent(s)), 120)
    click('Send')
    enter('Receiver address', second)
    time.sleep(8)  # one more sync round, so that the balance stands still
    click('\uf534')
    before = fresh()['spendable']
    check('the whole balance button fills in the exact balance', before, field('Amount'))
    state = review()
    details = state['details']
    check('whole balance: amount plus fee is the balance before', pico(before), pico(details['amount']) + pico(details['fee']))
    check('whole balance: total', before, details['total'])
    shows('whole balance: confirm on the screen', details['amount'], details['fee'], before)
    check('nothing in the pool before Send', 0, len(pool()))
    shot('confirm-whole-balance-dark')
    enter('Wallet password', 'sample')
    click('Send', len(found(fresh(), 'Send')) - 1, repeat=2)
    wait('the field is empty', lambda: [i[0] for i in ui()['items'] if i[1] == 'Amount'] == [''], 240)
    time.sleep(8)
    waiting = pool()
    check('as many transactions in the pool as shown', details['count'], len(waiting))
    check('fees in the pool are the fee shown', pico(details['fee']), sum(t['fee'] for t in waiting))
    ids = sorted(t['id_hash'] for t in waiting)
    mine(1, second)
    click('Transactions')
    state = synced('the confirmed rows', lambda s: sorted(t['tx_id'] for t in sent(s) if not t['pending'] and t['tx_id'] in ids) == ids, 120)
    rows = [t for t in sent(state) if t['tx_id'] in ids]
    check('history: whole balance amount', pico(details['amount']), sum(pico(t['amount']) for t in rows))
    check('history: whole balance destination', {second}, {d['address'] for t in rows for d in t['destinations']})
    check('history: whole balance fees', [xmr(transaction(t['tx_id'])['fee']) for t in rows], [t['fee'] for t in rows])

    # ---------- security: seed phrase ----------
    SEED = 'Password to show the seed'
    CURRENT, NEW, AGAIN = 'Current password', 'New password (at least 8 characters)', 'New password again'
    PASSWORD = 'second-password-1'

    def words_on_screen():
        found_words = {}
        for text in texts():
            number, dot, word = text.partition('. ')
            if dot and number.isdigit() and word.isalpha():
                found_words[int(number)] = word
        return [found_words[n] for n in sorted(found_words)]

    def reveal(password):
        enter(SEED, password)
        click('Show seed phrase')

    def seed_shown():
        return wait('the seed words', lambda: (lambda s: s if s.get('words') else None)(ui()), 30)

    def change(current, new, again):
        enter(CURRENT, current)
        enter(NEW, new)
        enter(AGAIN, again)
        click('Change password', 1)  # the first one is the heading
        time.sleep(3)

    def password_fields():
        return [i[0] for i in fresh()['items'] if i[1] in (CURRENT, NEW, AGAIN)]

    click('Security')
    shot('security-dark')
    reveal('wrong-password')
    shows('seed: a wrong password is refused', 'Wrong password')
    check('seed: a wrong password shows no words', (0, []), (fresh()['words'], words_on_screen()))
    reveal('sample')
    shown = seed_shown()
    seed = words_on_screen()
    check('seed: the right password shows 25 words', (25, 25), (shown['words'], len(seed)))
    true('seed: they are the words of the wallet', shown['seedRight'])
    shows('seed: the warning', 'Anyone who has these words can take your money')
    shot('security-seed-dark')
    click('Transactions')
    click('Security')
    check('seed: words gone after leaving the tab', (0, []), (fresh()['words'], words_on_screen()))

    def clipboard():
        return subprocess.run(['xclip', '-o', '-selection', 'clipboard'], capture_output=True, text=True, timeout=10).stdout

    reveal('sample')
    seed_shown()
    click('Copy seed phrase')
    end_at = time.time() + 15
    while clipboard() != ' '.join(seed) and time.time() < end_at:
        time.sleep(1)
    check('seed: the copy button copies the 25 words', ' '.join(seed), clipboard())
    time.sleep(63)
    check('seed: hidden again after a minute', (0, []), (fresh()['words'], words_on_screen()))
    true('seed: removed from the clipboard after a minute', clipboard() != ' '.join(seed))

    # ---------- security: password ----------
    keys_file = os.path.join(work, 'wallets', 'sample.keys')
    change('not-the-password', PASSWORD, PASSWORD)
    shows('password: a wrong current password is refused', 'The current password is wrong')
    change('sample', 'short', 'short')
    shows('password: a short one is refused', 'too short')
    change('sample', PASSWORD, PASSWORD + 'x')
    shows('password: two different new ones are refused', 'do not match')
    check('password: the fields are empty afterwards', ['', '', ''], password_fields())
    # the wallet cannot write its keys file: a folder is in the way of the temporary file
    os.mkdir(keys_file + '.new')
    keys_before = open(keys_file, 'rb').read()
    change('sample', PASSWORD, PASSWORD)
    shows('password: a change that cannot be written says so', 'Your current password still works')
    true('password: the keys file is as before', open(keys_file, 'rb').read() == keys_before)
    os.rmdir(keys_file + '.new')
    change('sample', PASSWORD, PASSWORD)  # also shows that the file still has the old password
    shows('password: changed', 'Password changed')
    check('password: the fields are empty after the change', ['', '', ''], password_fields())
    shot('security-changed-dark')
    reveal('sample')
    shows('password: the old one no longer shows the seed', 'Wrong password')
    reveal(PASSWORD)
    true('password: the new one shows the same seed', seed_shown()['seedRight'])
    click('Hide')
    balance = fresh()['spendable']

    # ---------- restart ----------
    history = {t['tx_id']: (t['amount'], t['fee'], t['height'], sorted((d['address'], d['amount']) for d in t['destinations'])) for t in sent(state)}
    end(app)
    # neroshopd takes a while to end, an app that is started before that would wait for it forever
    wait_for_daemon = time.time() + 120
    app = None
    while subprocess.run(['pgrep', '-x', 'neroshopd'], capture_output=True).returncode == 0 and time.time() < wait_for_daemon:
        time.sleep(1)
    open(log_path + '.first', 'w').write(open(log_path, errors='replace').read())
    open(log_path, 'w').close()
    start()
    wait('the wallet again', lambda: count('REOPENED'), 180)
    check('password: the old one is refused after a restart', True, value('OLDPASSWORD') != '0')
    check('password: the new one logs in after a restart', '0', value('NEWPASSWORD'))
    driver(3)
    state = wait('the stored history', lambda: (lambda s: s if s.get('history') == 'offline' else None)(ui()), 120)
    offline = {t['tx_id']: sorted((d['address'], d['amount']) for d in t['destinations']) for t in sent(state)}
    check('offline after a restart: sent transactions with their destinations', {k: v[3] for k, v in history.items()}, offline)
    shows('offline: says that new payments are missing', 'Not connected to a node')
    shot('offline-history-dark')
    driver(0)
    wait('READY again', lambda: count('READY'), 180)
    state = synced('the history again', lambda s: len(sent(s)) >= len(history), 400)
    again = {t['tx_id']: (t['amount'], t['fee'], t['height'], sorted((d['address'], d['amount']) for d in t['destinations'])) for t in sent(state)}
    check('after a restart: the same sent transactions with their destinations', history, again)
    check('after a restart: the balance is still there', balance, synced('the balance', lambda s: s['spendable'] == balance, 180)['spendable'])
    click('Sent')
    click('Show transaction details')
    shows('after a restart: destinations on the screen', second)
    shot('history-restarted-dark')
    click('All')
    click('Receive')
    state = synced('the addresses again', lambda s: len(s['addresses']) == 3)
    check('after a restart: addresses, order mark and used', [(order, True, False), (new, False, True)], [(a['address'], a['order'], a['used']) for a in state['addresses'][1:]])

    # ---------- light theme ----------
    driver(2)
    click('Transactions')
    click('Sent')
    click('Show transaction details')
    shot('history-light')
    click('All')
    click('Receive')
    shot('receive-light')
    click('Security')
    shot('security-light')
    reveal(PASSWORD)
    seed_shown()
    shot('security-seed-light')
    click('Hide')
    mine(12, address)
    click('Send')
    synced('money again', lambda s: Decimal(s['spendable']) > 1, 180)
    enter('Receiver address', second)
    enter('Amount', '0.25')
    review()
    shot('confirm-light')
    click('Cancel')
    check('Cancel in the light theme sends nothing', 0, len(pool()))


try:
    run()
except (Stop, OSError, subprocess.SubprocessError, KeyError, IndexError, ValueError) as problem:
    import traceback
    failed = True
    traceback.print_exc()
    print('FAILED: %s' % problem, flush=True)
    subprocess.run(['import', '-window', 'root', os.path.join(out, 'failed.png')])
    for name in ('app.log', 'monerod.out'):
        path = os.path.join(out, name)
        if os.path.exists(path):
            lines = [l[:300] for l in open(path, errors='replace').read().split('\n') if 'TEST UI ' not in l]
            print('--- end of %s' % name)
            print('\n'.join(lines[-40:]), flush=True)
finally:
    for process in reversed(processes):
        end(process)

# the app itself must not print the seed or a password. "TEST" lines are the driver telling what is on the screen
printed = ''
for path in (log_path + '.first', log_path):
    if os.path.exists(path):
        printed += ''.join(l for l in open(path, errors='replace') if 'TEST ' not in l)
if seed:
    true('no password and no seed in the output of the app', 'second-password-1' not in printed and ' '.join(seed[:3]) not in printed)

# errors of the page itself
errors = set()
for path in (log_path + '.first', log_path):
    if os.path.exists(path):
        for line in open(path, errors='replace'):
            if 'WalletPage.qml:' in line and any(w in line for w in ('TypeError', 'ReferenceError', 'Error:', 'loop', 'Unable', 'Failed to get image')):
                errors.add(line.strip()[:300])
true('no errors of WalletPage.qml', not errors, sorted(errors))
print('ALL OK' if not failed else 'SOMETHING IS WRONG', flush=True)
sys.exit(1 if failed else 0)
