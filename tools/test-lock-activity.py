"""Exercise lock activity callbacks in Qt's JS engine without PAM or a display."""
from pathlib import Path
from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine

app = QCoreApplication([])
source = (Path(__file__).resolve().parents[1] / 'desktop/shell/shell/plugins/lock/Service.qml').read_text()
body = source.split('id: inputWakeCheck', 1)[1].split('onExited: function(exitCode) {', 1)[1].split('}', 1)[0]
calls = source[source.index('  function runWake()'):source.index('  // An attempt already running')]
engine = QJSEngine()
for locked, code, expected in [(True, 0, 1), (False, 0, 0), (True, 3, 0), (True, 1, 0)]:
    script = """
    (function(lockRequested, code, expected) {
        var wakeProcess = {running: false}, arms = 0, resumes = 0, nudges = 0;
        function armBlankTimer() { arms++ }
        function resumeFingerprint() { resumes++ }
        function nudgeFingerprint() { nudges++ }
        %s
        var root = {lockRequested: lockRequested, refreshLockActivity: refreshLockActivity, runWake: runWake};
        function done(exitCode) { %s }
        done(code);
        return !wakeProcess.running && arms === expected && resumes === expected && nudges === expected;
    })(%s, %d, %d)
    """ % (calls, body, str(locked).lower(), code, expected)
    result = engine.evaluate(script)
    if result.isError() or not result.toBool():
        raise AssertionError((locked, code, result.toString()))
print('4 lock activity cases passed')
