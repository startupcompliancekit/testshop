    // Test only: fills the app with sample data and helps run.sh to find what to click
    Item {
        id: testDriver
        z: 999
        width: 8; height: 120
        readonly property string page: "@PAGE@"
        readonly property string dir: "@DIR@"
        property int step: 0
        property int waited: 0
        property int theme: -1
        property string sellerId
        property var keys: []
        property var others: [] // listed by maple.leaf
        readonly property var products: [["Sencha Green Tea, 100 g", 42, 0.012], ["Ceramic Mug, Blue", 17, 0.05], ["Beeswax Candle", 63, 0.02], ["Linen Notebook A5", 8, 0.03], ["Lavender Soap Bar", 120, 0.01], ["Oak Phone Stand", 5, 0.08]]
        // name, orders (product: quantity), store rating, product rating
        readonly property var buyers: [
            { name: "river_oak", orders: [{0: 2}, {1: 1, 2: 1}], score: 1, comment: "Well packed and quick to arrive.", stars: [0, 5, "Fresh, and it smells wonderful."] },
            { name: "maple.leaf", orders: [{4: 4}], score: 1, comment: "Friendly answers to my questions." },
            { name: "quiet-pine", orders: [{2: 6, 0: 3}], score: 0, comment: "Took two weeks.", stars: [1, 4, "Nice colour, a little smaller than I expected it to be."] }
        ]
        readonly property var labels: ["Overview", "Customers", "Refresh", "Manage orders", "river_oak", "Copy user ID", "Send", "Receiver address", "Receiver address#2", "Amount", "Resolve", "+ Add Recipient", "Close", "Cancel", "Use this address",
            "Change picture", "Remove picture", "Save picture", "Save without picture", "Log out", "Log out#2", "Edit", "Edit#2", "Edit#3", "Remove", "Remove#4",
            "Save review", "Bad", "3 out of 5 stars", "Browse", "Wallet Password", "Confirm", "Seller: maple.leaf", "Pressed Flower Card",
            "7 days", "30 days", "12 months", "View all", "Beeswax Candle", "Inventory", "New  ▾", "Shipped  ▾", "Awaiting payment  ▾", "Needs attention  ▾", "Payment pending  ▾", "New", "Paid", "Shipped", "Completed", "Refunded", "Cancelled",
            "Transactions", "Receive", "Transfer", "New address", "All (4)", "Open (1)", "Completed (1)", "Cancelled (2)"]

        function log(text) { console.log("TEST " + text) }
        function check(ok, text) { if (!ok) throw new Error(text) }
        function wallet(name) { return dir + "/wallets/" + name }
        function register(name, avatar) {
            if (Wallet.isOpened()) Wallet.close(true)
            Wallet.createRandomWallet("sample", "sample", wallet(name))
            check(Wallet.isOpened(), "no wallet for " + name)
            const image = avatar ? Backend.uploadImageToObject(avatar, 0) : {}
            const result = Backend.registerUser(Wallet, name, User, image)
            check(result[0], "register " + name + ": " + result[1])
            if (avatar) Backend.saveAvatarImage(avatar, result[1])
            log("registered " + name)
        }
        // The app prepares photos in the background
        property var photos: ({})
        property var photoTokens: ({})
        function preparePhotos() { for (let i = 0; i < products.length; i++) photoTokens[Backend.prepareProductImage("file://" + dir + "/images/" + i + ".png", 0)] = i }
        Connections {
            target: Backend
            function onProductImageReady(token, image) { if (token in testDriver.photoTokens) testDriver.photos[testDriver.photoTokens[token]] = image }
        }
        property var uuids: ({}) // ratings belong to the id of a listing, not to its key
        function list(i) {
            check(photos[i] && photos[i].name, "photo " + i)
            const key = User.listProduct(products[i][0], "Sample product", 0.2, [], "", 0, [], [], [photos[i]],
                products[i][1], products[i][2], "XMR", "New", "Unspecified", 0, [0], [2], [0], [0], [], [])
            check(key, "listing " + i)
            Backend.saveProductImages([photos[i]], key)
            keys.push(key)
            const listed = User.inventory.find(function(item) { return item.key === key })
            check(listed && listed.listing_uuid, "id of listing " + i)
            uuids[key] = listed.listing_uuid
            log("listed " + products[i][0])
        }
        function buy(buyer) {
            register(buyer.name)
            if (page === "hub") {
                for (const order of buyer.orders) {
                    for (const i in order) log("cart " + User.addToCart(keys[i], order[i]))
                    const problem = User.createOrder("Sample Street 1", 2)
                    check(!problem, "order: " + problem)
                }
                if (buyer.stars) User.rateItem(uuids[keys[buyer.stars[0]]], buyer.stars[1], buyer.stars[2])
            }
            if (page === "openalias") log("OTHER " + User.getId())
            else User.rateSeller(sellerId, buyer.score, buyer.comment)
            if (page === "account" && buyer.name === "maple.leaf") {
                others = ["Pressed Flower Card", "Cork Coaster"].map(function(name, i) {
                    const key = User.listProduct(name, "Sample product", 0.2, [], "", 0, [], [], [photos[i + 1]], 9, 4.5, "USD", "New", "Unspecified", 0, [0], [2], [0], [0], [], [])
                    Backend.saveProductImages([photos[i + 1]], key)
                    return key
                })
                mapleId = User.getId()
            }
        }
        property string mapleId
        // What green_shop has on the Account page. One step per second, so that the reviews have different times
        function prepare(i) {
            if (i === 0) User.delistProduct(others[1]) // still logged in as maple.leaf
            else if (i === 1) register("fresh")
            else if (i === 2) login("green_shop")
            else if (i === 3) [keys[0], keys[4], others[0], others[1]].forEach(function(key) { User.addToFavorites(key) })
            else if (i === 4) User.rateSeller(mapleId, 1, "Quick answers to my questions.")
            else if (i === 5) User.rateItem(others[0], 5, "Lovely colours, and it arrived flat.")
            else User.rateItem(others[1], 2, "One corner was broken.")
        }
        function login(name) {
            if (Wallet.isOpened()) Wallet.close(true)
            const error = Backend.loginWithWalletFile(Wallet, wallet(name) + ".keys", "sample", User)
            check(error === 0, "login " + name + ": " + error)
        }
        function loginWithSeed() {
            const seed = Wallet.getSeed(), id = User.getId()
            Wallet.close(true)
            const error = Backend.loginWithMnemonic(Wallet, seed, 0, User)
            check(error === 0 && User.getId() === id, "login with seed: " + error)
            log("SEED LOGIN")
        }
        function emptyStore() {
            register("fresh")
            pageStack.goToMain()
            pageStack.lastPushedSource = ""
            open()
            log("EMPTY STORE")
        }
        property int size: 0
        function resize() {
            size = (size + 1) % 3
            mainWindow.width = [1024, 1600, 1024][size]
            mainWindow.height = [720, 1000, 600][size]
            log("RESIZED")
        }
        Component.onCompleted: { mainWindow.x = 0; mainWindow.y = 0 }
        function open() {
            navBar.checkButtonByIndex({ openalias: 0, wallet: 0, hub: 1, account: 4 }[page])
            pageStack.pushPage("qrc:/qml/pages/subpages/" + { openalias: "WalletPage", wallet: "WalletPage", hub: "StorePage", account: "AccountPage" }[page] + ".qml", StackView.Immediate)
        }
        function next() {
            const n = page === "openalias" ? 0 : products.length
            const buyers = page === "openalias" ? [testDriver.buyers[0]] : page === "account" ? [0, 2, 1].map(function(i) { return testDriver.buyers[i] }) : testDriver.buyers
            const extra = page === "account" ? 7 : 0
            if (step === 0) {
                if (!DaemonManager.daemonConnected) { check(++waited < 120, "daemon not connected"); return }
                if (Wallet.fileExists(wallet("green_shop"))) { // started again
                    login("green_shop")
                    open()
                    timer.stop()
                    log("READY")
                    return
                }
            } else if (step === 1) {
                if (page !== "openalias" && page !== "wallet") preparePhotos()
                register("green_shop", dir + "/images/avatar.png")
                sellerId = User.getId()
            } else if (page === "wallet") { // an empty wallet is all it needs
                open()
                timer.stop()
                log("READY")
            } else if (step < 2 + n) {
                if (step === 2 && Object.keys(photos).length < n) { check(++waited < 150, "photos not ready"); return }
                list(step - 2)
            } else if (step < 2 + n + buyers.length) {
                buy(buyers[step - 2 - n])
            } else if (step < 2 + n + buyers.length + extra) {
                prepare(step - 2 - n - buyers.length)
            } else if (step === 2 + n + buyers.length + extra) {
                Wallet.close(true)
                const error = Backend.loginWithWalletFile(Wallet, wallet("green_shop") + ".keys", "sample", User)
                check(error === 0 && User.getId() === sellerId, "login " + error)
                if (page === "account") log("AGES " + [0, 45, 291, 400].map(function(days) {
                    return Backend.getAccountAge({ created_at: new Date(Date.now() - (days * 24 + 1) * 3600000).toISOString().slice(0, 19) + "Z" })
                }).join(","))
            } else {
                open()
                timer.stop()
                log("SELLER " + sellerId)
                log("READY")
            }
            step++
        }
        function all(item, test, found) {
            if (!item.visible) return found
            if (test(item)) { found.push(item); return found }
            for (let i = 0; i < item.children.length; i++) all(item.children[i], test, found)
            return found
        }
        // The first item with this text, or the second with "text#2"
        function find(item, label) {
            const parts = label.split("#")
            return all(item, function(i) { return i.width > 0 && (i.text === parts[0] || i.placeholderText === parts[0]) }, [])[(parts[1] || 1) - 1]
        }
        // A window that is declared inside a page
        function inner(item, name) {
            for (let i = 0; i < item.resources.length; i++) if (item.resources[i][name] !== undefined && item.resources[i].contentItem) return item.resources[i]
            for (let i = 0; i < item.children.length; i++) {
                const found = inner(item.children[i], name)
                if (found) return found
            }
            return null
        }
        function chooseProxy(name) {
            const box = settingsDialog.proxyBoxForTest
            box.currentIndex = box.model.indexOf(name)
            box.activated(box.currentIndex)
            if (name === "Tor") ProxyManager.useTorProxy() // what the app does when Tor says it is ready
            log("PROXY " + name)
        }
        function report() {
            for (const label of labels) {
                const prompt = page === "openalias" ? inner(pageStack.currentItem, "alias") : page === "account" ? inner(pageStack.currentItem, "buttonModel") : null
                const top = messageBox.visible ? messageBox : prompt && prompt.visible ? prompt : mainWindow
                const popup = top === mainWindow && testDriver.Overlay.overlay.visible
                const item = (popup ? find(testDriver.Overlay.overlay, label) : undefined) || find(top.contentItem, label) // the popup may be a tooltip
                if (!item) continue
                const at = item.mapToGlobal(item.width / 2, item.height / 2)
                log("AT " + label + "=" + Math.round(at.x) + " " + Math.round(at.y))
            }
            const p = pageStack.currentItem
            if (page === "hub" && p.customerOrders !== undefined) {
                const s = p.salesStats
                const tabs = Array.from(p.contentItem.children).find(function(i) { return i.currentIndex !== undefined && i.anchors.margins === 20 })
                const fits = Math.round(tabs.y + tabs.height) === Math.round(p.height - 20) && Array.from(tabs.children).every(function(i) { return !i.visible || i.height === tabs.height })
                log("FACTS " + JSON.stringify({ fits: fits, loaded: p.reviewsLoaded, orders: p.customerOrders.length, sales: p.sales.length, completed: p.completedSales, soldOut: p.soldOutProducts, reputation: p.reputation,
                    period: p.salesPeriod, stats: [s.orders, s.items, s.customers, s.value, s.bars.length, s.bars[s.bars.length - 1].orders],
                    best: p.bestSellers.map(function(row) { return row.product.product_name + ":" + row.quantity }),
                    status: p.customerOrders.map(function(o) { return o.statusText }), rows: all(p, function(i) { return /^#[0-9a-f]{8}$/.test(i.text) }, []).length,
                    reviews: p.reviews.length, dated: p.reviews.filter(function(r) { return p.time(r.timestamp) > 0 }).length }))
            } else if (page === "hub") {
                log("FACTS " + JSON.stringify({ page: ("" + p).split("_")[0], name: p.userModel ? p.userModel.display_name : p.model ? p.model.product_name : "" }))
            } else if (page === "account") {
                const facts = { page: ("" + p).split("_")[0], logged: User.logged, wallet: Wallet.isOpened(), message: messageBox.visible ? messageBox.text : "" }
                if (p.accountAge !== undefined) {
                    Object.assign(facts, { name: p.userModel.display_name, age: p.accountAge, ratings: p.ratingsCount,
                        good: Backend.getSellerGoodRatings(p.ratingsModel), bad: Backend.getSellerBadRatings(p.ratingsModel),
                        picture: p.userModel.avatar ? p.userModel.avatar.name : "",
                        favorites: User.favorites.map(function(item) { return item.product_name || (item.loading ? "loading" : "not found") }),
                        reviews: p.reviews.map(function(item) { return (item.seller_id ? "thumb " + item.score : "stars " + item.stars) + (item.listing ? " " + item.listing.product_name : "") + ": " + item.comments }) })
                } else if (p.userModel) facts.name = p.userModel.display_name
                else if (p.model) facts.name = p.model.product_name
                log("FACTS " + JSON.stringify(facts))
            }
            if (page === "wallet" && p.shownTransfers !== undefined)
                log("FACTS " + JSON.stringify({ transfers: p.transfers.length, addresses: p.subaddresses.length, message: messageBox.visible ? messageBox.text : "" }))
            if (page === "openalias") {
                const prompt = inner(p, "alias")
                const line = function(box) { return box.visible ? box.text.split("\n\n").join(" | ") : "" }
                const fields = all(p, function(i) { return i.lookupId !== undefined }, [])
                log("FACTS " + JSON.stringify({ to: fields.map(function(i) { return i.text }), amount: (find(p, "Amount") || { text: "" }).text,
                    busy: fields.some(function(i) { return i.lookupId !== 0 }), prompt: line(prompt), message: line(messageBox) }))
            }
            log("REPORTED")
        }
        // Places to click for run.sh: next theme, report, open the page again, use no proxy, use Tor
        MouseArea { width: 8; height: 8; onClicked: {
            testDriver.theme = (testDriver.theme + 1) % 3
            const name = ["DefaultDark", "DefaultLight", "PurpleDust"][testDriver.theme]
            NeroshopComponents.Style.darkTheme = name !== "DefaultLight"
            NeroshopComponents.Style.themeName = name
            testDriver.log("THEME " + name)
        } }
        MouseArea { y: 16; width: 8; height: 8; onClicked: testDriver.report() }
        MouseArea { y: 32; width: 8; height: 8; onClicked: testDriver.open() }
        MouseArea { y: 48; width: 8; height: 8; onClicked: testDriver.page !== "openalias" ? pageStack.goBack() : testDriver.chooseProxy("None") }
        MouseArea { y: 64; width: 8; height: 8; onClicked: testDriver.page === "account" ? testDriver.loginWithSeed() : testDriver.page === "hub" ? testDriver.emptyStore() : testDriver.chooseProxy("Tor") }
        // Seller Hub: another window size, a product runs out of stock
        MouseArea { y: 80; width: 8; height: 8; onClicked: testDriver.resize() }
        MouseArea { y: 96; width: 8; height: 8; onClicked: { User.setStockQuantity(testDriver.keys[5], 0); testDriver.log("SOLD OUT") } }
        // Two orders with a delivery status, until the next refresh. And the status for every kind of order
        MouseArea { y: 112; width: 8; height: 8; onClicked: {
            const p = pageStack.currentItem
            p.orders = p.customerOrders.map(function(o, i) { return Object.assign({}, o, { direct: "paid", shippingStatus: ["shipped", "completed", "", ""][i] }) })
            const direct = function(saved, direct, shipping) { const r = p.orderStatus(saved, undefined, { status: "New", direct: direct, shippingStatus: shipping }); return r.statusText + "/" + r.group }
            const escrow = function(phase, hint, shipping) { const r = p.orderStatus("", { phase: phase, hint: hint, state: "", stage: "active" }, { shippingStatus: shipping }); return r.statusText + "/" + r.group }
            testDriver.log("CASES " + [direct("", "", ""), direct("", "unpaid", ""), direct("", "partial", ""), direct("", "pending", ""), direct("", "paid", ""), direct("", "missing", ""),
                direct("", "paid", "shipped"), direct("New", "paid", "shipped"), direct("Shipped", "paid", "completed"), direct("Refunded", "paid", "completed"), direct("Paid", "unpaid", ""),
                escrow("funded", "ship", ""), escrow("funded", "ship", "shipped"), escrow("releasing", "", "shipped"), escrow("disputed", "", "shipped")].join(", ") + ".")
            testDriver.log("DELIVERY")
        } }
        // An open message box or dialog blocks the clicks on the places above
        Timer {
            interval: 700; repeat: true
            running: messageBox.visible || (testDriver.page !== "openalias" && (testDriver.Overlay.overlay.visible || (testDriver.box !== null && testDriver.box.visible)))
            onTriggered: testDriver.report()
        }
        readonly property var box: pageStack.currentItem ? inner(pageStack.currentItem, "buttonModel") : null
        Timer {
            id: timer
            interval: 1000; repeat: true; running: true
            onTriggered: {
                try { testDriver.next() } catch (e) { stop(); testDriver.log("FAILED at step " + testDriver.step + ": " + e) }
            }
        }
    }

