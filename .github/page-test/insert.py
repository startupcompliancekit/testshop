# insert.py <main.qml> <hub|account> <work folder>: adds driver.qml to the main window of a test build
import pathlib, sys
target, page, folder = sys.argv[1:]
driver = (pathlib.Path(__file__).parent / "driver.qml").read_text().replace("@PAGE@", page).replace("@DIR@", folder)
source = pathlib.Path(target).read_text()
at = source.index("    StackView {")
pathlib.Path(target).write_text(source[:at] + driver + source[at:])
if page == "openalias":  # lets the test choose something in the proxy box of the settings
    settings = pathlib.Path(target).parent / "components/SettingsDialog.qml"
    text = settings.read_text()
    assert "    property alias noProxyChosen:" in text
    settings.write_text(text.replace("    property alias noProxyChosen:", "    property alias proxyBoxForTest: proxyBox\n    property alias noProxyChosen:", 1))
