    // Test only: makes two throw-away wallets on the private chain, opens the Wallet page and reports what is on the screen
    Item {
        id: testDriver
        width: 1; height: 1
        readonly property string dir: "@DIR@"
        property int seq: 0
        function log(text) { console.log("TEST " + text) }
        function check(ok, text) { if (!ok) throw new Error(text) }
        function wallet(name) { return dir + "/wallets/" + name }
        function create(name) {
            if (Wallet.isOpened()) Wallet.close(true)
            Wallet.createRandomWallet("sample", "sample", wallet(name))
            check(Wallet.isOpened(), "no wallet " + name)
            return Wallet.getPrimaryAddress()
        }
        function open(name) {
            if (Wallet.isOpened()) Wallet.close(true)
            const error = Wallet.open(wallet(name), "sample")
            check(error === 0, "could not open " + name + ": " + error)
        }
        function prepare() {
            settingsDialog.requirePasswordOnWithdrawal = true
            if (Wallet.fileExists(wallet("sample"))) { // started again
                Wallet.setNetworkTypeByString("mainnet") // regtest uses the mainnet address format
                // the test has changed the password before it started the app again
                if (Wallet.isOpened()) Wallet.close(true)
                const old = Wallet.open(wallet("sample"), "sample")
                log("OLDPASSWORD " + old)
                if (old === 0) Wallet.close(false)
                const changed = Wallet.open(wallet("sample"), "second-password-1")
                log("NEWPASSWORD " + changed)
                if (changed !== 0) open("sample")
                log("REOPENED")
                return
            }
            Wallet.setNetworkTypeByString("mainnet")
            log("SECOND " + create("second"))
            log("ADDRESS " + create("sample"))
            const order = Wallet.createUniqueSubaddressObject(0, "neroshop test-order 1")
            log("ORDER " + order.address)
            open("sample") // closing saves the label
            log("CREATED")
        }
        function show() {
            navBar.checkButtonByIndex(0)
            pageStack.pushPage("qrc:/qml/pages/subpages/WalletPage.qml", StackView.Immediate)
            log("SHOWN")
        }
        // The same call the app makes for a remote node
        function connect() {
            Wallet.nodeConnect("127.0.0.1", "38081")
            check(Wallet.isConnectedToDaemon(), "no connection to monerod")
            show()
            log("READY")
        }
        function theme(name) {
            NeroshopComponents.Style.darkTheme = name !== "DefaultLight"
            NeroshopComponents.Style.themeName = name
            log("THEME " + name)
        }
        function run(action) {
            try { action() } catch (e) { log("FAILED " + e) }
        }
        // Everything that can be seen, with the place to click. layer: 0 page, 1 popup, 2 message box
        function collect(item, layer, found) {
            if (!item.visible) return
            if (item === Overlay.overlay) layer = 1
            let text = typeof item.text === "string" ? item.text : ""
            if (item.echoMode === TextInput.Password) text = text.replace(/./g, "*")
            const hint = typeof item.placeholderText === "string" ? item.placeholderText : ""
            if ((text || hint) && item.width > 0) {
                const at = item.mapToGlobal(item.width / 2, item.height / 2)
                found.push([text, hint, Math.round(at.x), Math.round(at.y), item.enabled && item.opacity > 0 ? 1 : 0, layer])
            }
            for (let i = 0; i < item.children.length; i++) collect(item.children[i], layer, found)
        }
        // A dialog that is declared inside the page
        function inner(item) {
            for (let i = 0; i < item.resources.length; i++) if (item.resources[i].step !== undefined && item.resources[i].contentItem) return item.resources[i]
            for (let i = 0; i < item.children.length; i++) {
                const found = inner(item.children[i])
                if (found) return found
            }
            return null
        }
        function report() {
            const items = []
            collect(mainWindow.contentItem.parent, 0, items) // popups are next to the content, in the overlay
            if (messageBox.visible) collect(messageBox.contentItem, 2, items)
            const facts = { seq: ++seq, items: items }
            const page = pageStack.currentItem
            if (page && page.shownTransfers !== undefined) {
                const dialog = inner(page)
                facts.synced = Wallet.isSynced()
                facts.spendable = Wallet.getSpendableBalanceText()
                facts.count = page.transfers.length
                facts.history = page.historyState
                facts.words = page.seedWords.length
                facts.seedRight = facts.words > 0 && page.seedWords.join(" ") === Wallet.getSeed()
                // the mined rows are all alike: the first few, and everything that is not mining
                facts.transfers = page.transfers.filter(function(t, i) { return i < 3 || !t.is_incoming || t.destinations[0].address !== Wallet.getPrimaryAddress() })
                facts.addresses = page.subaddresses
                facts.selected = page.selectedIndex
                facts.step = dialog.step
                facts.details = dialog.details
            }
            log("UI " + JSON.stringify(facts))
        }
        // Three small places at the right edge of the window for the test to click: go on, dark, light
        Column {
            parent: mainWindow.contentItem.parent // the whole window, header included
            x: parent.width - 8
            z: 1000
            MouseArea { width: 8; height: 8; onClicked: testDriver.run(testDriver.connect) }
            MouseArea { width: 8; height: 8; onClicked: testDriver.theme("PurpleDust") }
            MouseArea { width: 8; height: 8; onClicked: testDriver.theme("DefaultLight") }
            MouseArea { width: 8; height: 8; onClicked: testDriver.run(testDriver.show) } // without a node
        }
        Timer {
            interval: 3000; running: true
            onTriggered: testDriver.run(testDriver.prepare)
        }
        Timer {
            interval: 500; repeat: true; running: true
            onTriggered: testDriver.run(testDriver.report)
        }
        Component.onCompleted: { mainWindow.x = 0; mainWindow.y = 0 }
    }

