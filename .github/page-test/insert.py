# insert.py <main.qml> <hub|account|openalias|wallet> <work folder>: adds driver.qml to the main window of a test build
import pathlib, sys
target, page, folder = sys.argv[1:]
driver = (pathlib.Path(__file__).parent / ("driver-wallet.qml" if page == "wallet" else "driver.qml")).read_text().replace("@PAGE@", page).replace("@DIR@", folder)
source = pathlib.Path(target).read_text()
at = source.index("    StackView {")
pathlib.Path(target).write_text(source[:at] + driver + source[at:])
if page == "openalias":  # lets the test choose something in the proxy box of the settings
    settings = pathlib.Path(target).parent / "components/SettingsDialog.qml"
    text = settings.read_text()
    assert "    property alias noProxyChosen:" in text
    settings.write_text(text.replace("    property alias noProxyChosen:", "    property alias proxyBoxForTest: proxyBox\n    property alias noProxyChosen:", 1))
if page == "wallet":
    # Test build only: let the wallets of the app work on the private regtest chain of the test
    wallet = pathlib.Path("src/core/wallet/wallet.cpp")
    text = wallet.read_text()
    for old, new in (
        # a new wallet starts at the first block of that chain and accepts its block versions
        ('wallet_config_obj.m_language = "English";  // default language',
         'wallet_config_obj.m_language = "English";  // default language\n    wallet_config_obj.m_regtest = true;\n'
         '    wallet_config_obj.m_server = std::make_shared<monero::monero_rpc_connection>("http://127.0.0.1:38081");'),
        ('open_wallet(path, password, static_cast<monero::monero_network_type>(Wallet::network_type))',
         'open_wallet(path, password, static_cast<monero::monero_network_type>(Wallet::network_type), true)')):
        assert text.count(old) == 1, old
        text = text.replace(old, new)
    wallet.write_text(text)
